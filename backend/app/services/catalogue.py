"""Product creation and maintenance (PRD 8).

Only a name is required.  A product always gets a default variant so stock,
sales and pricing have one shape to work with, and opening stock is posted as a
real movement rather than a silent balance (PRD 8.3, 9).
"""

from __future__ import annotations

import json
import uuid
from dataclasses import dataclass, field
from decimal import Decimal

from sqlalchemy import func, or_, select, update
from sqlalchemy.orm import Session

from app.core.audit import AuditAction, record_audit
from app.core.config import settings
from app.core.errors import ConflictError, NotFoundError, ValidationError
from app.core.permissions import Permission
from app.core.tenancy import (
    AuthContext,
    get_tenant_object,
    resolve_branch,
    resolve_location,
    tenant_query,
)
from app.models.catalogue import Category, Product, ProductVariant
from app.models.commerce import OnlineStore
from app.models.inventory import MovementReason, StockBalance
from app.services.inventory import StockPosting, post_movement
from app.services.pricing import quantize_money
from app.services.product_search import name_matches
from app.services.subscription import check_limit

ZERO = Decimal("0.00")

#: Money columns hold two decimals; round on input so the value held in memory
#: is the value that was stored.
MONEY_FIELDS = ("purchase_price", "transport_cost", "other_costs", "selling_price")


def _money(value: Decimal | None) -> Decimal | None:
    return None if value is None else quantize_money(Decimal(value))


@dataclass(slots=True)
class VariantInput:
    name: str | None = None
    attributes: dict[str, str] | None = None
    sku: str | None = None
    barcode: str | None = None
    purchase_price: Decimal | None = None
    transport_cost: Decimal | None = None
    other_costs: Decimal | None = None
    selling_price: Decimal | None = None
    tax_rate: Decimal | None = None
    max_discount_percent: Decimal | None = None
    min_stock: Decimal | None = None
    reorder_level: Decimal | None = None
    opening_stock: Decimal | None = None


@dataclass(slots=True)
class ProductInput:
    name: str
    local_name: str | None = None
    sku: str | None = None
    description: str | None = None
    brand: str | None = None
    unit_of_measure: str = "pcs"
    category_id: uuid.UUID | None = None
    category_name: str | None = None
    preferred_supplier_id: uuid.UUID | None = None
    track_stock: bool = True
    is_published: bool = False
    online_description: str | None = None
    variants: list[VariantInput] = field(default_factory=list)
    # Convenience fields for the "add a product quickly" flow (PRD A1).
    purchase_price: Decimal | None = None
    transport_cost: Decimal | None = None
    other_costs: Decimal | None = None
    selling_price: Decimal | None = None
    barcode: str | None = None
    opening_stock: Decimal | None = None
    min_stock: Decimal | None = None
    reorder_level: Decimal | None = None
    branch_id: uuid.UUID | None = None
    location_id: uuid.UUID | None = None


def get_or_create_category(
    db: Session, ctx: AuthContext, name: str | None
) -> Category | None:
    if not name or not name.strip():
        return None
    name = name.strip()
    category = db.execute(
        tenant_query(Category, ctx.tenant_id).where(func.lower(Category.name) == name.lower())
    ).scalar_one_or_none()
    if category is None:
        category = Category(tenant_id=ctx.tenant_id, name=name)
        db.add(category)
        db.flush()
    return category


def _assert_unique_code(
    db: Session, tenant_id: uuid.UUID, *, sku: str | None, barcode: str | None,
    exclude_variant_id: uuid.UUID | None = None,
) -> None:
    """Codes are unique inside a business; two businesses may reuse the same one."""
    if sku:
        clash = db.execute(
            tenant_query(ProductVariant, tenant_id).where(ProductVariant.sku == sku)
        ).scalars().first()
        if clash and clash.id != exclude_variant_id:
            raise ConflictError(f"SKU '{sku}' is already used by another product")
    if barcode:
        clash = db.execute(
            tenant_query(ProductVariant, tenant_id).where(ProductVariant.barcode == barcode)
        ).scalars().first()
        if clash and clash.id != exclude_variant_id:
            raise ConflictError(f"Barcode '{barcode}' is already used by another product")


