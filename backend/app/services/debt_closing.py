"""Money from somebody who owes the shop, taken off what they owe.

(docs/debt-page.md)

A bank's message says who sent the money the way the bank writes a name,
``KEBEDE ALEMU BEKELE``, and for telebirr the last four digits of their phone
too.  Where that can only be one of the customers who owe, the money is
written down as their payment, and the owner is told so:

* the same person has paid for this customer before, or
* the phone is theirs, and their name or the exact amount agrees, or
* two words of their name agree, and so does the exact amount.

Where it can be two people, or nobody, or where a sale may be waiting for the
same amount, nothing is done: it stays in the evening's list, where somebody
says whose it is (:func:`customers_for`, :func:`pay_by_hand`).

A customer can say on their own page that they have paid, and give the bank's
number (:func:`say_paid`).  The number settles it if its money is here
already, or once it comes.  Until then it is only what they say, for somebody
in the shop to look into (:func:`answer`).

Everything written down here can be undone like any payment, and money taken
apart from a debt is never tied by itself again.
"""

from __future__ import annotations

import re
import uuid
from collections.abc import Iterable, Sequence
from dataclasses import dataclass, field
from datetime import date, datetime, timedelta
from decimal import Decimal

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core import names
from app.core.audit import AuditAction, record_audit
from app.core.clock import local_date
from app.core.db import utcnow
from app.core.errors import ConflictError, NotFoundError, ValidationError
from app.core.permissions import Permission
from app.core.tenancy import AuthContext, get_tenant_object, tenant_query
from app.core.wording import plain_money
from app.models.contacts import Customer
from app.models.credit import CreditKind, CreditTransaction
from app.models.payment_check import ClaimState, MatchedHow, MoneyArrival, PaymentClaim
from app.models.platform import Tenant
from app.models.sales import Payment, PaymentMethod
from app.models.system import NotificationKind
from app.services import credit, payment_check
from app.services.notifications import notify, recipients_for
from app.services.payment_check import (
    SAME_TIME,
    SETTLE_AFTER,
    SETTLE_BACK,
    ZERO,
    came_at,
    one_at_a_time,
)
from app.services.pricing import quantize_money

#: Money that is all somebody owes, or one debt of theirs, waits as long as
#: any other for the till to take it.  An amount that only their name speaks
#: for waits until a sale it may be for has had its hour too.
WAIT_WHEN_EXACT = SETTLE_AFTER
WAIT_OTHERWISE = SETTLE_AFTER + SAME_TIME
#: The most a customer can have the shop look into at once, and in one day.
MOST_WAITING = 3
MOST_IN_A_DAY = 10

#: The banks whose digits of the payer are the end of a phone number.  The
#: others give the end of an account, which says nothing of whose phone.
_PHONE_BANKS = frozenset({"telebirr", "cbe_birr"})
#: Words of a bank's own name, where the bank wrote itself for the payer.
_NOT_A_PERSON = frozenset({"bank", "telebirr", "telecom", "cbe", "cbebirr", "mpesa"})


# --------------------------------------------------------------------------- #
# Who owes, and who paid
# --------------------------------------------------------------------------- #


@dataclass(slots=True)
class Owing:
    """A customer who owes, and what: each debt's balance, and since when."""

    customer: Customer
    debts: list[tuple[Decimal, datetime, date]] = field(default_factory=list)

    @property
    def owed(self) -> Decimal:
        return quantize_money(sum((balance for balance, _, _ in self.debts), ZERO))


@dataclass(slots=True)
class Likely:
    """What speaks for money being from one customer."""

    customer: Customer
    #: What they owed when it came.
    owed: Decimal
    paid_before: bool
    phone: bool
    #: How many words of the payer's name are theirs.
    name: int
    #: It is all they owe, or one debt of theirs.
    exact: bool

    @property
    def is_sure(self) -> bool:
        return (
            self.paid_before
            or (self.phone and (self.name >= 1 or self.exact))
            or (self.name >= 2 and self.exact)
        )

    @property
    def why(self) -> list[str]:
        said = [
            ("paid_before", self.paid_before),
            ("phone", self.phone),
            ("name", self.name >= 1),
            ("amount", self.exact),
        ]
        return [reason for reason, holds in said if holds]

    @property
    def weight(self) -> tuple:
        return (self.is_sure, self.paid_before, self.phone, min(self.name, 2), self.exact)


