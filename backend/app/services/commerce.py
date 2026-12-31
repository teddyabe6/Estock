"""Storefront, enquiries and proformas (PRD 13, 14).

Publishing uses the same catalogue and stock as physical sales.  An enquiry or
a proforma never reserves or reduces stock; only an explicit conversion to a
sale does.

A visitor can fill a basket on the storefront and request a proforma from it.
That creates a numbered proforma in the ``requested`` state, priced from the
catalogue, which the seller reviews and sends.  Nothing about it touches stock
until the explicit conversion step.
"""

from __future__ import annotations

import json
import uuid
from dataclasses import dataclass, field
from datetime import date, datetime, timedelta
from decimal import Decimal

from sqlalchemy import and_, func, or_, select
from sqlalchemy.orm import Session, selectinload

from app.core.audit import AuditAction, record_audit
from app.core.clock import local_today
from app.core.config import settings
from app.core.db import utcnow
from app.core.errors import ConflictError, NotFoundError, ValidationError
from app.core.permissions import Permission
from app.core.phone import normalise_et_phone
from app.core.security import generate_public_reference, generate_share_token
from app.core.tenancy import AuthContext, get_tenant_object, tenant_query
from app.core.wording import count_of
from app.models.catalogue import Category, Product, ProductVariant
from app.models.commerce import (
    CustomerEnquiry,
    EnquiryStatus,
    MarketplaceRequest,
    MarketplaceRequestStatus,
    OnlineStore,
    PaymentSlip,
    PaymentSlipStatus,
    Quotation,
    QuotationLine,
    QuotationStatus,
)
from app.models.contacts import Customer
from app.models.inventory import StockBalance
from app.models.organisation import Branch
from app.models.platform import Tenant, TenantStatus
from app.models.system import FileAsset, NotificationKind
from app.services.marketplace import UNAVAILABLE_STATUSES, taking_part
from app.services.numbering import next_number
from app.services.pricing import (
    below_list,
    check_price_allowance,
    normal_tax_rate,
    quantize_money,
    quantize_quantity,
)
from app.services.product_search import name_matches
from app.services.storage import (
    get_storage,
    picture_or_pdf_type,
    public_file_url,
    safe_filename,
    validate_upload,
)

ZERO = Decimal("0.00")
DEFAULT_VALIDITY_DAYS = 14
#: One basket request cannot price a whole catalogue.
MAX_REQUEST_LINES = 50
#: Statuses in which the seller may still change lines, prices and terms.
EDITABLE_STATUSES = (QuotationStatus.REQUESTED, QuotationStatus.DRAFT, QuotationStatus.SENT)


# --------------------------------------------------------------------------- #
# Public storefront
# --------------------------------------------------------------------------- #


@dataclass(slots=True)
class PublicProduct:
    id: uuid.UUID
    name: str
    description: str | None
    brand: str | None
    category: str | None
    unit_of_measure: str
    price: Decimal | None
    in_stock: bool
    image_url: str | None = None
    variants: list[dict] = field(default_factory=list)

    def as_dict(self) -> dict:
        return {
            "id": str(self.id),
            "name": self.name,
            "description": self.description,
            "brand": self.brand,
            "category": self.category,
            "unit_of_measure": self.unit_of_measure,
            "price": str(self.price) if self.price is not None else None,
            "in_stock": self.in_stock,
            "image_url": self.image_url,
            "variants": self.variants,
        }


def get_public_store(db: Session, slug: str) -> tuple[OnlineStore, Tenant]:
    store = db.execute(
        select(OnlineStore).where(OnlineStore.slug == slug, OnlineStore.is_published.is_(True))
    ).scalar_one_or_none()
    if store is None:
        raise NotFoundError("Shop not found")
    tenant = db.get(Tenant, store.tenant_id)
    if tenant is None or tenant.status == TenantStatus.SUSPENDED:
        raise NotFoundError("Shop not found")
    return store, tenant


def store_for_tenant(db: Session, tenant_id: uuid.UUID) -> OnlineStore | None:
    """The tenant's storefront if it is published, for linking back to it."""
    return db.execute(
        select(OnlineStore).where(
            OnlineStore.tenant_id == tenant_id, OnlineStore.is_published.is_(True)
        )
    ).scalar_one_or_none()


def _published_products(tenant_id: uuid.UUID):
    return tenant_query(Product, tenant_id).where(
        Product.is_published.is_(True), Product.is_active.is_(True)
    )


def public_categories(db: Session, store: OnlineStore) -> list[str]:
    """Category names that have at least one published product, for filtering."""
    rows = db.execute(
        select(Category.name)
        .join(Product, Product.category_id == Category.id)
        .where(
            Product.tenant_id == store.tenant_id,
            Product.is_published.is_(True),
            Product.is_active.is_(True),
        )
        .distinct()
        .order_by(Category.name)
    )
    return [row[0] for row in rows]


#: How a shopper may order a shop's catalogue.
SORT_ORDERS = ("name", "price_low", "price_high")


def _sort_key(order: str):
    """The key a sort uses, and where priceless products end up.

    A product with no price shown — the shop hides prices, or this one is
    "ask us" — sorts last either way rather than being treated as free, which
    is what a plain ``None`` comparison would do.
    """
    if order == "price_low":
        return lambda item: (item.price is None, item.price or ZERO, item.name.lower())
    if order == "price_high":
        return lambda item: (item.price is None, -(item.price or ZERO), item.name.lower())
    return lambda item: item.name.lower()


def list_public_products(
    db: Session,
    store: OnlineStore,
    tenant: Tenant,
    *,
    query: str | None = None,
    category: str | None = None,
    min_price: Decimal | None = None,
    max_price: Decimal | None = None,
    sort: str | None = None,
    limit: int = 50,
    offset: int = 0,
) -> tuple[list[PublicProduct], int]:
    """Published products, with availability from the one shared stock source.

    Price filtering and sorting happen here in Python rather than in SQL,
    beside the stock rule that already works this way, so one place decides
    what a shopper can see.  A price is a product's *shown* price, so a shop
    that hides prices has nothing to filter on and the caller does not offer
    it.
    """
    stmt = _published_products(store.tenant_id)
    if query:
        pattern = f"%{query.strip().lower()}%"
        stmt = stmt.where(
            or_(name_matches(pattern), func.lower(Product.brand).like(pattern))
        )
    if category:
        stmt = stmt.join(Category, Product.category_id == Category.id).where(
            func.lower(Category.name) == category.strip().lower()
        )

    products = list(
        db.execute(
            # Every product shows its category's name: read them together,
            # not one by one as each product is written out.
            stmt.order_by(Product.name).options(selectinload(Product.category))
        ).scalars()
    )
    stock = _stock_by_variant(db, store.tenant_id, products)

    results: list[PublicProduct] = []
    for product in products:
        item = _public_product(product, store, stock)
        if tenant.hide_out_of_stock_online and not item.in_stock and product.track_stock:
            continue
        # A bound excludes anything with no price to compare: a product whose
        # price is "ask us" cannot be said to be under 500 birr.
        if min_price is not None and (item.price is None or item.price < min_price):
            continue
        if max_price is not None and (item.price is None or item.price > max_price):
            continue
        results.append(item)

    results.sort(key=_sort_key(sort or "name"))
    total = len(results)
    return results[offset : offset + limit], total


def public_price_range(
    db: Session, store: OnlineStore, tenant: Tenant
) -> tuple[Decimal | None, Decimal | None]:
    """The cheapest and dearest shown price, so a filter can offer real bounds.

    ``(None, None)`` when the shop hides prices or nothing carries one, which
    is the signal not to show a price filter at all rather than show an empty
    one.
    """
    if not store.show_prices:
        return None, None
    products, _ = list_public_products(db, store, tenant, limit=10_000)
    prices = [item.price for item in products if item.price is not None]
    if not prices:
        return None, None
    return min(prices), max(prices)


