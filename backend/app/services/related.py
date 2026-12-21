"""Related products: what to show beside one product.

At the till, what a customer buying it may want too; in the online shop,
what else to look at.  In this order, none twice, never the product itself
and never one taken off sale:

1. the owner's own picks for it (``ProductRelation``), in their order;
2. what the shop's customers bought with it in the same sale, most often
   first, over the last half year;
3. the rest of its product group, the shop's best sellers first.

A shop with no sales yet still gets the third, and an owner who knows a
charger goes with a phone can say so on the first day.
"""

from __future__ import annotations

import uuid
from collections import defaultdict
from collections.abc import Iterable
from datetime import timedelta

from sqlalchemy import and_, func, select
from sqlalchemy.orm import Session, aliased

from app.core.audit import AuditAction, record_audit
from app.core.db import utcnow
from app.core.errors import ValidationError
from app.core.permissions import Permission
from app.core.tenancy import AuthContext, get_tenant_object
from app.models.catalogue import Product, ProductRelation
from app.models.sales import Sale, SaleLine, SaleStatus

#: How many a till or a product page shows.
LIMIT = 6
#: How many an owner may pick for one product.
MAX_PICKS = 8
#: How far back "bought together" looks.
BOUGHT_TOGETHER_DAYS = 180
#: The most product ids put in one statement's list.
_MAX_LISTED = 500


def related_map(
    db: Session,
    tenant_id: uuid.UUID,
    product_ids: Iterable[uuid.UUID],
    *,
    limit: int = LIMIT,
    allowed: set[uuid.UUID] | None = None,
) -> dict[uuid.UUID, list[uuid.UUID]]:
    """For each of [product_ids], its related products' ids, best first.

    ``allowed`` narrows what may be shown — the products on the online shop,
    say — before the [limit] is taken, so a page is not left short.
    """
    wanted = list(dict.fromkeys(product_ids))
    if not wanted:
        return {}

    active: dict[uuid.UUID, uuid.UUID | None] = {}
    names: dict[uuid.UUID, str] = {}
    for row in db.execute(
        select(Product.id, Product.category_id, Product.name).where(
            Product.tenant_id == tenant_id, Product.is_active.is_(True)
        )
    ):
        active[row.id] = row.category_id
        names[row.id] = row.name.lower()
    showable = set(active) if allowed is None else set(active) & set(allowed)
    since = utcnow() - timedelta(days=BOUGHT_TOGETHER_DAYS)
    kept_sales = and_(
        Sale.tenant_id == tenant_id,
        Sale.status == SaleStatus.COMPLETED,
        Sale.sold_at >= since,
    )

    picks: dict[uuid.UUID, list[uuid.UUID]] = defaultdict(list)
    for row in db.execute(
        select(ProductRelation.product_id, ProductRelation.related_product_id)
        .where(ProductRelation.tenant_id == tenant_id, ProductRelation.product_id.in_(wanted))
        .order_by(ProductRelation.sort_order, ProductRelation.id)
    ):
        picks[row.product_id].append(row.related_product_id)

    one, other = aliased(SaleLine), aliased(SaleLine)
    together: dict[uuid.UUID, list[tuple[int, uuid.UUID]]] = defaultdict(list)
    for row in db.execute(
        select(
            one.product_id.label("product_id"),
            other.product_id.label("with_id"),
            func.count(func.distinct(one.sale_id)).label("times"),
        )
        .join(other, and_(other.sale_id == one.sale_id, other.product_id != one.product_id))
        .join(Sale, Sale.id == one.sale_id)
        .where(kept_sales, one.product_id.in_(wanted))
        .group_by(one.product_id, other.product_id)
    ):
        together[row.product_id].append((int(row.times), row.with_id))

    # Only the groups of the products asked about are ranked, so one product
    # page counts its own group's sales rather than the whole shop's.
    wanted_groups = {active.get(pid) for pid in wanted} - {None}
    groups: dict[uuid.UUID, list[uuid.UUID]] = defaultdict(list)
    for pid, category_id in active.items():
        if category_id in wanted_groups:
            groups[category_id].append(pid)
    ranked = [pid for members in groups.values() for pid in members]
    sold: dict[uuid.UUID, int] = {}
    if ranked:
        counted = (
            select(SaleLine.product_id, func.count(func.distinct(SaleLine.sale_id)).label("times"))
            .join(Sale, Sale.id == SaleLine.sale_id)
            .where(kept_sales)
            .group_by(SaleLine.product_id)
        )
        # A long list of ids costs more than it saves, and a database caps
        # how many one statement may carry: past that, count them all.
        if len(ranked) <= _MAX_LISTED:
            counted = counted.where(SaleLine.product_id.in_(ranked))
        sold = {row.product_id: int(row.times) for row in db.execute(counted)}
    for members in groups.values():
        members.sort(key=lambda pid: (-sold.get(pid, 0), names.get(pid, "")))

    result: dict[uuid.UUID, list[uuid.UUID]] = {}
    for pid in wanted:
        bought_with = [with_id for _, with_id in sorted(together.get(pid, []), key=lambda p: -p[0])]
        category_id = active.get(pid)
        result[pid] = _first(
            limit,
            showable - {pid},
            picks.get(pid, []),
            bought_with,
            groups.get(category_id, []) if category_id is not None else [],
        )
    return result