def who_owes(db: Session, tenant_id: uuid.UUID) -> list[Owing]:
    """Every customer who owes the shop, whichever branch it is in."""
    rows = db.execute(
        select(
            Customer,
            CreditTransaction.original_amount - CreditTransaction.amount_paid,
            CreditTransaction.created_at,
            CreditTransaction.issued_on,
        )
        .join(CreditTransaction, CreditTransaction.customer_id == Customer.id)
        .where(
            CreditTransaction.tenant_id == tenant_id,
            CreditTransaction.kind == CreditKind.RECEIVABLE,
            CreditTransaction.cancelled_at.is_(None),
            CreditTransaction.original_amount > CreditTransaction.amount_paid,
        )
        .order_by(Customer.name, Customer.id)
    )
    found: dict[uuid.UUID, Owing] = {}
    for customer, balance, created_at, issued_on in rows:
        one = found.setdefault(customer.id, Owing(customer))
        one.debts.append((Decimal(balance), created_at, issued_on))
    return list(found.values())


def _was_there(created_at: datetime, issued_on: date, came: datetime, tz_name: str) -> bool:
    """Whether a debt was owed already when some money came.

    One copied out of the notebook today is from the day it was made.
    """
    return created_at <= came or issued_on < local_date(came, tz_name)


def payer_of(arrival: MoneyArrival) -> str | None:
    """Who sent it, unless the bank only names itself or another bank."""
    name = arrival.payer_name or ""
    if _NOT_A_PERSON & set(re.split(r"\W+", name.lower())):
        return None
    return name or None


def _phone_end(arrival: MoneyArrival) -> str | None:
    """The end of the payer's phone number, where that is what the bank gave."""
    number = arrival.payer_number
    if not number or len(number) < 4:
        return None
    if arrival.bank in _PHONE_BANKS or "telebirr" in (arrival.payer_name or "").lower():
        return number
    return None


def _paid_before(db: Session, arrival: MoneyArrival) -> set[uuid.UUID]:
    """The customers this same payer has paid for, as the same bank named them.

    Not by an amount that merely agreed: that was a guess at the sale, and
    says nothing of the person.
    """
    name = payer_of(arrival)
    if name is None or not (arrival.payer_number or len(names.words_of(name)) >= 2):
        return set()
    same = [
        MoneyArrival.bank == arrival.bank,
        func.lower(MoneyArrival.payer_name) == name.lower(),
        MoneyArrival.payer_number == arrival.payer_number
        if arrival.payer_number
        else MoneyArrival.payer_number.is_(None),
    ]
    return set(
        db.execute(
            select(Payment.customer_id)
            .join(MoneyArrival, MoneyArrival.payment_id == Payment.id)
            .join(Customer, Customer.id == Payment.customer_id)
            .where(
                MoneyArrival.tenant_id == arrival.tenant_id,
                MoneyArrival.id != arrival.id,
                MoneyArrival.matched_how.not_in((MatchedHow.AMOUNT, MatchedHow.SEEN)),
                *same,
                Payment.is_reversed.is_(False),
                Customer.is_walk_in.is_(False),
            )
            .distinct()
        ).scalars()
    )


def likely_payers(
    db: Session, arrival: MoneyArrival, owing: Iterable[Owing], tz_name: str
) -> list[Likely]:
    """What speaks for each of these customers having sent this money."""
    before = _paid_before(db, arrival)
    # Somebody who pays for two customers proves neither.
    known = before if len(before) == 1 else set()
    name, phone_end = payer_of(arrival), _phone_end(arrival)
    came = came_at(arrival)
    found = []
    for one in owing:
        there = [
            balance
            for balance, created_at, issued_on in one.debts
            if _was_there(created_at, issued_on, came, tz_name)
        ]
        owed = quantize_money(sum(there, ZERO))
        customer = one.customer
        found.append(
            Likely(
                customer=customer,
                owed=owed,
                paid_before=customer.id in known,
                phone=bool(phone_end) and (customer.phone or "").endswith(phone_end),
                name=max(
                    names.words_in_common(name, customer.name),
                    names.words_in_common(name, customer.company),
                ),
                exact=bool(there) and arrival.amount in {owed, *there},
            )
        )
    return found