def get_public_product(
    db: Session, store: OnlineStore, tenant: Tenant, product_id: uuid.UUID
) -> PublicProduct:
    """One product for its own page and shareable link (PRD 13)."""
    product = db.execute(
        _published_products(store.tenant_id).where(Product.id == product_id)
    ).scalar_one_or_none()
    if product is None:
        raise NotFoundError("This product is not available")
    item = _public_product(product, store, _stock_by_variant(db, store.tenant_id, [product]))
    if tenant.hide_out_of_stock_online and not item.in_stock and product.track_stock:
        raise NotFoundError("This product is not available at the moment")
    return item


def public_related(
    db: Session, store: OnlineStore, tenant: Tenant, product_id: uuid.UUID
) -> list[PublicProduct]:
    """What else to look at beside one product: only what the shop shows online.

    The owner's picks, what customers buy with it, then its group
    (``services/related``).  Out-of-stock ones go where the shop hides them.
    """
    from app.services.related import LIMIT, related_ids

    shown = set(
        db.execute(_published_products(store.tenant_id).with_only_columns(Product.id)).scalars()
    )
    if product_id not in shown:
        return []
    ids = related_ids(db, store.tenant_id, product_id, limit=LIMIT * 3, allowed=shown)
    if not ids:
        return []
    products = {
        product.id: product
        for product in db.execute(
            _published_products(store.tenant_id)
            .where(Product.id.in_(ids))
            .options(selectinload(Product.category))
        ).scalars()
    }
    ordered = [products[pid] for pid in ids if pid in products]
    stock = _stock_by_variant(db, store.tenant_id, ordered)
    items: list[PublicProduct] = []
    for product in ordered:
        item = _public_product(product, store, stock)
        if tenant.hide_out_of_stock_online and not item.in_stock and product.track_stock:
            continue
        items.append(item)
        if len(items) >= LIMIT:
            break
    return items


def _public_product(
    product: Product, store: OnlineStore, stock: dict[uuid.UUID, Decimal]
) -> PublicProduct:
    variants = [variant for variant in product.variants if variant.is_active]
    on_hand = sum((stock.get(variant.id, ZERO) for variant in variants), ZERO)
    in_stock = on_hand > 0 or not product.track_stock
    default = product.default_variant

    def price_of(variant: ProductVariant) -> Decimal | None:
        if store.show_prices and variant.selling_price is not None:
            return Decimal(variant.selling_price)
        return None

    return PublicProduct(
        id=product.id,
        name=product.name,
        description=product.online_description or product.description,
        brand=product.brand,
        category=product.category.name if product.category else None,
        unit_of_measure=product.unit_of_measure,
        price=price_of(default),
        in_stock=in_stock,
        image_url=public_file_url(product.image_asset_id) if product.image_asset_id else None,
        variants=[
            {
                "id": str(variant.id),
                "name": variant.name,
                "is_default": variant.is_default,
                "price": (
                    str(price_of(variant)) if price_of(variant) is not None else None
                ),
                "in_stock": stock.get(variant.id, ZERO) > 0 or not product.track_stock,
            }
            for variant in variants
        ],
    )


def _stock_by_variant(
    db: Session, tenant_id: uuid.UUID, products: list[Product]
) -> dict[uuid.UUID, Decimal]:
    variant_ids = [variant.id for product in products for variant in product.variants]
    if not variant_ids:
        return {}
    rows = db.execute(
        select(StockBalance.variant_id, func.sum(StockBalance.quantity))
        .where(StockBalance.tenant_id == tenant_id, StockBalance.variant_id.in_(variant_ids))
        .group_by(StockBalance.variant_id)
    )
    return {row[0]: Decimal(row[1] or 0) for row in rows}


def submit_enquiry(
    db: Session,
    store: OnlineStore,
    *,
    contact_name: str,
    contact_phone: str,
    contact_email: str | None = None,
    company: str | None = None,
    delivery_location: str | None = None,
    message: str | None = None,
    items: list[dict] | None = None,
    wants_proforma: bool = False,
    source_ip: str | None = None,
) -> CustomerEnquiry:
    """Accept a storefront enquiry.  No stock is touched (PRD 13, A4)."""
    if not contact_name.strip():
        raise ValidationError("Please give your name")
    if not contact_phone.strip():
        raise ValidationError("Please give a phone number we can reach you on")

    enquiry = CustomerEnquiry(
        tenant_id=store.tenant_id,
        reference=next_number(
            db, CustomerEnquiry, store.tenant_id, "enquiry", column="reference"
        ),
        status=EnquiryStatus.NEW,
        contact_name=contact_name.strip(),
        contact_phone=contact_phone.strip(),
        contact_email=(contact_email or "").strip() or None,
        company=company,
        delivery_location=delivery_location,
        message=message,
        requested_items_json=json.dumps(items) if items else None,
        wants_proforma=wants_proforma,
        source_ip=source_ip,
    )
    db.add(enquiry)
    db.flush()
    _notify_staff(
        db,
        tenant_id=enquiry.tenant_id,
        permission=Permission.ENQUIRY_VIEW,
        kind=NotificationKind.NEW_ENQUIRY,
        title=f"New enquiry from {enquiry.contact_name}",
        body=enquiry.message,
        link=f"/shop?tab=enquiries&open={enquiry.id}",
        entity_type="customer_enquiry",
        entity_id=enquiry.id,
    )
    return enquiry


def _notify_staff(
    db: Session,
    *,
    tenant_id: uuid.UUID,
    permission: Permission,
    kind: NotificationKind,
    title: str,
    body: str | None,
    link: str,
    entity_type: str,
    entity_id: uuid.UUID,
) -> int:
    """One in-app notification per active member who may act on it."""
    from app.models.access import MembershipStatus, TenantMembership
    from app.models.system import Notification

    memberships = db.execute(
        select(TenantMembership).where(
            TenantMembership.tenant_id == tenant_id,
            TenantMembership.status == MembershipStatus.ACTIVE,
        )
    ).scalars()
    count = 0
    for membership in memberships:
        if permission not in membership.effective_permissions():
            continue
        db.add(
            Notification(
                tenant_id=tenant_id,
                user_id=membership.user_id,
                kind=kind,
                title=title,
                body=body,
                link=link,
                entity_type=entity_type,
                entity_id=entity_id,
            )
        )
        count += 1
    db.flush()
    return count


# --------------------------------------------------------------------------- #
# Quotations / proformas
# --------------------------------------------------------------------------- #


@dataclass(slots=True)
class QuotationLineInput:
    description: str | None = None
    variant_id: uuid.UUID | None = None
    quantity: Decimal = Decimal("1")
    unit_price: Decimal | None = None
    discount_amount: Decimal | None = None
    tax_rate: Decimal | None = None


@dataclass(slots=True)
class QuotationInput:
    customer_name: str
    lines: list[QuotationLineInput]
    customer_id: uuid.UUID | None = None
    customer_phone: str | None = None
    customer_email: str | None = None
    customer_company: str | None = None
    delivery_location: str | None = None
    delivery_charge: Decimal = ZERO
    branch_id: uuid.UUID | None = None
    enquiry_id: uuid.UUID | None = None
    valid_until: date | None = None
    validity_days: int | None = None
    terms: str | None = None
    note: str | None = None


@dataclass(slots=True)
class BasketItem:
    variant_id: uuid.UUID
    quantity: Decimal


def _own(
    db: Session, ctx: AuthContext, model, object_id: uuid.UUID | None, label: str
) -> uuid.UUID | None:
    """``object_id`` once it is known to be this business's own; None if none was given."""
    if object_id is None:
        return None
    return get_tenant_object(db, model, object_id, ctx.tenant_id, label=label).id


def _own_branch(
    db: Session, ctx: AuthContext, branch_id: uuid.UUID | None
) -> uuid.UUID | None:
    """A branch of this business that the person writing the proforma works in."""
    branch_id = _own(db, ctx, Branch, branch_id, "Branch")
    if branch_id is not None:
        ctx.require_branch(branch_id)
    return branch_id


