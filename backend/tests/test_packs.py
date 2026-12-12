"""Packs and measured units: buy by the carton, sell by the piece (PRD 8, 10).

A shop buys soap by the carton of 24 and sells it a bar at a time, or the
whole carton to a trader; it buys sugar by the 50 kg sack and sells it by the
kilo, or 50 birr's worth.  The design these tests pin:

* Stock is always counted in the product's own unit — pieces, kg, litres,
  metres.  A pack is just so many of it.
* A sale or purchase line keeps what was agreed — 2 cartons at 550 — with the
  pack's name and size, and stock moves by the pieces in it.
* Cost on the stock ledger is per piece; cost on a line is per what the line
  counts, so quantity × unit cost is the line's cost either way.
* A pack may have a barcode of its own, unique across products and packs, and
  scanning it finds the product with the pack.
* Part of a pack can come back: six bars out of a carton, at six 24ths of
  the carton's price, and the last return of a line takes exactly what is left.
"""

from __future__ import annotations

from decimal import Decimal

import pytest

from app.core.errors import ValidationError
from app.core.permissions import RoleName
from app.models.sales import PaymentMethod
from app.services.catalogue import PackInput
from app.services.inventory import get_balance
from app.services.purchasing import PurchaseInput, PurchaseLineInput, receive_purchase
from app.services.reports import product_performance, range_for
from app.services.sales import (
    PaymentInput,
    ReturnLineInput,
    SaleInput,
    SaleLineInput,
    SaleReturnInput,
    create_sale,
    create_sale_return,
    returnable,
    void_sale,
)


def _soap(business, *, carton_price=None, opening="0", **kwargs):
    """Bars of soap at 25 a bar, in cartons of 24 with a code of their own."""
    return business.add_product(
        "Soap",
        selling_price="25.00",
        purchase_price=None,
        opening_stock=opening,
        barcode="BAR-1",
        packs=[
            PackInput(
                name="Carton",
                units=Decimal("24"),
                barcode="CARTON-24",
                selling_price=Decimal(carton_price) if carton_price else None,
            )
        ],
        **kwargs,
    )


def _carton(product):
    return product.default_variant.packs[0]


def _on_hand(business, product) -> Decimal:
    return get_balance(
        business.db, business.tenant.id, product.default_variant.id, business.location.id
    )


def _sell(business, lines):
    """Lines are (product, quantity, pack), each at its list price, paid in cash."""
    total = Decimal("0")
    sale_lines = []
    for product, quantity, pack in lines:
        price = pack.price() if pack is not None else product.default_variant.selling_price
        total += (Decimal(price) * Decimal(quantity)).quantize(Decimal("0.01"))
        sale_lines.append(
            SaleLineInput(
                variant_id=product.default_variant.id,
                quantity=Decimal(quantity),
                pack_id=pack.id if pack is not None else None,
            )
        )
    return create_sale(
        business.db,
        business.ctx,
        SaleInput(
            lines=sale_lines,
            payments=[PaymentInput(method=PaymentMethod.CASH, amount=total)],
        ),
    ).sale


def _receive(business, product, quantity, unit_cost, pack=None, **kwargs):
    return receive_purchase(
        business.db,
        business.ctx,
        PurchaseInput(
            lines=[
                PurchaseLineInput(
                    variant_id=product.default_variant.id,
                    quantity=Decimal(quantity),
                    unit_cost=Decimal(unit_cost),
                    pack_id=pack.id if pack is not None else None,
                )
            ],
            **kwargs,
        ),
    ).purchase


# --------------------------------------------------------------------------- #
# The product and its packs
# --------------------------------------------------------------------------- #


def test_a_product_lists_its_packs_smallest_first_with_their_prices(client, business):
    created = client.post(
        "/api/v1/products",
        json={
            "name": "Soap",
            "selling_price": "25.00",
            "barcode": "BAR-1",
            "packs": [
                {"name": "Carton", "units": "24", "barcode": "CARTON-24", "selling_price": "550"},
                {"name": "Half carton", "units": "12"},
            ],
        },
        headers=business.headers(),
    )
    assert created.status_code == 201, created.text
    packs = created.json()["variants"][0]["packs"]
    assert [(p["name"], Decimal(p["units"])) for p in packs] == [
        ("Half carton", Decimal("12")),
        ("Carton", Decimal("24")),
    ]
    # Its own price where it has one, else its pieces' price.
    assert Decimal(packs[0]["price"]) == Decimal("300.00")
    assert packs[0]["selling_price"] is None
    assert Decimal(packs[1]["price"]) == Decimal("550.00")


