"""The page a customer has of what they owe, and the message that takes them to it.

(docs/debt-page.md)

Every customer can have a page of their own: what they took on credit, what
they paid, what is left, until when, and where to pay.  Its address is a
secret, sent to them by whoever they owe, from their own phone: this server
never writes to a customer (PRD 11.4).  It composes the message, polite and in
their language, and the shop's phone sends it by SMS or Telegram.

The page says what the shop's books say, and nothing else in them: no other
customer, no cost, no note that staff wrote to each other.  What it lists adds
up to what is left.  What was undone or voided is not on it.
"""

from __future__ import annotations

import json
import secrets
import uuid
from collections.abc import Iterable, Sequence
from dataclasses import dataclass, field
from datetime import date, datetime, timedelta
from decimal import Decimal

from sqlalchemy import delete, func, select
from sqlalchemy.orm import Session, selectinload

from app.core.audit import AuditAction, record_audit
from app.core.clock import day_start, local_date, local_today
from app.core.config import settings
from app.core.db import utcnow
from app.core.errors import NotFoundError, ValidationError
from app.core.ethiopian import say_day
from app.core.permissions import Permission
from app.core.phone import telegram_or_none
from app.core.tenancy import AuthContext, get_tenant_object, tenant_query
from app.core.wording import say_amount, say_goods
from app.models.catalogue import Product, ProductVariant
from app.models.contacts import Customer
from app.models.credit import CreditKind, CreditTransaction, FollowUpActivity, FollowUpKind
from app.models.payment_check import ClaimState, PaymentClaim
from app.models.platform import Tenant, TenantStatus
from app.models.sales import Payment, PaymentDirection, PaymentMethod, Sale, SaleLine, SaleStatus
from app.services import bank_messages, credit, debt_closing, payment_check
from app.services.branding import logo_url
from app.services.commerce import store_for_tenant
from app.services.pricing import quantize_money

ZERO = Decimal("0.00")

LANGUAGES = ("am", "en")
#: No 0/o, 1/i/l: a link is read out over the phone when a message is lost.
_LETTERS = "23456789abcdefghjkmnpqrstuvwxyz"
_TOKEN_LENGTH = 16
#: The most the page lists; what is older is one line, so it still adds up.
MOST_ENTRIES = 100
#: The most of one sale's lines it lists.
MOST_ITEMS = 12
#: How long the page says that a payment was looked for and not found.
SAY_REFUSED_FOR = timedelta(days=7)
#: Opened again within this long, it is the same visit.
SAME_VISIT = timedelta(minutes=10)
#: The most accounts a shop lists to pay into.
MOST_ACCOUNTS = 6


# --------------------------------------------------------------------------- #
# The link
# --------------------------------------------------------------------------- #


def link_of(customer: Customer) -> str | None:
    if not customer.page_token:
        return None
    return f"{settings.public_base_url}/d/{customer.page_token}"


def _customer(db: Session, ctx: AuthContext, customer_id: uuid.UUID) -> Customer:
    """A customer who can have a page: not the one everybody without a name is."""
    customer = get_tenant_object(db, Customer, customer_id, ctx.tenant_id, label="Customer")
    if customer.is_walk_in:
        raise ValidationError(
            "This customer has no page. Add the buyer with their name and phone first.",
            code="no_page",
        )
    return customer


def _with_link(db: Session, customer: Customer) -> str:
    if not customer.page_token:
        customer.page_token = "".join(secrets.choice(_LETTERS) for _ in range(_TOKEN_LENGTH))
        db.flush()
    return link_of(customer)


def open_link(db: Session, ctx: AuthContext, customer_id: uuid.UUID) -> str:
    """The link to a customer's page, made the first time it is asked for."""
    ctx.require(Permission.CREDIT_VIEW, Permission.CREDIT_FOLLOWUP)
    return _with_link(db, _customer(db, ctx, customer_id))


def close_link(db: Session, ctx: AuthContext, customer_id: uuid.UUID) -> None:
    """Shut the page to whoever holds its link.  The next message carries a new one."""
    ctx.require(Permission.CREDIT_VIEW, Permission.CREDIT_FOLLOWUP)
    customer = _customer(db, ctx, customer_id)
    if customer.page_token is None:
        return
    customer.page_token = None
    customer.page_opened_at = None
    record_audit(
        db,
        action=AuditAction.CREDIT_PAGE_LINK_CHANGED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="customer",
        entity_id=customer.id,
        summary=f"Closed the link to {customer.name}'s page",
    )
    db.flush()


