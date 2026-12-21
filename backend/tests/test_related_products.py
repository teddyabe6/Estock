"""Related products: what to show beside one product (PRD 10, 13).

The owner's own picks first, then what the shop's customers buy with it,
then the rest of its product group.  The online shop always shows them;
the till only when the owner turned it on.
"""

from __future__ import annotations

import json
from datetime import timedelta
from decimal import Decimal

from sqlalchemy import select

from app.core.db import utcnow
from app.core.permissions import RoleName
from app.models.platform import AuditEvent
from app.models.sales import PaymentMethod, Sale, SaleStatus
from app.services.related import LIMIT, related_ids, related_map
from app.services.sales import PaymentInput, SaleInput, SaleLineInput, create_sale, void_sale
from tests.test_storefront import publish


def _product(business, name, group="Drinks", price="50", stock="40", **kwargs):
    return business.add_product(
        name, selling_price=price, opening_stock=stock, category_name=group, **kwargs
    )


def _together(business, *products, days_ago: int = 0):
    """One sale with one of each of [products] in it."""
    total = sum(Decimal(p.default_variant.selling_price) for p in products)
    sale = create_sale(
        business.db,
        business.ctx,
        SaleInput(
            lines=[
                SaleLineInput(variant_id=p.default_variant.id, quantity=Decimal("1"))
                for p in products
            ],
            payments=[PaymentInput(method=PaymentMethod.CASH, amount=total)],
            sold_at=utcnow() - timedelta(days=days_ago) if days_ago else None,
        ),
    ).sale
    business.db.flush()
    return sale


def _related(business, product):
    return related_ids(business.db, business.tenant.id, product.id)


def _put_picks(client, business, product, picked, user=None):
    return client.put(
        f"/api/v1/products/{product.id}/related-picks",
        json={"product_ids": [str(p.id) for p in picked]},
        headers=business.headers(user),
    )


# --------------------------------------------------------------------------- #
# What counts as related, and in what order
# --------------------------------------------------------------------------- #


def test_a_new_shop_gets_the_rest_of_the_products_group(business):
    tea = _product(business, "Tea 250g")
    coffee = _product(business, "Coffee 500g")
    juice = _product(business, "Mango juice")
    _product(business, "Rice 5kg", group="Food")

    # Nothing sold yet: the group, by name.
    assert _related(business, tea) == [coffee.id, juice.id]


def test_best_sellers_of_the_group_come_first(business):
    tea = _product(business, "Tea 250g")
    coffee = _product(business, "Coffee 500g")
    juice = _product(business, "Mango juice")
    business.sell(juice)
    business.sell(juice)
    business.db.flush()

    assert _related(business, tea) == [juice.id, coffee.id]


def test_what_customers_buy_with_it_comes_before_the_group(business):
    tea = _product(business, "Tea 250g")
    coffee = _product(business, "Coffee 500g")
    sugar = _product(business, "Sugar 1kg", group="Food")
    biscuits = _product(business, "Biscuits", group="Food")
    _together(business, tea, sugar)
    _together(business, tea, sugar, biscuits)

    assert _related(business, tea) == [sugar.id, biscuits.id, coffee.id]


def test_the_owners_picks_come_first_in_their_order(client, business):
    tea = _product(business, "Tea 250g")
    coffee = _product(business, "Coffee 500g")
    sugar = _product(business, "Sugar 1kg", group="Food")
    cups = _product(business, "Tea cups", group="Kitchen")
    kettle = _product(business, "Kettle", group="Kitchen")
    _together(business, tea, sugar)

    response = _put_picks(client, business, tea, [kettle, cups])

    assert response.status_code == 200, response.text
    assert [item["name"] for item in response.json()["items"]] == ["Kettle", "Tea cups"]
    assert _related(business, tea) == [kettle.id, cups.id, sugar.id, coffee.id]
    shown = client.get(
        f"/api/v1/products/{tea.id}/related-picks", headers=business.headers()
    ).json()["items"]
    assert [item["id"] for item in shown] == [str(kettle.id), str(cups.id)]
    kept = business.db.execute(
        select(AuditEvent).where(AuditEvent.action == "product.related_changed")
    ).scalars().all()
    assert len(kept) == 1
    assert json.loads(kept[0].payload_json)["product_ids"] == [str(kettle.id), str(cups.id)]

    # Sent again unchanged, nothing new is written down.
    assert _put_picks(client, business, tea, [kettle, cups]).status_code == 200
    assert business.db.execute(
        select(AuditEvent).where(AuditEvent.action == "product.related_changed")
    ).scalars().all() == kept


def test_never_itself_never_one_taken_off_sale_and_at_most_six(business):
    tea = _product(business, "Tea 250g")
    others = [_product(business, f"Drink {n}") for n in range(8)]
    others[0].is_active = False
    business.db.flush()

    found = _related(business, tea)

    assert len(found) == LIMIT
    assert tea.id not in found
    assert others[0].id not in found


def test_cancelled_and_old_sales_say_nothing(business):
    tea = _product(business, "Tea 250g")
    sugar = _product(business, "Sugar 1kg", group="Food")
    salt = _product(business, "Salt", group="Food")
    cancelled = _together(business, tea, sugar)
    void_sale(business.db, business.ctx, cancelled.id, reason="Rung up twice")
    _together(business, tea, salt, days_ago=200)
    business.db.flush()
    assert business.db.get(Sale, cancelled.id).status == SaleStatus.VOIDED

    assert _related(business, tea) == []


