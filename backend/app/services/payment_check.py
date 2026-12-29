"""Did the money come in?  (docs/payment-check.md)

A customer pays by telebirr or a bank transfer, into the owner's account.
The bank tells the owner's phone; whoever is at the till sees only what the
customer holds up, and that can be made up, or be yesterday's.  So a phone
the owner turned on for it passes on what the bank's messages say
(``services/bank_messages``), and here that meets the sales:

* **At the till.**  Before a sale paid that way is saved, the till asks
  whether that amount came in (:func:`look_for`).  One that has just come in
  is the customer's; when there are several, or it is older, somebody picks
  it by the payer's name.
* **By the number.**  With the owner's phone off, or on an iPhone, the number
  on the customer's own phone is typed in instead (:func:`look_up_number`).
* **Paying back ዱቤ.**  Money from somebody who owes the shop goes to what they
  owe, when it is plain who sent it (``services/debt_closing``).
* **In the evening.**  Money with no sale, and sales with no money, are
  listed (:func:`day_match`).

What holds everywhere:

* One amount that came in is tied to one payment, and no number is taken
  twice.  A payment that was split over several debts is one here
  (:func:`handover_of`).
* What somebody took apart stays apart.
* Nobody is stopped from selling because a message has not come.  The sale
  is saved, and shows in the evening as one whose money was not seen.
* What is not the bank's message is not kept: no balance, no account number,
  no text, and of the payer's number the last four digits.
"""

from __future__ import annotations

import hashlib
import json
import re
import secrets
import uuid
from collections.abc import Iterable, Sequence
from dataclasses import dataclass
from datetime import date, datetime, timedelta
from decimal import Decimal

from sqlalchemy import and_, delete, func, or_, select, update
from sqlalchemy.orm import Session

from app.core.app_version import current_policy
from app.core.audit import AuditAction, record_audit
from app.core.clock import day_end, day_start, local_today
from app.core.db import supports_row_locks, utcnow
from app.core.errors import (
    AuthenticationError,
    ConflictError,
    NotFoundError,
    PermissionDenied,
    ValidationError,
)
from app.core.permissions import Permission
from app.core.tenancy import AuthContext, get_tenant_object, tenant_query
from app.models.access import MembershipStatus, TenantMembership, User
from app.models.contacts import Customer
from app.models.credit import CreditTransaction
from app.models.organisation import Branch
from app.models.payment_check import MatchedHow, MoneyArrival, PaymentPhone
from app.models.platform import Tenant, TenantStatus
from app.models.sales import Payment, PaymentDirection, PaymentMethod, Sale, SaleStatus
from app.services import bank_messages
from app.services.pricing import quantize_money

ZERO = Decimal("0.00")

#: Money that came in this lately, alone in its amount, is the customer's at
#: the till: nobody has to say so.
FRESH = timedelta(minutes=5)
#: How far back the till looks for an amount.
TILL_LOOKS_BACK = timedelta(minutes=60)
#: Left alone this long for the till to take, before the amount alone decides
#: which sale it belongs to; and how long a sale waits before it counts as
#: one whose money was not seen.
SETTLE_AFTER = timedelta(minutes=15)
#: The most a sale and its money are apart for the amount alone to tie them.
SAME_TIME = timedelta(minutes=60)
#: How far back unclaimed money is still tied by itself.
SETTLE_BACK = timedelta(days=4)
#: A phone checks in every hour.  Not heard from for this long, it is off, or
#: has no connection, and what comes in may not be known here.
QUIET_AFTER = timedelta(hours=3)
#: Who paid is forgotten this long after money that no sale was found for.
FORGET_PAYER_AFTER = timedelta(days=90)
#: A sale sent this long after it was made was kept on a phone: the customer
#: is gone, so it is saved whatever became of the money meanwhile.
KEPT_AFTER = timedelta(minutes=2)
#: How long ago a message may be that a phone passes on.
OLDEST_MESSAGE = timedelta(days=4)
#: The most messages a phone sends at once.
MOST_AT_ONCE = 100

#: The ways of paying that a bank's message can show.
WAYS = (PaymentMethod.TELEBIRR, PaymentMethod.CBE_BIRR, PaymentMethod.BANK_TRANSFER)

#: The order money is listed in.  A phone that was off gets its messages all
#: together, so the moment alone leaves the order to the database.
NEWEST_FIRST = (
    MoneyArrival.arrived_at.desc(),
    MoneyArrival.created_at.desc(),
    MoneyArrival.id,
)


def _utc_iso(moment: datetime | None) -> str | None:
    return moment.isoformat() if moment is not None else None


# --------------------------------------------------------------------------- #
# The phones
# --------------------------------------------------------------------------- #


def _hash(key: str) -> str:
    return hashlib.sha256(key.encode("utf-8")).hexdigest()


_Span = tuple[datetime, datetime | None]


def _spans(phone: PaymentPhone) -> dict[str, list[_Span]]:
    """For each bank, every stretch of time the phone read its messages."""
    return {
        key: [
            (datetime.fromisoformat(since), datetime.fromisoformat(until) if until else None)
            for since, until in spans
        ]
        for key, spans in json.loads(phone.banks_json).items()
    }


def _keep_spans(phone: PaymentPhone, spans: dict[str, list[_Span]]) -> None:
    phone.banks_json = json.dumps(
        {
            key: [[_utc_iso(since), _utc_iso(until)] for since, until in stretches]
            for key, stretches in spans.items()
        }
    )


def banks_since(phone: PaymentPhone) -> dict[str, datetime]:
    """The banks a phone reads now, each with since when."""
    spans = _spans(phone)
    return {
        one["key"]: spans[one["key"]][-1][0]
        for one in bank_messages.banks()
        if one["key"] in spans and spans[one["key"]][-1][1] is None
    }


def _known_banks(keys: Iterable[str]) -> list[str]:
    chosen = [one["key"] for one in bank_messages.banks() if one["key"] in set(keys)]
    if not chosen:
        raise ValidationError("Choose at least one bank.", code="no_bank")
    return chosen


def _may_run_phones(db: Session, tenant_id: uuid.UUID, user_ids: Iterable) -> set[uuid.UUID]:
    """Which of these people may still have a phone pass on this shop's money."""
    wanted = {user_id for user_id in user_ids if user_id is not None}
    if not wanted:
        return set()
    memberships = db.execute(
        select(TenantMembership).where(
            TenantMembership.tenant_id == tenant_id,
            TenantMembership.user_id.in_(wanted),
            TenantMembership.status == MembershipStatus.ACTIVE,
        )
    ).scalars()
    return {
        one.user_id
        for one in memberships
        if one.user.is_active and Permission.SETTINGS_MANAGE in one.effective_permissions()
    }


def working_phones(db: Session, tenant_id: uuid.UUID) -> list[PaymentPhone]:
    phones = list(
        db.execute(
            tenant_query(PaymentPhone, tenant_id)
            .where(PaymentPhone.stopped_at.is_(None))
            .order_by(PaymentPhone.created_at)
        ).scalars()
    )
    if not phones:
        return []
    allowed = _may_run_phones(db, tenant_id, (phone.created_by_id for phone in phones))
    return [phone for phone in phones if phone.created_by_id in allowed]