# --------------------------------------------------------------------------- #
# Taking it off what they owe
# --------------------------------------------------------------------------- #


def _key_for(db: Session, arrival: MoneyArrival) -> str:
    """A key of its own each time: money undone here may go to another debt."""
    prefix = f"{credit.MONEY_KEY}{arrival.id}:"
    before = db.execute(
        select(func.count())
        .select_from(Payment)
        .where(
            Payment.tenant_id == arrival.tenant_id, Payment.idempotency_key.like(f"{prefix}%")
        )
    ).scalar_one()
    return f"{prefix}{before + 1}"


def _take_off(
    db: Session,
    tenant: Tenant,
    arrival: MoneyArrival,
    debts: Sequence[CreditTransaction],
    *,
    how: MatchedHow,
    by: uuid.UUID | None = None,
) -> list[Payment]:
    """This money, as a payment on these debts.  More than they come to stays over."""
    payments = credit.pay_with_money(
        db,
        tenant,
        debts,
        amount=min(Decimal(arrival.amount), credit.owed_on(debts)),
        method=arrival.method,
        paid_at=came_at(arrival),
        reference=arrival.reference,
        key=_key_for(db, arrival),
        by=by,
        label=None if by else "The money that came in",
    )
    payment_check.tie(db, arrival, payments[0], how=how, by=by)
    return payments


def _waiting_for_it(
    db: Session, arrival: MoneyArrival, customer_id: uuid.UUID
) -> tuple[Payment | None, bool]:
    """Payments of this amount whose money was not seen.

    The first is this customer's own, written down by hand before the money
    was known: it is that money, and must not be taken off twice.  The second
    says whether somebody else's sale, made within the hour, may be what the
    money is for.
    """
    came = came_at(arrival)
    others = False
    for one in payment_check.unseen_payments(
        db, arrival.tenant_id, since=came - SETTLE_BACK, amounts={Decimal(arrival.amount)}
    ):
        number = payment_check.tidy_number(one.payment.reference)
        if payment_check.is_a_number(number) and number != arrival.reference:
            continue
        if one.payment.customer_id == customer_id:
            if payment_check.may_go_to(arrival, one.payment):
                return one.payment, False
        elif abs(one.moment - came) <= SAME_TIME:
            others = True
    return None, others


def close_by_payer(
    db: Session, tenant_id: uuid.UUID, arrivals: Sequence[MoneyArrival], *, now: datetime
) -> int:
    """Money nobody claimed goes to what its payer owes.  Returns how many did.

    For the caller to hold: the shop's place in the queue, and the money.
    """
    waiting = [
        one
        for one in arrivals
        if one.let_go_at is None
        and one.set_aside_at is None
        and now - one.arrived_at >= WAIT_WHEN_EXACT
        and (payer_of(one) or _phone_end(one))
    ]
    if not waiting:
        return 0
    tenant = db.get(Tenant, tenant_id)
    if tenant.is_read_only or tenant.deletion_requested_at is not None:
        return 0
    closed = 0
    owing = who_owes(db, tenant_id)
    for arrival in sorted(waiting, key=came_at):
        sure = [
            one for one in likely_payers(db, arrival, owing, tenant.timezone) if one.is_sure
        ]
        if len(sure) != 1 or sure[0].owed < arrival.amount:
            continue
        who = sure[0]
        if now - arrival.arrived_at < (WAIT_WHEN_EXACT if who.exact else WAIT_OTHERWISE):
            continue
        written, somebody_elses = _waiting_for_it(db, arrival, who.customer.id)
        if written is not None:
            payment_check.tie(db, arrival, written, how=MatchedHow.PAYER)
            closed += 1
            continue
        if somebody_elses:
            continue
        debts = credit.open_debts(db, tenant_id, who.customer.id, for_update=True)
        if credit.owed_on(debts) < arrival.amount:
            continue
        _take_off(db, tenant, arrival, debts, how=MatchedHow.PAYER)
        _tell_it_was_paid(db, tenant, who.customer, arrival)
        closed += 1
        owing = who_owes(db, tenant_id)
    return closed


