"""Money the shop spends that is not stock: rent, wages, transport, tea.

Goods bought to sell are a purchase, which also puts them on the shelf; an
expense is everything else the money goes on, recorded by whoever paid it so
the owner can see where it went.
"""

from __future__ import annotations

import uuid
from datetime import date, datetime
from decimal import Decimal
from enum import StrEnum

from sqlalchemy import Date, ForeignKey, Index, String, Text, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column

from app.core.db import GUID, Base, Money, UTCDateTime
from app.models.base import (
    Auditable,
    CodeText,
    MediumText,
    ShortText,
    TenantScoped,
    Timestamped,
    UUIDPrimaryKey,
    enum_column,
)
from app.models.sales import PaymentMethod


class ExpenseCategory(StrEnum):
    """What the money went on.  A short fixed list, so every shop's totals
    read the same way; anything else is ``other``, with a note."""

    RENT = "rent"
    SALARIES = "salaries"
    UTILITIES = "utilities"
    PHONE_INTERNET = "phone_internet"
    TRANSPORT = "transport"
    TEA_FOOD = "tea_food"
    TAXES_FEES = "taxes_fees"
    REPAIRS = "repairs"
    SUPPLIES = "supplies"
    OTHER = "other"


class ExpenseStatus(StrEnum):
    RECORDED = "recorded"
    #: Recorded by mistake.  Kept, with who cancelled it and why, and left
    #: out of every total.
    VOIDED = "voided"


class Expense(UUIDPrimaryKey, Timestamped, TenantScoped, Auditable, Base):
    """One payment out of the shop's money that bought no stock.

    ``created_by_id`` is who recorded it — usually who paid it.
    """

    __tablename__ = "expenses"
    __table_args__ = (
        UniqueConstraint("tenant_id", "number", name="uq_expenses_tenant_number"),
        UniqueConstraint("tenant_id", "idempotency_key", name="uq_expenses_tenant_idempotency"),
        Index("ix_expenses_tenant_spent_on", "tenant_id", "spent_on"),
    )

    number: Mapped[str] = mapped_column(CodeText, nullable=False)
    branch_id: Mapped[uuid.UUID] = mapped_column(
        GUID, ForeignKey("branches.id", ondelete="RESTRICT"), nullable=False, index=True
    )
    category: Mapped[ExpenseCategory] = mapped_column(
        enum_column(ExpenseCategory), nullable=False
    )
    amount: Mapped[Decimal] = mapped_column(Money, nullable=False)
    currency: Mapped[str] = mapped_column(String(3), default="ETB", nullable=False)
    #: The shop's own calendar day the money was spent, which may be before
    #: the day it was written down.
    spent_on: Mapped[date] = mapped_column(Date, nullable=False)
    payment_method: Mapped[PaymentMethod] = mapped_column(
        enum_column(PaymentMethod), default=PaymentMethod.CASH, nullable=False
    )
    #: Who was paid: the landlord, the electricity office, a porter.
    paid_to: Mapped[str | None] = mapped_column(ShortText)
    note: Mapped[str | None] = mapped_column(Text)

    status: Mapped[ExpenseStatus] = mapped_column(
        enum_column(ExpenseStatus), default=ExpenseStatus.RECORDED, nullable=False
    )
    voided_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    voided_by_id: Mapped[uuid.UUID | None] = mapped_column(
        GUID, ForeignKey("users.id", ondelete="SET NULL")
    )
    void_reason: Mapped[str | None] = mapped_column(MediumText)
    idempotency_key: Mapped[str | None] = mapped_column(
        String(160), doc="Caller key, so a retried save records the expense once"
    )
