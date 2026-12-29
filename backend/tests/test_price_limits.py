"""A price typed below the shop's own is a discount by another name (PRD 10).

The product's discount limit used to look only at the discount box, so a
price typed lower slipped past it — at the till through the API, and in the
proforma editor, whose price then carried into the sale.  Now the price cut
and the discount count together, against the shop's price; a lower tax needs
the same permission; and every line below the shop's price or tax is written
to the activity log.
"""

from __future__ import annotations

from decimal import Decimal

import pytest

from app.core.audit import AuditAction
from app.core.errors import PermissionDenied
from app.models.access import RoleName
from app.models.platform import AuditEvent
from app.models.sales import PaymentMethod
from app.services.catalogue import PackInput
from app.services.commerce import (
    QuotationInput,
    QuotationLineInput,
    convert_to_sale,
    create_quotation,
    update_quotation,
)
from app.services.sales import PaymentInput, SaleInput, SaleLineInput, create_sale


def _capped(business, name="Capped", price="100.00", cap="0.10", **kwargs):
    product = business.add_product(name, selling_price=price, opening_stock="50", **kwargs)
    product.default_variant.max_discount_percent = Decimal(cap) if cap is not None else None
    business.db.flush()
    return product


def _sale(ctx, business, product, *, paid=None, pack=None, **line):
    line.setdefault("quantity", Decimal("1"))
    return create_sale(
        business.db,
        ctx,
        SaleInput(
            lines=[
                SaleLineInput(
                    variant_id=product.default_variant.id,
                    pack_id=pack.id if pack is not None else None,
                    **line,
                )
            ],
            payments=(
                [PaymentInput(method=PaymentMethod.CASH, amount=Decimal(paid))] if paid else []
            ),
        ),
    )


def _logged(business, action) -> list[AuditEvent]:
    return (
        business.db.query(AuditEvent)
        .filter(AuditEvent.tenant_id == business.tenant.id, AuditEvent.action == action)
        .all()
    )


def _salesperson(business):
    return business.add_user(RoleName.SALESPERSON)[1]


# --------------------------------------------------------------------------- #
# At the till
# --------------------------------------------------------------------------- #


def test_a_price_typed_below_the_limit_needs_a_manager(business):
    product = _capped(business)
    salesperson = _salesperson(business)

    with pytest.raises(PermissionDenied, match="20% below the shop's price"):
        _sale(salesperson, business, product, unit_price=Decimal("80"), paid="80")

    # The owner may approve it, and the sale says who did.
    sale = _sale(business.ctx, business, product, unit_price=Decimal("80"), paid="80").sale
    assert sale.total_amount == Decimal("80.00")
    assert sale.lines[0].discount_approved_by_id == business.owner.id


def test_a_price_within_the_limit_goes_through_and_is_logged(business):
    product = _capped(business)
    salesperson = _salesperson(business)

    sale = _sale(salesperson, business, product, unit_price=Decimal("95"), paid="95").sale

    assert sale.lines[0].unit_price == Decimal("95.00")
    (event,) = _logged(business, AuditAction.SOLD_BELOW_PRICE)
    assert event.entity_id == sale.id
    assert event.actor_user_id == salesperson.user_id
    assert "Capped" in event.summary
    assert '"shop_price": "100.00"' in event.payload_json
    assert '"sold_at_price": "95"' in event.payload_json


def test_a_price_cut_and_a_discount_count_together(business):
    product = _capped(business)
    salesperson = _salesperson(business)

    # 5 off the price and 6 off in the discount box: 11% of 100, over 10%.
    with pytest.raises(PermissionDenied, match="11% below the shop's price"):
        _sale(
            salesperson,
            business,
            product,
            unit_price=Decimal("95"),
            discount_amount=Decimal("6"),
            paid="89",
        )


def test_the_discount_box_alone_keeps_its_own_words(business):
    product = _capped(business)
    with pytest.raises(PermissionDenied, match="Discount of 20% exceeds the 10% limit"):
        _sale(
            _salesperson(business),
            business,
            product,
            discount_percent=Decimal("0.20"),
            paid="80",
        )


def test_a_price_above_the_shops_is_not_a_discount(business):
    product = _capped(business)
    sale = _sale(
        _salesperson(business),
        business,
        product,
        unit_price=Decimal("120"),
        discount_amount=Decimal("10"),
        paid="110",
    ).sale
    assert sale.total_amount == Decimal("110.00")
    assert _logged(business, AuditAction.SOLD_BELOW_PRICE) == []


def test_a_product_without_a_limit_is_only_logged(business):
    product = _capped(business, cap=None)
    _sale(_salesperson(business), business, product, unit_price=Decimal("10"), paid="10")
    assert len(_logged(business, AuditAction.SOLD_BELOW_PRICE)) == 1


