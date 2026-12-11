"""How a buyer reaches a seller from the basket: phone, and Telegram if set.

A buyer with a basket can ask for a proforma, or call or message the shop
instead. The basket shows each shop's phone number and, when the shop has
set one, a link to its Telegram account; that link is built from the name
the owner typed, so the name is cleaned and checked when it is saved.
"""

from __future__ import annotations

import pytest

from app.core.phone import telegram_or_none, telegram_username
from app.models.commerce import OnlineStore


def _store_of(business) -> OnlineStore:
    return (
        business.db.query(OnlineStore)
        .filter(OnlineStore.tenant_id == business.tenant.id)
        .one()
    )


def _save_telegram(client, business, value, **headers):
    return client.patch(
        "/api/v1/shop/settings",
        json={"telegram_username": value},
        headers={**business.headers(), **headers},
    )


@pytest.mark.parametrize(
    "typed",
    [
        "merkato_shop",
        "@merkato_shop",
        "t.me/merkato_shop",
        "https://t.me/merkato_shop",
        "https://telegram.me/merkato_shop/",
        "  @merkato_shop  ",
    ],
)
def test_the_owner_types_the_name_any_way_and_the_bare_name_is_kept(client, business, typed):
    response = _save_telegram(client, business, typed)

    assert response.status_code == 200, response.json()
    assert response.json()["telegram_username"] == "merkato_shop"


@pytest.mark.parametrize("typed", ["shop", "1merkato", "merkato shop", "merkato-shop", "a" * 33])
def test_a_name_telegram_would_refuse_is_refused(client, business, typed):
    response = _save_telegram(client, business, typed)

    assert response.status_code == 422
    assert "A Telegram username is 5 to 32 letters" in str(response.json())
    assert _store_of(business).telegram_username is None


def test_the_refusal_is_said_in_amharic_too(client, business):
    response = _save_telegram(client, business, "my shop", **{"Accept-Language": "am"})

    assert response.status_code == 422
    assert "የቴሌግራም ስም ከ5 እስከ 32 ፊደል" in str(response.json())


def test_emptying_the_box_takes_the_link_away(client, business):
    _save_telegram(client, business, "merkato_shop")

    response = _save_telegram(client, business, "")

    assert response.status_code == 200
    assert response.json()["telegram_username"] is None


def test_the_shop_page_gives_buyers_the_phone_and_the_telegram_name(client, business):
    store = _store_of(business)
    store.is_published = True
    store.contact_phone = "0911223344"
    business.db.flush()
    _save_telegram(client, business, "@merkato_shop")

    shop = client.get(f"/api/v1/public/shops/{store.slug}").json()

    assert shop["contact_phone"] == "0911223344"
    assert shop["telegram_username"] == "merkato_shop"


def test_a_name_saved_before_names_were_checked_is_shown_cleaned(client, business):
    """Shops set their Telegram before this check; their links still work."""
    store = _store_of(business)
    store.is_published = True
    store.telegram_username = "@old_shop_name"
    business.db.flush()

    shop = client.get(f"/api/v1/public/shops/{store.slug}").json()
    assert shop["telegram_username"] == "old_shop_name"

    store.telegram_username = "not a name"
    business.db.flush()
    shop = client.get(f"/api/v1/public/shops/{store.slug}").json()
    assert shop["telegram_username"] is None


def test_the_marketplace_basket_can_fetch_each_sellers_contacts(client, business):
    store = _store_of(business)
    store.slug = "addis-retail"
    store.display_name = "Addis Retail"
    store.contact_phone = "0711223344"
    store.list_on_marketplace = True
    business.db.flush()
    _save_telegram(client, business, "addis_retail")
    product = business.add_product("Teff 25kg", selling_price="2800", opening_stock="20")
    product.on_marketplace = True
    product.is_published = True
    business.db.flush()

    shop = client.get("/api/v1/market/shops/addis-retail").json()
    listed = client.get("/api/v1/market/shops").json()["shops"]

    assert shop["phone"] == "0711223344"
    assert shop["telegram_username"] == "addis_retail"
    assert [s["telegram_username"] for s in listed] == ["addis_retail"]


def test_the_cleaning_rules_themselves():
    assert telegram_username(None) is None
    assert telegram_username("   ") is None
    assert telegram_username("T.ME/Merkato_Shop") == "Merkato_Shop"
    assert telegram_or_none("@fine_name") == "fine_name"
    assert telegram_or_none("no good") is None
