"""Product, variant, category and pricing schemas."""

from __future__ import annotations

import uuid
from decimal import Decimal

from pydantic import BaseModel, Field, model_validator

from app.models.catalogue import PricingBasis, PricingScope
from app.schemas.common import Schema


class CategoryIn(BaseModel):
    name: str = Field(min_length=1, max_length=120)
    parent_id: uuid.UUID | None = None
    description: str | None = None


class CategoryUpdate(BaseModel):
    """A new name for a product group: only what is sent changes."""

    name: str | None = Field(None, min_length=1, max_length=120)
    description: str | None = None


class CategoryOut(Schema):
    id: uuid.UUID
    name: str
    parent_id: uuid.UUID | None = None
    is_active: bool = True
    #: How many products are in it, so a client can say what removing it does.
    product_count: int = 0


class PackIn(BaseModel):
    """A pack the product also comes in: a carton of 24, a sack of 50 kg.

    Stock stays counted in the product's own unit; a pack is so many of it.
    Sending a product's packs replaces them all: an ``id`` keeps that pack,
    one without is added, and one left out is taken away.  Sales already made
    in a pack keep its name and size, so taking one away rewrites nothing.
    """

    id: uuid.UUID | None = None
    #: "Carton", "Pack", "Sack", "Dozen" — what the shop calls it.
    name: str = Field(min_length=1, max_length=120)
    #: How many of the product's own unit are in one: 24, or 50 for 50 kg.
    units: Decimal = Field(gt=0, max_digits=14, decimal_places=3)
    barcode: str | None = Field(None, max_length=64)
    #: The whole pack's price; empty sells it for its pieces' price.
    selling_price: Decimal | None = Field(None, ge=0)


class PackOut(BaseModel):
    id: uuid.UUID
    name: str
    units: Decimal
    barcode: str | None = None
    #: The whole pack's own price, when it has one.
    selling_price: Decimal | None = None
    #: What one whole pack sells for: its own price, else its pieces'.
    price: Decimal | None = None
    #: What one whole pack last cost to buy; for users holding cost:view.
    purchase_price: Decimal | None = None


class VariantIn(BaseModel):
    name: str | None = Field(None, max_length=120)
    attributes: dict[str, str] | None = None
    sku: str | None = Field(None, max_length=64)
    barcode: str | None = Field(None, max_length=64)
    purchase_price: Decimal | None = Field(None, ge=0)
    transport_cost: Decimal | None = Field(None, ge=0)
    other_costs: Decimal | None = Field(None, ge=0)
    selling_price: Decimal | None = Field(None, ge=0)
    tax_rate: Decimal | None = Field(None, ge=0, le=1)
    max_discount_percent: Decimal | None = Field(None, ge=0, le=1)
    min_stock: Decimal | None = Field(None, ge=0)
    reorder_level: Decimal | None = Field(None, ge=0)
    opening_stock: Decimal | None = None
    packs: list[PackIn] = []


class ProductIn(BaseModel):
    """Only ``name`` is required; everything else is progressive disclosure."""

    name: str = Field(min_length=1, max_length=120)
    #: The name in Amharic, searched alongside the name.
    local_name: str | None = Field(None, max_length=120)
    sku: str | None = Field(None, max_length=64)
    barcode: str | None = Field(None, max_length=64)
    description: str | None = None
    brand: str | None = Field(None, max_length=120)
    unit_of_measure: str = "pcs"
    category_id: uuid.UUID | None = None
    category_name: str | None = Field(None, max_length=120)
    preferred_supplier_id: uuid.UUID | None = None
    track_stock: bool = True
    #: Shown online unless sent as false: in the shop's own online shop, and
    #: on the marketplace while the shop is on it.
    is_published: bool = True
    online_description: str | None = None

    purchase_price: Decimal | None = Field(None, ge=0)
    transport_cost: Decimal | None = Field(None, ge=0)
    other_costs: Decimal | None = Field(None, ge=0)
    selling_price: Decimal | None = Field(None, ge=0)
    opening_stock: Decimal | None = None
    min_stock: Decimal | None = Field(None, ge=0)
    reorder_level: Decimal | None = Field(None, ge=0)
    branch_id: uuid.UUID | None = None
    location_id: uuid.UUID | None = None
    #: The packs a simple product comes in; a product with variants gives
    #: each variant its own.
    packs: list[PackIn] = []

    variants: list[VariantIn] = []

    @model_validator(mode="after")
    def _no_conflicting_category(self):
        if self.category_id is not None and self.category_name:
            raise ValueError("Give a category id or a category name, not both")
        return self