def _of_token(db: Session, token: str) -> tuple[Customer, Tenant]:
    customer = None
    # Anything else cannot be a link of ours, and is not worth a question.
    if len(token) <= 32 and token.isascii() and token.isalnum():
        customer = db.execute(
            select(Customer).where(Customer.page_token == token)
        ).scalar_one_or_none()
    if customer is None or customer.is_walk_in:
        raise NotFoundError(
            "This page is closed. Ask the shop to send you a new link.", code="page_closed"
        )
    tenant = db.get(Tenant, customer.tenant_id)
    if tenant.status == TenantStatus.SUSPENDED or tenant.deletion_requested_at is not None:
        raise NotFoundError("This shop's pages are closed for now.", code="shop_closed")
    return customer, tenant


# --------------------------------------------------------------------------- #
# What they took, what they paid
# --------------------------------------------------------------------------- #


@dataclass(slots=True)
class Entry:
    """One line of the page.  ``amount`` is above zero for what they took."""

    kind: str
    at: datetime
    amount: Decimal
    #: Two things of one moment: the goods first, then what was paid for them.
    rank: int = 0
    items: list[dict] = field(default_factory=list)
    more_items: int = 0
    what_for: str | None = None
    method: str | None = None

    def as_dict(self, tz_name: str) -> dict:
        return {
            "kind": self.kind,
            "on": local_date(self.at, tz_name).isoformat(),
            "amount": str(abs(self.amount)),
            "takes_off": self.amount < ZERO,
            "items": self.items,
            "more_items": self.more_items,
            "what_for": self.what_for,
            "method": self.method,
        }


def _debts_of(db: Session, tenant_id: uuid.UUID, customer_id: uuid.UUID) -> list[CreditTransaction]:
    return list(
        db.execute(
            tenant_query(CreditTransaction, tenant_id)
            .where(
                CreditTransaction.customer_id == customer_id,
                CreditTransaction.kind == CreditKind.RECEIVABLE,
            )
            .options(selectinload(CreditTransaction.payments))
            # As it is now: money may have been taken off a moment ago.
            .execution_options(populate_existing=True)
        ).scalars()
    )


def _item_names(
    db: Session, lines: Iterable[SaleLine], language: str
) -> dict[uuid.UUID, tuple[str, str]]:
    """What each line's goods are called in a language, and what they are counted in.

    Nothing for a name where the sale's own words say it: they are what the
    customer was sold, whatever the shop calls it since.
    """
    wanted = {line.variant_id for line in lines}
    if not wanted:
        return {}
    rows = db.execute(
        select(
            ProductVariant.id,
            Product.name,
            Product.local_name,
            ProductVariant.name,
            Product.unit_of_measure,
        )
        .join(Product, Product.id == ProductVariant.product_id)
        .where(ProductVariant.id.in_(wanted))
    )
    found = {}
    for variant_id, name, local_name, variant_name, unit in rows:
        said = say_goods(name, local_name, language)
        if said == name:
            said = ""
        elif variant_name:
            said = f"{said} — {variant_name}"
        found[variant_id] = (said, unit)
    return found


def _items(sale: Sale, names: dict[uuid.UUID, tuple[str, str]]) -> tuple[list[dict], int]:
    # Each line's money only where the lines come to what the sale did: tax
    # or a discount on the whole would leave the reader a sum that is wrong.
    adds_up = sum((Decimal(line.line_total) for line in sale.lines), ZERO) == Decimal(
        sale.total_amount
    )
    listed = []
    for line in sale.lines[:MOST_ITEMS]:
        name, unit = names.get(line.variant_id, ("", ""))
        listed.append(
            {
                "name": name or line.description,
                "quantity": str(line.quantity),
                "unit": unit or None,
                "pack_name": line.pack_name,
                "units_per_pack": str(line.units_per_pack) if line.pack_name else None,
                "total": str(line.line_total) if adds_up else None,
            }
        )
    return listed, max(0, len(sale.lines) - MOST_ITEMS)