def create_quotation(db: Session, ctx: AuthContext, data: QuotationInput) -> Quotation:
    """Build a numbered proforma.  Not a sale and not a stock deduction (PRD 14)."""
    ctx.require(Permission.QUOTATION_MANAGE)
    if not data.lines:
        raise ValidationError("A proforma needs at least one line")
    if not data.customer_name.strip():
        raise ValidationError("Who is this proforma for?")

    today = local_today(ctx.tenant.timezone)
    valid_until = data.valid_until or (
        today + timedelta(days=data.validity_days or DEFAULT_VALIDITY_DAYS)
    )
    if valid_until < today:
        raise ValidationError("The validity date is in the past")

    # Checked before anything is kept: an id from the request is only an id.
    # Unchecked, a proforma could point at another business's customer or
    # branch, and later be turned into a sale against them.
    branch_id = _own_branch(db, ctx, data.branch_id)
    customer_id = _own(db, ctx, Customer, data.customer_id, "Customer")
    enquiry_id = _own(db, ctx, CustomerEnquiry, data.enquiry_id, "Enquiry")

    quotation = Quotation(
        tenant_id=ctx.tenant_id,
        number=next_number(db, Quotation, ctx.tenant_id, "quotation"),
        status=QuotationStatus.DRAFT,
        branch_id=branch_id,
        customer_id=customer_id,
        enquiry_id=enquiry_id,
        customer_name=data.customer_name.strip(),
        customer_phone=data.customer_phone,
        customer_email=data.customer_email,
        customer_company=data.customer_company,
        delivery_location=data.delivery_location,
        issued_on=today,
        valid_until=valid_until,
        delivery_charge=quantize_money(Decimal(data.delivery_charge or 0)),
        currency=ctx.tenant.currency,
        terms=data.terms,
        note=data.note,
        created_by_id=ctx.user_id,
    )
    db.add(quotation)
    db.flush()
    lowered = _apply_lines(
        db,
        ctx.tenant_id,
        quotation,
        data.lines,
        default_tax_rate=ctx.tenant.default_tax_rate,
        ctx=ctx,
    )
    _log_below_price(db, ctx, quotation, lowered)
    return quotation


def request_quotation(
    db: Session,
    store: OnlineStore,
    tenant: Tenant,
    *,
    items: list[BasketItem],
    contact_name: str,
    contact_phone: str,
    contact_email: str | None = None,
    company: str | None = None,
    delivery_location: str | None = None,
    message: str | None = None,
    from_marketplace: bool = False,
) -> Quotation:
    """A visitor's basket becomes a numbered proforma request (PRD 13, 14).

    Lines are priced from the catalogue so the seller reviews rather than
    retypes, the customer is matched to an existing record by phone, and staff
    who handle proformas are notified.  No stock is reserved.

    ``from_marketplace`` only changes what the notice says.  A shop answering
    a marketplace request is in a race it cannot see, and a notice that reads
    the same as a direct request tells it to take its time.  It still says
    nothing about who else was asked, or what they quoted.
    """
    if not items:
        raise ValidationError("Your basket is empty")
    if len(items) > MAX_REQUEST_LINES:
        raise ValidationError(f"A request can hold at most {MAX_REQUEST_LINES} different items")
    if not contact_name.strip():
        raise ValidationError("Please give your name")
    if not contact_phone.strip():
        raise ValidationError("Please give a phone number the seller can reach you on")

    wanted: dict[uuid.UUID, Decimal] = {}
    for item in items:
        quantity = Decimal(item.quantity)
        if quantity <= 0:
            raise ValidationError("Quantities must be positive")
        wanted[item.variant_id] = wanted.get(item.variant_id, ZERO) + quantity

    variants = db.execute(
        select(ProductVariant)
        .join(Product, ProductVariant.product_id == Product.id)
        .where(
            ProductVariant.tenant_id == store.tenant_id,
            ProductVariant.id.in_(list(wanted)),
            ProductVariant.is_active.is_(True),
            Product.is_published.is_(True),
            Product.is_active.is_(True),
        )
    ).scalars()
    by_id = {variant.id: variant for variant in variants}
    unavailable = [str(variant_id) for variant_id in wanted if variant_id not in by_id]
    if unavailable:
        raise ValidationError(
            "Some items in your basket are no longer available. Remove them and try again.",
            details={"unavailable": unavailable},
        )

    customer = _find_or_create_customer(
        db,
        store.tenant_id,
        name=contact_name,
        phone=contact_phone,
        email=contact_email,
        company=company,
        address=delivery_location,
    )
    quotation = Quotation(
        tenant_id=store.tenant_id,
        number=next_number(db, Quotation, store.tenant_id, "quotation"),
        status=QuotationStatus.REQUESTED,
        customer_id=customer.id,
        customer_name=contact_name.strip(),
        customer_phone=customer.phone,
        customer_email=(contact_email or "").strip() or None,
        customer_company=(company or "").strip() or None,
        delivery_location=(delivery_location or "").strip() or None,
        issued_on=local_today(tenant.timezone),
        valid_until=None,  # set when the seller sends it
        currency=tenant.currency,
        terms=store.default_terms,
        customer_message=(message or "").strip() or None,
        # The customer gets their tracking link straight away.
        share_token=generate_share_token(),
    )
    db.add(quotation)
    db.flush()
    _apply_lines(
        db,
        store.tenant_id,
        quotation,
        default_tax_rate=tenant.default_tax_rate,
        lines=[
            QuotationLineInput(
                variant_id=variant_id,
                quantity=quantity,
                unit_price=Decimal(by_id[variant_id].selling_price or 0),
            )
            for variant_id, quantity in wanted.items()
        ],
    )
    _notify_staff(
        db,
        tenant_id=store.tenant_id,
        permission=Permission.QUOTATION_VIEW,
        kind=NotificationKind.PROFORMA_REQUEST,
        title=(
            f"Marketplace request {quotation.number} from {quotation.customer_name}"
            if from_marketplace
            else f"Proforma request {quotation.number} from {quotation.customer_name}"
        ),
        body=(
            f"{count_of(len(quotation.lines), 'item')} · {quotation.total_amount} {quotation.currency}"
            + (
                " · other shops were asked for the same basket, so price it soon"
                if from_marketplace
                else ""
            )
            + (f" · {quotation.customer_message}" if quotation.customer_message else "")
        ),
        link=f"/shop?tab=proformas&open={quotation.id}",
        entity_type="quotation",
        entity_id=quotation.id,
    )
    return quotation


def _find_or_create_customer(
    db: Session,
    tenant_id: uuid.UUID,
    *,
    name: str,
    phone: str,
    email: str | None,
    company: str | None,
    address: str | None,
) -> Customer:
    """Match on the phone number, the one identifier a walk-in customer has."""
    normalised = normalise_et_phone(phone) or phone.strip()
    customer = db.execute(
        tenant_query(Customer, tenant_id)
        .where(Customer.phone.in_([normalised, phone.strip()]))
        .order_by(Customer.created_at)
    ).scalars().first()
    if customer is None:
        customer = Customer(
            tenant_id=tenant_id,
            name=name.strip(),
            phone=normalised,
            email=(email or "").strip() or None,
            company=(company or "").strip() or None,
            address=(address or "").strip() or None,
        )
        db.add(customer)
    else:
        customer.email = customer.email or (email or "").strip() or None
        customer.company = customer.company or (company or "").strip() or None
        customer.address = customer.address or (address or "").strip() or None
    db.flush()
    return customer


