"""The purchase list: every delivery, found by its number.

A shop records a purchase and the stock goes up at once; the purchase keeps
its own number, ``P-2026-000014``, as the reference on the stock movements
and the supplier's balance.  These tests pin that the list reads without
lookups — who it came from, where it went, who wrote it down — and that a
purchase can be found again by its number, the supplier, or the number on
the supplier's own invoice.
"""

from __future__ import annotations

from decimal import Decimal

from app.core.permissions import RoleName
from app.models.inventory import StockMovement
from app.services.inventory import get_balance

URL = "/api/v1/purchases"


def _buy(client, business, product, *, supplier=None, invoice=None, quantity="10", cost="50"):
    body = {
        "lines": [
            {
                "variant_id": str(product.default_variant.id),
                "quantity": quantity,
                "unit_cost": cost,
            }
        ],
        "amount_paid": str(Decimal(quantity) * Decimal(cost)),
    }
    if supplier is not None:
        body["supplier_id"] = str(supplier.id)
    if invoice is not None:
        body["supplier_invoice_ref"] = invoice
    response = client.post(URL, json=body, headers=business.headers())
    assert response.status_code == 201, response.text
    return response.json()["purchase"]


def test_a_purchase_fills_the_shelf_and_keeps_its_number(client, business):
    product = business.add_product("Sugar 1kg", opening_stock="4")
    purchase = _buy(client, business, product, quantity="20")

    assert purchase["number"].startswith("P-")
    balance = get_balance(
        business.db, business.tenant.id, product.default_variant.id, business.location.id
    )
    assert balance == Decimal("24")
    movement = (
        business.db.query(StockMovement)
        .filter(StockMovement.source_type == "purchase")
        .one()
    )
    assert str(movement.source_id) == purchase["id"]
    assert purchase["number"] in (movement.note or "")


def test_the_list_names_supplier_branch_and_who_received_it(client, business):
    supplier = business.add_supplier("Mesfin Wholesale")
    product = business.add_product("Rice 5kg")
    created = _buy(client, business, product, supplier=supplier)
    assert created["supplier_name"] == "Mesfin Wholesale"
    assert created["branch_name"] == business.branch.name
    assert created["received_by_name"] == business.owner.full_name

    row = client.get(URL, headers=business.headers()).json()["items"][0]
    assert row["supplier_name"] == "Mesfin Wholesale"
    assert row["branch_name"] == business.branch.name
    assert row["received_by_name"] == business.owner.full_name

    one = client.get(f"{URL}/{created['id']}", headers=business.headers()).json()
    assert one["supplier_name"] == "Mesfin Wholesale"
    assert one["lines"][0]["description"] == "Rice 5kg"


def test_a_purchase_is_found_by_number_supplier_or_their_invoice(client, business):
    mesfin = business.add_supplier("Mesfin Wholesale")
    abeba = business.add_supplier("Abeba Trading")
    product = business.add_product("Oil 3L")
    first = _buy(client, business, product, supplier=mesfin, invoice="INV-7781")
    second = _buy(client, business, product, supplier=abeba)
    third = _buy(client, business, product)  # no supplier at all

    def found(q):
        rows = client.get(URL, params={"q": q}, headers=business.headers()).json()["items"]
        return [row["number"] for row in rows]

    assert found(second["number"]) == [second["number"]]
    assert found("mesfin") == [first["number"]]
    assert found("inv-77") == [first["number"]]
    assert found(third["number"]) == [third["number"]]
    assert found("nobody") == []
    # Newest first when nothing narrows it.
    assert found("")[:3] == [third["number"], second["number"], first["number"]]


def test_reading_purchases_still_needs_cost_access(client, business):
    product = business.add_product("Flour")
    _buy(client, business, product)
    seller, _ = business.add_user(RoleName.SALESPERSON)
    assert client.get(URL, headers=business.headers(seller)).status_code == 403


def test_the_list_reads_suppliers_once_for_the_page(client, business, counted):
    product = business.add_product("Tea leaves")
    for i in range(6):
        _buy(client, business, product, supplier=business.add_supplier(f"Supplier {i}"))
    business.db.flush()
    business.db.expire_all()

    counter = counted()
    response = client.get(URL, headers=business.headers())
    assert response.status_code == 200
    assert len(response.json()["items"]) == 6
    reads = counter.matching("FROM suppliers")
    assert reads <= 1, f"listing 6 purchases read suppliers {reads} times"
    assert counter.matching("FROM branches") <= 2