def _ways_of(phones: Iterable[PaymentPhone]) -> list[str]:
    ways = {bank_messages.method_of(key) for phone in phones for key in banks_since(phone)}
    return [way.value for way in WAYS if way.value in ways]


def for_session(db: Session, tenant: Tenant) -> dict:
    """What a till has to know: whether to check, and which ways are watched.

    Checking with no way watched, it asks for the number on the customer's
    phone: what is left to an owner whose only phone is an iPhone.
    """
    return {
        "at_till": tenant.check_payments_at_till,
        "ways": _ways_of(working_phones(db, tenant.id)),
    }


def _is_quiet(phone: PaymentPhone, now: datetime) -> bool:
    seen = phone.last_seen_at or phone.created_at
    return now - seen > QUIET_AFTER


def _phone_out(
    phone: PaymentPhone, *, names: dict, ctx: AuthContext, now: datetime, language: str
) -> dict:
    return {
        "id": str(phone.id),
        "name": phone.name,
        "owner_name": names.get(phone.created_by_id),
        "is_mine": phone.created_by_id == ctx.user_id,
        "banks": [
            {"key": key, "name": bank_messages.bank_name(key, language)}
            for key in banks_since(phone)
        ],
        "started_at": _utc_iso(phone.created_at),
        "last_seen_at": _utc_iso(phone.last_seen_at),
        "is_quiet": _is_quiet(phone, now),
    }


def _names(db: Session, user_ids: Iterable) -> dict[uuid.UUID, str]:
    wanted = {user_id for user_id in user_ids if user_id is not None}
    if not wanted:
        return {}
    return dict(db.execute(select(User.id, User.full_name).where(User.id.in_(wanted))).all())


def overview(db: Session, ctx: AuthContext, language: str = "en") -> dict:
    """The owner's settings: the switch, the phones, and the banks to choose from."""
    ctx.require(Permission.SETTINGS_MANAGE)
    now = utcnow()
    phones = working_phones(db, ctx.tenant_id)
    names = _names(db, (phone.created_by_id for phone in phones))
    return {
        "at_till": ctx.tenant.check_payments_at_till,
        "ways": _ways_of(phones),
        "phones": [
            _phone_out(phone, names=names, ctx=ctx, now=now, language=language)
            for phone in phones
        ],
        "banks": [
            {
                "key": one["key"],
                "name": bank_messages.bank_name(one["key"], language),
                "method": one["method"],
                "is_known": bool(one["seen"]),
            }
            for one in bank_messages.banks()
        ],
        # The app that can read the bank's messages; the usual one cannot.
        "owner_app_url": current_policy(db).owner_download_url,
    }


def set_at_till(db: Session, ctx: AuthContext, on: bool) -> None:
    """Turn the look-up at the till on or off."""
    ctx.require(Permission.SETTINGS_MANAGE)
    if ctx.tenant.check_payments_at_till == on:
        return
    ctx.tenant.check_payments_at_till = on
    record_audit(
        db,
        action=AuditAction.PAYMENT_CHECK_CHANGED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="tenant",
        entity_id=ctx.tenant_id,
        summary=f"Checking payments at the till turned {'on' if on else 'off'}",
    )


def start_phone(
    db: Session,
    ctx: AuthContext,
    *,
    name: str,
    banks: Sequence[str],
    app_version: str | None = None,
) -> tuple[PaymentPhone, str]:
    """Have the phone in this person's hand pass on what these banks say.

    Returns the phone and its key, which is told once and kept only there.
    """
    ctx.require(Permission.SETTINGS_MANAGE)
    now = utcnow()
    keys = _known_banks(banks)
    key = secrets.token_urlsafe(32)
    phone = PaymentPhone(
        tenant_id=ctx.tenant_id,
        name=" ".join(name.split())[:120] or "Phone",
        key_hash=_hash(key),
        app_version=app_version,
        last_seen_at=now,
        created_by_id=ctx.user_id,
    )
    _keep_spans(phone, {bank: [(now, None)] for bank in keys})
    db.add(phone)
    db.flush()
    record_audit(
        db,
        action=AuditAction.PAYMENT_PHONE_STARTED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="payment_phone",
        entity_id=phone.id,
        summary=f"{phone.name} passes on messages from {_bank_list(keys)}",
        payload={"banks": keys},
    )
    set_at_till(db, ctx, True)
    db.flush()
    return phone, key


def _bank_list(keys: Iterable[str]) -> str:
    return ", ".join(bank_messages.bank_name(key) for key in keys)


def change_phone(
    db: Session, ctx: AuthContext, phone_id: uuid.UUID, *, banks: Sequence[str]
) -> PaymentPhone:
    """Choose other banks for a phone; those it already had keep their since."""
    ctx.require(Permission.SETTINGS_MANAGE)
    phone = _my_shops_phone(db, ctx, phone_id)
    keys = _known_banks(banks)
    before = banks_since(phone)
    now = utcnow()
    if set(keys) != set(before):
        spans = _spans(phone)
        for key in set(before) - set(keys):
            spans[key][-1] = (before[key], now)
        for key in set(keys) - set(before):
            spans.setdefault(key, []).append((now, None))
        _keep_spans(phone, spans)
        record_audit(
            db,
            action=AuditAction.PAYMENT_PHONE_CHANGED,
            tenant_id=ctx.tenant_id,
            actor_user_id=ctx.user_id,
            entity_type="payment_phone",
            entity_id=phone.id,
            summary=f"{phone.name} passes on messages from {_bank_list(keys)}",
            payload={"banks": keys, "before": list(before)},
        )
        db.flush()
    return phone


def _my_shops_phone(db: Session, ctx: AuthContext, phone_id: uuid.UUID) -> PaymentPhone:
    phone = get_tenant_object(db, PaymentPhone, phone_id, ctx.tenant_id, label="Phone")
    if phone.stopped_at is not None:
        raise ConflictError("This phone has already been turned off.", code="phone_stopped")
    return phone


def stop_phone(db: Session, ctx: AuthContext, phone_id: uuid.UUID) -> None:
    """Stop a phone from passing anything on, from wherever its owner is signed in."""
    ctx.require(Permission.SETTINGS_MANAGE)
    phone = _my_shops_phone(db, ctx, phone_id)
    _stop(db, phone, by=ctx.user_id)


def stop_itself(db: Session, phone: PaymentPhone) -> None:
    """The phone's own switch, which must work with nobody signed in on it."""
    _stop(db, phone, by=phone.created_by_id)


def _stop(db: Session, phone: PaymentPhone, *, by: uuid.UUID | None) -> None:
    phone.stopped_at = utcnow()
    phone.stopped_by_id = by
    record_audit(
        db,
        action=AuditAction.PAYMENT_PHONE_STOPPED,
        tenant_id=phone.tenant_id,
        actor_user_id=by,
        entity_type="payment_phone",
        entity_id=phone.id,
        summary=f"{phone.name} no longer passes on bank messages",
    )
    db.flush()
    # With the last phone goes the asking at the till: nothing would answer
    # it.  An owner who wants the numbers typed turns the switch back on.
    if not working_phones(db, phone.tenant_id):
        tenant = db.get(Tenant, phone.tenant_id)
        tenant.check_payments_at_till = False
        db.flush()


