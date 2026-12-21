"""Products, categories, variants and pricing rules.

Every product owns at least one variant.  Simple products get an implicit
default variant so the stock, sales and pricing code has exactly one shape to
handle, while the API still lets a user create a product from a name alone
(PRD 8.1).
"""

from __future__ import annotations

import uuid
from datetime import datetime
from decimal import ROUND_HALF_UP, Decimal
from enum import StrEnum

from sqlalchemy import (
    Boolean,
    ForeignKey,
    Index,
    Integer,
    String,
    Text,
    UniqueConstraint,
    event,
    false,
    inspect,
)
from sqlalchemy.orm import Mapped, Session, mapped_column, relationship

from app.core.db import GUID, Base, Money, Percent, Quantity, UTCDateTime, utcnow
from app.models.base import (
    CodeText,
    ShortText,
    TenantScoped,
    Timestamped,
    UUIDPrimaryKey,
    enum_column,
)


class PricingBasis(StrEnum):
    """What a target-profit percentage means.

    The UI may say "target profit", but the system always stores which of the
    two calculations applies (PRD 8.2).
    """

    #: price = cost * (1 + pct)
    MARKUP = "markup"
    #: price = cost / (1 - pct)
    MARGIN = "margin"


class PricingScope(StrEnum):
    BUSINESS = "business"
    CATEGORY = "category"
    PRODUCT = "product"


class Category(UUIDPrimaryKey, Timestamped, TenantScoped, Base):
    __tablename__ = "categories"
    __table_args__ = (UniqueConstraint("tenant_id", "name", name="uq_categories_tenant_name"),)

    name: Mapped[str] = mapped_column(ShortText, nullable=False)
    parent_id: Mapped[uuid.UUID | None] = mapped_column(
        GUID, ForeignKey("categories.id", ondelete="SET NULL")
    )
    description: Mapped[str | None] = mapped_column(Text)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)

    products: Mapped[list[Product]] = relationship(back_populates="category")


class Product(UUIDPrimaryKey, Timestamped, TenantScoped, Base):
    """Catalogue item.  Only ``name`` is required (PRD 8.1)."""

    __tablename__ = "products"
    __table_args__ = (
        Index("ix_products_tenant_name", "tenant_id", "name"),
        Index("uq_products_tenant_sku", "tenant_id", "sku", unique=True),
    )

    name: Mapped[str] = mapped_column(ShortText, nullable=False)
    #: The name in Amharic — ጤፍ ዱቄት for "Teff flour" — so a search in either
    #: language finds it, and an Amharic screen can lead with it (PRD 16).
    local_name: Mapped[str | None] = mapped_column(ShortText)
    sku: Mapped[str | None] = mapped_column(CodeText)
    description: Mapped[str | None] = mapped_column(Text)
    brand: Mapped[str | None] = mapped_column(ShortText)
    unit_of_measure: Mapped[str] = mapped_column(String(24), default="pcs", nullable=False)
    category_id: Mapped[uuid.UUID | None] = mapped_column(
        GUID, ForeignKey("categories.id", ondelete="SET NULL"), index=True
    )
    preferred_supplier_id: Mapped[uuid.UUID | None] = mapped_column(
        GUID, ForeignKey("suppliers.id", ondelete="SET NULL")
    )
    image_asset_id: Mapped[uuid.UUID | None] = mapped_column(
        GUID, ForeignKey("file_assets.id", ondelete="SET NULL")
    )

    # Online publication (PRD 13) — a simple availability toggle.
    #: On this shop's own storefront at /shop/<slug>.  On for a new product,
    #: unless whoever adds it says otherwise: what a shop sells is what it
    #: wants seen, and keeping something back is the exception.
    is_published: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False, index=True)
    #: On the central marketplace, alongside every other shop's.  Deliberately
    #: separate from ``is_published``: running your own shop page is not the
    #: same decision as appearing next to competitors, and a shop may want
    #: either, both or neither.
    #: ``server_default`` as well as ``default`` because this column was added
    #: to a populated table: see the marketplace migration for why the database
    #: default has to stay.
    on_marketplace: Mapped[bool] = mapped_column(
        Boolean, default=False, server_default=false(), nullable=False, index=True
    )
    online_description: Mapped[str | None] = mapped_column(Text)

    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    #: Services and non-stocked items skip inventory checks.
    track_stock: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)

    category: Mapped[Category | None] = relationship(back_populates="products")
    variants: Mapped[list[ProductVariant]] = relationship(
        back_populates="product", cascade="all, delete-orphan", lazy="selectin"
    )

    @property
    def default_variant(self) -> ProductVariant:
        for variant in self.variants:
            if variant.is_default:
                return variant
        return self.variants[0]

    @property
    def has_real_variants(self) -> bool:
        return len(self.variants) > 1


