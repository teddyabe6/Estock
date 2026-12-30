"""What a shop sells too cheaply since it last bought, and raising prices.

(docs/price-warning.md)

A price stays as it was written while the goods behind it become dearer.  So
each price is held against what one cost the last time it was bought: that is
what the next one will take.  What is said here, and what is proposed, comes
only from the shop's own purchases, and names the one it comes from.
"""

from __future__ import annotations

import uuid
from collections.abc import Collection, Iterable, Sequence
from dataclasses import dataclass, field
from datetime import datetime, timedelta
from decimal import ROUND_HALF_UP, Decimal
from enum import StrEnum
from statistics import median

from sqlalchemy import and_, func, or_, select
from sqlalchemy.orm import Session, selectinload

from app.core.audit import AuditAction, record_audit
from app.core.db import utcnow
from app.core.errors import ConflictError, NotFoundError, ValidationError
from app.core.permissions import Permission
from app.core.tenancy import AuthContext, get_tenant_object, tenant_query
from app.core.wording import plain_money
from app.models.catalogue import (
    Category,
    PriceChange,
    PriceRaise,
    PriceRaiseLine,
    PricingRule,
    Product,
    ProductPack,
    ProductVariant,
    RaiseScope,
    cost_of_pack,
)
from app.models.contacts import Supplier
from app.models.inventory import StockBalance
from app.models.purchasing import Purchase, PurchaseLine, PurchaseStatus
from app.services.pricing import active_rules, pick_rule, suggested_price

CENT = Decimal("0.01")
ZERO = Decimal("0.00")

#: The dearer cost has eaten this much of what one used to earn: it is said.
EATEN = Decimal("0.25")
#: Left at a loss, and this many times as dear since: it is said again.
DEARER_AGAIN = Decimal("1.02")
#: A cost this many times what it was is more often a slip of the finger.
DOUBTFUL = 2
#: Goods that are sold out are looked at for so long after they were bought.
LATELY = timedelta(days=30)
#: So many others have to say what is usual.
ENOUGH = 3

#: What a price can end on, the roundest first.
STEPS = tuple(
    Decimal(step)
    for step in ("1000", "500", "100", "50", "10", "5", "1", "0.5", "0.25", "0.1", "0.05")
)
#: A new price is rounded by at most so much of the price now.
MOST_ROUNDED = Decimal("0.05")
#: Nor finer than this, unless the price itself is.
FINEST = Decimal("0.5")

#: What a raise starts with where nothing became dearer.
USUAL_RAISE = Decimal("0.05")
#: The highest one there is: five times the price.
MOST_RAISED = 4
#: A price that was changed so lately is left out of a raise at first.
JUST_CHANGED = timedelta(hours=24)
#: How long a raise can be put back, and how many of them are listed.
PUT_BACK_WITHIN = timedelta(days=7)
MOST_RAISES = 5
#: More prices than this in one go is more than one request carries.
MOST_LINES = 3000
#: What the money columns hold.
MOST_MONEY = Decimal("999999999999.99")

Key = tuple[uuid.UUID, uuid.UUID | None]


class Reason(StrEnum):
    #: It sells for what it costs, or for less.
    LOSS = "loss"
    #: It earns much less than it did when its price was set.
    LESS = "less"


# --------------------------------------------------------------------------- #
# The rules
# --------------------------------------------------------------------------- #


def verdict(
    price: Decimal, cost: Decimal, priced_at: Decimal | None, kept_at: Decimal | None
) -> Reason | None:
    """Whether something sells too cheaply, and why.

    ``priced_at`` is what it cost when the price was set, and ``kept_at`` what
    it cost when somebody said to leave the price as it is.
    """
    if cost >= price:
        was_left_so = kept_at is not None and kept_at >= price
        return None if was_left_so and cost < kept_at * DEARER_AGAIN else Reason.LOSS
    before = kept_at or priced_at
    if not before or before >= cost:
        return None
    return Reason.LESS if cost - before >= (price - before) * EATEN else None


def step_for(price: Decimal, raise_by: Decimal, increment: Decimal | None = None) -> Decimal:
    """What a new price is rounded to: as round as the price is now.

    Though never by more than it is raised, or the raise would be lost in it.
    ``increment`` is what the shop's own price rule rounds to.
    """
    most = max(FINEST, min(price * MOST_ROUNDED, raise_by))
    step = next((step for step in STEPS if step <= most and price % step == 0), CENT)
    if increment and increment > step and price % increment == 0:
        return increment
    return step


def _nearest(amount: Decimal, step: Decimal) -> Decimal:
    return (amount / step).quantize(Decimal(1), rounding=ROUND_HALF_UP) * step