def _takes_money_in(tenant: Tenant) -> bool:
    """Not a suspended shop, nor one its owner has asked us to erase."""
    return tenant.status != TenantStatus.SUSPENDED and tenant.deletion_requested_at is None


def phone_of_key(db: Session, key: str | None) -> PaymentPhone:
    """The phone that sent this key, if it may still pass anything on."""
    phone = None
    if key:
        phone = db.execute(
            select(PaymentPhone).where(PaymentPhone.key_hash == _hash(key))
        ).scalar_one_or_none()
    if (
        phone is None
        or phone.stopped_at is not None
        or not _takes_money_in(db.get(Tenant, phone.tenant_id))
        or phone.created_by_id not in _may_run_phones(db, phone.tenant_id, [phone.created_by_id])
    ):
        raise AuthenticationError(
            "This phone no longer passes on payments. Turn it on again in Suqe.",
            code="phone_stopped",
        )
    return phone


# --------------------------------------------------------------------------- #
# Taking in what a phone passes on
# --------------------------------------------------------------------------- #


@dataclass(slots=True)
class ArrivalInput:
    bank: str
    amount: Decimal
    received_at: datetime
    fingerprint: str
    sent_at: datetime | None = None
    payer_name: str | None = None
    payer_number: str | None = None
    reference: str | None = None


def one_at_a_time(db: Session, tenant_id: uuid.UUID) -> None:
    """Queue behind whoever is tying this shop's money to its sales.

    A lock that rows naming the shop do not wait for: sales go on being saved.
    """
    if supports_row_locks(db):
        db.execute(
            select(Tenant.id).where(Tenant.id == tenant_id).with_for_update(key_share=True)
        )


def take_in(
    db: Session,
    phone: PaymentPhone,
    arrivals: Sequence[ArrivalInput],
    *,
    phone_clock: datetime | None = None,
    app_version: str | None = None,
    rules_version: int | None = None,
) -> int:
    """Keep what a phone read in its bank messages.  Returns how much was new.

    ``phone_clock`` is what the phone's own clock said as it sent this; its
    times are put right by the difference.  An empty list is a phone saying
    it is still there.
    """
    now = utcnow()
    phone.last_seen_at = now
    phone.app_version = app_version or phone.app_version
    phone.rules_version = rules_version or phone.rules_version
    watching = banks_since(phone)
    skew = now - phone_clock if phone_clock is not None else timedelta(0)

    new: list[MoneyArrival] = []
    if arrivals:
        one_at_a_time(db, phone.tenant_id)
    for one in arrivals:
        arrived = min(one.received_at + skew, now)
        amount = quantize_money(Decimal(one.amount))
        since = watching.get(one.bank)
        if since is None or amount <= ZERO or now - arrived > OLDEST_MESSAGE:
            continue
        # Nothing from before its owner turned it on, however it got here.
        if arrived < since - timedelta(minutes=1):
            continue
        reference = tidy_number(one.reference)
        same_message = and_(
            MoneyArrival.phone_id == phone.id, MoneyArrival.fingerprint == one.fingerprint
        )
        # Told by the bank to two phones, or read again after the app was
        # installed afresh.
        same_money = and_(
            MoneyArrival.bank == one.bank, MoneyArrival.reference == reference
        )
        already = db.execute(
            select(MoneyArrival.id).where(
                MoneyArrival.tenant_id == phone.tenant_id,
                or_(same_message, same_money) if reference else same_message,
            )
        ).first()
        if already is not None:
            continue
        arrival = MoneyArrival(
            tenant_id=phone.tenant_id,
            phone_id=phone.id,
            bank=one.bank,
            method=PaymentMethod(bank_messages.method_of(one.bank)),
            amount=amount,
            payer_name=(" ".join((one.payer_name or "").split())[:80] or None),
            payer_number=_last_four(one.payer_number),
            reference=reference,
            arrived_at=arrived,
            sent_at=_believable(one.sent_at, arrived),
            fingerprint=one.fingerprint,
        )
        db.add(arrival)
        db.flush()
        new.append(arrival)

    for arrival in new:
        # A sale saved with the number typed in was waiting for just this.
        if arrival.reference is None:
            continue
        payment = payment_with_number(db, phone.tenant_id, arrival.reference, unseen=True)
        if payment is not None and arrival.amount >= total_of(handover_of(db, payment)):
            tie(db, arrival, payment, how=MatchedHow.NUMBER)
    db.flush()
    if new:
        from app.services import debt_closing

        debt_closing.money_came_for_claims(db, db.get(Tenant, phone.tenant_id), new)
    settle(db, phone.tenant_id, now=now)
    return len(new)


def _last_four(number: str | None) -> str | None:
    digits = re.sub(r"[^0-9]", "", number or "")
    return digits[-4:] or None


def _believable(sent_at: datetime | None, arrived: datetime) -> datetime | None:
    """When the bank sent it, unless the network's clock makes no sense."""
    if sent_at is None or not (arrived - OLDEST_MESSAGE <= sent_at <= arrived):
        return None
    return sent_at


#: As the banks number a transfer, and as telebirr does.
_NUMBERS = (
    re.compile(r"FT[0-9]{5}[0-9A-Z]{5}"),
    re.compile(r"(?<![0-9A-Z])(?=[0-9]*[A-Z])(?=[A-Z]*[0-9])[0-9A-Z]{10}(?![0-9A-Z])"),
)


def tidy_number(raw: str | None) -> str | None:
    """A payment's number as the bank writes it, however it was typed or pasted.

    Finds it in the link to a bank's receipt and in the bank's whole message
    too, which is what a customer's "share" button gives.
    """
    text = (raw or "").strip().upper()
    for shape in _NUMBERS:
        found = shape.search(text)
        if found:
            return found.group(0)
    last = re.split(r"[/=]", text.rstrip("/"))[-1]
    return re.sub(r"[^0-9A-Z]", "", last)[:40] or None


def is_a_number(number: str | None) -> bool:
    """Whether this can be a bank's number, and not somebody's own note."""
    return bool(number) and len(number) >= 8 and any(char.isdigit() for char in number)


# --------------------------------------------------------------------------- #
# Tying money to a payment
# --------------------------------------------------------------------------- #


def _standing():
    """A payment that stands: not undone, nor of a sale that was voided."""
    return and_(
        Payment.is_reversed.is_(False),
        or_(Sale.id.is_(None), Sale.status != SaleStatus.VOIDED),
    )


def handover_of(db: Session, payment: Payment) -> list[Payment]:
    """The payments that one handing over of money was split into, those that stand.

    1,000 birr that paid off one debt and part of the next is a payment on
    each, and the bank's message is about the 1,000.  A payment on its own is
    all there is of it.
    """
    if payment.handover_id is None:
        return [payment]
    return list(
        db.execute(
            select(Payment)
            .outerjoin(Sale, Sale.id == Payment.sale_id)
            .where(
                Payment.tenant_id == payment.tenant_id,
                Payment.handover_id == payment.handover_id,
                _standing(),
            )
            .order_by(Payment.created_at, Payment.id)
        ).scalars()
    )


