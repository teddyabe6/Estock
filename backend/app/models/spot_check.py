"""Five goods that the app picks each day, counted against the books.

(services/spot_check, docs/five-items.md)

Counting a whole shop is a day's work, so it is done once a year, if at all,
and what went missing in March is found in September.  Five goods take two
minutes.  The app picks them, and only once somebody begins, so nobody knows
beforehand which shelf will be looked at.

What was counted is kept beside what the books said at that moment.  The
stock itself is not changed by a count: whoever may correct it decides that.
"""

from __future__ import annotations

import uuid
from datetime import date, datetime
from decimal import Decimal

from sqlalchemy import Date, ForeignKey, Index, Integer, Text, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column, relationship

from app.core.db import GUID, Base, Quantity, UTCDateTime
from app.models.base import Auditable, TenantScoped, Timestamped, UUIDPrimaryKey


class SpotCheck(UUIDPrimaryKey, Timestamped, TenantScoped, Auditable, Base):
    """One branch's goods to count on one day; ``created_by_id`` began it."""

    __tablename__ = "spot_checks"
    __table_args__ = (
        Index("uq_spot_checks_branch_day", "tenant_id", "branch_id", "day", unique=True),
    )

    branch_id: Mapped[uuid.UUID] = mapped_column(
        GUID, ForeignKey("branches.id", ondelete="CASCADE"), nullable=False
    )
    location_id: Mapped[uuid.UUID] = mapped_column(
        GUID, ForeignKey("stock_locations.id", ondelete="CASCADE"), nullable=False
    )
    #: The business's calendar day, in its own timezone.
    day: Mapped[date] = mapped_column(Date, nullable=False)
    started_at: Mapped[datetime] = mapped_column(UTCDateTime, nullable=False)
    #: The last time anything in it was counted, and by whom.
    counted_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    #: From when on there is no more to come: the last count, once all of them
    #: are counted, or a while after it where some were left out.
    rests_at: Mapped[datetime] = mapped_column(UTCDateTime, nullable=False)
    counted_by_id: Mapped[uuid.UUID | None] = mapped_column(
        GUID, ForeignKey("users.id", ondelete="SET NULL")
    )

    items: Mapped[list[SpotCheckItem]] = relationship(
        back_populates="check",
        cascade="all, delete-orphan",
        order_by="SpotCheckItem.position",
        lazy="selectin",
    )


class SpotCheckItem(UUIDPrimaryKey, TenantScoped, Base):
    """One of the goods: what was counted, and what the books said just then."""

    __tablename__ = "spot_check_items"
    __table_args__ = (
        UniqueConstraint("check_id", "variant_id", name="uq_spot_check_items_check_variant"),
        Index("ix_spot_check_items_variant", "tenant_id", "variant_id"),
    )

    check_id: Mapped[uuid.UUID] = mapped_column(
        GUID, ForeignKey("spot_checks.id", ondelete="CASCADE"), nullable=False
    )
    product_id: Mapped[uuid.UUID] = mapped_column(
        GUID, ForeignKey("products.id", ondelete="CASCADE"), nullable=False
    )
    variant_id: Mapped[uuid.UUID] = mapped_column(
        GUID, ForeignKey("product_variants.id", ondelete="CASCADE"), nullable=False
    )
    position: Mapped[int] = mapped_column(Integer, nullable=False)

    #: How often it was counted.  The first number is kept: one that did not
    #: fit, and then one that did, is something an owner may want to know.
    tries: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    first_counted: Mapped[Decimal | None] = mapped_column(Quantity)
    #: The last count, and what the books said at that moment.
    counted: Mapped[Decimal | None] = mapped_column(Quantity)
    expected: Mapped[Decimal | None] = mapped_column(Quantity)
    counted_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    counted_by_id: Mapped[uuid.UUID | None] = mapped_column(
        GUID, ForeignKey("users.id", ondelete="SET NULL")
    )
    #: The count and the books when somebody was first told that they do not
    #: fit, number and all.  Whoever counts after that knows what the app
    #: wants to hear, so a count that then fits is told to the owner as that.
    told_counted: Mapped[Decimal | None] = mapped_column(Quantity)
    told_expected: Mapped[Decimal | None] = mapped_column(Quantity)
    #: Why it may be, in the words of whoever counted: "2 broke this morning".
    note: Mapped[str | None] = mapped_column(Text)

    #: The books were changed to what was counted, when and by whom.
    put_right_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    put_right_by_id: Mapped[uuid.UUID | None] = mapped_column(
        GUID, ForeignKey("users.id", ondelete="SET NULL")
    )

    check: Mapped[SpotCheck] = relationship(back_populates="items")