def _entries(
    db: Session, tenant: Tenant, debts: Sequence[CreditTransaction], language: str
) -> list[Entry]:
    """Everything the customer's page lists, the oldest first."""
    sales = {
        sale.id: sale
        for sale in db.execute(
            select(Sale)
            .where(Sale.id.in_({debt.sale_id for debt in debts if debt.sale_id}))
            .options(selectinload(Sale.lines))
        ).scalars()
    }
    shown = [
        debt
        for debt in debts
        if not (
            # A sale that never was, and a debt written down by mistake.
            (debt.sale_id and sales[debt.sale_id].status == SaleStatus.VOIDED)
            or (
                credit.written_by_hand(debt)
                and debt.cancelled_at is not None
                and Decimal(debt.amount_paid) == ZERO
            )
        )
    ]
    names = _item_names(
        db,
        [
            line
            for debt in shown
            if debt.sale_id
            for line in sales[debt.sale_id].lines[:MOST_ITEMS]
        ],
        language,
    )

    entries: list[Entry] = []
    paid: dict[uuid.UUID, Entry] = {}
    for debt in shown:
        sale = sales.get(debt.sale_id) if debt.sale_id else None
        if sale is not None:
            items, more = _items(sale, names)
            entries.append(
                Entry(
                    "took", sale.sold_at, Decimal(debt.original_amount), items=items,
                    more_items=more,
                )
            )
        else:
            entries.append(
                Entry(
                    "old",
                    day_start(debt.issued_on, tenant.timezone),
                    Decimal(debt.original_amount),
                    what_for=debt.what_for,
                )
            )
        for payment in debt.payments:
            if payment.is_reversed:
                continue
            amount = Decimal(payment.amount)
            if payment.direction != PaymentDirection.IN:
                entries.append(Entry("given_back", payment.paid_at, amount, rank=1))
                continue
            if payment.method == PaymentMethod.CREDIT_NOTE:
                entries.append(Entry("returned", payment.paid_at, -amount, rank=1))
                continue
            # What was handed over once is one line, however many debts it paid.
            key = payment.handover_id or payment.id
            if key in paid:
                paid[key].amount -= amount
                continue
            paid[key] = Entry(
                "paid", payment.paid_at, -amount, rank=1, method=str(payment.method)
            )
            entries.append(paid[key])
        if debt.cancelled_at is not None and debt.balance > ZERO:
            entries.append(Entry("let_go", debt.cancelled_at, -debt.balance, rank=2))
    entries.sort(key=lambda entry: (entry.at, entry.rank))
    return entries


def _this_round(entries: Sequence[Entry]) -> int:
    """Where the last round begins: after they last owed nothing.

    With nothing left, that is the round that has just ended, so that the page
    says what was paid off, and not only zero.
    """
    begins, running = 0, ZERO
    for index, entry in enumerate(entries[:-1]):
        running += entry.amount
        if running == ZERO:
            begins = index + 1
    return begins


def due_of(debts: Iterable[CreditTransaction], today: date) -> dict | None:
    """The day that comes first, and how much of what is left is for by then."""
    open_ones = [debt for debt in debts if debt.cancelled_at is None and debt.balance > ZERO]
    days = [debt.due_date for debt in open_ones if debt.due_date is not None]
    if not days:
        return None
    # Of days that have gone by, the last: by then all of it was to be paid.
    until = max((day for day in days if day < today), default=min(days))
    amount = quantize_money(
        sum(
            (
                debt.balance
                for debt in open_ones
                if debt.due_date is not None and debt.due_date <= until
            ),
            ZERO,
        )
    )
    return {
        "on": until,
        "amount": amount,
        "is_all": amount == credit.owed_on(open_ones),
        "state": "past" if until < today else "today" if until == today else "coming",
    }