def test_sending_the_packs_again_keeps_the_ones_named_and_drops_the_rest(client, business):
    soap = _soap(business)
    carton = _carton(soap)
    changed = client.patch(
        f"/api/v1/products/{soap.id}",
        json={
            "packs": [
                # The carton's code moves to a new box of 6 in the same breath.
                {"id": str(carton.id), "name": "Carton", "units": "24", "barcode": "CARTON-NEW"},
                {"name": "Box", "units": "6", "barcode": "CARTON-24"},
            ]
        },
        headers=business.headers(),
    )
    assert changed.status_code == 200, changed.text
    packs = changed.json()["variants"][0]["packs"]
    assert [(p["name"], p["barcode"]) for p in packs] == [
        ("Box", "CARTON-24"),
        ("Carton", "CARTON-NEW"),
    ]
    assert packs[1]["id"] == str(carton.id)

    cleared = client.patch(
        f"/api/v1/products/{soap.id}", json={"packs": []}, headers=business.headers()
    )
    assert cleared.json()["variants"][0]["packs"] == []


def test_a_pack_needs_a_name_and_a_size(client, business):
    soap = _soap(business)
    for pack, status in (
        ({"name": " ", "units": "24"}, 422),
        ({"name": "Carton", "units": "0"}, 422),
        ({"name": "Carton", "units": "1.2345"}, 422),
    ):
        response = client.patch(
            f"/api/v1/products/{soap.id}", json={"packs": [pack]}, headers=business.headers()
        )
        assert response.status_code == status, (pack, response.text)

    twice = client.patch(
        f"/api/v1/products/{soap.id}",
        json={"packs": [{"name": "Carton", "units": "24"}, {"name": "carton", "units": "12"}]},
        headers=business.headers(),
    )
    assert twice.status_code == 422
    assert "two packs called" in twice.json()["message"]


def test_a_barcode_finds_one_thing_only(client, business):
    _soap(business)
    oil = business.add_product("Oil", barcode="OIL-1")

    # A pack may not take a product's code, nor another pack's.
    for code in ("OIL-1", "CARTON-24", "BAR-1"):
        response = client.patch(
            f"/api/v1/products/{oil.id}",
            json={"packs": [{"name": "Carton", "units": "12", "barcode": code}]},
            headers=business.headers(),
        )
        assert response.status_code == 409, (code, response.text)

    # Nor may a product take a pack's.
    taken = client.patch(
        f"/api/v1/products/{oil.id}", json={"barcode": "CARTON-24"}, headers=business.headers()
    )
    assert taken.status_code == 409
    assert "pack of Soap" in taken.json()["message"]

    # Two packs of one product may not share one either.
    both = client.patch(
        f"/api/v1/products/{oil.id}",
        json={
            "packs": [
                {"name": "Carton", "units": "12", "barcode": "OIL-C"},
                {"name": "Crate", "units": "24", "barcode": "OIL-C"},
            ]
        },
        headers=business.headers(),
    )
    assert both.status_code == 409


def test_another_business_may_use_the_same_pack_code(business, other_business):
    _soap(business)
    _soap(other_business)  # no clash: codes are unique inside a business


def test_scanning_a_carton_finds_the_product_and_the_carton(client, business):
    soap = _soap(business, carton_price="550")
    carton = client.get(
        "/api/v1/products/lookup/barcode/CARTON-24", headers=business.headers()
    ).json()
    assert carton["id"] == str(soap.default_variant.id)
    assert carton["pack"]["name"] == "Carton"
    assert carton["unit_of_measure"] == "pcs"
    assert Decimal(carton["pack"]["price"]) == Decimal("550.00")

    bar = client.get("/api/v1/products/lookup/barcode/BAR-1", headers=business.headers()).json()
    assert bar["id"] == str(soap.default_variant.id)
    assert bar["pack"] is None
    assert len(bar["packs"]) == 1


def test_what_a_carton_cost_is_shown_only_to_who_may_see_costs(client, business):
    soap = _soap(business)
    _receive(business, soap, "1", "480", pack=_carton(soap))
    seller, _ = business.add_user(RoleName.SALESPERSON)

    owner_view = client.get(f"/api/v1/products/{soap.id}", headers=business.headers()).json()
    assert Decimal(owner_view["variants"][0]["packs"][0]["purchase_price"]) == Decimal("480.00")
    seller_view = client.get(
        f"/api/v1/products/{soap.id}", headers=business.headers(seller)
    ).json()
    assert seller_view["variants"][0]["packs"][0]["purchase_price"] is None