def new_price(
    price: Decimal, cost: Decimal, wanted: Decimal | None, increment: Decimal | None = None
) -> Decimal | None:
    """A price near ``wanted`` that this shop would write, above its cost.

    With nothing wanted, the next one above the cost.
    """
    least = max(price, cost)
    wanted = max(wanted or least, least)
    step = step_for(price, wanted - price, increment)
    found = _nearest(wanted, step)
    if found <= least:
        found = (least // step + 1) * step
    return found.quantize(CENT) if found <= MOST_MONEY else None


def raised(price: Decimal, rate: Decimal, increment: Decimal | None = None) -> Decimal | None:
    """The price so much higher, or None where that is too little to change it."""
    wanted = price * (1 + rate)
    found = _nearest(wanted, step_for(price, wanted - price, increment))
    return found.quantize(CENT) if price < found <= MOST_MONEY else None


# --------------------------------------------------------------------------- #
# The shop's prices
# --------------------------------------------------------------------------- #


@dataclass(slots=True)
class Price:
    """One price: of a product's own unit, or of a pack that has its own."""

    product_id: uuid.UUID
    variant_id: uuid.UUID
    pack_id: uuid.UUID | None
    category_id: uuid.UUID | None
    name: str
    local_name: str | None
    variant_name: str | None
    pack_name: str | None
    units: Decimal
    unit_of_measure: str
    is_stocked: bool
    price: Decimal
    #: What one cost the last time it was bought; None where nobody knows.
    cost: Decimal | None
    #: Transport or other costs are part of it.
    with_transport: bool
    #: What one piece cost, as the purchase has it.
    piece: Decimal | None
    priced_at: Decimal | None
    kept_at: Decimal | None

    @property
    def key(self) -> Key:
        return self.variant_id, self.pack_id

    @property
    def share(self) -> Decimal | None:
        """What it earned on its cost when the price was set: 0.05 is 5%."""
        if not self.priced_at or self.priced_at >= self.price:
            return None
        return (self.price - self.priced_at) / self.priced_at

    @property
    def rise(self) -> Decimal | None:
        """How much dearer it became since: 0.05 is 5%."""
        if not self.priced_at or self.cost is None or self.cost <= self.priced_at:
            return None
        return self.cost / self.priced_at - 1

    @property
    def is_doubtful(self) -> bool:
        """The cost is more likely a slip of the finger than what was paid."""
        if self.cost is None:
            return False
        return self.cost >= DOUBTFUL * (self.price if self.share is None else self.priced_at)

    def names(self) -> dict:
        return {
            "product_id": str(self.product_id),
            "variant_id": str(self.variant_id),
            "pack_id": str(self.pack_id) if self.pack_id else None,
            "name": self.name,
            "local_name": self.local_name,
            "variant_name": self.variant_name,
            "pack_name": self.pack_name,
            "units": str(self.units),
            "unit_of_measure": self.unit_of_measure,
        }


def _may_be_too_low(price, cost, before):
    """The rows worth reading; ``verdict`` decides.

    A cent wide of it, because SQLite reckons in floating point.
    """
    return or_(
        cost + CENT >= price,
        and_(before < cost, cost - before + CENT >= (price - before) * EATEN),
    )


def _prices(
    db: Session, tenant_id: uuid.UUID, *where, may_be_too_low: bool = False
) -> list[Price]:
    """The prices of all goods that are sold, by name."""
    goods = (
        Product.id.label("product_id"),
        Product.category_id,
        Product.name,
        Product.local_name,
        Product.unit_of_measure,
        Product.track_stock,
        ProductVariant.id.label("variant_id"),
        ProductVariant.name.label("variant_name"),
        ProductVariant.purchase_price.label("piece"),
        ProductVariant.transport_cost,
        ProductVariant.other_costs,
    )
    sold = (
        Product.tenant_id == tenant_id,
        Product.is_active.is_(True),
        ProductVariant.is_active.is_(True),
        *where,
    )
    extra = func.coalesce(ProductVariant.transport_cost, 0) + func.coalesce(
        ProductVariant.other_costs, 0
    )
    pieces = (
        select(
            *goods,
            ProductVariant.selling_price.label("price"),
            ProductVariant.priced_at_cost.label("priced_at"),
            ProductVariant.price_kept_at_cost.label("kept_at"),
        )
        .join(Product, Product.id == ProductVariant.product_id)
        .where(*sold, ProductVariant.selling_price > 0)
        .order_by(Product.name, Product.id, ProductVariant.sort_order, ProductVariant.id)
    )
    packs = (
        select(
            *goods,
            ProductPack.selling_price.label("price"),
            ProductPack.priced_at_cost.label("priced_at"),
            ProductPack.price_kept_at_cost.label("kept_at"),
            ProductPack.id.label("pack_id"),
            ProductPack.name.label("pack_name"),
            ProductPack.units,
            ProductPack.purchase_price.label("last_pack"),
        )
        .join(ProductVariant, ProductVariant.id == ProductPack.variant_id)
        .join(Product, Product.id == ProductVariant.product_id)
        .where(*sold, ProductPack.selling_price > 0)
        .order_by(ProductPack.units, ProductPack.id)
    )
    if may_be_too_low:
        pieces = pieces.where(
            _may_be_too_low(
                ProductVariant.selling_price,
                ProductVariant.purchase_price + extra,
                func.coalesce(ProductVariant.price_kept_at_cost, ProductVariant.priced_at_cost),
            )
        )
        before = func.coalesce(ProductPack.price_kept_at_cost, ProductPack.priced_at_cost)
        packs = packs.where(
            or_(
                *(
                    _may_be_too_low(ProductPack.selling_price, cost, before)
                    for cost in (
                        (ProductVariant.purchase_price + extra) * ProductPack.units,
                        ProductPack.purchase_price + extra * ProductPack.units,
                    )
                )
            )
        )

    found = [_price(row) for row in db.execute(pieces)]
    # A pack comes after its pieces; one whose pieces are not here, at the end.
    after: dict[uuid.UUID, list[Price]] = {}
    for row in db.execute(packs):
        after.setdefault(row.variant_id, []).append(_price(row))
    listed: list[Price] = []
    for one in found:
        listed += [one, *after.pop(one.variant_id, [])]
    return listed + [one for rest in after.values() for one in rest]


def _price(row) -> Price:
    is_pack = hasattr(row, "pack_id")
    extra = Decimal(row.transport_cost or 0) + Decimal(row.other_costs or 0)
    units = Decimal(row.units) if is_pack else Decimal(1)
    cost = cost_of_pack(
        units=units,
        last_pack=row.last_pack if is_pack else None,
        piece=row.piece,
        extra=extra,
    )
    return Price(
        product_id=row.product_id,
        variant_id=row.variant_id,
        pack_id=row.pack_id if is_pack else None,
        category_id=row.category_id,
        name=row.name,
        local_name=row.local_name,
        variant_name=row.variant_name,
        pack_name=row.pack_name if is_pack else None,
        units=units,
        unit_of_measure=row.unit_of_measure,
        is_stocked=row.track_stock,
        price=Decimal(row.price),
        # Nothing is what somebody wrote who did not know it.
        cost=cost or None,
        with_transport=extra > 0,
        piece=row.piece,
        priced_at=row.priced_at,
        kept_at=row.kept_at,
    )


# --------------------------------------------------------------------------- #
# What sells too cheaply
# --------------------------------------------------------------------------- #


@dataclass(slots=True)
class _Bought:
    """The last purchase of something."""

    at: datetime
    purchase_id: uuid.UUID
    number: str
    branch_id: uuid.UUID
    supplier: str | None
    #: What a piece cost on it; two lines of the same goods can differ.
    pieces: set[Decimal] = field(default_factory=set)


@dataclass(slots=True)
class Found:
    """Something that sells too cheaply."""

    of: Price
    reason: Reason
    on_hand: Decimal
    bought: _Bought | None
    proposed: Decimal | None = None

    @property
    def at_stake(self) -> Decimal:
        """What there is to lose, by all that is on the shelf."""
        less = (
            self.of.cost - self.of.price
            if self.reason == Reason.LOSS
            else self.of.cost - (self.of.kept_at or self.of.priced_at)
        )
        return less * max(self.on_hand, Decimal(1))

    def as_dict(
        self, ctx: AuthContext, branch_ids: Collection[uuid.UUID], kinds: dict[uuid.UUID, str]
    ) -> dict:
        bought = self.bought
        # A cost somebody typed since then is not from that purchase.
        is_its_cost = bought is not None and self.of.piece in bought.pieces
        shown = (
            is_its_cost
            and ctx.has(Permission.PURCHASE_VIEW)
            and bought.branch_id in branch_ids
        )
        kind = self.of.category_id
        return {
            **self.of.names(),
            #: To raise all of its kind from here.
            "category_id": str(kind) if kind else None,
            "category_name": kinds.get(kind),
            "reason": str(self.reason),
            "price": str(self.of.price),
            "cost": str(self.of.cost),
            "with_transport": self.of.with_transport,
            #: What it earned on each when its price was set, where it did.
            "earned": (
                str(self.of.price - self.of.priced_at) if self.of.share is not None else None
            ),
            "proposed": str(self.proposed) if self.proposed is not None else None,
            "is_doubtful": self.of.is_doubtful,
            "bought_at": bought.at.isoformat() if is_its_cost else None,
            "purchase": (
                {
                    "id": str(bought.purchase_id),
                    "number": bought.number,
                    "supplier": bought.supplier,
                }
                if shown
                else None
            ),
        }


def may_see(ctx: AuthContext) -> bool:
    return ctx.has(Permission.COST_VIEW, Permission.PRODUCT_VIEW)


def may_change(ctx: AuthContext) -> bool:
    return (
        may_see(ctx)
        and ctx.has(Permission.PRODUCT_MANAGE)
        and not ctx.is_support
        and not ctx.tenant.is_read_only
    )


def _on_hand(
    db: Session, tenant_id: uuid.UUID, variant_ids: Collection[uuid.UUID]
) -> dict[uuid.UUID, Decimal]:
    if not variant_ids:
        return {}
    rows = db.execute(
        select(StockBalance.variant_id, func.sum(StockBalance.quantity))
        .where(StockBalance.tenant_id == tenant_id, StockBalance.variant_id.in_(variant_ids))
        .group_by(StockBalance.variant_id)
    )
    return {variant_id: Decimal(quantity or 0) for variant_id, quantity in rows}


def _last_bought(
    db: Session, tenant_id: uuid.UUID, prices: Sequence[Price]
) -> dict[uuid.UUID, _Bought]:
    if not prices:
        return {}
    newest = (
        func.rank()
        .over(
            partition_by=PurchaseLine.variant_id,
            order_by=(Purchase.received_at.desc(), Purchase.created_at.desc(), Purchase.id.desc()),
        )
        .label("newest")
    )
    lines = (
        select(
            PurchaseLine.variant_id,
            PurchaseLine.unit_cost,
            PurchaseLine.units_per_pack,
            Purchase.id,
            Purchase.number,
            Purchase.received_at,
            Purchase.branch_id,
            Supplier.name.label("supplier"),
            newest,
        )
        .join(Purchase, Purchase.id == PurchaseLine.purchase_id)
        .outerjoin(Supplier, Supplier.id == Purchase.supplier_id)
        .where(
            Purchase.tenant_id == tenant_id,
            Purchase.status == PurchaseStatus.RECEIVED,
            # By product, which is what the lines have an index on.
            PurchaseLine.product_id.in_({one.product_id for one in prices}),
        )
        .subquery()
    )
    found: dict[uuid.UUID, _Bought] = {}
    for row in db.execute(select(lines).where(lines.c.newest == 1)):
        bought = found.setdefault(
            row.variant_id,
            _Bought(
                at=row.received_at,
                purchase_id=row.id,
                number=row.number,
                branch_id=row.branch_id,
                supplier=row.supplier,
            ),
        )
        piece = Decimal(row.unit_cost) / Decimal(row.units_per_pack)
        bought.pieces.add(piece.quantize(CENT, rounding=ROUND_HALF_UP))
    return found


def _find(
    db: Session,
    ctx: AuthContext,
    *,
    variant_ids: Collection[uuid.UUID] | None = None,
    now: datetime | None = None,
) -> list[Found]:
    """What sells too cheaply, with the most to lose first.

    Of these goods, whether any are left or not; or of all the shop's, where
    what is sold out counts for a while after it was bought.
    """
    where = [] if variant_ids is None else [ProductVariant.id.in_(variant_ids)]
    said = [
        (one, reason)
        for one in _prices(db, ctx.tenant_id, *where, may_be_too_low=True)
        if one.cost is not None
        and (reason := verdict(one.price, one.cost, one.priced_at, one.kept_at))
    ]
    left = _on_hand(db, ctx.tenant_id, {one.variant_id for one, _ in said})
    bought = _last_bought(db, ctx.tenant_id, [one for one, _ in said])
    lately = (now or utcnow()) - LATELY

    found = []
    for one, reason in said:
        on_hand, last = left.get(one.variant_id, ZERO), bought.get(one.variant_id)
        is_gone = one.is_stocked and on_hand <= 0 and (last is None or last.at < lately)
        if variant_ids is None and is_gone:
            continue
        found.append(Found(of=one, reason=reason, on_hand=on_hand, bought=last))
    found.sort(
        key=lambda one: (
            one.reason != Reason.LOSS,
            -one.at_stake,
            one.of.name,
            str(one.of.variant_id),
            one.of.units,
            str(one.of.pack_id),
        )
    )
    return found


def _usual_shares(db: Session, tenant_id: uuid.UUID) -> dict[uuid.UUID | None, Decimal]:
    """What goods of each kind mostly earn on their cost, and under None, all."""
    shares: dict[uuid.UUID | None, list[Decimal]] = {None: []}
    for one in _prices(db, tenant_id):
        if one.share is not None:
            shares[None].append(one.share)
            if one.category_id is not None:
                shares.setdefault(one.category_id, []).append(one.share)
    return {kind: median(known) for kind, known in shares.items() if len(known) >= ENOUGH}


def _propose(db: Session, tenant_id: uuid.UUID, found: Sequence[Found]) -> None:
    """A price for each that earns its share again."""
    rules = active_rules(db, tenant_id)
    usual: dict[uuid.UUID | None, Decimal] | None = None
    for one in found:
        of = one.of
        rule = pick_rule(rules, product_id=of.product_id, category_id=of.category_id)
        share = of.share
        if share is None and rule is None:
            if usual is None:
                usual = _usual_shares(db, tenant_id)
            share = usual.get(of.category_id, usual.get(None))
        if share is not None:
            wanted = of.cost * (1 + share)
        elif rule is not None:
            wanted = suggested_price(of.cost, rule.basis, Decimal(rule.rate))
        else:
            wanted = None
        one.proposed = new_price(of.price, of.cost, wanted, _increment(rule))


def _increment(rule: PricingRule | None) -> Decimal | None:
    return Decimal(rule.rounding_increment) if rule and rule.rounding_increment else None


def _as_dicts(db: Session, ctx: AuthContext, found: Sequence[Found]) -> list[dict]:
    if not found:
        return []
    _propose(db, ctx.tenant_id, found)
    branch_ids = set(ctx.visible_branch_ids(db))
    kinds = _names_of(db, ctx.tenant_id, {one.of.category_id for one in found})
    return [one.as_dict(ctx, branch_ids, kinds) for one in found]


def to_look_at(db: Session, ctx: AuthContext) -> dict:
    """All that sells too cheaply, and the raises that can still be put back."""
    ctx.require(Permission.COST_VIEW, Permission.PRODUCT_VIEW)
    return {
        "items": _as_dicts(db, ctx, _find(db, ctx)),
        "raises": last_raises(db, ctx),
        "may_change": may_change(ctx),
    }


def waiting(db: Session, ctx: AuthContext) -> dict | None:
    """How many prices whoever looks at Home could put right; None is not theirs."""
    if not may_change(ctx):
        return None
    reasons = [one.reason for one in _find(db, ctx)]
    return {str(reason): reasons.count(reason) for reason in Reason}


def after_purchase(db: Session, ctx: AuthContext, purchase: Purchase) -> list[dict]:
    """Of what was just bought, what now sells too cheaply."""
    if not may_change(ctx):
        return []
    bought = {line.variant_id for line in purchase.lines}
    return _as_dicts(db, ctx, _find(db, ctx, variant_ids=bought))


def bought_above_price(
    db: Session,
    ctx: AuthContext,
    branch_ids: Collection[uuid.UUID],
    start: datetime,
    end: datetime,
) -> list[Price]:
    """Goods bought in that time that still sell for less than they cost."""
    if not may_see(ctx) or not branch_ids:
        return []
    bought = (
        select(PurchaseLine.variant_id)
        .join(Purchase, Purchase.id == PurchaseLine.purchase_id)
        .where(
            Purchase.tenant_id == ctx.tenant_id,
            Purchase.status == PurchaseStatus.RECEIVED,
            Purchase.branch_id.in_(branch_ids),
            # By when it was written down: nobody could know of it before.
            Purchase.created_at >= start,
            Purchase.created_at <= end,
        )
    )
    variant_ids = set(db.execute(bought).scalars())
    if not variant_ids:
        return []
    return [
        one.of
        for one in _find(db, ctx, variant_ids=variant_ids)
        if one.reason == Reason.LOSS and one.of.cost > one.of.price
    ]


# --------------------------------------------------------------------------- #
# Leaving a price as it is
# --------------------------------------------------------------------------- #


def leave(
    db: Session,
    ctx: AuthContext,
    *,
    variant_id: uuid.UUID,
    pack_id: uuid.UUID | None,
    cost: Decimal | None,
) -> dict:
    """Say no more of a price until its goods cost more than ``cost``.

    ``cost`` is the one that whoever decided was looking at: a purchase that
    was saved in the meantime is still news to them.  None looks at it again.
    """
    ctx.require(Permission.PRODUCT_MANAGE, Permission.COST_VIEW)
    target = _locked(db, ctx.tenant_id, [(variant_id, pack_id)]).get((variant_id, pack_id))
    if target is None:
        raise NotFoundError("This is no longer among your goods.")
    before = target.price_kept_at_cost
    now = target.landed_cost
    target.price_kept_at_cost = min(cost, now) if cost is not None and now is not None else None
    if target.price_kept_at_cost != before:
        left = target.price_kept_at_cost is not None
        record_audit(
            db,
            action=AuditAction.PRICE_LEFT,
            tenant_id=ctx.tenant_id,
            actor_user_id=ctx.user_id,
            entity_type="product_variant",
            entity_id=variant_id,
            summary=(
                f"Price of {_said(target)} left at {target.selling_price}, "
                f"which costs {target.price_kept_at_cost}"
                if left
                else f"Price of {_said(target)} looked at again"
            ),
            payload={"pack_id": str(pack_id) if pack_id else None},
        )
    db.flush()
    return {
        "variant_id": str(variant_id),
        "pack_id": str(pack_id) if pack_id else None,
        #: To send back when it was a slip of the finger.
        "before": str(before) if before is not None else None,
    }


def correct_cost(
    db: Session,
    ctx: AuthContext,
    *,
    variant_id: uuid.UUID,
    pack_id: uuid.UUID | None,
    cost: Decimal,
) -> dict:
    """What one really cost: the number on its purchase was a slip of the finger.

    ``cost`` is the number that stands on the list, so a whole pack's for a
    pack, and with its share of the transport.  The purchase stays as written.
    """
    ctx.require(Permission.PRODUCT_MANAGE, Permission.COST_VIEW)
    target = _locked(db, ctx.tenant_id, [(variant_id, pack_id)]).get((variant_id, pack_id))
    if target is None:
        raise NotFoundError("This is no longer among your goods.")
    is_pack = isinstance(target, ProductPack)
    variant = target.variant if is_pack else target
    units = Decimal(target.units) if is_pack else Decimal(1)
    before = target.landed_cost
    # A price that was set while the slip stood there stands against it, too.
    fooled = [
        one
        for one in (variant, *variant.packs)
        if one.priced_at_cost is not None and one.priced_at_cost == one.landed_cost
    ]

    extra = (Decimal(variant.transport_cost or 0) + Decimal(variant.other_costs or 0)) * units
    if cost <= extra:
        # Then the slip was in the transport.
        variant.transport_cost = variant.other_costs = None
        extra = ZERO
    goods = (cost - extra).quantize(CENT, rounding=ROUND_HALF_UP)
    variant.purchase_price = (goods / units).quantize(CENT, rounding=ROUND_HALF_UP)
    if is_pack:
        target.purchase_price = goods
    variant.average_cost = variant.landed_cost
    for one in fooled:
        one.priced_at_cost = one.landed_cost
    for one in (variant, *variant.packs):
        one.price_kept_at_cost = None

    if target.landed_cost != before:
        record_audit(
            db,
            action=AuditAction.COST_CORRECTED,
            tenant_id=ctx.tenant_id,
            actor_user_id=ctx.user_id,
            entity_type="product_variant",
            entity_id=variant_id,
            summary=f"Cost of {_said(target)} corrected from {before} to {target.landed_cost}",
            payload={"pack_id": str(pack_id) if pack_id else None},
        )
    db.flush()
    return {
        "variant_id": str(variant_id),
        "pack_id": str(pack_id) if pack_id else None,
        "cost": str(target.landed_cost),
        #: What of these goods, and of their packs, still sells too cheaply.
        "too_low": _as_dicts(db, ctx, _find(db, ctx, variant_ids=[variant_id])),
    }


def _said(target: ProductVariant | ProductPack) -> str:
    if isinstance(target, ProductPack):
        return f"{target.variant.display_name}, {target.name}"
    return target.display_name


def _locked(
    db: Session, tenant_id: uuid.UUID, keys: Iterable[Key]
) -> dict[Key, ProductVariant | ProductPack]:
    """These goods and packs as they are now, and nobody else's until we are done.

    Always taken in the same order, so that two people raising the same prices
    wait for one another instead of for ever.
    """
    keys = set(keys)
    variants = {
        variant.id: variant
        for variant in db.execute(
            tenant_query(ProductVariant, tenant_id)
            .where(ProductVariant.id.in_({variant_id for variant_id, _ in keys}))
            .options(selectinload(ProductVariant.product))
            .order_by(ProductVariant.id)
            .with_for_update()
            .execution_options(populate_existing=True)
        ).scalars()
    }
    pack_ids = {pack_id for _, pack_id in keys if pack_id is not None}
    packs = (
        {
            pack.id: pack
            for pack in db.execute(
                tenant_query(ProductPack, tenant_id)
                .where(ProductPack.id.in_(pack_ids))
                .order_by(ProductPack.id)
                .with_for_update()
                .execution_options(populate_existing=True)
            ).scalars()
        }
        if pack_ids
        else {}
    )
    found: dict[Key, ProductVariant | ProductPack] = {}
    for variant_id, pack_id in keys:
        variant = variants.get(variant_id)
        if variant is None or not variant.is_active or not variant.product.is_active:
            continue
        if pack_id is None:
            found[variant_id, None] = variant
        elif (pack := packs.get(pack_id)) is not None and pack.variant_id == variant_id:
            found[variant_id, pack_id] = pack
    return found


# --------------------------------------------------------------------------- #
# Raising many at once
# --------------------------------------------------------------------------- #


def _in_scope(scope: RaiseScope, category_id: uuid.UUID | None) -> list:
    if scope == RaiseScope.KIND:
        return [Product.category_id == category_id]
    if scope == RaiseScope.NO_KIND:
        return [Product.category_id.is_(None)]
    return []


def _names_of(
    db: Session, tenant_id: uuid.UUID, category_ids: Iterable[uuid.UUID | None]
) -> dict[uuid.UUID, str]:
    wanted = {category_id for category_id in category_ids if category_id is not None}
    if not wanted:
        return {}
    rows = db.execute(
        select(Category.id, Category.name).where(
            Category.tenant_id == tenant_id, Category.id.in_(wanted)
        )
    )
    return {row.id: row.name for row in rows}


def kinds(db: Session, ctx: AuthContext) -> list[dict]:
    """The kinds of goods there are to raise, those that became dearer first."""
    ctx.require(Permission.COST_VIEW, Permission.PRODUCT_VIEW)
    goods: dict[uuid.UUID | None, set[uuid.UUID]] = {}
    dearer: dict[uuid.UUID | None, set[uuid.UUID]] = {}
    for one in _prices(db, ctx.tenant_id):
        goods.setdefault(one.category_id, set()).add(one.product_id)
        if one.rise is not None:
            dearer.setdefault(one.category_id, set()).add(one.product_id)
    if not goods:
        return []

    named = _names_of(db, ctx.tenant_id, goods)

    def told(scope: RaiseScope, category_id=None, name=None, count=0, became=0) -> dict:
        return {
            "scope": str(scope),
            "category_id": str(category_id) if category_id else None,
            "name": name,
            "goods": count,
            "dearer": became,
        }

    listed = [
        told(RaiseScope.KIND, kind, named.get(kind), len(them), len(dearer.get(kind, ())))
        for kind, them in goods.items()
        if kind is not None
    ]
    listed.sort(key=lambda one: (-one["dearer"], one["name"] or "", one["category_id"]))
    if None in goods and listed:
        listed.append(
            told(
                RaiseScope.NO_KIND, count=len(goods[None]), became=len(dearer.get(None, ()))
            )
        )
    listed.append(
        told(
            RaiseScope.ALL,
            count=sum(map(len, goods.values())),
            became=sum(map(len, dearer.values())),
        )
    )
    return listed


def price_list(
    db: Session,
    ctx: AuthContext,
    *,
    scope: RaiseScope,
    category_id: uuid.UUID | None = None,
    rate: Decimal | None = None,
) -> dict:
    """The prices of a kind of goods, as they are and so much higher.

    Without a ``rate``, by as much as these goods mostly became dearer in the
    shop's own purchases.
    """
    ctx.require(Permission.COST_VIEW, Permission.PRODUCT_VIEW)
    kind = (
        get_tenant_object(db, Category, category_id, ctx.tenant_id, label="Category")
        if scope == RaiseScope.KIND
        else None
    )
    prices = _prices(db, ctx.tenant_id, *_in_scope(scope, category_id))
    rises = [one.rise for one in prices if one.rise is not None]
    rise = median(rises) if rises else None
    if rate is None:
        whole = (rise or USUAL_RAISE).quantize(CENT, rounding=ROUND_HALF_UP)
        rate = min(max(whole, CENT), Decimal(1))

    rules = active_rules(db, ctx.tenant_id)
    changes = (
        select(PriceChange.variant_id, PriceChange.pack_id, PriceChange.old_price)
        .where(
            PriceChange.tenant_id == ctx.tenant_id,
            PriceChange.changed_at > utcnow() - JUST_CHANGED,
        )
        .order_by(PriceChange.changed_at.desc())
    )
    # What each was a day ago: raised and put back since, it is not changed.
    a_day_ago = {(variant, pack): old for variant, pack, old in db.execute(changes)}
    lines = []
    for one in prices:
        rule = pick_rule(rules, product_id=one.product_id, category_id=one.category_id)
        to = raised(one.price, rate, _increment(rule))
        lines.append(
            {
                **one.names(),
                "price": str(one.price),
                "to": str(to) if to is not None else None,
                "cost": str(one.cost) if one.cost is not None else None,
                "is_dearer": one.rise is not None,
                "just_changed": a_day_ago.get(one.key, one.price) != one.price,
            }
        )
    return {
        "scope": str(scope),
        "category_id": str(category_id) if kind else None,
        "name": kind.name if kind else None,
        "rate": str(rate.normalize()),
        "goods": len({one.product_id for one in prices}),
        "dearer": len({one.product_id for one in prices if one.rise is not None}),
        "rise": str(rise.quantize(Decimal("0.001"))) if rise is not None else None,
        "lines": lines,
    }


@dataclass(slots=True, frozen=True)
class NewPrice:
    variant_id: uuid.UUID
    pack_id: uuid.UUID | None
    #: What it was on the screen of whoever changes it.
    old: Decimal
    new: Decimal

    @property
    def key(self) -> Key:
        return self.variant_id, self.pack_id


def raise_prices(
    db: Session,
    ctx: AuthContext,
    wanted: Sequence[NewPrice],
    *,
    scope: RaiseScope = RaiseScope.PICKED,
    category_id: uuid.UUID | None = None,
    rate: Decimal | None = None,
    idempotency_key: str | None = None,
) -> dict:
    """Give these goods their new prices, all of them at once.

    One whose price is no longer what it was on the screen stays as somebody
    else made it, and is named in the answer.
    """
    ctx.require(Permission.PRODUCT_MANAGE, Permission.COST_VIEW)
    if not wanted:
        raise ValidationError("Choose at least one price.")
    if len(wanted) > MOST_LINES:
        raise ValidationError(f"Raise at most {MOST_LINES:,} prices at a time.")
    if len({one.key for one in wanted}) != len(wanted):
        raise ValidationError("The same price is in the list twice.")
    if any(one.new <= one.old for one in wanted):
        raise ValidationError("The new price must be higher than the price now.")
    if scope == RaiseScope.KIND:
        get_tenant_object(db, Category, category_id, ctx.tenant_id, label="Category")

    targets = _locked(db, ctx.tenant_id, [one.key for one in wanted])
    # Asked for only once nobody else holds these: a phone that did not hear
    # the answer sends the same again while the first is still being saved.
    if idempotency_key:
        done = db.execute(
            tenant_query(PriceRaise, ctx.tenant_id).where(
                PriceRaise.idempotency_key == idempotency_key
            )
        ).scalar_one_or_none()
        if done is not None:
            raised_then = {(line.variant_id, line.pack_id) for line in done.lines}
            left = [one.key for one in wanted if one.key not in raised_then]
            return {
                **_raise_as_dict(done),
                "skipped": [_skipped(key, targets.get(key)) for key in left],
            }

    made = PriceRaise(
        tenant_id=ctx.tenant_id,
        made_at=utcnow(),
        scope=scope,
        category_id=category_id if scope == RaiseScope.KIND else None,
        rate=rate,
        idempotency_key=idempotency_key,
        created_by_id=ctx.user_id,
    )
    skipped = []
    for one in wanted:
        target = targets.get(one.key)
        if target is None or target.selling_price != one.old:
            skipped.append(_skipped(one.key, target))
            continue
        made.lines.append(
            PriceRaiseLine(
                tenant_id=ctx.tenant_id,
                variant_id=one.variant_id,
                pack_id=one.pack_id,
                old_price=target.selling_price,
                new_price=one.new.quantize(CENT),
                old_priced_at_cost=target.priced_at_cost,
                old_kept_at_cost=target.price_kept_at_cost,
            )
        )
        target.selling_price = made.lines[-1].new_price
    if not made.lines:
        return {**_raise_as_dict(None), "skipped": skipped}
    db.add(made)
    db.flush()

    if len(made.lines) == 1:
        [line] = made.lines
        action = AuditAction.PRICE_CHANGED
        said = _said(targets[line.variant_id, line.pack_id])
        summary = f"Price of {said} changed from {line.old_price} to {line.new_price}"
    else:
        action = AuditAction.PRICES_RAISED
        by = f" by {plain_money(rate * 100)}%" if rate is not None else ""
        summary = f"{len(made.lines)} prices raised{by}"
    record_audit(
        db,
        action=action,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="price_raise",
        entity_id=made.id,
        summary=summary,
        payload={"scope": str(scope), "count": len(made.lines), "left_out": len(skipped)},
    )
    return {**_raise_as_dict(made), "skipped": skipped}


def _skipped(key: Key, target: ProductVariant | ProductPack | None) -> dict:
    """One that was left as it is, and what it sells for now."""
    variant_id, pack_id = key
    variant = target.variant if isinstance(target, ProductPack) else target
    price = target.selling_price if target is not None else None
    return {
        "variant_id": str(variant_id),
        "pack_id": str(pack_id) if pack_id else None,
        #: Without a name, it is gone.
        "name": variant.product.name if variant else None,
        "local_name": variant.product.local_name if variant else None,
        "variant_name": variant.name if variant else None,
        "pack_name": target.name if isinstance(target, ProductPack) else None,
        "price": str(price) if price is not None else None,
    }


def _raise_as_dict(made: PriceRaise | None) -> dict:
    """What came of it: each price as it is now, unless it was put back."""
    return {
        "id": str(made.id) if made else None,
        "prices": [
            {
                "variant_id": str(line.variant_id),
                "pack_id": str(line.pack_id) if line.pack_id else None,
                "price": str(line.new_price),
            }
            for line in (made.lines if made else [])
        ],
        "skipped": [],
    }


def put_back(db: Session, ctx: AuthContext, raise_id: uuid.UUID) -> dict:
    """Undo a raise: every price that nobody changed again since."""
    ctx.require(Permission.PRODUCT_MANAGE, Permission.COST_VIEW)
    made = db.execute(
        tenant_query(PriceRaise, ctx.tenant_id)
        .where(PriceRaise.id == raise_id)
        .with_for_update()
        .execution_options(populate_existing=True)
    ).scalar_one_or_none()
    if made is None:
        raise NotFoundError("These prices cannot be put back any more.")
    if made.put_back_at is None and made.made_at < utcnow() - PUT_BACK_WITHIN:
        raise ConflictError(
            f"These prices were raised more than {PUT_BACK_WITHIN.days} days ago. "
            "Change them one by one."
        )
    targets = _locked(db, ctx.tenant_id, [(line.variant_id, line.pack_id) for line in made.lines])

    def is_as_raised(line: PriceRaiseLine) -> bool:
        target = targets.get((line.variant_id, line.pack_id))
        return target is not None and target.selling_price == line.new_price

    back = [line for line in made.lines if is_as_raised(line)] if not made.put_back_at else []
    for line in back:
        targets[line.variant_id, line.pack_id].selling_price = line.old_price
    db.flush()
    # Setting a price settles it at the cost of now; this one goes back to
    # what it stood against, so it is on the list again.
    for line in back:
        target = targets[line.variant_id, line.pack_id]
        target.priced_at_cost = line.old_priced_at_cost
        target.price_kept_at_cost = line.old_kept_at_cost

    if made.put_back_at is None:
        made.put_back_at = utcnow()
        made.put_back_by_id = ctx.user_id
        record_audit(
            db,
            action=AuditAction.PRICES_PUT_BACK,
            tenant_id=ctx.tenant_id,
            actor_user_id=ctx.user_id,
            entity_type="price_raise",
            entity_id=made.id,
            summary=f"{len(back)} of {len(made.lines)} raised prices put back",
        )
    db.flush()
    return {
        "id": str(made.id),
        "prices": [
            {
                "variant_id": str(line.variant_id),
                "pack_id": str(line.pack_id) if line.pack_id else None,
                "price": str(line.old_price),
            }
            for line in made.lines
            if (target := targets.get((line.variant_id, line.pack_id))) is not None
            and target.selling_price == line.old_price
        ],
        "skipped": [
            _skipped((line.variant_id, line.pack_id), targets.get((line.variant_id, line.pack_id)))
            for line in made.lines
            if (target := targets.get((line.variant_id, line.pack_id))) is None
            or target.selling_price != line.old_price
        ],
    }


def last_raises(db: Session, ctx: AuthContext) -> list[dict]:
    """The raises that can still be put back, the last one first."""
    from app.services.expenses import people_names

    made = list(
        db.execute(
            tenant_query(PriceRaise, ctx.tenant_id)
            .where(
                PriceRaise.put_back_at.is_(None),
                PriceRaise.made_at >= utcnow() - PUT_BACK_WITHIN,
                # A pack that is gone took its line with it.
                PriceRaise.lines.any(),
            )
            .options(selectinload(PriceRaise.lines))
            .order_by(PriceRaise.made_at.desc(), PriceRaise.id)
            .limit(MOST_RAISES)
        ).scalars()
    )
    if not made:
        return []
    people = people_names(db, ctx, {one.created_by_id for one in made})
    kinds_named = _names_of(db, ctx.tenant_id, {one.category_id for one in made})
    # One price is told by its name, and more of them by how many they are.
    alone = {one.lines[0].variant_id for one in made if len(one.lines) == 1}
    goods = {
        variant.id: variant
        for variant in db.execute(
            tenant_query(ProductVariant, ctx.tenant_id)
            .where(ProductVariant.id.in_(alone))
            .options(selectinload(ProductVariant.product))
        ).scalars()
    }

    def only(one: PriceRaise) -> dict | None:
        if len(one.lines) != 1:
            return None
        [line] = one.lines
        variant = goods[line.variant_id]
        pack = next((pack for pack in variant.packs if pack.id == line.pack_id), None)
        return {
            "name": variant.product.name,
            "local_name": variant.product.local_name,
            "variant_name": variant.name,
            "pack_name": pack.name if pack else None,
            "from": str(line.old_price),
            "to": str(line.new_price),
        }

    return [
        {
            "id": str(one.id),
            "made_at": one.made_at.isoformat(),
            "by": people.get(one.created_by_id),
            "scope": str(one.scope),
            "name": kinds_named.get(one.category_id),
            "rate": str(Decimal(one.rate).normalize()) if one.rate is not None else None,
            "count": len(one.lines),
            "only": only(one),
        }
        for one in made
    ]