def create_product(db: Session, ctx: AuthContext, data: ProductInput) -> Product:
    ctx.require(Permission.PRODUCT_MANAGE)
    check_limit(db, ctx.tenant_id, "products")
    if not data.name or not data.name.strip():
        raise ValidationError("Product name is required")

    category = None
    if data.category_id is not None:
        category = get_tenant_object(
            db, Category, data.category_id, ctx.tenant_id, label="Category"
        )
    elif data.category_name:
        category = get_or_create_category(db, ctx, data.category_name)

    if data.sku:
        existing = db.execute(
            tenant_query(Product, ctx.tenant_id).where(Product.sku == data.sku)
        ).scalars().first()
        if existing is not None:
            raise ConflictError(f"SKU '{data.sku}' is already used by another product")

    product = Product(
        tenant_id=ctx.tenant_id,
        name=data.name.strip(),
        local_name=(data.local_name or "").strip() or None,
        sku=data.sku,
        description=data.description,
        brand=data.brand,
        unit_of_measure=data.unit_of_measure or "pcs",
        category_id=category.id if category else None,
        preferred_supplier_id=data.preferred_supplier_id,
        track_stock=data.track_stock,
        is_published=data.is_published,
        online_description=data.online_description,
    )
    db.add(product)
    follow_publication(db, product)
    db.flush()

    variant_inputs = data.variants or [
        VariantInput(
            sku=data.sku,
            barcode=data.barcode,
            purchase_price=data.purchase_price,
            transport_cost=data.transport_cost,
            other_costs=data.other_costs,
            selling_price=data.selling_price,
            min_stock=data.min_stock,
            reorder_level=data.reorder_level,
            opening_stock=data.opening_stock,
        )
    ]

    for index, variant_input in enumerate(variant_inputs):
        _assert_unique_code(
            db, ctx.tenant_id, sku=variant_input.sku, barcode=variant_input.barcode
        )
        variant = ProductVariant(
            tenant_id=ctx.tenant_id,
            product_id=product.id,
            name=variant_input.name,
            attributes_json=(
                json.dumps(variant_input.attributes) if variant_input.attributes else None
            ),
            sku=variant_input.sku,
            barcode=variant_input.barcode,
            is_default=index == 0,
            purchase_price=_money(variant_input.purchase_price),
            transport_cost=_money(variant_input.transport_cost),
            other_costs=_money(variant_input.other_costs),
            selling_price=_money(variant_input.selling_price),
            tax_rate=variant_input.tax_rate,
            max_discount_percent=variant_input.max_discount_percent,
            min_stock=variant_input.min_stock,
            reorder_level=variant_input.reorder_level,
            sort_order=index,
        )
        landed = variant.landed_cost
        if landed is not None:
            variant.average_cost = landed
        db.add(variant)
        db.flush()

        opening = variant_input.opening_stock
        if opening is not None and Decimal(opening) != 0 and product.track_stock:
            post_opening_stock(
                db, ctx, variant, Decimal(opening), data.branch_id, data.location_id
            )

    db.flush()
    db.refresh(product)
    return product


def post_opening_stock(
    db: Session,
    ctx: AuthContext,
    variant: ProductVariant,
    quantity: Decimal,
    branch_id: uuid.UUID | None = None,
    location_id: uuid.UUID | None = None,
) -> None:
    """Opening stock is an auditable movement, never a silent balance (PRD 8.3)."""
    branch = resolve_branch(db, ctx, branch_id)
    location = resolve_location(db, ctx, branch, location_id)
    post_movement(
        db,
        ctx,
        StockPosting(
            variant_id=variant.id,
            location_id=location.id,
            quantity=Decimal(quantity),
            reason=MovementReason.OPENING,
            unit_cost=variant.cost_for_valuation,
            note="Opening stock",
            source_type="opening",
            source_id=variant.id,
            idempotency_key=f"opening:{variant.id}:{location.id}",
        ),
    )