class ProductVariant(UUIDPrimaryKey, Timestamped, TenantScoped, Base):
    """A sellable, stockable unit.  Costs and prices live here."""

    __tablename__ = "product_variants"
    __table_args__ = (
        Index("uq_product_variants_tenant_barcode", "tenant_id", "barcode", unique=True),
        Index("uq_product_variants_tenant_sku", "tenant_id", "sku", unique=True),
        Index("ix_product_variants_product", "product_id"),
    )

    product_id: Mapped[uuid.UUID] = mapped_column(
        GUID, ForeignKey("products.id", ondelete="CASCADE"), nullable=False
    )
    name: Mapped[str | None] = mapped_column(
        ShortText, doc="Variant label such as 'Red / Large'; null on the default variant"
    )
    attributes_json: Mapped[str | None] = mapped_column(
        Text, doc='Variant attributes, e.g. {"colour": "red", "size": "L"}'
    )
    sku: Mapped[str | None] = mapped_column(CodeText)
    barcode: Mapped[str | None] = mapped_column(CodeText)
    is_default: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)

    # Purchase/cost inputs.  Landed cost is derived from these (PRD 8.2).
    purchase_price: Mapped[Decimal | None] = mapped_column(Money)
    transport_cost: Mapped[Decimal | None] = mapped_column(Money)
    other_costs: Mapped[Decimal | None] = mapped_column(Money)
    #: Weighted average landed cost, maintained by receiving (PRD 8.2, 9).
    average_cost: Mapped[Decimal | None] = mapped_column(Money)

    # Sales fields.  The price before a change is kept (see PriceChange),
    # so a sale made offline is judged by the price of its own day.
    selling_price: Mapped[Decimal | None] = mapped_column(Money, active_history=True)
    tax_rate: Mapped[Decimal | None] = mapped_column(Percent)
    max_discount_percent: Mapped[Decimal | None] = mapped_column(Percent)

    # Stock control thresholds (PRD 9)
    min_stock: Mapped[Decimal | None] = mapped_column(Quantity)
    reorder_level: Mapped[Decimal | None] = mapped_column(Quantity)

    sort_order: Mapped[int] = mapped_column(Integer, default=0, nullable=False)

    product: Mapped[Product] = relationship(back_populates="variants")
    #: The packs it is also bought or sold in: a carton of 24, a sack of 50 kg.
    packs: Mapped[list[ProductPack]] = relationship(
        back_populates="variant",
        cascade="all, delete-orphan",
        lazy="selectin",
        order_by="ProductPack.sort_order",
    )

    @property
    def landed_cost(self) -> Decimal | None:
        """Purchase price plus directly attributed additional costs (PRD 8.2)."""
        if self.purchase_price is None:
            return None
        return (
            Decimal(self.purchase_price)
            + Decimal(self.transport_cost or 0)
            + Decimal(self.other_costs or 0)
        )

    @property
    def cost_for_valuation(self) -> Decimal | None:
        """Average cost where receiving has established one, else landed cost."""
        if self.average_cost is not None:
            return Decimal(self.average_cost)
        return self.landed_cost

    @property
    def display_name(self) -> str:
        base = self.product.name if self.product else ""
        return f"{base} — {self.name}" if self.name else base


class ProductPack(UUIDPrimaryKey, Timestamped, TenantScoped, Base):
    """A pack a product comes in: a carton of 24, a dozen, a sack of 50 kg.

    Stock is always counted in the product's own unit — pieces, kg, litres,
    metres — and a pack is just so many of them.  A shop buys sugar by the
    50 kg sack and sells it by the kg, or soap by the carton of 24 and sells
    the bars one at a time, or the whole carton to a trader; every one of
    those moves the same stock, converted here.

    A pack may have a barcode of its own (the carton's, not the bar's), and a
    price of its own for selling the whole pack.  Without one, a pack sells
    for its pieces' price.
    """

    __tablename__ = "product_packs"
    __table_args__ = (
        Index("ix_product_packs_variant", "variant_id"),
        Index("uq_product_packs_tenant_barcode", "tenant_id", "barcode", unique=True),
    )

    variant_id: Mapped[uuid.UUID] = mapped_column(
        GUID, ForeignKey("product_variants.id", ondelete="CASCADE"), nullable=False
    )
    #: "Carton", "Pack", "Sack", "Dozen" — what the shop calls it.
    name: Mapped[str] = mapped_column(ShortText, nullable=False)
    #: How many of the product's own unit are in one: 24 pieces, 50 kg.
    units: Mapped[Decimal] = mapped_column(Quantity, nullable=False)
    barcode: Mapped[str | None] = mapped_column(CodeText)
    #: The price of the whole pack; empty means so many times the unit price.
    selling_price: Mapped[Decimal | None] = mapped_column(Money, active_history=True)
    #: What one whole pack last cost to buy, so the next delivery starts from
    #: the carton's own price rather than 24 rounded piece prices.
    purchase_price: Mapped[Decimal | None] = mapped_column(Money)
    sort_order: Mapped[int] = mapped_column(Integer, default=0, nullable=False)

    variant: Mapped[ProductVariant] = relationship(back_populates="packs")

    def price(self) -> Decimal | None:
        """What one whole pack sells for."""
        if self.selling_price is not None:
            return Decimal(self.selling_price)
        if self.variant is None or self.variant.selling_price is None:
            return None
        # Half a santim goes up, as it does on a sale line.
        return (Decimal(self.variant.selling_price) * Decimal(self.units)).quantize(
            Decimal("0.01"), rounding=ROUND_HALF_UP
        )


