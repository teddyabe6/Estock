"""A new shop is online from the start, and so is what it adds.

A shop that has to find a switch before anyone can see it online mostly
never does.  So a new shop's online shop opens at sign-up, a product added
to it goes into it — and onto the marketplace, where the shop starts too —
and keeping something back is the thing that takes a tap.  A default only
ever decides new rows: nothing that already exists is changed.
"""

from __future__ import annotations

from app.models.commerce import OnlineStore
from app.services.catalogue import ProductInput, create_product

REGISTER = "/api/v1/auth/register"


def _sign_up(client, phone="0911 44 55 66"):
    """A shop opened the way the phone app opens one."""
    response = client.post(
        REGISTER,
        json={
            "business_name": "Abebe Mini Market",
            "full_name": "Abebe Kebede",
            "phone": phone,
            "password": "abebe-pass-1",
            "locale": "am",
        },
    )
    assert response.status_code == 201, response.json()
    return {"Authorization": f"Bearer {response.json()['access_token']}"}


def _slug(client, headers):
    settings = client.get("/api/v1/shop/settings", headers=headers).json()
    return settings["slug"], settings


def _public_names(client, slug):
    rows = client.get(f"/api/v1/public/shops/{slug}/products").json()["items"]
    return {row["name"] for row in rows}


def _market_names(client, slug):
    rows = client.get("/api/v1/market/products", params={"shop": slug}).json()["items"]
    return {row["name"] for row in rows}


def test_a_new_shop_is_open_online_from_sign_up(client):
    headers = _sign_up(client)
    slug, settings = _slug(client, headers)

    assert settings["is_published"] is True
    assert settings["list_on_marketplace"] is True
    # Anyone can open its page straight away; it just has nothing in it yet.
    page = client.get(f"/api/v1/public/shops/{slug}")
    assert page.status_code == 200, page.json()
    assert page.json()["display_name"] == "Abebe Mini Market"
    assert _public_names(client, slug) == set()


def test_a_new_product_goes_online_and_onto_the_marketplace(client):
    headers = _sign_up(client)
    slug, _ = _slug(client, headers)

    created = client.post(
        "/api/v1/products",
        json={"name": "Teff flour 25kg", "selling_price": "2800", "opening_stock": "5"},
        headers=headers,
    )
    assert created.status_code == 201, created.json()
    product = created.json()
    assert product["is_published"] is True
    assert product["on_marketplace"] is True

    assert _public_names(client, slug) == {"Teff flour 25kg"}
    assert _market_names(client, slug) == {"Teff flour 25kg"}


def test_a_product_kept_back_stays_off_both(client):
    headers = _sign_up(client)
    slug, _ = _slug(client, headers)

    created = client.post(
        "/api/v1/products",
        json={"name": "Shop carrier bags", "is_published": False},
        headers=headers,
    )
    assert created.status_code == 201
    assert created.json()["is_published"] is False
    assert created.json()["on_marketplace"] is False
    assert _public_names(client, slug) == set()
    assert _market_names(client, slug) == set()


def test_a_closed_shop_shows_nothing_whatever_its_products_say(client):
    headers = _sign_up(client)
    slug, _ = _slug(client, headers)
    client.post("/api/v1/products", json={"name": "Sugar 1kg"}, headers=headers)

    closed = client.patch("/api/v1/shop/settings", json={"is_published": False}, headers=headers)
    assert closed.status_code == 200
    assert client.get(f"/api/v1/public/shops/{slug}").status_code == 404


def test_whatever_route_adds_a_product_puts_it_online(business):
    """The spreadsheet import, the delivery screen and the product form all
    add through one service, and its default is the shop's."""
    product = create_product(business.db, business.ctx, ProductInput(name="Rice 5kg"))
    assert product.is_published is True
    assert product.on_marketplace is True


def test_a_shop_off_the_marketplace_keeps_new_products_off_it(business):
    store = business.db.query(OnlineStore).filter_by(tenant_id=business.tenant.id).one()
    store.list_on_marketplace = False
    business.db.flush()

    product = create_product(business.db, business.ctx, ProductInput(name="Oil 3L"))
    # In the shop's own online shop, but not beside other shops'.
    assert product.is_published is True
    assert product.on_marketplace is False