# --------------------------------------------------------------------------- #
# Buying in packs
# --------------------------------------------------------------------------- #


def test_buying_cartons_adds_their_pieces_at_a_piece_cost(business):
    soap = _soap(business)
    carton = _carton(soap)

    purchase = _receive(
        business, soap, "2", "480", pack=carton,
        transport_cost=Decimal("48"), cost_allocation_method="by_quantity",
    )

    line = purchase.lines[0]
    assert (line.quantity, line.pack_name, line.units_per_pack) == (2, "Carton", 24)
    assert line.base_quantity == 48
    assert line.line_total == Decimal("1008.00")
    assert _on_hand(business, soap) == 48

    variant = soap.default_variant
    # 480 a carton is 20 a bar; the 48 birr of transport is 1 a bar on top.
    assert variant.purchase_price == Decimal("20.00")
    assert variant.transport_cost == Decimal("1.00")
    assert variant.average_cost == Decimal("21.00")
    # And the next carton starts from what this one cost, not 24 × 20.00.
    assert carton.purchase_price == Decimal("480.00")


def test_transport_is_shared_by_pieces_not_by_cartons(business):
    soap = _soap(business)
    oil = business.add_product("Oil", selling_price="200", purchase_price=None, opening_stock="0")
    receive_purchase(
        business.db,
        business.ctx,
        PurchaseInput(
            lines=[
                # One carton of 24 bars, and 24 single bottles: the same count.
                PurchaseLineInput(
                    variant_id=soap.default_variant.id,
                    quantity=Decimal("1"),
                    unit_cost=Decimal("480"),
                    pack_id=_carton(soap).id,
                ),
                PurchaseLineInput(
                    variant_id=oil.default_variant.id,
                    quantity=Decimal("24"),
                    unit_cost=Decimal("150"),
                ),
            ],
            transport_cost=Decimal("96"),
            cost_allocation_method="by_quantity",
        ),
    )
    assert soap.default_variant.transport_cost == Decimal("2.00")
    assert oil.default_variant.transport_cost == Decimal("2.00")


def test_a_pack_must_belong_to_the_product(business):
    soap = _soap(business)
    oil = business.add_product("Oil")
    with pytest.raises(ValidationError) as caught:
        _receive(business, oil, "1", "100", pack=_carton(soap))
    assert caught.value.code == "pack_not_found"
    with pytest.raises(ValidationError):
        _sell(business, [(oil, "1", _carton(soap))])


# --------------------------------------------------------------------------- #
# Selling single pieces, whole packs, and by weight
# --------------------------------------------------------------------------- #


def test_selling_single_bars_and_a_whole_carton(business):
    soap = _soap(business, carton_price="550")
    _receive(business, soap, "2", "480", pack=_carton(soap))

    sale = _sell(business, [(soap, "3", None), (soap, "1", _carton(soap))])

    bars, carton = sale.lines
    assert (bars.quantity, bars.pack_name, bars.units_per_pack) == (3, None, 1)
    assert bars.line_total == Decimal("75.00")
    assert (carton.quantity, carton.pack_name, carton.units_per_pack) == (1, "Carton", 24)
    assert carton.unit_price == Decimal("550.00")
    assert carton.line_total == Decimal("550.00")
    assert sale.total_amount == Decimal("625.00")
    # 48 in, 3 and 24 out.
    assert _on_hand(business, soap) == 21
    # Cost per what each line counts: a bar at 20, a carton at 480.
    assert bars.unit_cost == Decimal("20.00")
    assert carton.unit_cost == Decimal("480.00")
    assert sale.cost_total == Decimal("540.00")


def test_a_carton_with_no_price_of_its_own_sells_for_its_bars(business):
    soap = _soap(business, opening="48")
    sale = _sell(business, [(soap, "2", _carton(soap))])
    assert sale.lines[0].unit_price == Decimal("600.00")
    assert sale.total_amount == Decimal("1200.00")