def page(db: Session, token: str, *, language: str, by_shop: bool = False) -> dict:
    """What a customer sees at their link.

    ``by_shop`` is somebody in the shop looking at what their customer sees,
    which is not the customer having opened it.
    """
    customer, tenant = _of_token(db, token)
    now = utcnow()
    if not by_shop:
        last = customer.page_opened_at
        if last is None or now - last > SAME_VISIT:
            customer.page_opened_at = now
    if not tenant.is_read_only:
        # What they paid this morning is off before they look.
        payment_check.settle(db, tenant.id, now=now)
    db.flush()

    debts = _debts_of(db, tenant.id, customer.id)
    entries = _entries(db, tenant, debts, language)
    left = quantize_money(sum((entry.amount for entry in entries), ZERO))
    begins = _this_round(entries)
    cut = max(0, len(entries) - MOST_ENTRIES)
    before = entries[:cut]
    listed = [entry.as_dict(tenant.timezone) for entry in entries]
    today = local_today(tenant.timezone)
    due = due_of(debts, today) if left > ZERO else None
    store = store_for_tenant(db, tenant.id)
    return {
        "language": customer.page_language,
        "today": today.isoformat(),
        "currency": tenant.currency,
        "shop": {
            "name": tenant.name,
            "logo_url": logo_url(tenant),
            "phone": tenant.phone or (store.contact_phone if store else None),
            "telegram_username": telegram_or_none(store.telegram_username) if store else None,
            "address": tenant.address,
            "slug": store.slug if store else None,
        },
        "customer": {"name": customer.name},
        "left": str(left),
        "due": {**due, "on": due["on"].isoformat(), "amount": str(due["amount"])} if due else None,
        # Newest first: what somebody opens it to see is the last thing.
        "entries": listed[max(begins, cut) :][::-1],
        "earlier": listed[cut : max(begins, cut)][::-1],
        "before": (
            {"count": cut, "left": str(quantize_money(sum((e.amount for e in before), ZERO)))}
            if cut
            else None
        ),
        "accounts": accounts_of(tenant, language),
        "claims": [
            {
                "amount": str(claim.amount),
                "number": claim.reference,
                "state": str(claim.state),
                "on": local_date(claim.created_at, tenant.timezone).isoformat(),
            }
            for claim in _still_open(
                debt_closing.claims_of(db, tenant.id, customer.id), now
            )
        ],
        "can_say_paid": left > ZERO and not tenant.is_read_only,
    }


def _still_open(claims: Sequence[PaymentClaim], now: datetime) -> list[PaymentClaim]:
    """What they said they paid and nobody has found, of all they ever said.

    One that was not found is said for a week, or until they give that number
    again, or another whose money did come: the first was only typed wrong.
    """
    said = {one.reference for one in claims if one.state != ClaimState.REFUSED}
    found = max(
        (one.created_at for one in claims if one.state == ClaimState.TAKEN), default=None
    )
    still = []
    for one in claims:
        if one.state == ClaimState.WAITING:
            still.append(one)
        elif (
            one.reference not in said
            and one.answered_at
            and now - one.answered_at < SAY_REFUSED_FOR
            and (found is None or one.created_at > found)
        ):
            said.add(one.reference)
            still.append(one)
    return still


def say_paid(db: Session, token: str, *, number: str, amount: Decimal) -> str:
    """The customer says they paid.  Returns ``taken`` or ``waiting``."""
    customer, tenant = _of_token(db, token)
    if tenant.is_read_only:
        raise NotFoundError("This shop's pages are closed for now.", code="shop_closed")
    claim = debt_closing.say_paid(db, tenant, customer, number=number, amount=amount)
    return str(claim.state)


# --------------------------------------------------------------------------- #
# Where customers pay
# --------------------------------------------------------------------------- #


def _kept_accounts(tenant: Tenant) -> list[dict]:
    try:
        rows = json.loads(tenant.pay_to_json or "[]")
    except ValueError:
        return []
    return rows if isinstance(rows, list) else []


def accounts_of(tenant: Tenant, language: str) -> list[dict]:
    """Where customers pay this shop, each bank named in the reader's language."""
    return [
        {
            "bank": row["bank"],
            "bank_name": bank_messages.bank_name(row["bank"], language),
            "account_name": row["account_name"] or None,
            "account_number": row["account_number"],
        }
        for row in _kept_accounts(tenant)
    ]