def total_of(payments: Iterable[Payment]) -> Decimal:
    return quantize_money(sum((Decimal(one.amount) for one in payments), ZERO))


def handed_over(db: Session, payments: Sequence[Payment]) -> dict[uuid.UUID, Decimal]:
    """For each payment, how much was handed over with it, in one query for the lot."""
    split = {one.handover_id for one in payments if one.handover_id is not None}
    whole: dict[uuid.UUID, Decimal] = {}
    if split:
        whole = {
            handover_id: quantize_money(Decimal(total))
            for handover_id, total in db.execute(
                select(Payment.handover_id, func.sum(Payment.amount))
                .outerjoin(Sale, Sale.id == Payment.sale_id)
                .where(
                    Payment.tenant_id == payments[0].tenant_id,
                    Payment.handover_id.in_(split),
                    _standing(),
                )
                .group_by(Payment.handover_id)
            )
        }
    return {one.id: whole.get(one.handover_id, Decimal(one.amount)) for one in payments}


def _money_for(db: Session, payments: Sequence[Payment]) -> list[MoneyArrival]:
    if not payments:
        return []
    return list(
        db.execute(
            tenant_query(MoneyArrival, payments[0].tenant_id).where(
                MoneyArrival.payment_id.in_([payment.id for payment in payments])
            )
        ).scalars()
    )


def _refresh_seen(db: Session, payment: Payment) -> None:
    """A payment's money is seen once all of it is: two transfers may make one."""
    parts = handover_of(db, payment)
    came = sum((one.amount for one in _money_for(db, parts)), ZERO)
    enough = came >= total_of(parts)
    for part in parts:
        if not enough:
            part.money_seen_at = None
        elif part.money_seen_at is None:
            part.money_seen_at = utcnow()


def tie(
    db: Session,
    arrival: MoneyArrival,
    payment: Payment,
    *,
    how: MatchedHow,
    by: uuid.UUID | None = None,
) -> None:
    arrival.payment_id = payment.id
    arrival.matched_how = how
    arrival.matched_at = utcnow()
    arrival.matched_by_id = by
    db.flush()
    _refresh_seen(db, payment)
    db.flush()


def _untie(db: Session, arrival: MoneyArrival) -> None:
    if arrival.matched_how == MatchedHow.SEEN:
        # It was never a message, only somebody's word for one payment.
        db.delete(arrival)
    else:
        arrival.payment_id = None
        arrival.matched_how = None
        arrival.matched_at = None
        arrival.matched_by_id = None
        arrival.let_go_at = utcnow()
    db.flush()


def let_go(db: Session, payments: Iterable[Payment]) -> None:
    """Payments that no longer stand give their money back to be matched.

    Where only a part of what was handed over goes, a voided sale's, the money
    stays with the parts that still stand.
    """
    gone = [payment for payment in payments if payment.method in WAYS]
    if not gone:
        return
    # Behind any matching that is under way, which may be tying one of them.
    one_at_a_time(db, gone[0].tenant_id)
    ids = {payment.id for payment in gone}
    for payment in gone:
        still = [part for part in handover_of(db, payment) if part.id not in ids]
        for arrival in _money_for(db, [payment]):
            if still:
                arrival.payment_id = still[0].id
            else:
                _untie(db, arrival)
        payment.money_seen_at = None
        db.flush()
        if still:
            _refresh_seen(db, still[0])
    db.flush()


def _sale_number(db: Session, payment_id: uuid.UUID | None) -> str | None:
    if payment_id is None:
        return None
    return db.execute(
        select(Sale.number)
        .join(Payment, Payment.sale_id == Sale.id)
        .where(Payment.id == payment_id)
    ).scalar_one_or_none()


def _already_used(db: Session, payment_id: uuid.UUID | None) -> ConflictError:
    number = _sale_number(db, payment_id)
    if number is not None:
        return ConflictError(
            f"This payment was already used for sale {number}.",
            code="money_used",
            details={"sale_number": number},
        )
    return ConflictError("This payment was already used.", code="money_used")


def refuse_if_used(db: Session, arrival: MoneyArrival) -> None:
    """Money that is tied, or that the owner said is not the shop's, is taken."""
    if arrival.payment_id is not None or arrival.set_aside_at is not None:
        raise _already_used(db, arrival.payment_id)


def _too_little(arrival: MoneyArrival, asked: Decimal) -> ValidationError:
    return ValidationError(
        f"Only {arrival.amount:,.2f} birr came in, not {asked:,.2f}.",
        code="money_short",
        details={"came_in": str(arrival.amount), "asked": str(asked)},
    )


def payment_with_number(
    db: Session,
    tenant_id: uuid.UUID,
    number: str,
    *,
    unseen: bool = False,
    other_than: Payment | None = None,
) -> Payment | None:
    """A payment that stands and carries this number."""
    query = (
        select(Payment)
        .outerjoin(Sale, Sale.id == Payment.sale_id)
        .where(
            Payment.tenant_id == tenant_id,
            Payment.direction == PaymentDirection.IN,
            Payment.method.in_(WAYS),
            # However it was typed: "dab1 c2d3 e4".
            func.upper(func.replace(Payment.reference, " ", "")) == number,
            _standing(),
        )
        .order_by(Payment.created_at)
        .limit(1)
    )
    if unseen:
        query = query.where(Payment.money_seen_at.is_(None))
    if other_than is not None:
        query = query.where(Payment.id != other_than.id)
        if other_than.handover_id is not None:
            query = query.where(
                or_(
                    Payment.handover_id.is_(None),
                    Payment.handover_id != other_than.handover_id,
                )
            )
    return db.execute(query).scalars().first()


def take_money(
    db: Session,
    ctx: AuthContext,
    payment: Payment,
    *,
    arrival_id: uuid.UUID | None = None,
    was_kept: bool = False,
) -> bool:
    """Tie a payment being recorded to the money the till found for it.

    By ``arrival_id``, or by the number typed as the payment's reference.
    Money or a number already used, or too little money, refuses the payment
    — unless it was kept on a phone without a connection (``was_kept``): the
    goods are gone, so it is recorded, and shows among those whose money was
    not seen.  Returns whether money was tied to it.
    """
    if payment.direction != PaymentDirection.IN:
        return False
    parts = handover_of(db, payment)
    asked = total_of(parts)
    if arrival_id is not None:
        arrival = get_tenant_object(
            db, MoneyArrival, arrival_id, ctx.tenant_id, label="Payment", for_update=True
        )
        how = MatchedHow.TILL
    else:
        number = tidy_number(payment.reference)
        if payment.method not in WAYS or not is_a_number(number):
            return False
        arrival = money_with_number(db, ctx.tenant_id, number)
        how = MatchedHow.NUMBER
        if arrival is None:
            if ctx.tenant.check_payments_at_till and not was_kept:
                before = payment_with_number(
                    db, ctx.tenant_id, number, other_than=payment
                )
                if before is not None:
                    raise _already_used(db, before.id)
            return False
    if arrival.payment_id is not None or arrival.set_aside_at is not None:
        if was_kept or (arrival_id is None and not ctx.tenant.check_payments_at_till):
            return False
        raise _already_used(db, arrival.payment_id)
    if arrival.amount < asked:
        if was_kept or (arrival_id is None and not ctx.tenant.check_payments_at_till):
            return False
        raise _too_little(arrival, asked)
    # Where the money is, whatever way the till was told: a customer asked
    # for telebirr may pay into the bank account beside it.
    for part in parts:
        part.method = arrival.method
        part.reference = arrival.reference or part.reference
    tie(db, arrival, payment, how=how, by=ctx.user_id)
    return True


