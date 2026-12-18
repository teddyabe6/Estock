"""The drawer counted at the end of a day.

What should be in a branch's drawer is worked out from the day's money:
taken at the till and paid back on debts, less what went out in cash —
refunds, suppliers, expenses — on top of what was in it that morning.
Somebody counts what is really there; the count, and the difference, are
kept, one per branch and day.  A recount replaces it; the activity log keeps
each one.
"""

from __future__ import annotations

import uuid
from datetime import date, datetime
from decimal import Decimal

from sqlalchemy import Date, ForeignKey, Index, Text
from sqlalchemy.orm import Mapped, mapped_column

from app.core.db import GUID, Base, Money, UTCDateTime
from app.models.base import Auditable, TenantScoped, Timestamped, UUIDPrimaryKey


class CashCount(UUIDPrimaryKey, Timestamped, TenantScoped, Auditable, Base):
    """One branch's drawer, counted on one day; ``created_by_id`` counted it."""

    __tablename__ = "cash_counts"
    __table_args__ = (
        Index("uq_cash_counts_branch_day", "tenant_id", "branch_id", "day", unique=True),
    )

    branch_id: Mapped[uuid.UUID] = mapped_column(
        GUID, ForeignKey("branches.id", ondelete="CASCADE"), nullable=False
    )
    #: The business's calendar day, in its own timezone.
    day: Mapped[date] = mapped_column(Date, nullable=False)
    #: What was in the drawer that morning: the change it is left with.
    opening_float: Mapped[Decimal] = mapped_column(Money, nullable=False)
    #: The day's cash in and out when it was counted, so the count still
    #: says what it was measured against if a late sale changes the day.
    cash_in: Mapped[Decimal] = mapped_column(Money, nullable=False)
    cash_out: Mapped[Decimal] = mapped_column(Money, nullable=False)
    expected: Mapped[Decimal] = mapped_column(Money, nullable=False)
    counted: Mapped[Decimal] = mapped_column(Money, nullable=False)
    #: Counted less expected: more than expected is positive, short negative.
    difference: Mapped[Decimal] = mapped_column(Money, nullable=False)
    note: Mapped[str | None] = mapped_column(Text)
    counted_at: Mapped[datetime] = mapped_column(UTCDateTime, nullable=False)
