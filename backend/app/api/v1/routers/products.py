"""Products, categories and pricing rules (PRD 8)."""

from __future__ import annotations

import uuid
from decimal import Decimal

from fastapi import APIRouter, File, Query, UploadFile, status
from sqlalchemy import func, select

from app.api.v1.serializers import product_out, stock_totals, variant_out
from app.core.audit import AuditAction, record_audit
from app.core.deps import Ctx, DbSession, WritableCtx
from app.core.errors import ConflictError, NotFoundError, ValidationError
from app.core.permissions import Permission
from app.core.tenancy import get_tenant_object, tenant_query
from app.models.catalogue import Category, PricingRule, Product, ProductVariant
from app.schemas.catalogue import (
    CategoryIn,
    CategoryOut,
    CategoryUpdate,
    PackIn,
    PriceSuggestion,
    PricingRuleIn,
    PricingRuleOut,
    ProductIn,
    ProductOut,
    ProductUpdate,
    RelatedPicksIn,
    VariantIn,
    VariantOut,
    VariantUpdate,
)
from app.schemas.common import Page
from app.services.catalogue import (
    PackInput,
    ProductInput,
    VariantInput,
    create_product,
    find_by_barcode,
    remove_product_image,
    search_products,
    set_on_marketplace,
    set_product_image,
    set_published,
    stock_by_branch,
    update_product,
    update_variant,
)
from app.services.catalogue import (
    add_variant as add_variant_to_product,
)
from app.services.pricing import resolve_pricing_rule, suggested_price
from app.services.related import picks_for, related_ids, related_map, set_picks
from app.services.storage import read_upload

router = APIRouter(tags=["catalogue"])


@router.get("/products", response_model=Page[ProductOut])
def list_products(
    ctx: Ctx,
    db: DbSession,
    q: str | None = None,
    category_id: uuid.UUID | None = None,
    published: bool | None = Query(
        None, description="True for the ones on the online shop, False for the ones not."
    ),
    include_inactive: bool = False,
    sort: str = Query("name", pattern="^(name|price|stock|category)$"),
    direction: str | None = Query(
        None,
        pattern="^(asc|desc)$",
        description="Defaults to whichever way round the column is usually read.",
    ),
    limit: int = Query(50, ge=1, le=200),
    offset: int = Query(0, ge=0),
    branch_id: uuid.UUID | None = Query(
        None,
        description="Count the stock on this branch's shelf only, as a till selling from it does.",
    ),
    related: bool = Query(
        False, description="Add each product's related products' ids, as a till shows them."
    ),
) -> Page[ProductOut]:
    """The catalogue, narrowed and ordered as the reader asked (PRD 8).

    The order is the grouping: ask for it by category and a category's
    products arrive together, so a heading can be drawn as the list is read.
    """
    if branch_id is not None:
        ctx.require_branch(branch_id)
    products, total = search_products(
        db,
        ctx,
        query=q,
        category_id=category_id,
        published=published,
        include_inactive=include_inactive,
        sort=sort,
        direction=direction,
        limit=limit,
        offset=offset,
    )
    stock = (
        stock_totals(db, ctx, [p.id for p in products], branch_id)
        if ctx.has(Permission.STOCK_VIEW)
        else {}
    )
    items = [product_out(ctx, p, stock) for p in products]
    if related:
        found = related_map(db, ctx.tenant_id, [p.id for p in products])
        for item in items:
            item.related_ids = found.get(item.id, [])
    return Page(items=items, total=total, limit=limit, offset=offset)


def _packs(packs: list[PackIn]) -> list[PackInput]:
    return [
        PackInput(
            id=pack.id,
            name=pack.name,
            units=pack.units,
            barcode=pack.barcode,
            selling_price=pack.selling_price,
        )
        for pack in packs
    ]