#: How each way of paying is said in a notice.
_WAY = {
    PaymentMethod.TELEBIRR: "telebirr",
    PaymentMethod.CBE_BIRR: "CBE Birr",
    PaymentMethod.BANK_TRANSFER: "bank transfer",
}


def _tell_it_was_paid(
    db: Session, tenant: Tenant, customer: Customer, arrival: MoneyArrival
) -> None:
    """The owner hears of a debt that went down with nobody writing it."""
    left = credit.customer_outstanding(db, tenant.id, customer.id)
    way = _WAY.get(arrival.method, "bank transfer")
    sender = arrival.payer_name
    came = f"It came by {way} from {sender}." if sender else f"It came by {way}."
    still = (
        f"{plain_money(left)} birr is left to pay." if left > ZERO else "Nothing is left to pay."
    )
    _tell(
        db,
        tenant,
        customer,
        kind=NotificationKind.DEBT_PAID,
        title=f"{customer.name} paid {plain_money(arrival.amount)} birr",
        body=f"{came} · {still}",
    )


def _tell(
    db: Session,
    tenant: Tenant,
    customer: Customer,
    *,
    kind: NotificationKind,
    title: str,
    body: str,
) -> None:
    for membership in recipients_for(db, tenant.id, Permission.REPORT_SALES):
        notify(
            db,
            tenant_id=tenant.id,
            user_id=membership.user_id,
            kind=kind,
            title=title,
            body=body,
            link=f"/contacts?customer={customer.id}",
            entity_type="customer",
            entity_id=customer.id,
        )
    db.flush()


# --------------------------------------------------------------------------- #
# Somebody says whose it is
# --------------------------------------------------------------------------- #


def customers_for(db: Session, ctx: AuthContext, arrival_id: uuid.UUID) -> list[dict]:
    """Who owes, for somebody to say whose money this was: the likeliest first."""
    ctx.require(Permission.REPORT_SALES, Permission.CREDIT_VIEW)
    arrival = get_tenant_object(db, MoneyArrival, arrival_id, ctx.tenant_id, label="Payment")
    owing = who_owes(db, ctx.tenant_id)
    owed_now = {one.customer.id: one.owed for one in owing}
    found = likely_payers(db, arrival, owing, ctx.tenant.timezone)
    # By name among equals: who_owes gives them so, and the sort keeps it.
    found.sort(key=lambda one: one.weight, reverse=True)
    return [
        {
            "customer_id": str(one.customer.id),
            "name": one.customer.name,
            "phone": one.customer.phone,
            "owed": str(owed_now[one.customer.id]),
            "why": one.why,
        }
        for one in found
    ]


def pay_by_hand(
    db: Session, ctx: AuthContext, arrival_id: uuid.UUID, customer_id: uuid.UUID
) -> None:
    """Somebody says this money is from a customer, for what they owe."""
    ctx.require(Permission.REPORT_SALES, Permission.CREDIT_PAYMENT_RECORD)
    one_at_a_time(db, ctx.tenant_id)
    arrival = get_tenant_object(
        db, MoneyArrival, arrival_id, ctx.tenant_id, label="Payment", for_update=True
    )
    customer = get_tenant_object(db, Customer, customer_id, ctx.tenant_id, label="Customer")
    if arrival.payment_id is not None:
        payment = db.get(Payment, arrival.payment_id)
        if payment.customer_id == customer.id and credit.made_by_money(payment):
            return
    payment_check.refuse_if_used(db, arrival)
    written, _ = _waiting_for_it(db, arrival, customer.id)
    if written is not None:
        payment_check.tie(db, arrival, written, how=MatchedHow.PERSON, by=ctx.user_id)
    else:
        debts = credit.open_debts(
            db,
            ctx.tenant_id,
            customer.id,
            branch_ids=ctx.visible_branch_ids(db),
            for_update=True,
        )
        if not debts:
            raise _nothing_owed()
        _take_off(db, ctx.tenant, arrival, debts, how=MatchedHow.PERSON, by=ctx.user_id)
    record_audit(
        db,
        action=AuditAction.MONEY_TIED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="money_arrival",
        entity_id=arrival.id,
        summary=(
            f"{arrival.amount} {ctx.tenant.currency} that came in "
            f"taken off what {customer.name} owes"
        ),
        payload={"customer_id": str(customer.id), "payment_id": str(arrival.payment_id)},
    )
    db.flush()