def test_many_at_once_for_a_till(business):
    tea = _product(business, "Tea 250g")
    coffee = _product(business, "Coffee 500g")
    rice = _product(business, "Rice 5kg", group="Food")

    found = related_map(business.db, business.tenant.id, [tea.id, coffee.id, rice.id])

    assert found == {tea.id: [coffee.id], coffee.id: [tea.id], rice.id: []}


# --------------------------------------------------------------------------- #
# The owner's picks
# --------------------------------------------------------------------------- #


def test_picks_are_the_owners_to_make(client, business, other_business):
    tea = _product(business, "Tea 250g")
    coffee = _product(business, "Coffee 500g")
    seller, _ = business.add_user(RoleName.SALESPERSON)

    assert _put_picks(client, business, tea, [coffee], seller).status_code == 403
    assert _put_picks(client, business, tea, [tea]).status_code == 422
    elsewhere = other_business.add_product("Their tea", selling_price="40")
    assert _put_picks(client, business, tea, [elsewhere]).status_code == 422
    too_many = [_product(business, f"Drink {n}") for n in range(9)]
    answer = _put_picks(client, business, tea, too_many)
    assert answer.status_code == 422
    assert "at most 8" in answer.json()["message"]


def test_a_pick_taken_off_sale_is_not_offered_back(client, business):
    tea = _product(business, "Tea 250g")
    cups = _product(business, "Tea cups", group="Kitchen")
    sugar = _product(business, "Sugar 1kg", group="Grains")
    _put_picks(client, business, tea, [cups, sugar])
    cups.is_active = False
    business.db.flush()

    shown = client.get(
        f"/api/v1/products/{tea.id}/related-picks", headers=business.headers()
    ).json()["items"]
    assert [item["name"] for item in shown] == ["Sugar 1kg"]
    # So the form sends back only what it was given, and the save goes through.
    saved = _put_picks(client, business, tea, [sugar])
    assert saved.status_code == 200
    assert [item["name"] for item in saved.json()["items"]] == ["Sugar 1kg"]


def test_picks_can_be_cleared(client, business):
    tea = _product(business, "Tea 250g")
    cups = _product(business, "Tea cups", group="Kitchen")
    _put_picks(client, business, tea, [cups])

    cleared = _put_picks(client, business, tea, [])

    assert cleared.json()["items"] == []
    assert _related(business, tea) == []


# --------------------------------------------------------------------------- #
# Through the API: the till and the online shop
# --------------------------------------------------------------------------- #


def test_a_till_can_ask_for_them_with_the_catalogue(client, business):
    tea = _product(business, "Tea 250g")
    coffee = _product(business, "Coffee 500g")

    plain = client.get("/api/v1/products", headers=business.headers()).json()["items"]
    asked = client.get(
        "/api/v1/products", params={"related": "true"}, headers=business.headers()
    ).json()["items"]

    assert {item["related_ids"] for item in plain} == {None}
    by_name = {item["name"]: item["related_ids"] for item in asked}
    assert by_name["Tea 250g"] == [str(coffee.id)]
    assert by_name["Coffee 500g"] == [str(tea.id)]


def test_one_products_related_with_their_stock(client, business):
    tea = _product(business, "Tea 250g")
    _product(business, "Coffee 500g", stock="7")

    answer = client.get(f"/api/v1/products/{tea.id}/related", headers=business.headers())

    assert answer.status_code == 200, answer.text
    [coffee] = answer.json()["items"]
    assert coffee["name"] == "Coffee 500g"
    assert Decimal(coffee["quantity_on_hand"]) == Decimal("7")


def test_the_online_shop_shows_only_what_it_shows(client, business):
    store = publish(business)
    tea = _product(business, "Tea 250g")
    coffee = _product(business, "Coffee 500g")
    hidden = _product(business, "Staff tea", is_published=False)
    empty = _product(business, "Mango juice", stock="0")

    answer = client.get(f"/api/v1/public/shops/{store.slug}/products/{tea.id}/related")

    assert answer.status_code == 200, answer.text
    names = [item["name"] for item in answer.json()["items"]]
    assert names == ["Coffee 500g", "Mango juice"]
    assert hidden.name not in names
    assert answer.json()["currency"] == business.tenant.currency

    # A shop that hides what has run out hides it here too.
    business.tenant.hide_out_of_stock_online = True
    business.db.flush()
    again = client.get(f"/api/v1/public/shops/{store.slug}/products/{tea.id}/related")
    assert [item["name"] for item in again.json()["items"]] == ["Coffee 500g"]
    assert empty.id  # still in the catalogue, only not shown

    # Nothing for a product the shop does not show.
    none = client.get(f"/api/v1/public/shops/{store.slug}/products/{hidden.id}/related")
    assert none.json()["items"] == []
    assert coffee.id


def test_the_till_switch_is_off_until_the_owner_turns_it_on(client, business):
    session = client.get("/api/v1/auth/session", headers=business.headers()).json()
    assert session["related_at_till"] is False
    assert client.get("/api/v1/business", headers=business.headers()).json()[
        "show_related_at_till"
    ] is False

    turned = client.patch(
        "/api/v1/business", json={"show_related_at_till": True}, headers=business.headers()
    )

    assert turned.status_code == 200, turned.text
    assert turned.json()["show_related_at_till"] is True
    session = client.get("/api/v1/auth/session", headers=business.headers()).json()
    assert session["related_at_till"] is True

    seller, _ = business.add_user(RoleName.SALESPERSON)
    refused = client.patch(
        "/api/v1/business", json={"show_related_at_till": False}, headers=business.headers(seller)
    )
    assert refused.status_code == 403