@router.post("/products", response_model=ProductOut, status_code=status.HTTP_201_CREATED)
def add_product(payload: ProductIn, ctx: Ctx, db: DbSession) -> ProductOut:
    """Add a product.  Name is the only required field (PRD A1)."""
    data = ProductInput(
        name=payload.name,
        local_name=payload.local_name,
        sku=payload.sku,
        barcode=payload.barcode,
        description=payload.description,
        brand=payload.brand,
        unit_of_measure=payload.unit_of_measure,
        category_id=payload.category_id,
        category_name=payload.category_name,
        preferred_supplier_id=payload.preferred_supplier_id,
        track_stock=payload.track_stock,
        is_published=payload.is_published,
        online_description=payload.online_description,
        purchase_price=payload.purchase_price,
        transport_cost=payload.transport_cost,
        other_costs=payload.other_costs,
        selling_price=payload.selling_price,
        opening_stock=payload.opening_stock,
        min_stock=payload.min_stock,
        reorder_level=payload.reorder_level,
        branch_id=payload.branch_id,
        location_id=payload.location_id,
        packs=_packs(payload.packs),
        variants=[
            VariantInput(
                name=v.name,
                attributes=v.attributes,
                sku=v.sku,
                barcode=v.barcode,
                purchase_price=v.purchase_price,
                transport_cost=v.transport_cost,
                other_costs=v.other_costs,
                selling_price=v.selling_price,
                tax_rate=v.tax_rate,
                max_discount_percent=v.max_discount_percent,
                min_stock=v.min_stock,
                reorder_level=v.reorder_level,
                opening_stock=v.opening_stock,
                packs=_packs(v.packs),
            )
            for v in payload.variants
        ],
    )
    product = create_product(db, ctx, data)
    return product_out(ctx, product, stock_totals(db, ctx, [product.id]))


@router.get("/products/{product_id}", response_model=ProductOut)
def get_product(product_id: uuid.UUID, ctx: Ctx, db: DbSession) -> ProductOut:
    ctx.require(Permission.PRODUCT_VIEW)
    product = get_tenant_object(db, Product, product_id, ctx.tenant_id, label="Product")
    return product_out(ctx, product, stock_totals(db, ctx, [product.id]))


@router.get("/products/{product_id}/related")
def related_products(
    product_id: uuid.UUID,
    ctx: Ctx,
    db: DbSession,
    branch_id: uuid.UUID | None = Query(
        None, description="Count the stock on this branch's shelf only, as a till does."
    ),
) -> dict:
    """What goes with this product, best first: the owner's picks, what the
    shop's customers buy with it, then the rest of its group."""
    ctx.require(Permission.PRODUCT_VIEW)
    get_tenant_object(db, Product, product_id, ctx.tenant_id, label="Product")
    if branch_id is not None:
        ctx.require_branch(branch_id)
    ids = related_ids(db, ctx.tenant_id, product_id)
    by_id = {
        product.id: product
        for product in db.execute(
            tenant_query(Product, ctx.tenant_id).where(Product.id.in_(ids))
        ).scalars()
    }
    stock = (
        stock_totals(db, ctx, ids, branch_id) if ctx.has(Permission.STOCK_VIEW) and ids else {}
    )
    return {"items": [product_out(ctx, by_id[pid], stock) for pid in ids if pid in by_id]}


def _picks(products: list[Product]) -> dict:
    return {"items": [{"id": str(product.id), "name": product.name} for product in products]}


@router.get("/products/{product_id}/related-picks")
def related_picks(product_id: uuid.UUID, ctx: Ctx, db: DbSession) -> dict:
    """The products the owner chose to show with this one, in their order."""
    return _picks(picks_for(db, ctx, product_id))


@router.put("/products/{product_id}/related-picks")
def change_related_picks(
    product_id: uuid.UUID, payload: RelatedPicksIn, ctx: WritableCtx, db: DbSession
) -> dict:
    """Choose what to show with this product, first among its related products."""
    return _picks(set_picks(db, ctx, product_id, payload.product_ids))


@router.patch("/products/{product_id}", response_model=ProductOut)
def edit_product(
    product_id: uuid.UUID, payload: ProductUpdate, ctx: Ctx, db: DbSession
) -> ProductOut:
    product = update_product(
        db, ctx, product_id, payload.model_dump(exclude_unset=True)
    )
    return product_out(ctx, product, stock_totals(db, ctx, [product.id]))