def test_a_pack_is_held_to_the_packs_own_price(business):
    product = _capped(
        business,
        name="Soap",
        price="25.00",
        packs=[PackInput(name="Carton", units=Decimal("12"), selling_price=Decimal("280"))],
    )
    carton = product.default_variant.packs[0]
    salesperson = _salesperson(business)

    # 250 for a carton that is 280 is 11% off: over the limit.
    with pytest.raises(PermissionDenied, match="11% below the shop's price"):
        _sale(salesperson, business, product, pack=carton, unit_price=Decimal("250"), paid="250")

    # 270 is under 4% off the carton's price, though it is below twelve bars at 25.
    sale = _sale(
        salesperson, business, product, pack=carton, unit_price=Decimal("270"), paid="270"
    ).sale
    assert sale.lines[0].pack_name == "Carton"


def test_lowering_the_tax_needs_a_manager(business):
    business.tenant.default_tax_rate = Decimal("0.15")
    product = _capped(business, cap=None)
    salesperson = _salesperson(business)

    with pytest.raises(PermissionDenied, match="Only a manager can lower the tax on Capped"):
        _sale(salesperson, business, product, tax_rate=Decimal("0"), paid="100")

    # The usual rate, or more, needs nobody; the owner may lower it.
    _sale(salesperson, business, product, tax_rate=Decimal("0.15"), paid="115")
    sale = _sale(business.ctx, business, product, tax_rate=Decimal("0"), paid="100").sale
    assert sale.tax_total == Decimal("0.00")
    (event,) = _logged(business, AuditAction.SOLD_BELOW_PRICE)
    assert event.entity_id == sale.id


def test_the_api_refuses_it_in_amharic_too(client, business):
    product = _capped(business)
    user, _ = business.add_user(RoleName.SALESPERSON)
    body = {
        "lines": [
            {"variant_id": str(product.default_variant.id), "quantity": "1", "unit_price": "50"}
        ],
        "payments": [{"method": "cash", "amount": "50"}],
    }
    english = client.post("/api/v1/sales", json=body, headers=business.headers(user))
    assert english.status_code == 403
    assert "50% below the shop's price" in english.json()["message"]

    amharic = client.post(
        "/api/v1/sales", json=body, headers={**business.headers(user), "Accept-Language": "am"}
    )
    assert amharic.json()["message"].startswith("Capped፦ ዋጋው ከሱቁ ዋጋ በ50% ቀንሷል")


# --------------------------------------------------------------------------- #
# On a proforma, and when it becomes a sale
# --------------------------------------------------------------------------- #


def _proforma(ctx, business, product, **line):
    line.setdefault("quantity", Decimal("2"))
    return create_quotation(
        business.db,
        ctx,
        QuotationInput(
            customer_name="Selam Trading",
            customer_phone="0911000222",
            lines=[QuotationLineInput(variant_id=product.default_variant.id, **line)],
        ),
    )


def _convert(ctx, business, quotation, paid):
    return convert_to_sale(
        business.db,
        ctx,
        quotation.id,
        payments=[PaymentInput(method=PaymentMethod.CASH, amount=Decimal(paid))],
    )


def test_a_proforma_priced_below_the_limit_needs_a_manager(business):
    product = _capped(business)
    salesperson = _salesperson(business)

    with pytest.raises(PermissionDenied, match="20% below the shop's price"):
        _proforma(salesperson, business, product, unit_price=Decimal("80"))

    quotation = _proforma(salesperson, business, product, unit_price=Decimal("95"))
    assert quotation.lines[0].list_price == Decimal("100.00")
    (event,) = _logged(business, AuditAction.QUOTED_BELOW_PRICE)
    assert event.entity_id == quotation.id


def test_a_price_a_manager_agreed_is_honoured_when_a_salesperson_sells_it(business):
    product = _capped(business)
    quotation = _proforma(business.ctx, business, product, unit_price=Decimal("70"))

    # The price goes up after the customer was promised 70.
    product.default_variant.selling_price = Decimal("120")
    business.db.flush()

    result = _convert(_salesperson(business), business, quotation, paid="140")
    line = result.sale.lines[0]
    assert line.unit_price == Decimal("70.00")
    assert result.sale.total_amount == Decimal("140.00")
    sold = _logged(business, AuditAction.SOLD_BELOW_PRICE)
    assert len(sold) == 1 and '"from_proforma": true' in sold[0].payload_json


def test_a_salesperson_can_edit_around_an_agreed_price_but_not_lower_it(business):
    product = _capped(business)
    quotation = _proforma(business.ctx, business, product, unit_price=Decimal("70"))
    salesperson = _salesperson(business)
    variant_id = product.default_variant.id

    # More of the same at the agreed price: no manager needed.
    update_quotation(
        business.db,
        salesperson,
        quotation.id,
        lines=[QuotationLineInput(variant_id=variant_id, quantity=Decimal("5"), unit_price=Decimal("70"))],
        fields={"delivery_location": "Bole"},
    )
    assert quotation.lines[0].quantity == Decimal("5")
    assert quotation.lines[0].list_price == Decimal("100.00")

    # Lower still, or a discount on top, is a new price.
    for lower in (
        QuotationLineInput(variant_id=variant_id, quantity=Decimal("5"), unit_price=Decimal("65")),
        QuotationLineInput(
            variant_id=variant_id,
            quantity=Decimal("5"),
            unit_price=Decimal("70"),
            discount_amount=Decimal("10"),
        ),
    ):
        with pytest.raises(PermissionDenied, match="ask a manager"):
            update_quotation(business.db, salesperson, quotation.id, lines=[lower])