def _apply_lines(
    db: Session,
    tenant_id: uuid.UUID,
    quotation: Quotation,
    lines: list[QuotationLineInput],
    *,
    default_tax_rate: Decimal | None = None,
    ctx: AuthContext | None = None,
) -> list[dict]:
    """Replace the lines and recompute every total from them.

    ``ctx`` is the person pricing the proforma.  Each product line is held to
    the product's discount limit exactly as a sale is — a price typed below
    the shop's own counts as a discount, and so does a lower tax — and keeps
    the shop's price it was checked against, which is what lets the sale
    honour it later.  A line kept as it was (same product, price and tax, and
    no bigger discount on each one) keeps the check it already passed, so a
    salesperson changing a quantity or the delivery address does not need a
    manager again for a price a manager agreed.  Without ``ctx`` the lines
    are a customer's request, priced from the catalogue.

    Returns the lines newly priced below the shop's own price or tax.
    """
    if not lines:
        raise ValidationError("A proforma needs at least one line")
    checked_before = [
        (
            line.variant_id,
            Decimal(line.unit_price),
            Decimal(line.tax_rate),
            Decimal(line.discount_amount),
            Decimal(line.quantity),
            line.list_price,
        )
        for line in quotation.lines
        if line.variant_id is not None and line.list_price is not None
    ]
    quotation.lines.clear()
    db.flush()

    lowered: list[dict] = []
    for index, line in enumerate(lines):
        quantity = quantize_quantity(Decimal(line.quantity))
        if quantity <= 0:
            raise ValidationError("Quantities must be positive")

        variant = None
        if line.variant_id is not None:
            variant = get_tenant_object(
                db, ProductVariant, line.variant_id, tenant_id, label="Product"
            )
        description = line.description or (variant.display_name if variant else None)
        if not description:
            raise ValidationError("Each line needs a product or a description")

        list_price = Decimal(variant.selling_price or 0) if variant is not None else ZERO
        unit_price = quantize_money(
            Decimal(line.unit_price if line.unit_price is not None else list_price)
        )
        if unit_price < 0:
            raise ValidationError("Prices cannot be negative")
        gross = quantize_money(unit_price * quantity)
        discount = quantize_money(Decimal(line.discount_amount or 0))
        if discount < 0:
            raise ValidationError("Discounts cannot be negative")
        if discount > gross:
            raise ValidationError("Discount cannot exceed the line total")
        net = quantize_money(gross - discount)
        # The tax a sale of it would carry: its own rate, else the shop's.
        normal_tax = normal_tax_rate(variant, default_tax_rate)
        tax_rate = Decimal(line.tax_rate) if line.tax_rate is not None else normal_tax
        if tax_rate < 0:
            raise ValidationError("Tax rate cannot be negative")
        tax_amount = quantize_money(net * tax_rate)

        shop_price = None
        if variant is not None:
            kept = next(
                (
                    before
                    for before in checked_before
                    if before[0] == variant.id
                    and before[1] == unit_price
                    and before[2] == tax_rate
                    and discount * before[4] <= before[3] * quantity
                ),
                None,
            )
            if kept is not None:
                shop_price = kept[5]
            else:
                if ctx is not None:
                    check_price_allowance(
                        ctx,
                        variant,
                        list_price=list_price,
                        unit_price=unit_price,
                        quantity=quantity,
                        discount=discount,
                        tax_rate=tax_rate,
                        normal_tax=normal_tax,
                        tax_given=line.tax_rate is not None,
                    )
                shop_price = quantize_money(list_price)
                if below_list(list_price, unit_price, quantity) > 0 or tax_rate < normal_tax:
                    lowered.append(
                        {
                            "product": variant.display_name,
                            "quantity": str(quantity),
                            "shop_price": str(shop_price),
                            "quoted_price": str(unit_price),
                            "tax_rate": str(tax_rate),
                            "usual_tax_rate": str(normal_tax),
                        }
                    )

        quotation.lines.append(
            QuotationLine(
                product_id=variant.product_id if variant else None,
                variant_id=variant.id if variant else None,
                description=description,
                quantity=quantity,
                unit_price=unit_price,
                discount_amount=discount,
                tax_rate=tax_rate,
                tax_amount=tax_amount,
                line_total=quantize_money(net + tax_amount),
                sort_order=index,
                list_price=shop_price,
            )
        )
    _recalculate(quotation)
    db.flush()
    return lowered


def _log_below_price(
    db: Session, ctx: AuthContext, quotation: Quotation, lowered: list[dict]
) -> None:
    if not lowered:
        return
    names = ", ".join(line["product"] for line in lowered)
    record_audit(
        db,
        action=AuditAction.QUOTED_BELOW_PRICE,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="quotation",
        entity_id=quotation.id,
        summary=f"Proforma {quotation.number} below the shop's price: {names}",
        payload={"lines": lowered},
    )


def _recalculate(quotation: Quotation) -> None:
    subtotal = discount_total = tax_total = ZERO
    for line in quotation.lines:
        subtotal = quantize_money(
            subtotal + quantize_money(Decimal(line.unit_price) * Decimal(line.quantity))
        )
        discount_total = quantize_money(discount_total + Decimal(line.discount_amount))
        tax_total = quantize_money(tax_total + Decimal(line.tax_amount))
    quotation.subtotal = subtotal
    quotation.discount_total = discount_total
    quotation.tax_total = tax_total
    quotation.total_amount = quantize_money(
        subtotal - discount_total + tax_total + Decimal(quotation.delivery_charge or 0)
    )


def update_quotation(
    db: Session,
    ctx: AuthContext,
    quotation_id: uuid.UUID,
    *,
    lines: list[QuotationLineInput] | None = None,
    delivery_charge: Decimal | None = None,
    valid_until: date | None = None,
    validity_days: int | None = None,
    fields: dict | None = None,
) -> Quotation:
    """The seller's review step: adjust lines, prices, delivery and terms.

    Allowed while the proforma is requested, a draft, or sent but not yet
    answered.  Once the customer has accepted it, or it has become a sale,
    the numbers it carries are what was agreed and stay as they are.
    """
    ctx.require(Permission.QUOTATION_MANAGE)
    quotation = get_tenant_object(db, Quotation, quotation_id, ctx.tenant_id, label="Proforma")
    if quotation.status not in EDITABLE_STATUSES:
        raise ConflictError(f"A proforma that is {quotation.status} can no longer be changed")

    for key, value in (fields or {}).items():
        if key not in {
            "customer_name",
            "customer_phone",
            "customer_email",
            "customer_company",
            "delivery_location",
            "terms",
            "note",
            "branch_id",
        }:
            raise ValidationError(f"'{key}' cannot be changed here")
        if key == "customer_name" and not (value or "").strip():
            raise ValidationError("Who is this proforma for?")
        if key == "branch_id":
            value = _own_branch(db, ctx, value)
        setattr(quotation, key, value)

    today = local_today(ctx.tenant.timezone)
    if valid_until is not None:
        if valid_until < today:
            raise ValidationError("The validity date is in the past")
        quotation.valid_until = valid_until
    elif validity_days is not None:
        quotation.valid_until = today + timedelta(days=validity_days)

    if delivery_charge is not None:
        if Decimal(delivery_charge) < 0:
            raise ValidationError("The delivery charge cannot be negative")
        quotation.delivery_charge = quantize_money(Decimal(delivery_charge))

    if lines is not None:
        lowered = _apply_lines(
            db,
            ctx.tenant_id,
            quotation,
            lines,
            default_tax_rate=ctx.tenant.default_tax_rate,
            ctx=ctx,
        )
        _log_below_price(db, ctx, quotation, lowered)
    else:
        _recalculate(quotation)

    record_audit(
        db,
        action=AuditAction.QUOTATION_UPDATED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="quotation",
        entity_id=quotation.id,
        summary=f"Updated proforma {quotation.number}",
    )
    db.flush()
    return quotation