class ProductRelation(UUIDPrimaryKey, TenantScoped, Base):
    """A product the owner chose to show with another: a charger with a phone.

    One way: shown with ``product_id``.  These come first among a product's
    related products, in the owner's order, before what the shop's customers
    buy with it and the rest of its group (``services/related``).
    """

    __tablename__ = "product_relations"
    __table_args__ = (
        UniqueConstraint("product_id", "related_product_id", name="uq_product_relations_pair"),
    )

    product_id: Mapped[uuid.UUID] = mapped_column(
        GUID, ForeignKey("products.id", ondelete="CASCADE"), nullable=False, index=True
    )
    related_product_id: Mapped[uuid.UUID] = mapped_column(
        GUID, ForeignKey("products.id", ondelete="CASCADE"), nullable=False
    )
    sort_order: Mapped[int] = mapped_column(Integer, default=0, nullable=False)


class PriceChange(UUIDPrimaryKey, TenantScoped, Base):
    """The shop's price of something, changed: what it was and when it changed.

    A sale made on a phone with no connection reaches the server later,
    sometimes after the owner has changed a price.  Judged by today's price,
    it looked like a discount nobody gave, or an overpayment.  With these the
    server can tell which prices were the shop's own while the sale was made.

    Written for every change, from wherever it comes, by the flush hook
    below; ``pack_id`` is empty for the product's own price.
    """

    __tablename__ = "price_changes"
    __table_args__ = (
        Index("ix_price_changes_variant_changed", "variant_id", "changed_at"),
    )

    variant_id: Mapped[uuid.UUID] = mapped_column(
        GUID, ForeignKey("product_variants.id", ondelete="CASCADE"), nullable=False
    )
    pack_id: Mapped[uuid.UUID | None] = mapped_column(
        GUID, ForeignKey("product_packs.id", ondelete="CASCADE")
    )
    old_price: Mapped[Decimal | None] = mapped_column(Money)
    new_price: Mapped[Decimal | None] = mapped_column(Money)
    changed_at: Mapped[datetime] = mapped_column(UTCDateTime, default=utcnow, nullable=False)


def _changed_price(target) -> tuple[bool, Decimal | None, Decimal | None]:
    history = inspect(target).attrs.selling_price.history
    if not history.deleted and not history.added:
        return False, None, None
    old = history.deleted[0] if history.deleted else None
    new = history.added[0] if history.added else None
    same = (old is None and new is None) or (
        old is not None and new is not None and Decimal(old) == Decimal(new)
    )
    return not same, old, new


@event.listens_for(Session, "before_flush")
def _remember_price_changes(session: Session, flush_context, instances) -> None:
    """Keep the price before every change of a product's or a pack's price."""
    now = utcnow()
    for target in list(session.dirty):
        if isinstance(target, ProductVariant):
            changed, old, new = _changed_price(target)
            if changed:
                session.add(
                    PriceChange(
                        tenant_id=target.tenant_id,
                        variant_id=target.id,
                        pack_id=None,
                        old_price=old,
                        new_price=new,
                        changed_at=now,
                    )
                )
        elif isinstance(target, ProductPack):
            changed, old, new = _changed_price(target)
            if changed:
                session.add(
                    PriceChange(
                        tenant_id=target.tenant_id,
                        variant_id=target.variant_id,
                        pack_id=target.id,
                        old_price=old,
                        new_price=new,
                        changed_at=now,
                    )
                )


class PricingRule(UUIDPrimaryKey, Timestamped, TenantScoped, Base):
    """Target-profit rule applied at business, category or product level.

    Resolution order is business default → category rule → product override
    (PRD 8.2).
    """

    __tablename__ = "pricing_rules"
    __table_args__ = (
        Index("ix_pricing_rules_tenant_scope", "tenant_id", "scope"),
        UniqueConstraint(
            "tenant_id", "scope", "category_id", "product_id", name="uq_pricing_rules_scope_target"
        ),
    )

    scope: Mapped[PricingScope] = mapped_column(enum_column(PricingScope), nullable=False)
    category_id: Mapped[uuid.UUID | None] = mapped_column(
        GUID, ForeignKey("categories.id", ondelete="CASCADE")
    )
    product_id: Mapped[uuid.UUID | None] = mapped_column(
        GUID, ForeignKey("products.id", ondelete="CASCADE")
    )
    basis: Mapped[PricingBasis] = mapped_column(
        enum_column(PricingBasis), default=PricingBasis.MARKUP, nullable=False
    )
    #: Fractional rate: 0.25 means 25%.
    rate: Mapped[Decimal] = mapped_column(Percent, nullable=False)
    #: Round suggested prices to this increment, e.g. 0.25 or 1.00.
    rounding_increment: Mapped[Decimal | None] = mapped_column(Money)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, nullable=False)
