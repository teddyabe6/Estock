"""Landed cost, markup/margin and the pricing-rule hierarchy (PRD 8.2).

The interface may call it "target profit", but every calculation here states
which of markup or gross margin it means, and the suggested price is always
shown before anything is saved.
"""

from __future__ import annotations

import uuid
from collections.abc import Sequence
from dataclasses import dataclass
from decimal import ROUND_HALF_UP, Decimal

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.errors import PermissionDenied, ValidationError
from app.core.permissions import Permission
from app.core.tenancy import AuthContext
from app.models.catalogue import (
    PricingBasis,
    PricingRule,
    PricingScope,
    Product,
    ProductVariant,
)

MONEY_QUANT = Decimal("0.01")
ONE = Decimal("1")


def quantize_money(value: Decimal) -> Decimal:
    return Decimal(value).quantize(MONEY_QUANT, rounding=ROUND_HALF_UP)


QUANTITY_QUANT = Decimal("0.001")


def quantize_quantity(value: Decimal) -> Decimal:
    """Quantities hold three decimals: a gram in a kilo, a millilitre in a litre.

    Rounded on the way in, so 50 birr of sugar at 45 a kilo is the 1.111 kg
    that gets stored, and the stock, the money and the receipt all agree.
    """
    return Decimal(value).quantize(QUANTITY_QUANT, rounding=ROUND_HALF_UP)


def normal_tax_rate(variant: ProductVariant | None, shop_default: Decimal | None) -> Decimal:
    """The tax a product is sold with: its own rate, else the shop's default."""
    if variant is not None and variant.tax_rate is not None:
        return Decimal(variant.tax_rate)
    return Decimal(shop_default or 0)


def below_list(list_price: Decimal, unit_price: Decimal, quantity: Decimal) -> Decimal:
    """How much less than the shop's own price a line is charged, before any discount."""
    if list_price <= 0 or unit_price >= list_price:
        return Decimal("0.00")
    return quantize_money((list_price - unit_price) * quantity)


def check_price_allowance(
    ctx: AuthContext,
    variant: ProductVariant,
    *,
    list_price: Decimal,
    unit_price: Decimal,
    quantity: Decimal,
    discount: Decimal,
    tax_rate: Decimal,
    normal_tax: Decimal,
    tax_given: bool,
) -> None:
    """Hold one line to the discount limit: the product's own, else the shop's (PRD 10).

    A price typed below the shop's own is a discount by another name, so what
    a line gives away is the price cut and the discount together, measured
    against the shop's price.  Beyond the product's limit only someone who may
    approve discounts can give it.  A tax rate below the product's own lowers
    what the customer pays just as surely, so it needs the same permission.
    """
    approver = ctx.has(Permission.DISCOUNT_APPROVE)
    if tax_given and tax_rate < normal_tax and not approver:
        raise PermissionDenied(f"Only a manager can lower the tax on {variant.display_name}")

    cap = (
        variant.max_discount_percent
        if variant.max_discount_percent is not None
        else ctx.tenant.max_discount_percent
    )
    if cap is None or approver:
        return
    cut = below_list(list_price, unit_price, quantity)
    given = cut + discount
    base = max(quantize_money(list_price * quantity), quantize_money(unit_price * quantity))
    if given <= 0 or base <= 0:
        return
    applied = given / base
    if applied <= Decimal(cap):
        return
    details = {"variant_id": str(variant.id), "max_discount_percent": str(cap)}
    if cut > 0:
        raise PermissionDenied(
            f"The price of {variant.display_name} is {applied:.0%} below the shop's price, "
            f"more than the {Decimal(cap):.0%} limit; ask a manager to approve it",
            details=details,
        )
    raise PermissionDenied(
        f"Discount of {applied:.0%} exceeds the {Decimal(cap):.0%} limit for "
        f"{variant.display_name}; ask a manager to approve it",
        details=details,
    )


def landed_cost(
    purchase_price: Decimal | None,
    transport_cost: Decimal | None = None,
    other_costs: Decimal | None = None,
) -> Decimal | None:
    """Purchase cost plus the additional costs attributed to one unit."""
    if purchase_price is None:
        return None
    total = Decimal(purchase_price) + Decimal(transport_cost or 0) + Decimal(other_costs or 0)
    return quantize_money(total)


def allocate_shared_cost(
    shared_cost: Decimal,
    line_weights: list[Decimal],
) -> list[Decimal]:
    """Split a shared cost across lines in proportion to their weights.

    ``line_weights`` is line value for ``by_value`` allocation, or line quantity
    for ``by_quantity``.  Rounding differences land on the largest line so the
    parts always sum back to ``shared_cost`` exactly (PRD 8.2).
    """
    shared_cost = Decimal(shared_cost)
    if shared_cost == 0 or not line_weights:
        return [Decimal("0.00") for _ in line_weights]

    total_weight = sum((Decimal(w) for w in line_weights), Decimal("0"))
    if total_weight <= 0:
        # Nothing to weight by: split evenly.
        even = quantize_money(shared_cost / Decimal(len(line_weights)))
        parts = [even for _ in line_weights]
    else:
        parts = [
            quantize_money(shared_cost * Decimal(w) / total_weight) for w in line_weights
        ]

    drift = quantize_money(shared_cost - sum(parts, Decimal("0.00")))
    if drift != 0:
        largest = max(range(len(parts)), key=lambda i: parts[i])
        parts[largest] = quantize_money(parts[largest] + drift)
    return parts