def add_variant(
    db: Session, ctx: AuthContext, product_id: uuid.UUID, data: VariantInput
) -> ProductVariant:
    """Add a variant to an existing product, with its own codes, prices and stock."""
    ctx.require(Permission.PRODUCT_MANAGE)
    product = get_tenant_object(db, Product, product_id, ctx.tenant_id, label="Product")
    _assert_unique_code(db, ctx.tenant_id, sku=data.sku, barcode=data.barcode)
    variant = ProductVariant(
        tenant_id=ctx.tenant_id,
        product_id=product.id,
        name=data.name,
        attributes_json=json.dumps(data.attributes) if data.attributes else None,
        sku=data.sku,
        barcode=data.barcode,
        is_default=False,
        purchase_price=_money(data.purchase_price),
        transport_cost=_money(data.transport_cost),
        other_costs=_money(data.other_costs),
        selling_price=_money(data.selling_price),
        tax_rate=data.tax_rate,
        max_discount_percent=data.max_discount_percent,
        min_stock=data.min_stock,
        reorder_level=data.reorder_level,
        sort_order=len(product.variants),
    )
    landed = variant.landed_cost
    if landed is not None:
        variant.average_cost = landed
    db.add(variant)
    db.flush()
    if data.opening_stock is not None and Decimal(data.opening_stock) != 0 and product.track_stock:
        post_opening_stock(db, ctx, variant, Decimal(data.opening_stock))
    db.refresh(product)
    return variant


#: Where a product is shown to the public.  Both have a dedicated endpoint
#: that asks for ``shop:manage``, so editing them through the generic update
#: has to ask for the same thing — otherwise the gate is decoration.
_PUBLICATION_FIELDS = {"is_published", "on_marketplace"}


def update_product(
    db: Session, ctx: AuthContext, product_id: uuid.UUID, changes: dict
) -> Product:
    ctx.require(Permission.PRODUCT_MANAGE)
    if _PUBLICATION_FIELDS & set(changes):
        ctx.require(Permission.SHOP_MANAGE)
    product = get_tenant_object(db, Product, product_id, ctx.tenant_id, label="Product")
    changes = dict(changes)

    if "local_name" in changes:
        changes["local_name"] = (changes["local_name"] or "").strip() or None
    if "category_name" in changes:
        category = get_or_create_category(db, ctx, changes.pop("category_name"))
        product.category_id = category.id if category else None

    # A simple product's code and barcode live on its one variant as well, so
    # the sales screen and the product list keep agreeing with each other.
    default = product.default_variant if not product.has_real_variants else None
    sku = changes.get("sku", product.sku) or None
    barcode = changes.pop("barcode", None)
    if "sku" in changes and sku:
        clash = db.execute(
            tenant_query(Product, ctx.tenant_id).where(
                Product.sku == sku, Product.id != product.id
            )
        ).scalars().first()
        if clash is not None:
            raise ConflictError(f"SKU '{sku}' is already used by another product")
    if default is not None and ("sku" in changes or barcode is not None):
        _assert_unique_code(
            db,
            ctx.tenant_id,
            sku=sku if "sku" in changes else None,
            barcode=barcode or None,
            exclude_variant_id=default.id,
        )
        if "sku" in changes:
            default.sku = sku
        if barcode is not None:
            default.barcode = barcode or None

    for field_name, value in changes.items():
        if field_name in {"id", "tenant_id", "created_at"}:
            continue
        if field_name == "sku":
            value = sku
        if hasattr(product, field_name):
            setattr(product, field_name, value)
    follow_publication(db, product)
    db.flush()
    return product