@router.post("/products/{product_id}/variants", response_model=VariantOut, status_code=201)
def add_variant(
    product_id: uuid.UUID, payload: VariantIn, ctx: Ctx, db: DbSession
) -> VariantOut:
    variant = add_variant_to_product(
        db,
        ctx,
        product_id,
        VariantInput(
            name=payload.name,
            attributes=payload.attributes,
            sku=payload.sku,
            barcode=payload.barcode,
            purchase_price=payload.purchase_price,
            transport_cost=payload.transport_cost,
            other_costs=payload.other_costs,
            selling_price=payload.selling_price,
            tax_rate=payload.tax_rate,
            max_discount_percent=payload.max_discount_percent,
            min_stock=payload.min_stock,
            reorder_level=payload.reorder_level,
            opening_stock=payload.opening_stock,
            packs=_packs(payload.packs),
        ),
    )
    stock = stock_totals(db, ctx, [variant.product_id])
    return variant_out(ctx, variant, stock.get(variant.id))


@router.patch("/variants/{variant_id}", response_model=VariantOut)
def edit_variant(
    variant_id: uuid.UUID, payload: VariantUpdate, ctx: Ctx, db: DbSession
) -> VariantOut:
    variant = update_variant(
        db, ctx, variant_id, payload.model_dump(exclude_unset=True)
    )
    return variant_out(ctx, variant)


@router.get("/products/{product_id}/stock")
def product_stock(product_id: uuid.UUID, ctx: Ctx, db: DbSession) -> list[dict]:
    get_tenant_object(db, Product, product_id, ctx.tenant_id, label="Product")
    return [
        {
            "branch_id": str(row["branch_id"]),
            "variant_id": str(row["variant_id"]),
            "quantity": str(row["quantity"]),
        }
        for row in stock_by_branch(db, ctx, product_id)
    ]


@router.post("/products/{product_id}/publish", response_model=ProductOut)
def publish_product(
    product_id: uuid.UUID, ctx: Ctx, db: DbSession, published: bool = True
) -> ProductOut:
    """Show this product on the shop's own storefront (PRD 13)."""
    product = set_published(db, ctx, product_id, published)
    return product_out(ctx, product, stock_totals(db, ctx, [product.id]))


@router.post("/products/{product_id}/marketplace", response_model=ProductOut)
def list_on_marketplace(
    product_id: uuid.UUID, ctx: Ctx, db: DbSession, listed: bool = True
) -> ProductOut:
    """Show this product on the central marketplace, alongside other shops'.

    A separate decision from the storefront toggle above.
    """
    product = set_on_marketplace(db, ctx, product_id, listed)
    return product_out(ctx, product, stock_totals(db, ctx, [product.id]))


@router.post("/products/{product_id}/image", response_model=ProductOut)
async def upload_product_image(
    product_id: uuid.UUID,
    ctx: WritableCtx,
    db: DbSession,
    file: UploadFile = File(...),
) -> ProductOut:
    """Attach a photo for the storefront: JPEG, PNG or WebP (PRD 13)."""
    content = await read_upload(file)
    product = set_product_image(
        db,
        ctx,
        product_id,
        filename=file.filename or "image",
        content_type=file.content_type or "application/octet-stream",
        content=content,
    )
    return product_out(ctx, product, stock_totals(db, ctx, [product.id]))


@router.delete("/products/{product_id}/image", response_model=ProductOut)
def delete_product_image(product_id: uuid.UUID, ctx: WritableCtx, db: DbSession) -> ProductOut:
    product = remove_product_image(db, ctx, product_id)
    return product_out(ctx, product, stock_totals(db, ctx, [product.id]))