def test_a_packs_price_rounds_a_half_santim_up_like_every_other_amount(business):
    """Half a kilo at 12.25 a kilo is 6.125: 6.13, as a sale line would round it."""
    teff = business.add_product(
        "Teff",
        selling_price="12.25",
        purchase_price=None,
        opening_stock="10",
        packs=[PackInput(name="Half kilo", units=Decimal("0.5"))],
    )
    half = teff.default_variant.packs[0]
    assert half.price() == Decimal("6.13")

    sale = create_sale(
        business.db,
        business.ctx,
        SaleInput(
            lines=[
                SaleLineInput(
                    variant_id=teff.default_variant.id, quantity=Decimal("1"), pack_id=half.id
                )
            ],
            payments=[PaymentInput(method=PaymentMethod.CASH, amount=Decimal("6.13"))],
        ),
    ).sale
    assert sale.lines[0].unit_price == Decimal("6.13")
    assert sale.total_amount == Decimal("6.13")
    assert sale.balance_due == Decimal("0.00")


def test_a_carton_price_can_be_bargained_like_any_other(business):
    soap = _soap(business, carton_price="550", opening="48")
    result = create_sale(
        business.db,
        business.ctx,
        SaleInput(
            lines=[
                SaleLineInput(
                    variant_id=soap.default_variant.id,
                    quantity=Decimal("1"),
                    pack_id=_carton(soap).id,
                    unit_price=Decimal("530"),
                )
            ],
            payments=[PaymentInput(method=PaymentMethod.CASH, amount=Decimal("530"))],
        ),
    )
    assert result.sale.total_amount == Decimal("530.00")


def test_voiding_a_carton_sale_puts_its_bars_back(business):
    soap = _soap(business, opening="48")
    sale = _sell(business, [(soap, "1", _carton(soap))])
    assert _on_hand(business, soap) == 24
    void_sale(business.db, business.ctx, sale.id, reason="Rang it up twice")
    assert _on_hand(business, soap) == 48


def test_selling_by_the_kilo(business):
    sugar = business.add_product(
        "Sugar", selling_price="45.00", purchase_price="40.00", opening_stock="50",
        unit_of_measure="kg",
    )
    sale = _sell(business, [(sugar, "1.5", None)])
    assert sale.total_amount == Decimal("67.50")
    assert _on_hand(business, sugar) == Decimal("48.5")

    # 50 birr's worth: the till sends 50 / 45 kg, and the gram it is
    # rounded to still comes to 50 birr.
    worth = _sell(business, [(sugar, str(Decimal(50) / Decimal(45)), None)])
    assert worth.lines[0].quantity == Decimal("1.111")
    assert worth.total_amount == Decimal("50.00")
    assert _on_hand(business, sugar) == Decimal("47.389")


def test_a_sack_of_sugar_sells_as_fifty_kilos(business):
    sugar = business.add_product(
        "Sugar", selling_price="45.00", purchase_price=None, opening_stock="0",
        unit_of_measure="kg",
        packs=[PackInput(name="Sack", units=Decimal("50"), selling_price=Decimal("2150"))],
    )
    sack = sugar.default_variant.packs[0]
    _receive(business, sugar, "4", "2000", pack=sack)
    assert _on_hand(business, sugar) == 200
    assert sugar.default_variant.average_cost == Decimal("40.00")

    sale = _sell(business, [(sugar, "1", sack), (sugar, "2.25", None)])
    assert sale.total_amount == Decimal("2251.25")
    assert _on_hand(business, sugar) == Decimal("147.75")


def test_selling_a_pack_over_the_api(client, business):
    soap = _soap(business, carton_price="550", opening="48")
    response = client.post(
        "/api/v1/sales",
        json={
            "lines": [
                {
                    "variant_id": str(soap.default_variant.id),
                    "pack_id": str(_carton(soap).id),
                    "quantity": "1",
                }
            ],
            "payments": [{"method": "cash", "amount": "550"}],
        },
        headers=business.headers(),
    )
    assert response.status_code == 201, response.text
    line = response.json()["sale"]["lines"][0]
    assert line["pack_name"] == "Carton"
    assert Decimal(line["units_per_pack"]) == 24
    assert Decimal(line["base_quantity"]) == 24

    sale_id = response.json()["sale"]["id"]
    receipt = client.get(f"/api/v1/sales/{sale_id}/receipt", headers=business.headers()).json()
    assert receipt["lines"][0]["pack_name"] == "Carton"
    assert receipt["lines"][0]["unit"] == "pcs"


# --------------------------------------------------------------------------- #
# Returns
# --------------------------------------------------------------------------- #