def set_accounts(db: Session, ctx: AuthContext, accounts: Sequence[dict]) -> None:
    """Change where customers pay.

    The owner alone, and written down: whoever changes the number here has the
    customers' money sent to themselves.
    """
    ctx.require(Permission.SETTINGS_MANAGE)
    kept = []
    for row in accounts:
        account = {
            "bank": " ".join(str(row.get("bank") or "").split())[:60],
            "account_name": " ".join(str(row.get("account_name") or "").split())[:80],
            "account_number": " ".join(str(row.get("account_number") or "").split())[:40],
        }
        if not any(account.values()):
            continue
        if not account["bank"]:
            raise ValidationError("Choose the bank, or telebirr.", code="no_bank")
        if sum(char.isdigit() for char in account["account_number"]) < 4:
            raise ValidationError(
                "Write the account number, or the phone number for telebirr.",
                code="no_account_number",
            )
        kept.append(account)
    if len(kept) > MOST_ACCOUNTS:
        raise ValidationError(f"At most {MOST_ACCOUNTS} accounts can be listed.")
    before = _kept_accounts(ctx.tenant)
    if kept == before:
        return
    ctx.tenant.pay_to_json = json.dumps(kept, ensure_ascii=False) if kept else None

    def said(rows: list[dict]) -> str:
        return (
            ", ".join(
                f"{bank_messages.bank_name(row['bank'])} {row['account_number']}" for row in rows
            )
            or "none"
        )

    record_audit(
        db,
        action=AuditAction.PAY_TO_CHANGED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="tenant",
        entity_id=ctx.tenant_id,
        summary=f"Where customers pay: {said(before)} → {said(kept)}"[:500],
        payload={"before": before, "after": kept},
    )
    db.flush()


# --------------------------------------------------------------------------- #
# The message
# --------------------------------------------------------------------------- #

#: Our words at the end of a reminder, for a shop that has none of its own.
OUR_WORDS = {
    "en": "Please pay when you can. Thank you.",
    "am": "ሲመችዎት ይክፈሉን። እናመሰግናለን።",
}

#: Everything a message is put together from.
SAID = {
    "en": {
        "hello": "Hello {name},",
        "owes": "you have {left} left to pay at {shop}.",
        "due_coming": "The day to pay is {day}.",
        "due_today": "The day to pay is today.",
        "due_past": "The day to pay was {day}.",
        "part_coming": "The day to pay {part} of it is {day}.",
        "part_today": "The day to pay {part} of it is today.",
        "part_past": "The day to pay {part} of it was {day}.",
        "took_today": "you took goods for {amount} from {shop} today.",
        "took_then": "you took goods for {amount} from {shop} on {day}.",
        "left": "You have {left} left to pay.",
        "got": "your {amount} has reached {shop}. Thank you.",
        "finished": "You have paid everything.",
    },
    "am": {
        "hello": "ሰላም {name}፣",
        "owes": "በ{shop} የቀረዎት ዱቤ {left} ነው።",
        "due_coming": "የመክፈያ ቀኑ {day} ነው።",
        "due_today": "የመክፈያ ቀኑ ዛሬ ነው።",
        "due_past": "የመክፈያ ቀኑ {day} ነበር።",
        "part_coming": "ከዚህ ውስጥ የ{part} መክፈያ ቀን {day} ነው።",
        "part_today": "ከዚህ ውስጥ የ{part} መክፈያ ቀን ዛሬ ነው።",
        "part_past": "ከዚህ ውስጥ የ{part} መክፈያ ቀን {day} ነበር።",
        "took_today": "ዛሬ ከ{shop} የ{amount} ዕቃ ወስደዋል።",
        "took_then": "በ{day} ከ{shop} የ{amount} ዕቃ ወስደዋል።",
        "left": "የቀረዎት ዱቤ {left} ነው።",
        "got": "የከፈሉት {amount} ለ{shop} ደርሷል። እናመሰግናለን።",
        "finished": "ዱቤዎን ከፍለው ጨርሰዋል።",
    },
}


def _say_due(due: dict | None, currency: str, language: str, today: date) -> str:
    if due is None:
        return ""
    which = ("due_" if due["is_all"] else "part_") + due["state"]
    return SAID[language][which].format(
        day=say_day(due["on"], language, today=today),
        part=say_amount(due["amount"], currency, language),
    )


def words_of(tenant: Tenant, language: str) -> str:
    kept = tenant.reminder_words_am if language == "am" else tenant.reminder_words_en
    return kept or OUR_WORDS[language]


