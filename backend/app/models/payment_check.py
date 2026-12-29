"""Money that came in, as the bank's own message told it (services/payment_check).

Customers pay into the owner's telebirr or bank account, and the bank tells
the owner's phone, not the shop.  A phone the owner turned on for it passes
on what each of those messages says — how much, from whom, which number —
and never the balance or the message itself.  Each such piece of money can
be tied to one payment and no more, so the same transfer is never taken
twice.
"""

from __future__ import annotations

import uuid
from datetime import datetime
from decimal import Decimal
from enum import StrEnum

from sqlalchemy import ForeignKey, Index, Integer, String, Text
from sqlalchemy.orm import Mapped, mapped_column

from app.core.db import GUID, Base, Money, UTCDateTime
from app.models.base import (
    Auditable,
    ShortText,
    TenantScoped,
    Timestamped,
    UUIDPrimaryKey,
    enum_column,
)
from app.models.sales import PaymentMethod


class MatchedHow(StrEnum):
    """How a payment and the money that came in found each other."""

    #: At the till: it came in while the customer stood there.
    TILL = "till"
    #: By the bank's own number for the payment.
    NUMBER = "number"
    #: By the same amount, the same way of paying, at about the same time.
    AMOUNT = "amount"
    #: Somebody put the two together from the lists.
    PERSON = "person"
    #: No message at all: the owner looked in the account and saw it there.
    SEEN = "seen"
    #: By who paid: they owed the shop, and it went to what they owe.
    PAYER = "payer"


class PaymentPhone(UUIDPrimaryKey, Timestamped, TenantScoped, Auditable, Base):
    """A phone that passes on what its bank messages say.

    ``created_by_id`` turned it on, on that phone.  It works only while that
    person may still change the shop's settings, and can be stopped from
    anywhere they are signed in.
    """

    __tablename__ = "payment_phones"

    #: What the phone calls itself: "Samsung SM-A125F".
    name: Mapped[str] = mapped_column(ShortText, nullable=False)
    #: SHA-256 of the key the phone sends with every message.  The key itself
    #: is on the phone and nowhere else.
    key_hash: Mapped[str] = mapped_column(String(64), nullable=False, unique=True)
    #: ``{"telebirr": [["2026-12-28T07:00:00+00:00", null]]}``: the banks whose
    #: messages it reads, each with from when to when.  A sale from another
    #: time is not expected to have its money seen.
    banks_json: Mapped[str] = mapped_column(Text, nullable=False)
    app_version: Mapped[str | None] = mapped_column(String(32))
    rules_version: Mapped[int | None] = mapped_column(Integer)
    last_seen_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    stopped_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    stopped_by_id: Mapped[uuid.UUID | None] = mapped_column(GUID)


class MoneyArrival(UUIDPrimaryKey, Timestamped, TenantScoped, Base):
    """One amount that came into one of the owner's accounts."""

    __tablename__ = "money_arrivals"
    __table_args__ = (
        # The same message sent twice by a phone is the same money, and so is
        # one the bank sent to two phones.
        Index("uq_money_arrivals_phone_message", "phone_id", "fingerprint", unique=True),
        Index(
            "uq_money_arrivals_tenant_reference", "tenant_id", "bank", "reference", unique=True
        ),
        Index("ix_money_arrivals_tenant_arrived", "tenant_id", "arrived_at"),
    )

    #: Empty when the owner saw the money for themselves (``MatchedHow.SEEN``).
    phone_id: Mapped[uuid.UUID | None] = mapped_column(
        GUID, ForeignKey("payment_phones.id", ondelete="SET NULL")
    )
    #: The bank, by its key in ``data/bank_messages.json``.
    bank: Mapped[str | None] = mapped_column(String(32))
    method: Mapped[PaymentMethod] = mapped_column(enum_column(PaymentMethod), nullable=False)
    amount: Mapped[Decimal] = mapped_column(Money, nullable=False)
    payer_name: Mapped[str | None] = mapped_column(ShortText)
    #: The last four digits, and never more.
    payer_number: Mapped[str | None] = mapped_column(String(4))
    reference: Mapped[str | None] = mapped_column(ShortText)
    #: When the message reached the phone, by our own clock.
    arrived_at: Mapped[datetime] = mapped_column(UTCDateTime, nullable=False)
    #: When the bank sent it, by the network.  Hours earlier when the phone
    #: was off; some networks get it wrong, so it is only ever a second guess.
    sent_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    #: What makes one message itself, made on the phone with a secret of its
    #: own, so it says nothing about what the message said.
    fingerprint: Mapped[str | None] = mapped_column(String(64))

    payment_id: Mapped[uuid.UUID | None] = mapped_column(
        GUID, ForeignKey("payments.id", ondelete="SET NULL"), index=True
    )
    matched_how: Mapped[MatchedHow | None] = mapped_column(enum_column(MatchedHow))
    matched_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    matched_by_id: Mapped[uuid.UUID | None] = mapped_column(
        GUID, ForeignKey("users.id", ondelete="SET NULL")
    )
    #: When it was last taken apart from a payment: undone, voided, or found
    #: to be for something else.  By itself it is then tied only to a payment
    #: written down later, or it would go straight back where it came from,
    #: and it never goes to what its payer owes.
    let_go_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    #: The owner said it is not the shop's money: a relative, a loan.  Who it
    #: came from is forgotten at once.
    set_aside_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    set_aside_by_id: Mapped[uuid.UUID | None] = mapped_column(
        GUID, ForeignKey("users.id", ondelete="SET NULL")
    )


class ClaimState(StrEnum):
    WAITING = "waiting"
    #: The money was found, or somebody in the shop said that it came.
    TAKEN = "taken"
    #: Somebody in the shop looked, and it had not come.
    REFUSED = "refused"


class PaymentClaim(UUIDPrimaryKey, Timestamped, TenantScoped, Base):
    """A customer said, on their own page, that they have paid.

    By itself it changes nothing they owe.  The debt goes down once the money
    is seen: by the bank's message with the same number, or by somebody in the
    shop who looked in the account.
    """

    __tablename__ = "payment_claims"
    __table_args__ = (
        Index("ix_payment_claims_customer_state", "customer_id", "state"),
        Index("ix_payment_claims_tenant_reference", "tenant_id", "reference"),
    )

    customer_id: Mapped[uuid.UUID] = mapped_column(
        GUID, ForeignKey("customers.id", ondelete="CASCADE"), nullable=False
    )
    amount: Mapped[Decimal] = mapped_column(Money, nullable=False)
    method: Mapped[PaymentMethod] = mapped_column(enum_column(PaymentMethod), nullable=False)
    #: The bank's number for the payment, as the customer gave it.
    reference: Mapped[str] = mapped_column(ShortText, nullable=False)
    state: Mapped[ClaimState] = mapped_column(
        enum_column(ClaimState), default=ClaimState.WAITING, nullable=False
    )
    #: The payment it became.
    payment_id: Mapped[uuid.UUID | None] = mapped_column(
        GUID, ForeignKey("payments.id", ondelete="SET NULL")
    )
    answered_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    answered_by_id: Mapped[uuid.UUID | None] = mapped_column(
        GUID, ForeignKey("users.id", ondelete="SET NULL")
    )