def price_from_markup(cost: Decimal, rate: Decimal) -> Decimal:
    """``price = cost x (1 + rate)``.  A 25% markup on 100 gives 125."""
    if rate < 0:
        raise ValidationError("Markup cannot be negative")
    return quantize_money(Decimal(cost) * (ONE + Decimal(rate)))


def price_from_margin(cost: Decimal, rate: Decimal) -> Decimal:
    """``price = cost / (1 - rate)``.  A 25% gross margin on 100 gives 133.33."""
    rate = Decimal(rate)
    if rate < 0:
        raise ValidationError("Margin cannot be negative")
    if rate >= ONE:
        raise ValidationError("Gross margin must be below 100%")
    return quantize_money(Decimal(cost) / (ONE - rate))


def suggested_price(
    cost: Decimal,
    basis: PricingBasis,
    rate: Decimal,
    rounding_increment: Decimal | None = None,
) -> Decimal:
    price = (
        price_from_markup(cost, rate)
        if basis == PricingBasis.MARKUP
        else price_from_margin(cost, rate)
    )
    return round_to_increment(price, rounding_increment)


def round_to_increment(value: Decimal, increment: Decimal | None) -> Decimal:
    """Round up to a shop-friendly increment, e.g. the nearest 0.25 or 1 Birr."""
    if not increment or Decimal(increment) <= 0:
        return quantize_money(value)
    increment = Decimal(increment)
    steps = (Decimal(value) / increment).quantize(Decimal("1"), rounding=ROUND_HALF_UP)
    return quantize_money(steps * increment)


def margin_percent(price: Decimal, cost: Decimal) -> Decimal | None:
    """Gross margin as a fraction of the selling price."""
    price = Decimal(price)
    if price == 0:
        return None
    return ((price - Decimal(cost)) / price).quantize(Decimal("0.0001"), rounding=ROUND_HALF_UP)


def markup_percent(price: Decimal, cost: Decimal) -> Decimal | None:
    """Markup as a fraction of cost."""
    cost = Decimal(cost)
    if cost == 0:
        return None
    return ((Decimal(price) - cost) / cost).quantize(Decimal("0.0001"), rounding=ROUND_HALF_UP)


@dataclass(slots=True)
class ResolvedPricingRule:
    basis: PricingBasis
    rate: Decimal
    rounding_increment: Decimal | None
    scope: PricingScope
    rule_id: uuid.UUID | None


def active_rules(db: Session, tenant_id: uuid.UUID) -> Sequence[PricingRule]:
    """The shop's price rules, to pick from for as many goods as there are."""
    return db.execute(
        select(PricingRule).where(
            PricingRule.tenant_id == tenant_id,
            PricingRule.is_active.is_(True),
        )
    ).scalars().all()


def pick_rule(
    rules: Sequence[PricingRule],
    *,
    product_id: uuid.UUID | None = None,
    category_id: uuid.UUID | None = None,
) -> PricingRule | None:
    """Most specific active rule wins: product → category → business (PRD 8.2)."""
    by_scope: dict[PricingScope, PricingRule] = {}
    for rule in rules:
        if rule.scope == PricingScope.PRODUCT and rule.product_id == product_id and product_id:
            by_scope[PricingScope.PRODUCT] = rule
        elif rule.scope == PricingScope.CATEGORY and rule.category_id == category_id and category_id:
            by_scope[PricingScope.CATEGORY] = rule
        elif rule.scope == PricingScope.BUSINESS:
            by_scope[PricingScope.BUSINESS] = rule
    for scope in (PricingScope.PRODUCT, PricingScope.CATEGORY, PricingScope.BUSINESS):
        if scope in by_scope:
            return by_scope[scope]
    return None


def resolve_pricing_rule(
    db: Session,
    tenant_id: uuid.UUID,
    *,
    product: Product | None = None,
    category_id: uuid.UUID | None = None,
) -> ResolvedPricingRule | None:
    """The rule one product's price is suggested by, as numbers."""
    if category_id is None and product is not None:
        category_id = product.category_id
    rule = pick_rule(
        active_rules(db, tenant_id),
        product_id=product.id if product else None,
        category_id=category_id,
    )
    if rule is None:
        return None
    return ResolvedPricingRule(
        basis=rule.basis,
        rate=Decimal(rule.rate),
        rounding_increment=(
            Decimal(rule.rounding_increment) if rule.rounding_increment else None
        ),
        scope=rule.scope,
        rule_id=rule.id,
    )


def suggest_price_for_variant(
    db: Session, tenant_id: uuid.UUID, variant: ProductVariant
) -> tuple[Decimal | None, ResolvedPricingRule | None]:
    """Suggested selling price for a variant, or ``None`` when cost is unknown."""
    cost = variant.cost_for_valuation
    if cost is None:
        return None, None
    rule = resolve_pricing_rule(db, tenant_id, product=variant.product)
    if rule is None:
        return None, None
    return suggested_price(cost, rule.basis, rule.rate, rule.rounding_increment), rule