def update_variant(
    db: Session, ctx: AuthContext, variant_id: uuid.UUID, changes: dict
) -> ProductVariant:
    ctx.require(Permission.PRODUCT_MANAGE)
    variant = get_tenant_object(
        db, ProductVariant, variant_id, ctx.tenant_id, label="Product variant"
    )
    cost_fields = {"purchase_price", "transport_cost", "other_costs", "average_cost"}
    if cost_fields & set(changes):
        ctx.require(Permission.COST_VIEW)

    _assert_unique_code(
        db,
        ctx.tenant_id,
        sku=changes.get("sku"),
        barcode=changes.get("barcode"),
        exclude_variant_id=variant.id,
    )
    price_before = variant.selling_price
    for field_name, value in changes.items():
        if field_name in {"id", "tenant_id", "product_id", "created_at"}:
            continue
        if field_name in MONEY_FIELDS:
            value = _money(value)
        if hasattr(variant, field_name):
            setattr(variant, field_name, value)

    if "selling_price" in changes and variant.selling_price != price_before:
        currency = ctx.tenant.currency if ctx.tenant else ""

        def said(value) -> str:
            return f"{value} {currency}".strip() if value is not None else "no price"

        record_audit(
            db,
            action=AuditAction.PRICE_CHANGED,
            tenant_id=ctx.tenant_id,
            actor_user_id=ctx.user_id,
            entity_type="product_variant",
            entity_id=variant.id,
            summary=(
                f"Price of {variant.display_name} changed from {said(price_before)} "
                f"to {said(variant.selling_price)}"
            ),
            payload={
                "from": str(price_before) if price_before is not None else None,
                "to": (
                    str(variant.selling_price)
                    if variant.selling_price is not None
                    else None
                ),
            },
        )

    if cost_fields & set(changes):
        landed = variant.landed_cost
        if landed is not None:
            variant.average_cost = landed
    db.flush()
    return variant


#: What a catalogue can be ordered by — and so, grouped by.
PRODUCT_SORTS = ("name", "price", "stock", "category")

#: The way round each column is usually read, when nobody says.
_PRODUCT_FACING = {"name": "asc", "price": "desc", "stock": "desc", "category": "asc"}


def search_products(
    db: Session,
    ctx: AuthContext,
    *,
    query: str | None = None,
    category_id: uuid.UUID | None = None,
    published: bool | None = None,
    include_inactive: bool = False,
    sort: str = "name",
    direction: str | None = None,
    limit: int = 50,
    offset: int = 0,
) -> tuple[list[Product], int]:
    """A page of the catalogue, narrowed and ordered as the reader asked.

    Price and quantity come from a product's variants, so they are read
    through correlated subqueries rather than a join: a join would multiply
    the rows and make the count wrong, and the point of the count is that a
    pager can be honest about what is left.
    """
    ctx.require(Permission.PRODUCT_VIEW)
    stmt = tenant_query(Product, ctx.tenant_id)
    if not include_inactive:
        stmt = stmt.where(Product.is_active.is_(True))
    if published is not None:
        stmt = stmt.where(Product.is_published.is_(published))
    if category_id is not None:
        stmt = stmt.where(Product.category_id == category_id)
    if query:
        pattern = f"%{query.strip().lower()}%"
        variant_match = select(ProductVariant.product_id).where(
            ProductVariant.tenant_id == ctx.tenant_id,
            or_(
                func.lower(ProductVariant.sku).like(pattern),
                func.lower(ProductVariant.barcode).like(pattern),
            ),
        )
        stmt = stmt.where(
            or_(
                name_matches(pattern),
                func.lower(Product.sku).like(pattern),
                func.lower(Product.brand).like(pattern),
                Product.id.in_(variant_match),
            )
        )

    total = db.execute(
        select(func.count()).select_from(stmt.subquery())
    ).scalar_one()

    cheapest = (
        select(func.min(ProductVariant.selling_price))
        .where(
            ProductVariant.product_id == Product.id,
            ProductVariant.tenant_id == ctx.tenant_id,
        )
        .correlate(Product)
        .scalar_subquery()
    )
    held = (
        select(func.coalesce(func.sum(StockBalance.quantity), 0))
        .where(
            StockBalance.product_id == Product.id,
            StockBalance.tenant_id == ctx.tenant_id,
            StockBalance.branch_id.in_(ctx.visible_branch_ids(db)),
        )
        .correlate(Product)
        .scalar_subquery()
    )
    # Outside the subquery, not inside it: a product with no category
    # matches no row, so the subquery is null and a coalesce written within
    # it never fires.  Which also settles where null sorts — SQLite puts it
    # first and PostgreSQL last, and "uncategorised" is not a heading
    # anybody wants at the top.
    category_name = func.coalesce(
        select(Category.name)
        .where(Category.id == Product.category_id)
        .correlate(Product)
        .scalar_subquery(),
        "\uffff",
    )
    leading = {
        "name": Product.name,
        "price": cheapest,
        "stock": held,
        "category": category_name,
    }.get(sort, Product.name)
    facing = direction or _PRODUCT_FACING.get(sort, "asc")
    order = leading.desc() if facing == "desc" else leading.asc()

    rows = (
        db.execute(
            # Alphabetical under whatever the heading is, and a stable
            # tie-break so a product never appears on two pages.
            stmt.order_by(order, Product.name, Product.id).limit(limit).offset(offset)
        )
        .scalars()
        .all()
    )
    return list(rows), total