def _first(limit: int, showable: set[uuid.UUID], *sources: Iterable[uuid.UUID]) -> list[uuid.UUID]:
    """Up to [limit] showable ids from [sources], in turn, none twice."""
    chosen: list[uuid.UUID] = []
    for source in sources:
        for candidate in source:
            if len(chosen) >= limit:
                return chosen
            if candidate in showable and candidate not in chosen:
                chosen.append(candidate)
    return chosen


def related_ids(
    db: Session,
    tenant_id: uuid.UUID,
    product_id: uuid.UUID,
    *,
    limit: int = LIMIT,
    allowed: set[uuid.UUID] | None = None,
) -> list[uuid.UUID]:
    return related_map(db, tenant_id, [product_id], limit=limit, allowed=allowed)[product_id]


def picks_for(db: Session, ctx: AuthContext, product_id: uuid.UUID) -> list[Product]:
    """The products the owner chose to show with this one, in their order.

    Not one taken off sale since: it is never shown, and offering it back to
    be saved would have the save refused.
    """
    ctx.require(Permission.PRODUCT_VIEW)
    get_tenant_object(db, Product, product_id, ctx.tenant_id, label="Product")
    rows = db.execute(
        select(Product)
        .join(ProductRelation, ProductRelation.related_product_id == Product.id)
        .where(
            ProductRelation.tenant_id == ctx.tenant_id,
            ProductRelation.product_id == product_id,
            Product.is_active.is_(True),
        )
        .order_by(ProductRelation.sort_order, ProductRelation.id)
    ).scalars()
    return list(rows)


def set_picks(
    db: Session, ctx: AuthContext, product_id: uuid.UUID, picked: list[uuid.UUID]
) -> list[Product]:
    """Make the owner's picks for a product exactly [picked], in that order."""
    ctx.require(Permission.PRODUCT_MANAGE)
    product = get_tenant_object(db, Product, product_id, ctx.tenant_id, label="Product")
    picked = list(dict.fromkeys(picked))
    if product.id in picked:
        raise ValidationError("A product cannot be shown with itself.")
    if len(picked) > MAX_PICKS:
        raise ValidationError(f"Choose at most {MAX_PICKS} products to show with it.")
    if picked:
        found = set(
            db.execute(
                select(Product.id).where(
                    Product.tenant_id == ctx.tenant_id,
                    Product.id.in_(picked),
                    Product.is_active.is_(True),
                )
            ).scalars()
        )
        if found != set(picked):
            raise ValidationError("One of those products is not in this shop's catalogue.")

    before = list(
        db.execute(
            select(ProductRelation.related_product_id)
            .where(
                ProductRelation.tenant_id == ctx.tenant_id,
                ProductRelation.product_id == product.id,
            )
            .order_by(ProductRelation.sort_order, ProductRelation.id)
        ).scalars()
    )
    if before != picked:
        for relation in db.execute(
            select(ProductRelation).where(
                ProductRelation.tenant_id == ctx.tenant_id,
                ProductRelation.product_id == product.id,
            )
        ).scalars():
            db.delete(relation)
        db.flush()
        for order, related_id in enumerate(picked):
            db.add(
                ProductRelation(
                    tenant_id=ctx.tenant_id,
                    product_id=product.id,
                    related_product_id=related_id,
                    sort_order=order,
                )
            )
        db.flush()
        record_audit(
            db,
            action=AuditAction.RELATED_PRODUCTS_CHANGED,
            tenant_id=ctx.tenant_id,
            actor_user_id=ctx.user_id,
            entity_type="product",
            entity_id=product.id,
            summary=f"Shown with {product.name}: {len(picked)} chosen",
            payload={"product_ids": [str(pid) for pid in picked]},
        )
    return picks_for(db, ctx, product.id)