def message(
    db: Session,
    ctx: AuthContext,
    customer_id: uuid.UUID,
    *,
    kind: str,
    debt_id: uuid.UUID | None = None,
    payment_id: uuid.UUID | None = None,
    language: str = "en",
) -> dict:
    """What to send a customer, in both languages, for the shop's phone to send.

    ``reminder`` says what they owe; ``taken`` what they took just now;
    ``thanks`` what they just paid.  The words at the end of a reminder are
    the shop's own to change, so they come apart from the rest.
    """
    ctx.require(Permission.CREDIT_VIEW, Permission.CREDIT_FOLLOWUP)
    customer = _customer(db, ctx, customer_id)
    tenant = ctx.tenant
    today = local_today(tenant.timezone)
    debts = credit.open_debts(db, tenant.id, customer.id)
    left = credit.owed_on(debts)
    due = due_of(debts, today)

    amount, day = ZERO, today
    if kind == "taken":
        debt = get_tenant_object(
            db, CreditTransaction, debt_id, ctx.tenant_id, label="Credit transaction"
        )
        ctx.require_branch(debt.branch_id)
        if debt.customer_id != customer.id:
            raise NotFoundError("Credit transaction not found")
        amount, day = Decimal(debt.original_amount), debt.issued_on
    elif kind == "thanks":
        payment = get_tenant_object(db, Payment, payment_id, ctx.tenant_id, label="Payment")
        ctx.require_branch(payment.branch_id)
        if payment.customer_id != customer.id or payment.is_reversed:
            raise NotFoundError("Payment not found")
        amount = payment_check.total_of(payment_check.handover_of(db, payment))
    if kind != "thanks" and left <= ZERO:
        raise ValidationError("Nothing is left to pay.", code="nothing_owed")

    def said_in(lang: str) -> str:
        said = SAID[lang]
        fill = {
            "name": customer.name,
            "shop": tenant.name,
            "left": say_amount(left, tenant.currency, lang),
            "amount": say_amount(amount, tenant.currency, lang),
            "day": say_day(day, lang, today=today),
        }
        if kind == "reminder":
            parts = ["hello", "owes"]
        elif kind == "taken":
            parts = ["hello", "took_today" if day == today else "took_then", "left"]
        else:
            parts = ["hello", "got", "left" if left > ZERO else "finished"]
        sentences = [said[part].format(**fill) for part in parts]
        if kind != "thanks":
            sentences.append(_say_due(due, tenant.currency, lang, today))
        return " ".join(sentence for sentence in sentences if sentence)

    return {
        "kind": kind,
        "language": customer.page_language or language,
        "link": _with_link(db, customer),
        "texts": {
            lang: {
                "opening": said_in(lang),
                "words": words_of(tenant, lang) if kind == "reminder" else None,
                "our_words": OUR_WORDS[lang] if kind == "reminder" else None,
            }
            for lang in LANGUAGES
        },
        "may_keep_words": ctx.has(Permission.SETTINGS_MANAGE),
        "phone": customer.phone,
        "telegram_username": telegram_or_none(customer.telegram_username),
        "has_accounts": bool(_kept_accounts(tenant)),
        **seen_by_customer(db, customer),
    }


def seen_by_customer(db: Session, customer: Customer) -> dict:
    """When they were last written to, and when they last looked at their page."""
    last = db.execute(
        select(func.max(FollowUpActivity.occurred_at))
        .join(
            CreditTransaction, CreditTransaction.id == FollowUpActivity.credit_transaction_id
        )
        .where(
            FollowUpActivity.tenant_id == customer.tenant_id,
            FollowUpActivity.kind == FollowUpKind.MESSAGE_SENT,
            CreditTransaction.customer_id == customer.id,
        )
    ).scalar_one()
    return {
        "last_message_at": last.isoformat() if last else None,
        "opened_at": customer.page_opened_at.isoformat() if customer.page_opened_at else None,
    }