def find_by_barcode(db: Session, ctx: AuthContext, barcode: str) -> ProductVariant:
    """Barcode lookup for the sales screen (PRD 10)."""
    ctx.require(Permission.PRODUCT_VIEW)
    variant = db.execute(
        tenant_query(ProductVariant, ctx.tenant_id).where(
            ProductVariant.barcode == barcode.strip(), ProductVariant.is_active.is_(True)
        )
    ).scalar_one_or_none()
    if variant is None:
        raise NotFoundError(f"No product found for barcode {barcode}")
    return variant


def _shop_is_on_marketplace(db: Session, tenant_id: uuid.UUID) -> bool:
    """Whether this shop has joined the marketplace.

    Not ``store_for_tenant``: that one finds only a *published* storefront,
    and a shop may be on the marketplace without running a page of its own.
    """
    return bool(
        db.execute(
            select(OnlineStore.list_on_marketplace).where(
                OnlineStore.tenant_id == tenant_id
            )
        ).scalar()
    )


def follow_publication(db: Session, product: Product) -> None:
    """A published product is listed where its shop has joined the marketplace.

    "Put this up for sale online" is the one decision a seller thinks they are
    making.  Keeping the two flags wholly apart is what left shops in the
    marketplace with nothing of theirs in it, so publishing carries the
    listing with it.

    It never *unlists*.  Taking a product off your own page is not a decision
    to leave the marketplace — a shop that sells only through the marketplace
    publishes no page at all — so coming off is its own deliberate act.

    Called from every path that can publish: creating a product, editing one,
    and the availability toggle.  One rule in one place; three copies of it
    would be three chances to disagree.
    """
    if (
        product.is_published
        and not product.on_marketplace
        and _shop_is_on_marketplace(db, product.tenant_id)
    ):
        product.on_marketplace = True


def set_published(
    db: Session, ctx: AuthContext, product_id: uuid.UUID, published: bool
) -> Product:
    """The online availability toggle (PRD 13)."""
    ctx.require(Permission.SHOP_MANAGE)
    product = get_tenant_object(db, Product, product_id, ctx.tenant_id, label="Product")
    product.is_published = published
    follow_publication(db, product)
    db.flush()
    return product


def list_published_on_marketplace(db: Session, ctx: AuthContext) -> int:
    """Put everything this shop already publishes onto the marketplace.

    For the shop that joins after it has a catalogue: without this, ticking
    the shop's own switch lists the shop and none of its products, which is
    the trap two separate flags set.  Returns how many it moved.

    What the shop has *not* published stays off.  Joining a marketplace is not
    a decision to publish what you were deliberately keeping back.
    """
    ctx.require(Permission.SHOP_MANAGE)
    result = db.execute(
        update(Product)
        .where(
            Product.tenant_id == ctx.tenant_id,
            Product.is_published.is_(True),
            Product.on_marketplace.is_(False),
        )
        .values(on_marketplace=True)
        # Products already loaded in this session are updated too; without it
        # a caller holding one reads a value the database no longer has.
        .execution_options(synchronize_session="fetch")
    )
    return result.rowcount or 0