def _nothing_owed() -> ValidationError:
    return ValidationError("Nothing is left to pay.", code="nothing_owed")


# --------------------------------------------------------------------------- #
# The customer says they have paid
# --------------------------------------------------------------------------- #


def claims_of(
    db: Session, tenant_id: uuid.UUID, customer_id: uuid.UUID, *states: ClaimState
) -> list[PaymentClaim]:
    query = tenant_query(PaymentClaim, tenant_id).where(PaymentClaim.customer_id == customer_id)
    if states:
        query = query.where(PaymentClaim.state.in_(states))
    return list(
        db.execute(query.order_by(PaymentClaim.created_at.desc(), PaymentClaim.id)).scalars()
    )


def _method_of_number(number: str) -> PaymentMethod:
    """How it was paid, by the shape of the number: ``FT…`` is a bank's."""
    return (
        PaymentMethod.BANK_TRANSFER
        if re.fullmatch(r"FT[0-9]{5}[0-9A-Z]{5}", number)
        else PaymentMethod.TELEBIRR
    )


def say_paid(
    db: Session, tenant: Tenant, customer: Customer, *, number: str, amount: Decimal
) -> PaymentClaim:
    """What a customer says on their page: this number, this much.

    Money that is here and free goes to what they owe at once.  A number that
    was used is refused, without a word on whose it was.  Anything else waits,
    and somebody in the shop is told.
    """
    tidy = payment_check.tidy_number(number)
    if not payment_check.is_a_number(tidy):
        raise ValidationError(
            "That is not a payment number. It has letters and digits, like DAB1C2D3E4.",
            code="not_a_number",
        )
    amount = quantize_money(Decimal(amount))
    one_at_a_time(db, tenant.id)
    before = claims_of(db, tenant.id, customer.id)
    for claim in before:
        if claim.reference == tidy and claim.state != ClaimState.REFUSED:
            return claim
    debts = credit.open_debts(db, tenant.id, customer.id, for_update=True)
    if not debts:
        raise _nothing_owed()

    arrival = payment_check.money_with_number(db, tenant.id, tidy)
    used = (
        payment_check.payment_with_number(db, tenant.id, tidy)
        if arrival is None
        else db.get(Payment, arrival.payment_id)
        if arrival.payment_id is not None
        else None
    )
    if used is not None:
        raise _used(used, customer)

    waiting = [claim for claim in before if claim.state == ClaimState.WAITING]
    today = [claim for claim in before if utcnow() - claim.created_at < timedelta(days=1)]
    if len(waiting) >= MOST_WAITING or len(today) >= MOST_IN_A_DAY:
        raise ConflictError(
            "The shop is still looking at what you sent before. Call them if it is urgent.",
            code="too_many_claims",
        )
    claim = PaymentClaim(
        tenant_id=tenant.id,
        customer_id=customer.id,
        amount=amount,
        method=_method_of_number(tidy),
        reference=tidy,
        state=ClaimState.WAITING,
    )
    db.add(claim)
    db.flush()
    if arrival is not None and _take_claim(db, tenant, customer, claim, arrival, debts):
        return claim
    _tell(
        db,
        tenant,
        customer,
        kind=NotificationKind.PAYMENT_CLAIM,
        title=f"{customer.name} says they paid {plain_money(amount)} birr",
        body="Look in your account, then say if it came.",
    )
    return claim


def _used(payment: Payment, customer: Customer) -> ConflictError:
    if payment.customer_id == customer.id and payment.credit_transaction_id is not None:
        return ConflictError(
            "This payment is already here. It was taken off what you owe.",
            code="already_here",
        )
    # Whose it was is not for whoever is asking to know.
    return ConflictError("This payment was already used.", code="money_used")