def money_with_number(db: Session, tenant_id: uuid.UUID, number: str) -> MoneyArrival | None:
    """The money that carries a bank's number, held; a free one before a used one."""
    query = (
        tenant_query(MoneyArrival, tenant_id)
        .where(MoneyArrival.reference == number)
        .order_by(MoneyArrival.payment_id.is_not(None), *NEWEST_FIRST)
        .limit(1)
    )
    if supports_row_locks(db):
        query = query.with_for_update().execution_options(populate_existing=True)
    return db.execute(query).scalars().first()


def _moment(payment: Payment, sold_at: datetime | None) -> datetime:
    """When a payment was really taken.

    A sale's is the sale's own, which a phone kept with no connection knows
    better than the server.  A debt paid back is dated by the day alone, so
    there it is when it was written down.
    """
    if payment.sale_id is not None and payment.paid_at == sold_at:
        return payment.paid_at
    return payment.created_at


def came_at(arrival: MoneyArrival) -> datetime:
    """When money really came: earlier than its message, if the phone was off."""
    return min(arrival.arrived_at, arrival.sent_at or arrival.arrived_at)


def _apart(arrival: MoneyArrival, moment: datetime) -> timedelta:
    gaps = [abs(moment - arrival.arrived_at)]
    if arrival.sent_at is not None:
        gaps.append(abs(moment - arrival.sent_at))
    return min(gaps)


@dataclass(slots=True)
class _Unseen:
    """A payment whose money was not seen yet, whole if it was split."""

    payment: Payment
    amount: Decimal
    moment: datetime


def _unseen(rows: Iterable[tuple[Payment, datetime | None]]) -> list[_Unseen]:
    """Payments and when their sales were made, each handing over of money once."""
    found: dict[uuid.UUID, _Unseen] = {}
    for payment, sold_at in rows:
        one = found.get(payment.handover_id or payment.id)
        if one is None:
            found[payment.handover_id or payment.id] = _Unseen(
                payment, Decimal(payment.amount), _moment(payment, sold_at)
            )
        else:
            one.amount = quantize_money(one.amount + Decimal(payment.amount))
    return list(found.values())


def may_go_to(arrival: MoneyArrival, payment: Payment) -> bool:
    """Whether money may be tied to a payment with nobody saying so.

    Money that was taken apart from one goes only to a payment written down
    since: a sale made again after the first was voided.
    """
    return arrival.let_go_at is None or payment.created_at > arrival.let_go_at


def settle(db: Session, tenant_id: uuid.UUID, *, now: datetime | None = None) -> int:
    """Tie money nobody took at the till to a sale of the same amount.

    For sales saved without looking, on the web or with no connection: the
    same way of paying, the same amount, the nearest in time and within the
    hour.  Not before both are a quarter of an hour old, so that money a till
    is waiting for this minute is never given to another sale.

    What is still free after that may be somebody paying back what they owe.
    """
    now = now or utcnow()
    free = (
        MoneyArrival.tenant_id == tenant_id,
        MoneyArrival.payment_id.is_(None),
        MoneyArrival.set_aside_at.is_(None),
        MoneyArrival.arrived_at >= now - SETTLE_BACK,
        MoneyArrival.arrived_at <= now - SETTLE_AFTER,
    )
    if db.execute(select(MoneyArrival.id).where(*free).limit(1)).first() is None:
        return 0
    one_at_a_time(db, tenant_id)
    query = select(MoneyArrival).where(*free)
    if supports_row_locks(db):
        query = query.with_for_update().execution_options(populate_existing=True)
    arrivals = list(db.execute(query).scalars())
    if not arrivals:
        return 0

    waiting = unseen_payments(
        db,
        tenant_id,
        since=now - SETTLE_BACK - OLDEST_MESSAGE,
        amounts={arrival.amount for arrival in arrivals},
    )
    pairs = sorted(
        (
            (_apart(arrival, one.moment), arrival.arrived_at, index, number)
            for index, arrival in enumerate(arrivals)
            for number, one in enumerate(waiting)
            if one.payment.method == arrival.method
            and one.amount == arrival.amount
            and one.moment <= now - SETTLE_AFTER
            and _apart(arrival, one.moment) <= SAME_TIME
            and may_go_to(arrival, one.payment)
            # One with a number of its own is waiting for that number.
            and not is_a_number(tidy_number(one.payment.reference))
        ),
    )
    given: set[int] = set()
    paid: set[int] = set()
    for _, _, index, number in pairs:
        if index in given or number in paid:
            continue
        given.add(index)
        paid.add(number)
        tie(db, arrivals[index], waiting[number].payment, how=MatchedHow.AMOUNT)

    from app.services import debt_closing

    closed = debt_closing.close_by_payer(
        db, tenant_id, [one for one in arrivals if one.payment_id is None], now=now
    )
    return len(given) + closed


def unseen_payments(
    db: Session, tenant_id: uuid.UUID, *, since: datetime, amounts: set[Decimal]
) -> list[_Unseen]:
    """Payments of these amounts, not by cash, whose money was not seen."""
    rows = db.execute(
        select(Payment, Sale.sold_at)
        .outerjoin(Sale, Sale.id == Payment.sale_id)
        .where(
            Payment.tenant_id == tenant_id,
            Payment.direction == PaymentDirection.IN,
            Payment.method.in_(WAYS),
            # Of one that was split, the parts are of any amount.
            or_(Payment.amount.in_(amounts), Payment.handover_id.is_not(None)),
            Payment.money_seen_at.is_(None),
            Payment.created_at >= since,
            _standing(),
        )
        .order_by(Payment.created_at, Payment.id)
    ).tuples()
    return [one for one in _unseen(rows) if one.amount in amounts]


def settle_every_shop(db: Session, *, now: datetime | None = None) -> int:
    """The hourly run, for every shop with money nobody has claimed.  Commits."""
    now = now or utcnow()
    shops = db.execute(
        select(MoneyArrival.tenant_id)
        .where(
            MoneyArrival.payment_id.is_(None),
            MoneyArrival.set_aside_at.is_(None),
            MoneyArrival.arrived_at >= now - SETTLE_BACK,
        )
        .distinct()
    ).scalars()
    tied = 0
    for tenant_id in list(shops):
        tied += settle(db, tenant_id, now=now)
        db.commit()
    return tied


def forget_payers(db: Session, *, now: datetime | None = None) -> int:
    """Who paid money that no sale was found for is not ours to keep for long."""
    now = now or utcnow()
    result = db.execute(
        update(MoneyArrival)
        .where(
            MoneyArrival.payment_id.is_(None),
            MoneyArrival.arrived_at < now - FORGET_PAYER_AFTER,
            or_(MoneyArrival.payer_name.is_not(None), MoneyArrival.payer_number.is_not(None)),
        )
        .values(payer_name=None, payer_number=None)
        .execution_options(synchronize_session=False)
    )
    return result.rowcount or 0