def send_quotation(db: Session, ctx: AuthContext, quotation_id: uuid.UUID) -> Quotation:
    """Mark as sent and mint the secure share link (PRD 14).

    For a storefront request this is the seller's confirmation: the customer's
    existing link starts showing the priced proforma, and they can accept it.
    """
    ctx.require(Permission.QUOTATION_MANAGE)
    quotation = get_tenant_object(
        db, Quotation, quotation_id, ctx.tenant_id, label="Proforma"
    )
    if quotation.status in (QuotationStatus.CONVERTED, QuotationStatus.CANCELLED):
        raise ConflictError(f"This proforma is {quotation.status}")
    unpriced = [
        line.description
        for line in quotation.lines
        if line.variant_id is not None and Decimal(line.unit_price) == 0
    ]
    if unpriced:
        raise ValidationError(
            f"Give every item a price before sending: {', '.join(unpriced[:3])}"
            + (" and more" if len(unpriced) > 3 else "")
        )

    was_requested = quotation.status == QuotationStatus.REQUESTED
    today = local_today(ctx.tenant.timezone)
    if quotation.valid_until is None or quotation.valid_until < today:
        quotation.valid_until = today + timedelta(days=DEFAULT_VALIDITY_DAYS)
    if not quotation.share_token:
        quotation.share_token = generate_share_token()
    quotation.status = QuotationStatus.SENT
    quotation.sent_at = utcnow()

    record_audit(
        db,
        action=AuditAction.QUOTATION_SENT,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="quotation",
        entity_id=quotation.id,
        summary=f"Sent proforma {quotation.number}",
    )
    db.flush()

    if was_requested and quotation.customer_email:
        from app.services.notifications import send_email

        send_email(
            to=quotation.customer_email,
            subject=f"Your proforma {quotation.number} from {ctx.tenant.name}",
            body=(
                f"Hello {quotation.customer_name},\n\n{ctx.tenant.name} has sent your "
                f"proforma {quotation.number} for {quotation.total_amount} "
                f"{quotation.currency}. Open it here:\n\n{share_links(quotation)['url']}\n"
            ),
        )
    return quotation


def cancel_quotation(
    db: Session, ctx: AuthContext, quotation_id: uuid.UUID, *, reason: str | None = None
) -> Quotation:
    """Withdraw a proforma.  Its share link stops working; nothing else changes."""
    ctx.require(Permission.QUOTATION_MANAGE)
    quotation = get_tenant_object(db, Quotation, quotation_id, ctx.tenant_id, label="Proforma")
    if quotation.status == QuotationStatus.CONVERTED:
        raise ConflictError("This proforma became a sale; void the sale instead")
    if quotation.status == QuotationStatus.CANCELLED:
        raise ConflictError("This proforma is already cancelled")
    quotation.status = QuotationStatus.CANCELLED
    record_audit(
        db,
        action=AuditAction.QUOTATION_CANCELLED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="quotation",
        entity_id=quotation.id,
        summary=f"Cancelled proforma {quotation.number}"
        + (f": {reason.strip()}" if reason and reason.strip() else ""),
    )
    db.flush()
    return quotation


def share_links(quotation: Quotation) -> dict[str, str | None]:
    """Web link plus a ready-to-use Telegram/email share (PRD 14)."""
    if not quotation.share_token:
        return {"url": None, "telegram": None, "mailto": None}
    from urllib.parse import quote

    url = f"{settings.public_base_url}/q/{quotation.share_token}"
    text = f"Proforma {quotation.number} — {quotation.total_amount} {quotation.currency}"
    return {
        "url": url,
        "telegram": f"https://t.me/share/url?url={quote(url)}&text={quote(text)}",
        "mailto": (
            f"mailto:{quotation.customer_email or ''}"
            f"?subject={quote(text)}&body={quote(url)}"
        ),
    }


def get_quotation_by_token(db: Session, token: str) -> Quotation:
    quotation = db.execute(
        select(Quotation).where(Quotation.share_token == token)
    ).scalar_one_or_none()
    if quotation is None or quotation.status == QuotationStatus.CANCELLED:
        raise NotFoundError("This proforma link is no longer valid")
    return quotation


#: A request a shop has not answered by the next day is worth a reminder.
NUDGE_AFTER = timedelta(hours=24)
#: One nobody has answered in a week is not going to be answered because it
#: was mentioned again.  Reminders past that are noise, and a shop that learns
#: to ignore them stops reading the ones that matter.
NUDGE_UNTIL = timedelta(days=7)


def waiting_requests(
    db: Session, tenant_id: uuid.UUID, *, now: datetime | None = None
) -> list[Quotation]:
    """Requests this shop has had for a while and still not priced.

    Only ``REQUESTED``: once a shop has sent its prices the ball is the
    buyer's, and chasing the shop for an answer it has already given would be
    worse than silence.  Bounded at both ends, oldest first.
    """
    now = now or utcnow()
    return list(
        db.execute(
            tenant_query(Quotation, tenant_id)
            .where(
                Quotation.status == QuotationStatus.REQUESTED,
                Quotation.created_at <= now - NUDGE_AFTER,
                Quotation.created_at > now - NUDGE_UNTIL,
            )
            .order_by(Quotation.created_at)
        ).scalars()
    )


def orders_waiting(db: Session, tenant_id: uuid.UUID) -> int:
    """Orders where the next move is the shop's.

    One to price and send, one the customer has said yes to, one somebody says
    they have paid for, and one whose money the shop has found but whose goods
    have not gone out.  Counted the way the list is sorted, and once, so the
    badge, the list and the evening message cannot disagree.
    """
    still_open = Quotation.status.notin_((QuotationStatus.CONVERTED, QuotationStatus.CANCELLED))
    paid_for = select(PaymentSlip.quotation_id).where(
        PaymentSlip.tenant_id == tenant_id,
        PaymentSlip.status.in_((PaymentSlipStatus.SUBMITTED, PaymentSlipStatus.ACCEPTED)),
    )
    waiting = tenant_query(Quotation, tenant_id).where(
        or_(
            Quotation.status.in_(
                (QuotationStatus.REQUESTED, QuotationStatus.DRAFT, QuotationStatus.ACCEPTED)
            ),
            and_(still_open, Quotation.id.in_(paid_for)),
        )
    )
    return db.execute(select(func.count()).select_from(waiting.subquery())).scalar_one()


def quotation_status_for(
    quotation: Quotation,
    *,
    today: date | None = None,
    has_payment: bool | None = None,
) -> QuotationStatus:
    """Expire a sent proforma once its validity date has passed.

    Unless the customer has paid for it, or says they have: a slip waiting
    to be checked, or one the seller has found the money for.  The price
    held long enough to be paid, and telling somebody who has paid that
    their proforma "expired" tells them to start again.  A slip the seller
    did not find the money for does not count.

    ``today`` is the day where the shop is; left out, it is Addis Ababa's.
    ``has_payment`` is passed by a caller that has already counted slips
    for a whole page; left out, it is read off this one proforma.
    """
    today = today or local_today(None)
    if (
        quotation.status == QuotationStatus.SENT
        and quotation.valid_until is not None
        and quotation.valid_until < today
    ):
        if has_payment is None:
            has_payment = any(
                slip.status in (PaymentSlipStatus.SUBMITTED, PaymentSlipStatus.ACCEPTED)
                for slip in quotation.payment_slips
            )
        if not has_payment:
            return QuotationStatus.EXPIRED
    return quotation.status