@router.get("/products/lookup/barcode/{barcode}", response_model=VariantOut)
def lookup_barcode(
    barcode: str,
    ctx: Ctx,
    db: DbSession,
    branch_id: uuid.UUID | None = Query(
        None, description="Count the stock on this branch's shelf only."
    ),
) -> VariantOut:
    """Barcode scan on the sales screen (PRD 10).

    A pack's own barcode — the carton's — finds the product with ``pack`` set,
    so the till adds a carton rather than a single bar.
    """
    if branch_id is not None:
        ctx.require_branch(branch_id)
    variant, pack = find_by_barcode(db, ctx, barcode)
    stock = stock_totals(db, ctx, [variant.product_id], branch_id)
    return variant_out(ctx, variant, stock.get(variant.id), pack)


# --------------------------------------------------------------------------- #
# Categories
# --------------------------------------------------------------------------- #


def _product_counts(db, tenant_id: uuid.UUID) -> dict[uuid.UUID, int]:
    rows = db.execute(
        select(Product.category_id, func.count())
        .where(
            Product.tenant_id == tenant_id,
            Product.category_id.is_not(None),
            Product.is_active.is_(True),
        )
        .group_by(Product.category_id)
    ).all()
    return dict(rows)


def _category_out(category: Category, counts: dict[uuid.UUID, int]) -> CategoryOut:
    out = CategoryOut.model_validate(category)
    out.product_count = counts.get(category.id, 0)
    return out


@router.get("/categories", response_model=list[CategoryOut])
def list_categories(ctx: Ctx, db: DbSession) -> list[CategoryOut]:
    ctx.require(Permission.PRODUCT_VIEW)
    rows = db.execute(
        tenant_query(Category, ctx.tenant_id).order_by(Category.name)
    ).scalars()
    counts = _product_counts(db, ctx.tenant_id)
    return [_category_out(c, counts) for c in rows]


@router.post("/categories", response_model=CategoryOut, status_code=status.HTTP_201_CREATED)
def add_category(payload: CategoryIn, ctx: WritableCtx, db: DbSession) -> CategoryOut:
    ctx.require(Permission.PRODUCT_MANAGE)
    from app.services.catalogue import get_or_create_category

    category = get_or_create_category(db, ctx, payload.name)
    if payload.parent_id is not None:
        get_tenant_object(db, Category, payload.parent_id, ctx.tenant_id, label="Category")
        category.parent_id = payload.parent_id
    if payload.description:
        category.description = payload.description
    db.flush()
    return _category_out(category, _product_counts(db, ctx.tenant_id))


@router.patch("/categories/{category_id}", response_model=CategoryOut)
def edit_category(
    category_id: uuid.UUID, payload: CategoryUpdate, ctx: WritableCtx, db: DbSession
) -> CategoryOut:
    """Rename a product group — one a new shop started with, or its own."""
    ctx.require(Permission.PRODUCT_MANAGE)
    category = get_tenant_object(db, Category, category_id, ctx.tenant_id, label="Category")
    changes = payload.model_dump(exclude_unset=True)
    if "name" in changes:
        name = (changes["name"] or "").strip()
        if not name:
            raise ValidationError("A product group needs a name")
        clash = db.execute(
            tenant_query(Category, ctx.tenant_id).where(
                func.lower(Category.name) == name.lower(), Category.id != category.id
            )
        ).scalars().first()
        if clash is not None:
            raise ConflictError("There is already a product group with that name")
        category.name = name
    if "description" in changes:
        category.description = (changes["description"] or "").strip() or None
    db.flush()
    return _category_out(category, _product_counts(db, ctx.tenant_id))


@router.delete("/categories/{category_id}")
def remove_category(category_id: uuid.UUID, ctx: WritableCtx, db: DbSession) -> dict:
    """Remove a product group.  Its products stay, in no group, and the
    answer says how many that was.

    Not while the group has a price rule of its own: removing the group
    would quietly change what its products cost.
    """
    ctx.require(Permission.PRODUCT_MANAGE)
    category = get_tenant_object(db, Category, category_id, ctx.tenant_id, label="Category")
    has_rule = db.execute(
        tenant_query(PricingRule, ctx.tenant_id).where(PricingRule.category_id == category.id)
    ).scalars().first()
    if has_rule is not None:
        raise ConflictError(
            "This product group has its own price rule. Remove the rule first."
        )
    # Said here, not left to the database: SQLite does not always act on
    # "ON DELETE SET NULL".
    ungrouped = 0
    for product in db.execute(
        tenant_query(Product, ctx.tenant_id).where(Product.category_id == category.id)
    ).scalars():
        product.category_id = None
        ungrouped += 1
    for child in db.execute(
        tenant_query(Category, ctx.tenant_id).where(Category.parent_id == category.id)
    ).scalars():
        child.parent_id = None
    db.flush()
    db.delete(category)
    db.flush()
    return {"removed": True, "products_ungrouped": ungrouped}


