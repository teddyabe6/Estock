"""Which prices were the shop's own, and when.

Every change of a selling price is kept with the price before it
(``models/catalogue.PriceChange``).  A sale made on a phone with no
connection reaches the server later, sometimes after a price changed; these
say what the shop was asking while the sale was being made.
"""

from __future__ import annotations

import uuid
from datetime import datetime
from decimal import ROUND_HALF_UP, Decimal

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.models.catalogue import PriceChange, ProductPack, ProductVariant

CENT = Decimal("0.01")


def _own_prices(
    db: Session,
    variant: ProductVariant,
    pack_id: uuid.UUID | None,
    current: Decimal | None,
    start: datetime,
    end: datetime,
) -> list[Decimal | None]:
    """The price at [start], then every price it was changed to up to [end].

    ``None`` is "no price": a pack with none of its own sells for so many of
    the unit.  With no change since [start], the price now is the one.
    """
    changes = db.execute(
        select(PriceChange.old_price, PriceChange.new_price, PriceChange.changed_at)
        .where(
            PriceChange.tenant_id == variant.tenant_id,
            PriceChange.variant_id == variant.id,
            PriceChange.pack_id.is_(None) if pack_id is None else PriceChange.pack_id == pack_id,
            PriceChange.changed_at > start,
        )
        .order_by(PriceChange.changed_at.asc(), PriceChange.id.asc())
    ).all()
    at_start = changes[0].old_price if changes else current
    return [at_start, *(change.new_price for change in changes if change.changed_at <= end)]


def _money(value: Decimal | None) -> Decimal | None:
    return None if value is None else Decimal(value).quantize(CENT)


def shop_prices_between(
    db: Session,
    variant: ProductVariant,
    pack: ProductPack | None,
    start: datetime,
    end: datetime,
) -> set[Decimal]:
    """Every price the shop asked for one of these from [start] to [end].

    One of a pack is the whole pack.  ``start`` and ``end`` may be the same
    moment, for the price then.
    """
    unit_prices = _own_prices(db, variant, None, variant.selling_price, start, end)
    if pack is None:
        return {price for price in map(_money, unit_prices) if price is not None}
    own = _own_prices(db, variant, pack.id, pack.selling_price, start, end)
    found = {price for price in map(_money, own) if price is not None}
    if any(price is None for price in own):
        # While it had no price of its own, a pack sold for so many of the
        # unit, rounded as a sale line rounds it.
        units = Decimal(pack.units)
        found |= {
            (Decimal(price) * units).quantize(CENT, rounding=ROUND_HALF_UP)
            for price in unit_prices
            if price is not None
        }
    return found


def shop_price_at(
    db: Session, variant: ProductVariant, pack: ProductPack | None, when: datetime
) -> Decimal | None:
    """What the shop asked for one of these at [when]; ``None`` for no price."""
    unit = _money(_own_prices(db, variant, None, variant.selling_price, when, when)[0])
    if pack is None:
        return unit
    own = _money(_own_prices(db, variant, pack.id, pack.selling_price, when, when)[0])
    if own is not None:
        return own
    if unit is None:
        return None
    return (unit * Decimal(pack.units)).quantize(CENT, rounding=ROUND_HALF_UP)