def _return(business, sale, quantity, *, in_product_unit=False, restock=True):
    return create_sale_return(
        business.db,
        business.ctx,
        sale.id,
        SaleReturnInput(
            lines=[
                ReturnLineInput(
                    sale_line_id=sale.lines[0].id,
                    quantity=Decimal(quantity),
                    in_product_unit=in_product_unit,
                    restock=restock,
                )
            ],
            reason="Some were broken",
        ),
    )


def test_a_whole_carton_comes_back_as_a_carton(business):
    soap = _soap(business, carton_price="550", opening="48")
    sale = _sell(business, [(soap, "2", _carton(soap))])
    assert _on_hand(business, soap) == 0

    back = _return(business, sale, "1")
    line = back.lines[0]
    assert (line.quantity, line.pack_name, line.units_per_pack) == (1, "Carton", 24)
    assert back.total_amount == Decimal("550.00")
    assert _on_hand(business, soap) == 24


def test_six_bars_can_come_back_out_of_a_carton(business):
    soap = _soap(business, carton_price="550", opening="48")
    sale = _sell(business, [(soap, "1", _carton(soap))])

    back = _return(business, sale, "6", in_product_unit=True)
    line = back.lines[0]
    # Six bars, at a bar's share of the carton's price.
    assert (line.quantity, line.pack_name, line.units_per_pack) == (6, None, 1)
    assert back.total_amount == Decimal("137.50")
    assert _on_hand(business, soap) == 30

    left = returnable(business.db, business.ctx, sale.id)[0]
    assert Decimal(left["base_quantity_returnable"]) == 18
    assert Decimal(left["quantity_returnable"]) == Decimal("0.75")
    assert left["pack_name"] == "Carton"
    assert left["unit"] == "pcs"

    # The rest comes back to the cent: 412.50 + 137.50 is the carton's 550.
    rest = _return(business, sale, "18", in_product_unit=True)
    assert rest.total_amount == Decimal("412.50")
    assert _on_hand(business, soap) == 48

    with pytest.raises(ValidationError) as caught:
        _return(business, sale, "1", in_product_unit=True)
    assert caught.value.code == "return_exceeds_sold"


def test_bars_that_do_not_divide_a_carton_still_add_up_to_it(business):
    soap = _soap(business, carton_price="550", opening="48")
    sale = _sell(business, [(soap, "1", _carton(soap))])
    first = _return(business, sale, "5", in_product_unit=True)
    second = _return(business, sale, "7", in_product_unit=True)
    last = _return(business, sale, "12", in_product_unit=True)
    assert first.total_amount + second.total_amount + last.total_amount == Decimal("550.00")


def test_asking_for_more_cartons_than_were_sold_says_so_in_cartons(business):
    soap = _soap(business, opening="48")
    sale = _sell(business, [(soap, "1", _carton(soap))])
    with pytest.raises(ValidationError) as caught:
        _return(business, sale, "2")
    assert "Only 1 Carton of Soap" in caught.value.message
    assert "2 Carton was asked for" in caught.value.message


def test_damaged_bars_from_a_carton_are_written_off_in_bars(business):
    soap = _soap(business, opening="48")
    sale = _sell(business, [(soap, "1", _carton(soap))])
    _return(business, sale, "4", in_product_unit=True, restock=False)
    # Back on the ledger, then off it again as a loss.
    assert _on_hand(business, soap) == 24


# --------------------------------------------------------------------------- #
# Reports count pieces
# --------------------------------------------------------------------------- #


def test_reports_count_a_carton_as_its_bars(business):
    soap = _soap(business, carton_price="550")
    _receive(business, soap, "2", "480", pack=_carton(soap))
    sale = _sell(business, [(soap, "3", None), (soap, "1", _carton(soap))])
    _return(business, sale, "1")  # one bar back, from the bars line

    period = range_for("today", tz_name=business.tenant.timezone)
    row = next(
        r for r in product_performance(business.db, business.ctx, period)
        if r["name"] == "Soap"
    )
    assert Decimal(row["quantity_sold"]) == 27
    assert Decimal(row["quantity_returned"]) == 1
    assert Decimal(row["revenue"]) == Decimal("625.00")
    assert Decimal(row["cost"]) == Decimal("540.00")
    assert Decimal(row["returns_cost"]) == Decimal("20.00")


def test_old_lines_read_as_the_product_own_unit(business):
    """Every line recorded before packs is one of the product's own unit."""
    soap = _soap(business, opening="10")
    sale = _sell(business, [(soap, "2", None)])
    line = sale.lines[0]
    assert line.pack_name is None
    assert line.units_per_pack == 1
    assert line.base_quantity == 2
