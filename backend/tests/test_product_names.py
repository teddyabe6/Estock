"""A product's name in Amharic, and finding it in either language (PRD 8, 16).

Somebody at the counter types ጤፍ; the product is called "Teff flour 25kg".
With its name in Amharic saved beside it, every search finds it either way.
"""

from __future__ import annotations

import pytest

from app.core.wording import say_goods
from app.models.commerce import OnlineStore


def _names(page) -> list[str]:
    return [row["name"] for row in page["items"]]


def test_a_product_is_added_and_changed_with_its_name_in_amharic(client, business):
    added = client.post(
        "/api/v1/products",
        json={"name": "Teff flour 25kg", "local_name": "  ጤፍ ዱቄት 25 ኪ.ግ ", "selling_price": "1200"},
        headers=business.headers(),
    )
    assert added.status_code == 201, added.json()
    assert added.json()["local_name"] == "ጤፍ ዱቄት 25 ኪ.ግ", "kept without the spaces typed around it"

    product_id = added.json()["id"]
    changed = client.patch(
        f"/api/v1/products/{product_id}",
        json={"local_name": "ነጭ ጤፍ"},
        headers=business.headers(),
    )
    assert changed.json()["local_name"] == "ነጭ ጤፍ"

    cleared = client.patch(
        f"/api/v1/products/{product_id}",
        json={"local_name": "   "},
        headers=business.headers(),
    )
    assert cleared.json()["local_name"] is None


def test_the_catalogue_finds_a_product_in_either_language(client, business):
    business.add_product("Teff flour 25kg", local_name="ጤፍ ዱቄት")
    business.add_product("Sugar 50kg", local_name="ስኳር")

    def search(q):
        return _names(
            client.get("/api/v1/products", params={"q": q}, headers=business.headers()).json()
        )

    assert search("ጤፍ") == ["Teff flour 25kg"]
    assert search("teff") == ["Teff flour 25kg"]
    assert search("ስኳር") == ["Sugar 50kg"]


def test_stock_levels_find_a_product_by_its_name_in_amharic(client, business):
    business.add_product("Teff flour 25kg", local_name="ጤፍ ዱቄት", opening_stock="12")
    business.add_product("Sugar 50kg", opening_stock="4")

    levels = client.get(
        "/api/v1/stock/levels", params={"q": "ጤፍ"}, headers=business.headers()
    ).json()
    names = {row.get("product_name") or row.get("name") for row in levels["items"]}
    assert names == {"Teff flour 25kg"}


def test_the_online_shop_finds_a_product_by_its_name_in_amharic(client, business):
    store = business.db.query(OnlineStore).filter_by(tenant_id=business.tenant.id).one()
    store.is_published = True
    business.add_product("Teff flour 25kg", local_name="ጤፍ ዱቄት", is_published=True)
    business.add_product("Sugar 50kg", is_published=True)
    business.db.flush()

    found = client.get(
        f"/api/v1/public/shops/{store.slug}/products", params={"q": "ጤፍ"}
    ).json()
    assert [row["name"] for row in found["items"]] == ["Teff flour 25kg"]


@pytest.mark.parametrize(
    ("name", "other", "in_english", "in_amharic"),
    [
        ("Sugar 50kg", "ስኳር 50 ኪሎ", "Sugar 50kg", "ስኳር 50 ኪሎ"),
        ("ስኳር 50 ኪሎ", " Sugar 50kg ", "Sugar 50kg", "ስኳር 50 ኪሎ"),
        # Two names in the same letters: the first is the product's own.
        ("Cola", "Coke", "Cola", "Cola"),
        ("ጤፍ", "ነጭ ጤፍ", "ጤፍ", "ጤፍ"),
        ("Cola", None, "Cola", "Cola"),
        ("ጤፍ", "  ", "ጤፍ", "ጤፍ"),
    ],
)
def test_goods_are_named_in_the_readers_own_letters(name, other, in_english, in_amharic):
    """As the phone app does (``Product.shownName``), whichever box was used."""
    assert say_goods(name, other, "en") == in_english
    assert say_goods(name, other, "am") == in_amharic