def test_a_proforma_from_before_the_check_is_checked_when_it_is_sold(business):
    product = _capped(business)
    quotation = _proforma(business.ctx, business, product, unit_price=Decimal("70"))
    quotation.lines[0].list_price = None  # as every line saved before this change
    business.db.flush()

    with pytest.raises(PermissionDenied, match="30% below the shop's price"):
        _convert(_salesperson(business), business, quotation, paid="140")

    result = _convert(business.ctx, business, quotation, paid="140")
    assert result.sale.total_amount == Decimal("140.00")


def test_a_proforma_carries_the_shops_own_tax(business):
    business.tenant.default_tax_rate = Decimal("0.15")
    own_rate = business.add_product("Own rate", selling_price="100", opening_stock="5")
    own_rate.default_variant.tax_rate = Decimal("0.02")
    shop_rate = business.add_product("Shop rate", selling_price="100", opening_stock="5")
    business.db.flush()

    quotation = create_quotation(
        business.db,
        business.ctx,
        QuotationInput(
            customer_name="Tax Check",
            lines=[
                QuotationLineInput(variant_id=own_rate.default_variant.id),
                QuotationLineInput(variant_id=shop_rate.default_variant.id),
            ],
        ),
    )
    rates = {line.description: line.tax_rate for line in quotation.lines}
    assert rates == {"Own rate": Decimal("0.02"), "Shop rate": Decimal("0.15")}
    assert quotation.total_amount == Decimal("217.00")


def test_a_customers_request_is_priced_and_checked_from_the_catalogue(client, business):
    from tests.test_storefront import basket_request, publish

    store = publish(business)
    product = _capped(business, is_published=True)
    response = basket_request(
        client, store, [{"variant_id": str(product.default_variant.id), "quantity": "3"}]
    )
    assert response.status_code in (200, 201), response.text

    from app.models.commerce import QuotationLine

    line = business.db.query(QuotationLine).one()
    assert line.unit_price == Decimal("100.00")
    assert line.list_price == Decimal("100.00")


# --------------------------------------------------------------------------- #
# The shop's own limit, set by the owner
# --------------------------------------------------------------------------- #


def test_the_shops_limit_holds_where_a_product_has_none(business):
    business.tenant.max_discount_percent = Decimal("0.10")
    product = _capped(business, cap=None)
    salesperson = _salesperson(business)

    with pytest.raises(PermissionDenied, match="20% below the shop's price"):
        _sale(salesperson, business, product, unit_price=Decimal("80"), paid="80")
    with pytest.raises(PermissionDenied, match="Discount of 15% exceeds the 10% limit"):
        _sale(salesperson, business, product, discount_percent=Decimal("0.15"), paid="85")

    _sale(salesperson, business, product, discount_percent=Decimal("0.10"), paid="90")
    _sale(business.ctx, business, product, unit_price=Decimal("50"), paid="50")


def test_a_products_own_limit_wins_over_the_shops(business):
    business.tenant.max_discount_percent = Decimal("0.10")
    generous = _capped(business, name="Generous", cap="0.30")
    strict = _capped(business, name="Strict", cap="0")
    salesperson = _salesperson(business)

    _sale(salesperson, business, generous, unit_price=Decimal("75"), paid="75")
    with pytest.raises(PermissionDenied, match="ask a manager"):
        _sale(salesperson, business, strict, discount_amount=Decimal("1"), paid="99")


def test_the_owner_sets_the_shops_limit_and_it_is_logged(client, business):
    changed = client.patch(
        "/api/v1/business", json={"max_discount_percent": "0.10"}, headers=business.headers()
    )
    assert changed.status_code == 200, changed.text
    assert Decimal(changed.json()["max_discount_percent"]) == Decimal("0.10")
    (event,) = _logged(business, AuditAction.DISCOUNT_LIMIT_CHANGED)
    assert event.summary == "Most discount staff can give: no limit → 10%"

    # A form that saves every field sends it unchanged: nothing new is logged.
    client.patch(
        "/api/v1/business",
        json={"name": "Merkato Wholesale", "max_discount_percent": "0.1"},
        headers=business.headers(),
    ).raise_for_status()
    assert len(_logged(business, AuditAction.DISCOUNT_LIMIT_CHANGED)) == 1

    cleared = client.patch(
        "/api/v1/business", json={"max_discount_percent": None}, headers=business.headers()
    )
    assert cleared.json()["max_discount_percent"] is None
    assert _logged(business, AuditAction.DISCOUNT_LIMIT_CHANGED)[-1].summary.endswith(
        "10% → no limit"
    )


def test_only_the_owner_moves_the_limit(client, business):
    manager, _ = business.add_user(RoleName.MANAGER)
    response = client.patch(
        "/api/v1/business", json={"max_discount_percent": "0.50"}, headers=business.headers(manager)
    )
    assert response.status_code == 403
    assert business.tenant.max_discount_percent is None