def respond_to_quotation(db: Session, token: str, *, accept: bool) -> Quotation:
    """Customer acceptance.  Records intent only — no sale, no stock (PRD 14)."""
    quotation = get_quotation_by_token(db, token)
    if quotation.status == QuotationStatus.REQUESTED:
        raise ConflictError("The seller has not sent this proforma yet")
    shop = db.get(Tenant, quotation.tenant_id)
    today = local_today(shop.timezone if shop else None)
    if quotation_status_for(quotation, today=today) == QuotationStatus.EXPIRED:
        raise ConflictError("This proforma has expired. Ask the seller for a new one.")
    if quotation.status not in (QuotationStatus.SENT, QuotationStatus.DRAFT):
        raise ConflictError(f"This proforma is already {quotation.status}")

    if accept:
        quotation.status = QuotationStatus.ACCEPTED
        quotation.accepted_at = utcnow()
    else:
        quotation.status = QuotationStatus.DECLINED
        quotation.declined_at = utcnow()
    db.flush()
    _notify_staff(
        db,
        tenant_id=quotation.tenant_id,
        permission=Permission.QUOTATION_VIEW,
        kind=NotificationKind.PROFORMA_RESPONSE,
        title=(
            f"{quotation.customer_name} accepted proforma {quotation.number}"
            if accept
            else f"{quotation.customer_name} declined proforma {quotation.number}"
        ),
        body=(
            f"{quotation.total_amount} {quotation.currency}. Convert it to a sale when the "
            "goods go out."
            if accept
            else None
        ),
        link=f"/shop?tab=proformas&open={quotation.id}",
        entity_type="quotation",
        entity_id=quotation.id,
    )
    return quotation


def convert_to_sale(
    db: Session,
    ctx: AuthContext,
    quotation_id: uuid.UUID,
    *,
    branch_id: uuid.UUID | None = None,
    location_id: uuid.UUID | None = None,
    payments: list | None = None,
    due_date: date | None = None,
    due_date_preset: str | None = None,
):
    """The explicit step that turns a proforma into a sale (PRD 14)."""
    from app.services.sales import SaleInput, SaleLineInput, create_sale

    ctx.require(Permission.QUOTATION_MANAGE, Permission.SALE_CREATE)
    quotation = get_tenant_object(
        db, Quotation, quotation_id, ctx.tenant_id, label="Proforma"
    )
    if quotation.status == QuotationStatus.CONVERTED:
        raise ConflictError("This proforma has already been converted to a sale")
    if quotation.status == QuotationStatus.CANCELLED:
        raise ConflictError("This proforma has been cancelled")

    lines = []
    for line in quotation.lines:
        if line.variant_id is None:
            raise ValidationError(
                f"'{line.description}' is not linked to a product, so it cannot be sold. "
                "Edit the proforma and choose a product for each line."
            )
        if line.list_price is None:
            # Priced before proformas were held to the discount limit: hold
            # its price to it now, against today's price.  Its tax is what
            # the proforma said, so that is left as it is.
            variant = get_tenant_object(
                db, ProductVariant, line.variant_id, ctx.tenant_id, label="Product"
            )
            check_price_allowance(
                ctx,
                variant,
                list_price=Decimal(variant.selling_price or 0),
                unit_price=Decimal(line.unit_price),
                quantity=Decimal(line.quantity),
                discount=Decimal(line.discount_amount),
                tax_rate=Decimal(line.tax_rate),
                normal_tax=Decimal(line.tax_rate),
                tax_given=False,
            )
        lines.append(
            SaleLineInput(
                variant_id=line.variant_id,
                quantity=Decimal(line.quantity),
                unit_price=Decimal(line.unit_price),
                discount_amount=Decimal(line.discount_amount),
                tax_rate=Decimal(line.tax_rate),
                # What the customer was promised, and already checked.
                price_agreed=True,
            )
        )

    customer_id = quotation.customer_id
    if customer_id is None and quotation.customer_phone:
        customer = Customer(
            tenant_id=ctx.tenant_id,
            name=quotation.customer_name,
            phone=quotation.customer_phone,
            email=quotation.customer_email,
            company=quotation.customer_company,
            address=quotation.delivery_location,
        )
        db.add(customer)
        db.flush()
        customer_id = customer.id
        quotation.customer_id = customer_id

    result = create_sale(
        db,
        ctx,
        SaleInput(
            lines=lines,
            payments=payments or [],
            branch_id=branch_id or quotation.branch_id,
            location_id=location_id,
            customer_id=customer_id,
            note=f"From proforma {quotation.number}",
            due_date=due_date,
            due_date_preset=due_date_preset,
            idempotency_key=f"quotation:{quotation.id}",
        ),
    )
    if Decimal(quotation.delivery_charge or 0) > 0:
        # A sale has no delivery line; say so rather than let the charge vanish.
        result.warnings.append(
            f"The delivery charge of {quotation.delivery_charge} {quotation.currency} "
            "is not part of the sale. Collect it separately."
        )

    quotation.status = QuotationStatus.CONVERTED
    quotation.converted_sale_id = result.sale.id
    record_audit(
        db,
        action=AuditAction.QUOTATION_CONVERTED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="quotation",
        entity_id=quotation.id,
        summary=f"Converted {quotation.number} to sale {result.sale.number}",
    )
    db.flush()
    return result


# --------------------------------------------------------------------------- #
# Cross-shop requests from the marketplace
# --------------------------------------------------------------------------- #
#
# A buyer fills one basket from several shops and asks all of them for prices
# at once.  That becomes one MarketplaceRequest — theirs, not any shop's — and
# one Quotation per shop, each priced from that shop's own catalogue and each
# following the review-and-send lifecycle it already had.
#
# Three rules hold the thing together:
#
# * **Each shop sees only its own part.**  A quotation records that it came
#   from the marketplace, because knowing the buyer is probably asking others
#   is fair and useful.  It does not record who else was asked or what they
#   quoted, and nothing joins from a quotation to its siblings.
# * **The buyer sees everything**, through the one tracking link they are given
#   at once — they submitted it.
# * **Nothing reserves stock**, exactly as for a single-shop request.  Only an
#   explicit conversion to a sale moves anything.

#: One basket cannot canvass the whole platform.
MAX_REQUEST_SHOPS = 10
#: Across every shop in one request, so a basket cannot price a catalogue.
MAX_REQUEST_TOTAL_LINES = 60


@dataclass(slots=True)
class MarketplaceBasketItem:
    variant_id: uuid.UUID
    quantity: Decimal


@dataclass(slots=True)
class MarketplaceRequestResult:
    request: MarketplaceRequest
    #: One per shop, in the order the shops are named.
    quotations: list[Quotation]


def submit_marketplace_request(
    db: Session,
    *,
    items: list[MarketplaceBasketItem],
    contact_name: str,
    contact_phone: str,
    contact_email: str | None = None,
    company: str | None = None,
    delivery_location: str | None = None,
    message: str | None = None,
    source_ip: str | None = None,
) -> MarketplaceRequestResult:
    """Turn one cross-shop basket into a request each shop answers separately."""
    if not items:
        raise ValidationError("Your basket is empty")
    if not contact_name.strip():
        raise ValidationError("Please give your name")
    if not contact_phone.strip():
        raise ValidationError("Please give a phone number the shops can reach you on")

    wanted: dict[uuid.UUID, Decimal] = {}
    for item in items:
        quantity = Decimal(item.quantity)
        if quantity <= 0:
            raise ValidationError("Quantities must be positive")
        wanted[item.variant_id] = wanted.get(item.variant_id, ZERO) + quantity

    if len(wanted) > MAX_REQUEST_TOTAL_LINES:
        raise ValidationError(
            f"A request can hold at most {MAX_REQUEST_TOTAL_LINES} different items"
        )

    by_shop = _group_by_shop(db, wanted)
    if len(by_shop) > MAX_REQUEST_SHOPS:
        raise ValidationError(
            f"A single request can go to at most {MAX_REQUEST_SHOPS} shops. "
            "Split your basket and send them separately."
        )

    request = MarketplaceRequest(
        reference=_unique_reference(db),
        share_token=generate_share_token(),
        contact_name=contact_name.strip(),
        contact_phone=normalise_et_phone(contact_phone) or contact_phone.strip(),
        contact_email=(contact_email or "").strip() or None,
        company=(company or "").strip() or None,
        delivery_location=(delivery_location or "").strip() or None,
        message=(message or "").strip() or None,
        source_ip=source_ip,
    )
    db.add(request)
    db.flush()

    quotations: list[Quotation] = []
    for store, tenant, shop_items in by_shop:
        quotation = request_quotation(
            db,
            store,
            tenant,
            items=[BasketItem(variant_id, quantity) for variant_id, quantity in shop_items],
            contact_name=contact_name,
            contact_phone=contact_phone,
            contact_email=contact_email,
            company=company,
            delivery_location=delivery_location,
            message=message,
            from_marketplace=True,
        )
        # Appended through the relationship: the request's collection is
        # eagerly loaded, so attaching by foreign key alone would leave it
        # stale and shop_count reading zero.
        request.quotations.append(quotation)
        quotations.append(quotation)
    db.flush()

    return MarketplaceRequestResult(request=request, quotations=quotations)