# --------------------------------------------------------------------------- #
# Pricing
# --------------------------------------------------------------------------- #


@router.get("/pricing-rules", response_model=list[PricingRuleOut])
def list_pricing_rules(ctx: Ctx, db: DbSession) -> list[PricingRuleOut]:
    ctx.require(Permission.PRICING_MANAGE)
    rows = db.execute(tenant_query(PricingRule, ctx.tenant_id)).scalars()
    return [PricingRuleOut.model_validate(rule) for rule in rows]


@router.put("/pricing-rules", response_model=PricingRuleOut)
def upsert_pricing_rule(payload: PricingRuleIn, ctx: Ctx, db: DbSession) -> PricingRuleOut:
    """Set the rule for a scope.  One rule per business/category/product (PRD 8.2)."""
    ctx.require(Permission.PRICING_MANAGE)
    if payload.category_id:
        get_tenant_object(db, Category, payload.category_id, ctx.tenant_id, label="Category")
    if payload.product_id:
        get_tenant_object(db, Product, payload.product_id, ctx.tenant_id, label="Product")

    rule = db.execute(
        tenant_query(PricingRule, ctx.tenant_id).where(
            PricingRule.scope == payload.scope,
            PricingRule.category_id == payload.category_id,
            PricingRule.product_id == payload.product_id,
        )
    ).scalar_one_or_none()

    if rule is None:
        rule = PricingRule(
            tenant_id=ctx.tenant_id,
            scope=payload.scope,
            category_id=payload.category_id,
            product_id=payload.product_id,
        )
        db.add(rule)
    rule.basis = payload.basis
    rule.rate = payload.rate
    rule.rounding_increment = payload.rounding_increment
    rule.is_active = True
    db.flush()

    record_audit(
        db,
        action=AuditAction.PRICING_RULE_CHANGED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="pricing_rule",
        entity_id=rule.id,
        summary=f"{payload.scope} rule: {payload.basis} {payload.rate}",
    )
    db.flush()
    return PricingRuleOut.model_validate(rule)


@router.get("/pricing/suggest", response_model=PriceSuggestion)
def suggest(
    ctx: Ctx,
    db: DbSession,
    cost: Decimal = Query(gt=0),
    variant_id: uuid.UUID | None = None,
    category_id: uuid.UUID | None = None,
) -> PriceSuggestion:
    """Show the suggested price and say which calculation produced it (PRD 8.2)."""
    ctx.require(Permission.PRODUCT_VIEW, Permission.COST_VIEW)
    product = None
    if variant_id is not None:
        variant = get_tenant_object(
            db, ProductVariant, variant_id, ctx.tenant_id, label="Product"
        )
        product = variant.product
    rule = resolve_pricing_rule(db, ctx.tenant_id, product=product, category_id=category_id)
    if rule is None:
        raise NotFoundError(
            "No pricing rule is set yet. Add a default rule in settings first."
        )
    price = suggested_price(cost, rule.basis, rule.rate, rule.rounding_increment)
    basis_text = (
        f"{rule.rate:.0%} markup on cost"
        if rule.basis == "markup"
        else f"{rule.rate:.0%} gross margin on the selling price"
    )
    return PriceSuggestion(
        cost=Decimal(cost),
        basis=rule.basis,
        rate=rule.rate,
        suggested_price=price,
        applied_scope=rule.scope,
        explanation=f"{basis_text}, from the {rule.scope} rule.",
    )