def note_sent(
    db: Session,
    ctx: AuthContext,
    customer_id: uuid.UUID,
    *,
    language: str,
    payment_id: uuid.UUID | None = None,
) -> FollowUpActivity | None:
    """A message was handed to the phone to send: kept with what it was about.

    With each debt that is still open, or, when all is paid, with those the
    payment went to.  Their page opens in the language they were written to in.
    """
    ctx.require(Permission.CREDIT_VIEW, Permission.CREDIT_FOLLOWUP)
    customer = _customer(db, ctx, customer_id)
    if language in LANGUAGES:
        customer.page_language = language
    branch_ids = ctx.visible_branch_ids(db)
    about = [
        debt.id for debt in credit.open_debts(db, ctx.tenant_id, customer.id, branch_ids=branch_ids)
    ]
    if not about and payment_id is not None:
        payment = get_tenant_object(db, Payment, payment_id, ctx.tenant_id, label="Payment")
        ctx.require_branch(payment.branch_id)
        about = [
            part.credit_transaction_id
            for part in payment_check.handover_of(db, payment)
            if part.credit_transaction_id is not None and part.customer_id == customer.id
        ]
    now = utcnow()
    noted = [
        FollowUpActivity(
            tenant_id=ctx.tenant_id,
            credit_transaction_id=debt_id,
            kind=FollowUpKind.MESSAGE_SENT,
            occurred_at=now,
            created_by_id=ctx.user_id,
        )
        for debt_id in about
    ]
    db.add_all(noted)
    db.flush()
    return noted[0] if noted else None


def was_not_sent(
    db: Session, ctx: AuthContext, customer_id: uuid.UUID, activity_id: uuid.UUID
) -> None:
    """They came back from the messages without sending it."""
    ctx.require(Permission.CREDIT_VIEW, Permission.CREDIT_FOLLOWUP)
    customer = _customer(db, ctx, customer_id)
    noted = get_tenant_object(
        db, FollowUpActivity, activity_id, ctx.tenant_id, label="Message", required=False
    )
    if (
        noted is None
        or noted.kind != FollowUpKind.MESSAGE_SENT
        or noted.created_by_id != ctx.user_id
        or noted.credit_transaction.customer_id != customer.id
    ):
        return
    db.execute(
        delete(FollowUpActivity)
        .where(
            FollowUpActivity.tenant_id == ctx.tenant_id,
            FollowUpActivity.kind == FollowUpKind.MESSAGE_SENT,
            FollowUpActivity.occurred_at == noted.occurred_at,
            FollowUpActivity.created_by_id == ctx.user_id,
            FollowUpActivity.credit_transaction_id.in_(
                select(CreditTransaction.id).where(CreditTransaction.customer_id == customer.id)
            ),
        )
        .execution_options(synchronize_session="fetch")
    )
    db.flush()


def set_words(db: Session, ctx: AuthContext, *, language: str, words: str | None) -> str:
    """The shop's own words for every reminder from now on; ours again when empty."""
    ctx.require(Permission.SETTINGS_MANAGE)
    kept = " ".join((words or "").split())[:250] or None
    if kept == OUR_WORDS[language]:
        kept = None
    if language == "am":
        ctx.tenant.reminder_words_am = kept
    else:
        ctx.tenant.reminder_words_en = kept
    db.flush()
    return words_of(ctx.tenant, language)


# --------------------------------------------------------------------------- #
# On the customer's screen in the apps
# --------------------------------------------------------------------------- #


def for_customer(db: Session, ctx: AuthContext, customer: Customer) -> dict | None:
    """What the shop's own screen of a customer says of their page."""
    if customer.is_walk_in:
        return None
    return {
        "link": link_of(customer),
        "has_accounts": bool(_kept_accounts(ctx.tenant)),
        **seen_by_customer(db, customer),
        "claims": [
            claim_out(claim)
            for claim in debt_closing.claims_of(
                db, ctx.tenant_id, customer.id, ClaimState.WAITING
            )
        ],
    }


def claim_out(claim) -> dict:
    return {
        "id": str(claim.id),
        "customer_id": str(claim.customer_id),
        "amount": str(claim.amount),
        "method": str(claim.method),
        "number": claim.reference,
        "state": str(claim.state),
        "at": claim.created_at.isoformat(),
        # Where the bank itself shows the payment, for whoever looks into it.
        "receipt_url": bank_messages.receipt_url(
            payment_check.bank_for(claim.method), claim.reference
        ),
    }