def _unique_reference(db: Session, *, attempts: int = 5) -> str:
    """A reference no other request is using.

    The random space makes a collision unlikely rather than impossible, so
    this looks before it leaps.  The check is not atomic — two requests could
    still pick the same reference between the SELECT and the INSERT — which is
    what the unique constraint on the column is for.  This only keeps that
    from being the common path.
    """
    year = local_today(None).year
    for _ in range(attempts):
        candidate = generate_public_reference("MR", year=year)
        taken = db.execute(
            select(MarketplaceRequest.id).where(
                MarketplaceRequest.reference == candidate
            )
        ).first()
        if taken is None:
            return candidate
    raise ConflictError(
        "Could not start your request just now. Please try again."
    )


def _group_by_shop(
    db: Session, wanted: dict[uuid.UUID, Decimal]
) -> list[tuple[OnlineStore, Tenant, list[tuple[uuid.UUID, Decimal]]]]:
    """Resolve each variant to the shop that listed it, refusing the unavailable.

    Reads across tenants, so it goes through the marketplace's own rules: a
    variant counts only if its shop opted in and is in a state to answer.  An
    item that is no longer listed fails the whole request rather than being
    dropped quietly — the basket lives in the buyer's browser, so they lose
    nothing by removing it and trying again, and a request silently missing an
    item is worse than one refused with a reason.
    """
    rows = db.execute(
        select(ProductVariant, OnlineStore, Tenant)
        .join(Product, Product.id == ProductVariant.product_id)
        .join(OnlineStore, OnlineStore.tenant_id == Product.tenant_id)
        .join(Tenant, Tenant.id == Product.tenant_id)
        .where(
            ProductVariant.id.in_(list(wanted)),
            ProductVariant.is_active.is_(True),
            Product.is_active.is_(True),
            Product.on_marketplace.is_(True),
            OnlineStore.list_on_marketplace.is_(True),
            Tenant.status.notin_(UNAVAILABLE_STATUSES),
            # The same switch the catalogue honours, so a shop the platform
            # owner paused cannot be reached through a basket that was filled
            # before the pause.
            taking_part(db, Product.tenant_id),
        )
    ).all()

    found = {variant.id for variant, _store, _tenant in rows}
    unavailable = [str(variant_id) for variant_id in wanted if variant_id not in found]
    if unavailable:
        raise ValidationError(
            "Some items in your basket are no longer available. Remove them and try again.",
            details={"unavailable": unavailable},
        )

    grouped: dict[uuid.UUID, list[tuple[uuid.UUID, Decimal]]] = {}
    shops: dict[uuid.UUID, tuple[OnlineStore, Tenant]] = {}
    for variant, store, tenant in rows:
        shops[store.tenant_id] = (store, tenant)
        grouped.setdefault(store.tenant_id, []).append((variant.id, wanted[variant.id]))

    return [
        (shops[tenant_id][0], shops[tenant_id][1], shop_items)
        for tenant_id, shop_items in grouped.items()
    ]


def get_marketplace_request(db: Session, token: str) -> MarketplaceRequest:
    """The buyer's own view, by the tracking link they were given."""
    request = db.execute(
        select(MarketplaceRequest).where(MarketplaceRequest.share_token == token)
    ).scalar_one_or_none()
    if request is None:
        raise NotFoundError("Request not found")
    return request


def marketplace_request_state(
    db: Session, request: MarketplaceRequest, *, today: date | None = None
) -> dict:
    """What the buyer's tracking page shows: one row per shop, and the total.

    Each row carries the shop's name so the buyer knows who answered, and the
    shop's own share link so they can accept that quotation. The per-shop
    quotation is where acceptance happens, which is why a buyer can take one
    shop's price and leave another's.
    """
    # Not store_for_tenant: that one only finds a *published* storefront, and
    # a shop may be on the marketplace without running a page of its own.
    # Fetched for every shop at once, rather than per row.
    stores = {
        store.tenant_id: store
        for store in db.execute(
            select(OnlineStore).where(
                OnlineStore.tenant_id.in_(
                    {quotation.tenant_id for quotation in request.quotations}
                )
            )
        ).scalars()
    }

    rows = []
    for quotation in request.quotations:
        store = stores.get(quotation.tenant_id)
        status = quotation_status_for(quotation, today=today)
        answered = status not in (QuotationStatus.REQUESTED,)
        rows.append(
            {
                "shop": store.display_name if store else "Shop",
                "shop_slug": store.slug if store else None,
                "number": quotation.number,
                "status": str(status),
                "answered": answered,
                "item_count": len(quotation.lines),
                "total_amount": (
                    str(quotation.total_amount)
                    if answered and quotation.total_amount is not None
                    else None
                ),
                "currency": quotation.currency,
                "valid_until": quotation.valid_until.isoformat()
                if quotation.valid_until
                else None,
                # The buyer accepts or declines on the shop's own proforma page.
                "token": quotation.share_token,
            }
        )
    rows.sort(key=lambda row: row["shop"])
    return {
        "reference": request.reference,
        "status": str(_derive_request_status(request, today=today)),
        "submitted_at": request.created_at.isoformat() if request.created_at else None,
        "contact_name": request.contact_name,
        "delivery_location": request.delivery_location,
        "message": request.message,
        "shop_count": len(rows),
        "answered_count": sum(1 for row in rows if row["answered"]),
        "shops": rows,
    }


def _derive_request_status(
    request: MarketplaceRequest, *, today: date | None = None
) -> MarketplaceRequestStatus:
    """Derived from the quotations, never assigned — as credit status is.

    A request is answered once no shop is still sitting on it, and accepted as
    soon as the buyer takes any one shop's price.  Those are facts about the
    children, so reading them from the children means the two can never
    disagree.
    """
    if request.withdrawn_at is not None:
        return MarketplaceRequestStatus.WITHDRAWN
    statuses = [quotation_status_for(q, today=today) for q in request.quotations]
    if any(status == QuotationStatus.ACCEPTED for status in statuses):
        return MarketplaceRequestStatus.ACCEPTED
    if statuses and all(status != QuotationStatus.REQUESTED for status in statuses):
        return MarketplaceRequestStatus.ANSWERED
    return MarketplaceRequestStatus.OPEN


def withdraw_marketplace_request(db: Session, token: str) -> MarketplaceRequest:
    """The buyer changes their mind before anyone has quoted.

    Cancels every quotation still sitting unanswered, which kills each shop's
    link to it.  Quotations a shop has already sent are left alone: the buyer
    can decline those individually, and silently cancelling work a shop has
    done would be rude.
    """
    request = get_marketplace_request(db, token)
    if request.withdrawn_at is not None:
        return request
    for quotation in request.quotations:
        if quotation.status != QuotationStatus.REQUESTED:
            continue
        # Cancelled the same way a shop cancels one of its own: the status is
        # what stops the link working (get_quotation_by_token refuses a
        # cancelled proforma), so the token is left alone.
        quotation.status = QuotationStatus.CANCELLED
        record_audit(
            db,
            action=AuditAction.QUOTATION_CANCELLED,
            tenant_id=quotation.tenant_id,
            # No actor: a buyer has no account here.  The label is what the
            # shop's audit log shows instead of a name.
            actor_label=f"Buyer ({request.contact_name})",
            entity_type="quotation",
            entity_id=quotation.id,
            summary=(
                f"Buyer withdrew marketplace request {request.reference}, "
                f"cancelling proforma {quotation.number}"
            ),
        )
    request.withdrawn_at = utcnow()
    db.flush()
    return request