# --------------------------------------------------------------------------- #
# At the till
# --------------------------------------------------------------------------- #


def _may_take_money(ctx: AuthContext) -> None:
    if not ctx.has_any(Permission.SALE_CREATE, Permission.CREDIT_PAYMENT_RECORD):
        raise PermissionDenied("You do not have permission to perform this action")


def _arrival_out(arrival: MoneyArrival, language: str) -> dict:
    return {
        "id": str(arrival.id),
        "bank": arrival.bank,
        "bank_name": bank_messages.bank_name(arrival.bank, language) if arrival.bank else None,
        "method": str(arrival.method),
        "amount": str(arrival.amount),
        "payer_name": arrival.payer_name,
        "payer_number": arrival.payer_number,
        "reference": arrival.reference,
        "arrived_at": _utc_iso(came_at(arrival)),
    }


def look_for(
    db: Session,
    ctx: AuthContext,
    *,
    amount: Decimal,
    method: PaymentMethod,
    language: str = "en",
) -> dict:
    """Whether an amount the till is waiting for has come in.

    ``taken`` names the one that is the customer's beyond asking: just in, by
    the way the till asked for, and the only one.  Otherwise ``arrivals``
    holds what somebody may pick from.  Money of any other amount is not
    mentioned: what else comes into the owner's account is not the till's to
    know.
    """
    _may_take_money(ctx)
    now = utcnow()
    amount = quantize_money(Decimal(amount))
    phones = working_phones(db, ctx.tenant_id)
    watching = [
        phone
        for phone in phones
        if any(bank_messages.method_of(key) == method.value for key in banks_since(phone))
    ]
    found = list(
        db.execute(
            tenant_query(MoneyArrival, ctx.tenant_id)
            .where(
                MoneyArrival.payment_id.is_(None),
                MoneyArrival.set_aside_at.is_(None),
                MoneyArrival.amount == amount,
                MoneyArrival.arrived_at >= now - TILL_LOOKS_BACK,
            )
            .order_by(*NEWEST_FIRST)
            .limit(10)
        ).scalars()
    )
    # The way that was asked for first, then the newest.
    found.sort(key=lambda one: (one.method != method, now - came_at(one)))
    just_in = [one for one in found if one.method == method and now - came_at(one) <= FRESH]
    seen = max((phone.last_seen_at for phone in watching if phone.last_seen_at), default=None)
    return {
        "is_watched": bool(watching),
        "is_quiet": bool(watching) and all(_is_quiet(phone, now) for phone in watching),
        "last_seen_at": _utc_iso(seen),
        "taken": str(just_in[0].id) if len(just_in) == 1 else None,
        "arrivals": [
            {
                **_arrival_out(one, language),
                "minutes_ago": max(0, int((now - came_at(one)).total_seconds() // 60)),
                "is_other_way": one.method != method,
            }
            for one in found
        ],
    }


def look_up_number(
    db: Session,
    ctx: AuthContext,
    *,
    number: str,
    amount: Decimal,
    method: PaymentMethod,
    language: str = "en",
) -> dict:
    """What is known of the number on a customer's phone.

    Refuses one that was already used, and one that brought too little.
    ``arrival`` is the money, when its message has come; without it the
    number is new to this shop and no more is known, and ``receipt_url`` is
    where the bank itself shows the payment.
    """
    _may_take_money(ctx)
    amount = quantize_money(Decimal(amount))
    tidy = tidy_number(number)
    if not is_a_number(tidy):
        raise ValidationError(
            "That is not a payment number. It has letters and digits, like DAB1C2D3E4.",
            code="not_a_number",
        )
    arrival = db.execute(
        tenant_query(MoneyArrival, ctx.tenant_id)
        .where(MoneyArrival.reference == tidy)
        .order_by(MoneyArrival.payment_id.is_not(None), *NEWEST_FIRST)
        .limit(1)
    ).scalars().first()
    if arrival is None:
        before = payment_with_number(db, ctx.tenant_id, tidy)
        if before is not None:
            raise _already_used(db, before.id)
    elif arrival.payment_id is not None or arrival.set_aside_at is not None:
        raise _already_used(db, arrival.payment_id)
    elif arrival.amount < amount:
        raise _too_little(arrival, amount)
    bank = arrival.bank if arrival is not None else bank_for(method)
    return {
        "reference": tidy,
        "arrival": _arrival_out(arrival, language) if arrival is not None else None,
        "receipt_url": bank_messages.receipt_url(bank, tidy),
    }


def bank_for(method: PaymentMethod) -> str | None:
    """The one bank behind a way of paying, for the ways that are one bank."""
    keys = [one["key"] for one in bank_messages.banks() if one["method"] == method.value]
    return keys[0] if len(keys) == 1 else None


# --------------------------------------------------------------------------- #
# In the evening
# --------------------------------------------------------------------------- #


@dataclass(slots=True)
class _Sum:
    count: int = 0
    total: Decimal = ZERO

    def add(self, amount: Decimal) -> None:
        self.count += 1
        self.total = quantize_money(self.total + Decimal(amount))

    def as_dict(self) -> dict:
        return {"count": self.count, "total": str(self.total)}


def _watched(
    db: Session, tenant_id: uuid.UUID, working: Sequence[PaymentPhone]
) -> list[tuple[str, datetime, datetime | None]]:
    """Each way of paying, from when to when some phone read its messages."""
    still = {phone.id for phone in working}
    stretches = []
    for phone in db.execute(tenant_query(PaymentPhone, tenant_id)).scalars():
        # One whose owner has left was last listened to when it last spoke.
        ended = phone.stopped_at or (None if phone.id in still else phone.last_seen_at)
        for key, spans in _spans(phone).items():
            way = bank_messages.method_of(key)
            stretches.extend((way, since, until or ended) for since, until in spans)
    return stretches


def _visible_branches(
    db: Session, ctx: AuthContext, branch_id: uuid.UUID | None
) -> list[uuid.UUID]:
    if branch_id is not None:
        branch = get_tenant_object(db, Branch, branch_id, ctx.tenant_id, label="Branch")
        ctx.require_branch(branch.id)
        return [branch.id]
    return ctx.visible_branch_ids(db)


def day_match(
    db: Session,
    ctx: AuthContext,
    *,
    day: date,
    branch_id: uuid.UUID | None = None,
    language: str = "en",
) -> dict:
    """One day's money that came in, against that day's sales.

    Money belongs to the whole shop, so what no sale was found for shows in
    every branch; what is tied to a sale shows where that sale was made.
    """
    ctx.require(Permission.REPORT_SALES)
    now = utcnow()
    if not ctx.is_support:
        settle(db, ctx.tenant_id, now=now)
    tz_name = ctx.tenant.timezone
    start, end = day_start(day, tz_name), day_end(day, tz_name)
    branches = set(_visible_branches(db, ctx, branch_id))
    phones = working_phones(db, ctx.tenant_id)
    watched = _watched(db, ctx.tenant_id, phones)

    arrivals = list(
        db.execute(
            tenant_query(MoneyArrival, ctx.tenant_id)
            .where(
                MoneyArrival.arrived_at >= start,
                MoneyArrival.arrived_at <= end,
                or_(
                    MoneyArrival.matched_how.is_(None),
                    MoneyArrival.matched_how != MatchedHow.SEEN,
                ),
            )
            .order_by(*NEWEST_FIRST)
        ).scalars()
    )
    tied_to = _payments_told(db, ctx, [one.payment_id for one in arrivals if one.payment_id])

    came_in, with_sale, no_sale, aside = _Sum(), _Sum(), _Sum(), _Sum()
    listed = []
    for one in arrivals:
        told = tied_to.get(one.payment_id) if one.payment_id else None
        if told is not None and told["branch_id"] not in {str(b) for b in branches}:
            continue
        if one.set_aside_at is not None:
            aside.add(one.amount)
            state = "aside"
        else:
            came_in.add(one.amount)
            if told is not None:
                with_sale.add(one.amount)
                state = "tied"
            elif now - one.arrived_at < SETTLE_AFTER:
                state = "new"
            else:
                no_sale.add(one.amount)
                state = "alone"
        listed.append(
            {
                **_arrival_out(one, language),
                "state": state,
                "how": str(one.matched_how) if one.matched_how else None,
                "payment": told,
                "over": str(quantize_money(one.amount - Decimal(told["amount"])))
                if told is not None and one.amount > Decimal(told["amount"])
                else None,
            }
        )

    unseen, not_seen, waiting = [], _Sum(), _Sum()
    seen_by_hand = _Sum()
    for one in _unseen(_payments_of(db, ctx, start, end, branches)):
        payment, moment = one.payment, one.moment
        if payment.money_seen_at is not None:
            continue
        if not any(
            way == payment.method.value and since <= moment and (until is None or moment <= until)
            for way, since, until in watched
        ):
            continue
        unseen.append((payment, now - moment < SETTLE_AFTER))
    told_unseen = _payments_told(db, ctx, [payment.id for payment, _ in unseen])
    part_came = _part_that_came(db, [payment for payment, _ in unseen])
    for payment, is_new in unseen:
        whole = Decimal(told_unseen[payment.id]["amount"])
        (waiting if is_new else not_seen).add(whole - part_came.get(payment.id, ZERO))
    for one in _seen_by_hand(db, ctx, start, end, branches):
        seen_by_hand.add(one.amount)

    return {
        "is_on": bool(watched),
        "day": day.isoformat(),
        "today": local_today(tz_name).isoformat(),
        "currency": ctx.tenant.currency,
        "branch_id": str(branch_id) if branch_id else None,
        "ways": _ways_of(phones),
        "phones": [
            {
                "name": phone.name,
                "last_seen_at": _utc_iso(phone.last_seen_at),
                "is_quiet": _is_quiet(phone, now),
            }
            for phone in phones
        ],
        "came_in": came_in.as_dict(),
        "with_sale": with_sale.as_dict(),
        "no_sale": no_sale.as_dict(),
        "no_money": not_seen.as_dict(),
        "waiting": waiting.as_dict(),
        "set_aside": aside.as_dict(),
        "seen_by_hand": seen_by_hand.as_dict(),
        "may_decide": ctx.has(Permission.SETTINGS_MANAGE),
        "arrivals": listed,
        "payments": [
            {
                **told_unseen[payment.id],
                "is_new": is_new,
                # Part of it, when that much did come in.
                "came_in": str(part_came[payment.id]) if payment.id in part_came else None,
            }
            for payment, is_new in unseen
        ],
    }


def _payments_of(
    db: Session, ctx: AuthContext, start: datetime, end: datetime, branches: set[uuid.UUID]
) -> list[tuple[Payment, datetime | None]]:
    if not branches:
        return []
    return list(
        db.execute(
            select(Payment, Sale.sold_at)
            .outerjoin(Sale, Sale.id == Payment.sale_id)
            .where(
                Payment.tenant_id == ctx.tenant_id,
                Payment.direction == PaymentDirection.IN,
                Payment.method.in_(WAYS),
                Payment.paid_at >= start,
                Payment.paid_at <= end,
                Payment.branch_id.in_(branches),
                _standing(),
            )
            .order_by(Payment.paid_at.desc(), Payment.id)
        ).tuples()
    )


def _part_that_came(db: Session, payments: Sequence[Payment]) -> dict[uuid.UUID, Decimal]:
    """How much of each of these payments came in, for those any of it did."""
    if not payments:
        return {}
    split = {one.handover_id for one in payments if one.handover_id is not None}
    rows = db.execute(
        select(MoneyArrival.payment_id, Payment.handover_id, MoneyArrival.amount)
        .join(Payment, Payment.id == MoneyArrival.payment_id)
        .where(
            MoneyArrival.tenant_id == payments[0].tenant_id,
            or_(Payment.id.in_([one.id for one in payments]), Payment.handover_id.in_(split)),
        )
    )
    sums: dict[uuid.UUID, Decimal] = {}
    for payment_id, handover_id, amount in rows:
        key = handover_id or payment_id
        sums[key] = quantize_money(sums.get(key, ZERO) + Decimal(amount))
    return {
        one.id: sums[one.handover_id or one.id]
        for one in payments
        if (one.handover_id or one.id) in sums
    }


def _seen_by_hand(
    db: Session, ctx: AuthContext, start: datetime, end: datetime, branches: set[uuid.UUID]
) -> list[MoneyArrival]:
    if not branches:
        return []
    return list(
        db.execute(
            select(MoneyArrival)
            .join(Payment, Payment.id == MoneyArrival.payment_id)
            .where(
                MoneyArrival.tenant_id == ctx.tenant_id,
                MoneyArrival.matched_how == MatchedHow.SEEN,
                Payment.paid_at >= start,
                Payment.paid_at <= end,
                Payment.branch_id.in_(branches),
            )
        ).scalars()
    )


def _payments_told(
    db: Session, ctx: AuthContext, payment_ids: Sequence[uuid.UUID]
) -> dict[uuid.UUID, dict]:
    """What a person needs to know a payment by, in one query for the lot."""
    if not payment_ids:
        return {}
    rows = db.execute(
        select(
            Payment,
            Sale.number,
            Sale.sold_at,
            Customer.name,
            User.full_name,
            CreditTransaction.reference,
            Branch.name,
        )
        .outerjoin(Sale, Sale.id == Payment.sale_id)
        .outerjoin(Customer, Customer.id == Payment.customer_id)
        .outerjoin(User, User.id == Payment.created_by_id)
        .outerjoin(CreditTransaction, CreditTransaction.id == Payment.credit_transaction_id)
        .outerjoin(Branch, Branch.id == Payment.branch_id)
        .where(Payment.tenant_id == ctx.tenant_id, Payment.id.in_(set(payment_ids)))
    ).all()
    from app.services import credit

    whole = handed_over(db, [row[0] for row in rows])
    return {
        payment.id: {
            "payment_id": str(payment.id),
            "sale_id": str(payment.sale_id) if payment.sale_id else None,
            "sale_number": sale_number,
            "is_debt": payment.sale_id is None or payment.paid_at != sold_at,
            # One that went to several debts is nobody's in particular.
            "debt_reference": debt_reference if payment.handover_id is None else None,
            "customer_id": str(payment.customer_id) if payment.customer_id else None,
            "customer_name": customer_name,
            "taken_by": taken_by,
            # Written out of the money itself, it goes when the two are taken
            # apart: to put it back, the money is given to the customer again.
            "from_money": credit.made_by_money(payment),
            "branch_id": str(payment.branch_id) if payment.branch_id else None,
            "branch_name": branch_name,
            "method": str(payment.method),
            "amount": str(whole[payment.id]),
            "at": _utc_iso(_moment(payment, sold_at)),
            "reference": payment.reference,
        }
        for payment, sale_number, sold_at, customer_name, taken_by, debt_reference, branch_name in rows
    }


# --------------------------------------------------------------------------- #
# What a person puts right
# --------------------------------------------------------------------------- #


def _visible_payment(db: Session, ctx: AuthContext, payment_id: uuid.UUID) -> Payment:
    payment = get_tenant_object(db, Payment, payment_id, ctx.tenant_id, label="Payment")
    ctx.require_branch(payment.branch_id)
    voided = payment.sale is not None and payment.sale.status == SaleStatus.VOIDED
    if (
        payment.direction != PaymentDirection.IN
        or payment.method not in WAYS
        or payment.is_reversed
        or voided
    ):
        raise NotFoundError("Payment not found")
    return payment


def _said(db: Session, payment: Payment) -> str:
    number = _sale_number(db, payment.id)
    return f"sale {number}" if number else "a debt payment"


def tie_by_hand(
    db: Session, ctx: AuthContext, arrival_id: uuid.UUID, payment_id: uuid.UUID
) -> None:
    """Somebody says which sale this money was for."""
    ctx.require(Permission.REPORT_SALES)
    one_at_a_time(db, ctx.tenant_id)
    arrival = get_tenant_object(
        db, MoneyArrival, arrival_id, ctx.tenant_id, label="Payment", for_update=True
    )
    payment = _visible_payment(db, ctx, payment_id)
    if arrival.payment_id == payment.id:
        return
    refuse_if_used(db, arrival)
    if payment.money_seen_at is not None:
        raise ConflictError("The money for this sale was already seen.", code="already_seen")
    tie(db, arrival, payment, how=MatchedHow.PERSON, by=ctx.user_id)
    record_audit(
        db,
        action=AuditAction.MONEY_TIED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="money_arrival",
        entity_id=arrival.id,
        summary=f"{arrival.amount} {ctx.tenant.currency} that came in tied to {_said(db, payment)}",
        payload={"payment_id": str(payment.id), "payment_amount": str(payment.amount)},
    )


def untie_by_hand(
    db: Session, ctx: AuthContext, arrival_id: uuid.UUID, payment_id: uuid.UUID
) -> None:
    """It was not for that sale after all.

    Nothing to do when it is not tied to that one: a page opened before
    somebody put it right must not undo what they did.  Money that wrote the
    payment down by itself takes it away again: the debt is owed as before.
    """
    ctx.require(Permission.REPORT_SALES)
    one_at_a_time(db, ctx.tenant_id)
    arrival = get_tenant_object(
        db, MoneyArrival, arrival_id, ctx.tenant_id, label="Payment", for_update=True
    )
    if arrival.payment_id is None:
        return
    payment = get_tenant_object(db, Payment, payment_id, ctx.tenant_id, label="Payment")
    if arrival.payment_id not in {part.id for part in handover_of(db, payment)}:
        return
    ctx.require_branch(payment.branch_id)
    record_audit(
        db,
        action=AuditAction.MONEY_UNTIED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="money_arrival",
        entity_id=arrival.id,
        summary=(
            f"{arrival.amount} {ctx.tenant.currency} that came in "
            f"is no longer tied to {_said(db, payment)}"
        ),
        payload={"payment_id": str(payment.id)},
    )
    from app.services import credit

    if credit.made_by_money(payment):
        credit.reverse_payment(
            db, ctx, payment.id, reason="The money that came in was not for this debt"
        )
        return
    _untie(db, arrival)
    _refresh_seen(db, payment)
    db.flush()


def set_aside(db: Session, ctx: AuthContext, arrival_id: uuid.UUID, *, on: bool) -> None:
    """The owner says this money is not the shop's, or that it is after all.

    The owner alone: said by anybody else it would hide a sale that was never
    written down.  Who it came from is forgotten at once, for good.
    """
    ctx.require(Permission.SETTINGS_MANAGE)
    one_at_a_time(db, ctx.tenant_id)
    arrival = get_tenant_object(
        db, MoneyArrival, arrival_id, ctx.tenant_id, label="Payment", for_update=True
    )
    if on == (arrival.set_aside_at is not None):
        return
    if arrival.payment_id is not None:
        raise _already_used(db, arrival.payment_id)
    arrival.set_aside_at = utcnow() if on else None
    arrival.set_aside_by_id = ctx.user_id if on else None
    if on:
        arrival.payer_name = None
        arrival.payer_number = None
    record_audit(
        db,
        action=AuditAction.MONEY_SET_ASIDE if on else AuditAction.MONEY_TAKEN_BACK,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="money_arrival",
        entity_id=arrival.id,
        summary=(
            f"{arrival.amount} {ctx.tenant.currency} that came in "
            + ("is not the shop's money" if on else "is the shop's money after all")
        ),
    )
    db.flush()


def say_seen(db: Session, ctx: AuthContext, payment_id: uuid.UUID, *, on: bool) -> None:
    """The owner looked in the account and saw a payment there, or takes it back.

    For the days the phone was off.  The owner alone, whose account it is.
    """
    ctx.require(Permission.SETTINGS_MANAGE)
    one_at_a_time(db, ctx.tenant_id)
    payment = _visible_payment(db, ctx, payment_id)
    parts = handover_of(db, payment)
    whole = total_of(parts)
    if on:
        if payment.money_seen_at is not None:
            return
        still = whole - sum((one.amount for one in _money_for(db, parts)), ZERO)
        now = utcnow()
        db.add(
            MoneyArrival(
                tenant_id=ctx.tenant_id,
                method=payment.method,
                amount=still,
                arrived_at=now,
                payment_id=payment.id,
                matched_how=MatchedHow.SEEN,
                matched_at=now,
                matched_by_id=ctx.user_id,
            )
        )
    else:
        gone = db.execute(
            delete(MoneyArrival)
            .where(
                MoneyArrival.tenant_id == ctx.tenant_id,
                MoneyArrival.payment_id.in_([part.id for part in parts]),
                MoneyArrival.matched_how == MatchedHow.SEEN,
            )
            .execution_options(synchronize_session=False)
        )
        if not gone.rowcount:
            return
    db.flush()
    _refresh_seen(db, payment)
    record_audit(
        db,
        action=AuditAction.MONEY_SEEN,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="payment",
        entity_id=payment.id,
        summary=(
            f"The owner {'saw' if on else 'did not see'} the {whole} "
            f"{ctx.tenant.currency} of {_said(db, payment)} in the account"
        ),
    )
    db.flush()