class ProductUpdate(BaseModel):
    name: str | None = Field(None, min_length=1, max_length=120)
    local_name: str | None = Field(None, max_length=120)
    sku: str | None = Field(None, max_length=64)
    #: For a simple product this is its one variant's barcode.
    barcode: str | None = Field(None, max_length=64)
    description: str | None = None
    brand: str | None = None
    unit_of_measure: str | None = None
    category_id: uuid.UUID | None = None
    category_name: str | None = None
    preferred_supplier_id: uuid.UUID | None = None
    is_active: bool | None = None
    is_published: bool | None = None
    on_marketplace: bool | None = None
    online_description: str | None = None
    track_stock: bool | None = None
    #: For a simple product, its one variant's packs, all of them.
    packs: list[PackIn] | None = None


class VariantUpdate(BaseModel):
    name: str | None = None
    sku: str | None = None
    barcode: str | None = None
    purchase_price: Decimal | None = Field(None, ge=0)
    transport_cost: Decimal | None = Field(None, ge=0)
    other_costs: Decimal | None = Field(None, ge=0)
    selling_price: Decimal | None = Field(None, ge=0)
    tax_rate: Decimal | None = Field(None, ge=0, le=1)
    max_discount_percent: Decimal | None = Field(None, ge=0, le=1)
    min_stock: Decimal | None = Field(None, ge=0)
    reorder_level: Decimal | None = Field(None, ge=0)
    is_active: bool | None = None
    #: All of the variant's packs; see PackIn.
    packs: list[PackIn] | None = None


class VariantOut(BaseModel):
    id: uuid.UUID
    product_id: uuid.UUID | None = None
    #: The product's name, and the name to show on a sales line (variant label included).
    product_name: str | None = None
    display_name: str | None = None
    #: The product's own unit — pcs, kg — so a scan can say "1.5 kg".
    unit_of_measure: str | None = None
    name: str | None = None
    sku: str | None = None
    barcode: str | None = None
    is_default: bool = True
    selling_price: Decimal | None = None
    tax_rate: Decimal | None = None
    min_stock: Decimal | None = None
    reorder_level: Decimal | None = None
    quantity_on_hand: Decimal | None = None
    # Cost fields are present only for users holding cost:view (PRD 8.2).
    purchase_price: Decimal | None = None
    transport_cost: Decimal | None = None
    other_costs: Decimal | None = None
    landed_cost: Decimal | None = None
    average_cost: Decimal | None = None
    #: The packs it also comes in, smallest first.
    packs: list[PackOut] = []
    #: The pack a barcode lookup found, when the code scanned was a pack's.
    pack: PackOut | None = None


class ProductOut(BaseModel):
    id: uuid.UUID
    name: str
    local_name: str | None = None
    sku: str | None = None
    description: str | None = None
    brand: str | None = None
    unit_of_measure: str = "pcs"
    category_id: uuid.UUID | None = None
    category_name: str | None = None
    is_active: bool = True
    #: On this shop's own storefront.
    is_published: bool = False
    #: On the central marketplace, beside other shops'.
    on_marketplace: bool = False
    track_stock: bool = True
    image_asset_id: uuid.UUID | None = None
    image_url: str | None = None
    variants: list[VariantOut] = []
    quantity_on_hand: Decimal | None = None
    stock_status: str | None = None
    #: What goes with it (``services/related``), best first; only when the
    #: list was asked for them, as a till that shows them does.
    related_ids: list[uuid.UUID] | None = None


class RelatedPicksIn(BaseModel):
    """The products an owner chooses to show with one, in their order."""

    product_ids: list[uuid.UUID] = Field(default_factory=list, max_length=20)


class PricingRuleIn(BaseModel):
    scope: PricingScope
    basis: PricingBasis = PricingBasis.MARKUP
    #: Fractional rate: 0.25 means 25%.
    rate: Decimal = Field(ge=0, lt=10)
    category_id: uuid.UUID | None = None
    product_id: uuid.UUID | None = None
    rounding_increment: Decimal | None = Field(None, ge=0)

    @model_validator(mode="after")
    def _scope_target(self):
        if self.scope == PricingScope.CATEGORY and self.category_id is None:
            raise ValueError("A category rule needs a category")
        if self.scope == PricingScope.PRODUCT and self.product_id is None:
            raise ValueError("A product rule needs a product")
        if self.basis == PricingBasis.MARGIN and self.rate >= 1:
            raise ValueError("Gross margin must be below 100%")
        return self


class PricingRuleOut(Schema):
    id: uuid.UUID
    scope: PricingScope
    basis: PricingBasis
    rate: Decimal
    category_id: uuid.UUID | None = None
    product_id: uuid.UUID | None = None
    rounding_increment: Decimal | None = None
    is_active: bool = True


class PriceSuggestion(BaseModel):
    """Always shown before a price is saved (PRD 8.2)."""

    cost: Decimal
    basis: PricingBasis
    rate: Decimal
    suggested_price: Decimal
    applied_scope: PricingScope | None = None
    explanation: str