# --------------------------------------------------------------------------- #
# Proof of payment
# --------------------------------------------------------------------------- #
#
# There is no payment gateway, and that is the design rather than a gap.  An
# Ethiopian buyer transfers by telebirr, CBE Birr or a bank deposit and then
# sends the seller the screenshot; the seller checks their own account and
# confirms.  A slip is that screenshot, attached to the proforma it pays for.
#
# A slip is a *claim*.  It records nothing in the shop's books: posting the
# money stays the seller's existing payment flow against the sale, which is
# what keeps a stranger with a share link from writing to a shop's ledger by
# uploading a picture.

#: What a buyer may send as proof: a photo of a slip, or a PDF from a bank app.
ALLOWED_SLIP_TYPES = {"image/jpeg", "image/png", "image/webp", "application/pdf"}

#: One proforma does not need more proof than this; the rest is a mistake or
#: an attempt to fill the shop's storage.
MAX_SLIPS_PER_QUOTATION = 10


@dataclass(slots=True)
class PaymentSlipInput:
    filename: str
    content_type: str
    content: bytes
    amount_claimed: Decimal | None = None
    method: str | None = None
    reference: str | None = None
    paid_on: date | None = None
    note: str | None = None
    sender_name: str | None = None
    sender_phone: str | None = None
    source_ip: str | None = None


def attach_payment_slip(db: Session, token: str, slip: PaymentSlipInput) -> PaymentSlip:
    """Record a buyer's proof of payment against the proforma it pays for.

    Reachable with the share link and no account, like accepting a proforma,
    because the buyer has neither.  What that buys them is narrow: a file and
    some text hung off one proforma, in the shop's own storage, changing
    nothing about what is owed or owned.
    """
    quotation = get_quotation_by_token(db, token)
    if quotation.status == QuotationStatus.REQUESTED:
        raise ConflictError(
            "The seller has not sent a price for this yet, so there is nothing "
            "to pay. They will send the proforma first."
        )
    if len(quotation.payment_slips) >= MAX_SLIPS_PER_QUOTATION:
        raise ConflictError(
            "There are already several slips against this proforma. "
            "Contact the seller directly instead."
        )

    checksum = validate_upload(
        filename=slip.filename,
        content_type=slip.content_type,
        content=slip.content,
        allowed_types=ALLOWED_SLIP_TYPES,
    )
    # Anybody with the link sends this.  What it is comes from its bytes, not
    # from the label they put on it, and that is the type staff are shown.
    actual_type = picture_or_pdf_type(slip.content)
    if actual_type is None:
        raise ValidationError(
            "That file is not a picture or a PDF. Send a photo of the slip, or a PDF."
        )
    storage = get_storage()
    key = storage.save(quotation.tenant_id, slip.filename, slip.content)
    asset = FileAsset(
        tenant_id=quotation.tenant_id,
        filename=safe_filename(slip.filename),
        content_type=actual_type,
        size_bytes=len(slip.content),
        storage_key=key,
        checksum_sha256=checksum,
        # The seller reaches it through their own authenticated screens; it is
        # a stranger's banking document and has no business on a public URL.
        is_public=False,
    )
    db.add(asset)
    db.flush()

    record = PaymentSlip(
        tenant_id=quotation.tenant_id,
        quotation_id=quotation.id,
        file_asset_id=asset.id,
        amount_claimed=(
            quantize_money(Decimal(slip.amount_claimed))
            if slip.amount_claimed is not None
            else None
        ),
        method=(slip.method or "").strip() or None,
        reference=(slip.reference or "").strip() or None,
        paid_on=slip.paid_on,
        note=(slip.note or "").strip() or None,
        sender_name=(slip.sender_name or "").strip() or None,
        sender_phone=(slip.sender_phone or "").strip() or None,
        source_ip=slip.source_ip,
    )
    # Through the relationship: the collection is eagerly loaded, so attaching
    # by foreign key alone would leave the count above reading one too few.
    quotation.payment_slips.append(record)
    db.flush()

    record_audit(
        db,
        action=AuditAction.PAYMENT_SLIP_SUBMITTED,
        tenant_id=quotation.tenant_id,
        actor_label=f"Buyer ({record.sender_name or quotation.customer_name})",
        entity_type="payment_slip",
        entity_id=record.id,
        summary=(
            f"Proof of payment sent against proforma {quotation.number}"
            + (f" for {record.amount_claimed}" if record.amount_claimed else "")
        ),
        payload={"reference": record.reference, "method": record.method},
    )
    _notify_slip(db, quotation, record)
    db.flush()
    return record


def _notify_slip(db: Session, quotation: Quotation, slip: PaymentSlip) -> None:
    """Tell the shop, so a slip does not sit unseen while a buyer waits."""
    from app.core.permissions import Permission
    from app.models.system import Notification
    from app.services.notifications import recipients_for

    for membership in recipients_for(db, quotation.tenant_id, Permission.QUOTATION_VIEW):
        db.add(
            Notification(
                tenant_id=quotation.tenant_id,
                user_id=membership.user_id,
                kind=NotificationKind.PAYMENT_SLIP,
                title=f"Proof of payment for {quotation.number}",
                body=(
                    f"{slip.sender_name or 'A buyer'} says they have paid"
                    + (f" {slip.amount_claimed}" if slip.amount_claimed else "")
                    + ". Check your account, then confirm or reject it."
                ),
                # The shape the Shop screen reads: ?tab picks the tab and
                # ?open names the row. The other three notices use it too.
                link=f"/shop?tab=proformas&open={quotation.id}",
            )
        )


def review_payment_slip(
    db: Session,
    ctx: AuthContext,
    slip_id: uuid.UUID,
    *,
    accept: bool,
    note: str | None = None,
) -> PaymentSlip:
    """The seller's judgement on a slip, after checking their own account.

    Accepting records that the seller found the money; it does not post it.
    The money reaches the books through the ordinary payment flow against the
    sale, so there is exactly one way value enters a shop's ledger.
    """
    ctx.require(Permission.QUOTATION_MANAGE)
    slip = get_tenant_object(db, PaymentSlip, slip_id, ctx.tenant_id, label="Payment slip")
    slip.status = PaymentSlipStatus.ACCEPTED if accept else PaymentSlipStatus.REJECTED
    slip.reviewed_at = utcnow()
    slip.reviewed_by_id = ctx.user_id
    slip.review_note = (note or "").strip() or None

    record_audit(
        db,
        action=AuditAction.PAYMENT_SLIP_REVIEWED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="payment_slip",
        entity_id=slip.id,
        summary=f"Proof of payment {slip.status}",
        payload={"note": slip.review_note},
    )
    db.flush()
    return slip


def payment_slip_as_dict(slip: PaymentSlip, *, include_file: bool = False) -> dict:
    payload = {
        "id": str(slip.id),
        "quotation_id": str(slip.quotation_id),
        "status": str(slip.status),
        "amount_claimed": str(slip.amount_claimed) if slip.amount_claimed is not None else None,
        "method": slip.method,
        "reference": slip.reference,
        "paid_on": slip.paid_on.isoformat() if slip.paid_on else None,
        "note": slip.note,
        "sender_name": slip.sender_name,
        "sender_phone": slip.sender_phone,
        "submitted_at": slip.created_at.isoformat() if slip.created_at else None,
        "reviewed_at": slip.reviewed_at.isoformat() if slip.reviewed_at else None,
        "review_note": slip.review_note,
    }
    if include_file:
        payload["file_asset_id"] = str(slip.file_asset_id)
    return payload