def set_on_marketplace(
    db: Session, ctx: AuthContext, product_id: uuid.UUID, listed: bool
) -> Product:
    """List this product on the central marketplace, or take it off.

    Separate from :func:`set_published`, which controls the shop's own page.
    Appearing beside other shops is its own decision.
    """
    ctx.require(Permission.SHOP_MANAGE)
    product = get_tenant_object(db, Product, product_id, ctx.tenant_id, label="Product")
    product.on_marketplace = listed
    db.flush()
    return product


def stock_by_branch(
    db: Session, ctx: AuthContext, product_id: uuid.UUID
) -> list[dict]:
    """On-hand quantity for a product, per branch the user may see (PRD 9)."""
    ctx.require(Permission.STOCK_VIEW)
    visible = ctx.visible_branch_ids(db)
    rows = db.execute(
        select(
            StockBalance.branch_id,
            StockBalance.variant_id,
            func.sum(StockBalance.quantity).label("quantity"),
        )
        .where(
            StockBalance.tenant_id == ctx.tenant_id,
            StockBalance.product_id == product_id,
            StockBalance.branch_id.in_(visible),
        )
        .group_by(StockBalance.branch_id, StockBalance.variant_id)
    )
    return [
        {
            "branch_id": row.branch_id,
            "variant_id": row.variant_id,
            "quantity": Decimal(row.quantity or 0),
        }
        for row in rows
    ]


# --------------------------------------------------------------------------- #
# Product photos (PRD 13)
# --------------------------------------------------------------------------- #


def set_product_image(
    db: Session,
    ctx: AuthContext,
    product_id: uuid.UUID,
    *,
    filename: str,
    content_type: str,
    content: bytes,
) -> Product:
    """Attach a photo for the storefront.

    The bytes live behind the storage interface; the asset is public because
    the storefront serves it to visitors without a token.  The asset id is
    unguessable, and only assets flagged public are ever served that way.
    """
    from app.models.system import FileAsset
    from app.services.storage import (
        ALLOWED_IMAGE_TYPES,
        get_storage,
        safe_filename,
        validate_upload,
    )

    ctx.require(Permission.PRODUCT_MANAGE)
    product = get_tenant_object(db, Product, product_id, ctx.tenant_id, label="Product")
    checksum = validate_upload(
        filename=filename,
        content_type=content_type,
        content=content,
        allowed_types=ALLOWED_IMAGE_TYPES,
    )
    key = get_storage().save(ctx.tenant_id, filename, content)
    asset = FileAsset(
        tenant_id=ctx.tenant_id,
        filename=safe_filename(filename),
        content_type=content_type,
        size_bytes=len(content),
        storage_backend=settings.storage_backend,
        storage_key=key,
        checksum_sha256=checksum,
        uploaded_by_id=ctx.user_id,
        is_public=True,
    )
    db.add(asset)
    db.flush()

    previous = product.image_asset_id
    product.image_asset_id = asset.id
    db.flush()
    if previous is not None:
        _discard_asset(db, ctx.tenant_id, previous)
    return product


def remove_product_image(db: Session, ctx: AuthContext, product_id: uuid.UUID) -> Product:
    ctx.require(Permission.PRODUCT_MANAGE)
    product = get_tenant_object(db, Product, product_id, ctx.tenant_id, label="Product")
    previous = product.image_asset_id
    product.image_asset_id = None
    db.flush()
    if previous is not None:
        _discard_asset(db, ctx.tenant_id, previous)
    return product


def _discard_asset(db: Session, tenant_id: uuid.UUID, asset_id: uuid.UUID) -> None:
    from app.models.system import FileAsset
    from app.services.storage import get_storage

    asset = db.get(FileAsset, asset_id)
    if asset is None or asset.tenant_id != tenant_id:
        return
    get_storage().delete(asset.storage_key)
    db.delete(asset)
    db.flush()