def _take_claim(
    db: Session,
    tenant: Tenant,
    customer: Customer,
    claim: PaymentClaim,
    arrival: MoneyArrival,
    debts: Sequence[CreditTransaction],
) -> bool:
    """The money a customer gave the number of, taken off what they owe.

    Not when a sale made within the hour waits for the same amount: the number
    may have been read off the phone of whoever stood at the till.
    """
    if arrival.set_aside_at is not None or arrival.let_go_at is not None:
        return False
    written, somebody_elses = _waiting_for_it(db, arrival, customer.id)
    if somebody_elses:
        return False
    if written is not None:
        payment_check.tie(db, arrival, written, how=MatchedHow.NUMBER)
        payment = written
    else:
        payment = _take_off(db, tenant, arrival, debts, how=MatchedHow.NUMBER)[0]
        _tell_it_was_paid(db, tenant, customer, arrival)
    claim.state = ClaimState.TAKEN
    claim.amount = arrival.amount
    claim.method = arrival.method
    claim.payment_id = payment.id
    claim.answered_at = utcnow()
    db.flush()
    return True


def money_came_for_claims(db: Session, tenant: Tenant, arrivals: Iterable[MoneyArrival]) -> None:
    """Money just in, whose number a customer gave before its message came.

    For the caller to hold: the shop's place in the queue.
    """
    numbers = {
        one.reference: one for one in arrivals if one.reference and one.payment_id is None
    }
    if not numbers or tenant.is_read_only:
        return
    claims = db.execute(
        tenant_query(PaymentClaim, tenant.id)
        .where(
            PaymentClaim.state == ClaimState.WAITING, PaymentClaim.reference.in_(numbers)
        )
        .order_by(PaymentClaim.created_at)
    ).scalars().all()
    for claim in claims:
        arrival = numbers[claim.reference]
        if arrival.payment_id is not None:
            continue
        customer = db.get(Customer, claim.customer_id)
        debts = credit.open_debts(db, tenant.id, customer.id, for_update=True)
        if debts:
            _take_claim(db, tenant, customer, claim, arrival, debts)


def answer(
    db: Session,
    ctx: AuthContext,
    customer_id: uuid.UUID,
    claim_id: uuid.UUID,
    *,
    came: bool,
) -> PaymentClaim:
    """Somebody in the shop looked in the account: it came, or it did not."""
    ctx.require(Permission.CREDIT_PAYMENT_RECORD)
    one_at_a_time(db, ctx.tenant_id)
    claim = get_tenant_object(
        db, PaymentClaim, claim_id, ctx.tenant_id, label="Payment", for_update=True
    )
    if claim.customer_id != customer_id:
        raise NotFoundError("Payment not found")
    wanted = ClaimState.TAKEN if came else ClaimState.REFUSED
    if claim.state != ClaimState.WAITING:
        if claim.state == wanted:
            return claim
        raise ConflictError("Somebody has already answered this.", code="already_answered")
    customer = get_tenant_object(db, Customer, customer_id, ctx.tenant_id, label="Customer")
    if came:
        owed = credit.owed_on(
            credit.open_debts(
                db, ctx.tenant_id, customer.id, branch_ids=ctx.visible_branch_ids(db)
            )
        )
        if owed <= ZERO:
            raise _nothing_owed()
        payments = credit.record_customer_payment(
            db,
            ctx,
            customer.id,
            amount=min(Decimal(claim.amount), owed),
            method=claim.method,
            reference=claim.reference,
            idempotency_key=f"claim:{claim.id}",
            is_another=True,
        )
        claim.payment_id = payments[0].id
    claim.state = wanted
    claim.answered_at = utcnow()
    claim.answered_by_id = ctx.user_id
    record_audit(
        db,
        action=AuditAction.PAYMENT_CLAIM_ANSWERED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="payment_claim",
        entity_id=claim.id,
        summary=(
            f"{customer.name} said they paid {claim.amount}: "
            + ("it came" if came else "it did not come")
        ),
        payload={"reference": claim.reference},
    )
    db.flush()
    return claim


def waiting_claims(db: Session, ctx: AuthContext) -> list[tuple[PaymentClaim, Customer]]:
    """What customers say they paid that nobody has looked into yet, oldest first."""
    ctx.require(Permission.CREDIT_VIEW)
    return list(
        db.execute(
            select(PaymentClaim, Customer)
            .join(Customer, Customer.id == PaymentClaim.customer_id)
            .where(
                PaymentClaim.tenant_id == ctx.tenant_id,
                PaymentClaim.state == ClaimState.WAITING,
            )
            .order_by(PaymentClaim.created_at)
        ).tuples()
    )
