"""What a new shop starts with, and what to do next (PRD 6).

A shop that has just signed up should not open onto empty screens.  It
starts with a few product groups in its own language, ready to rename or
remove, and one customer — the walk-in customer, for people who buy and go.
The home screen's checklist then says what to do next.
"""

from __future__ import annotations

from decimal import Decimal

from app.models.catalogue import Category, PricingBasis, PricingRule, PricingScope
from app.services.onboarding import STARTER_CATEGORIES, WALK_IN_CUSTOMER_NAMES

REGISTER = "/api/v1/auth/register"
AMHARIC = {"Accept-Language": "am"}


def _register(client, locale="en", phone="0911 55 66 77"):
    response = client.post(
        REGISTER,
        json={
            "business_name": "የአበበ ሱቅ" if locale == "am" else "Abebe Shop",
            "full_name": "አበበ ከበደ",
            "phone": phone,
            "password": "abebe-pass-1",
            "locale": locale,
        },
    )
    assert response.status_code == 201, response.json()
    return {"Authorization": f"Bearer {response.json()['access_token']}"}


def _groups(client, headers):
    return {row["name"]: row for row in client.get("/api/v1/categories", headers=headers).json()}


def _customers(client, headers):
    return client.get("/api/v1/customers", headers=headers).json()["items"]


# --------------------------------------------------------------------------- #
# What a new shop starts with
# --------------------------------------------------------------------------- #


def test_a_shop_signing_up_in_amharic_starts_with_groups_and_a_customer_in_amharic(client):
    headers = _register(client, locale="am")

    assert set(_groups(client, headers)) == set(STARTER_CATEGORIES["am"])
    customers = _customers(client, headers)
    assert [(c["name"], c["is_walk_in"]) for c in customers] == [("አላፊ ደንበኛ", True)]


def test_a_shop_signing_up_in_english_starts_with_them_in_english(client):
    headers = _register(client, locale="en")

    assert set(_groups(client, headers)) == set(STARTER_CATEGORIES["en"])
    assert [c["name"] for c in _customers(client, headers)] == [WALK_IN_CUSTOMER_NAMES["en"]]


def test_a_language_with_no_starter_list_gets_the_english_one(client):
    headers = _register(client, locale="fr")
    assert set(_groups(client, headers)) == set(STARTER_CATEGORIES["en"])


def test_the_walk_in_customer_comes_first_and_stays_first(client, business):
    business.add_customer("Abebe Kebede")
    business.add_customer("Almaz Tadesse")

    names = [c["name"] for c in _customers(client, business.headers())]
    assert names == ["Walk-in customer", "Abebe Kebede", "Almaz Tadesse"]


# --------------------------------------------------------------------------- #
# The groups are the shop's own to change
# --------------------------------------------------------------------------- #


def test_a_group_is_renamed_and_says_how_many_products_it_has(client, business):
    drinks = business.db.query(Category).filter_by(tenant_id=business.tenant.id, name="Drinks").one()
    business.add_product("Ambo water", category_id=drinks.id)
    business.add_product("Coca-Cola", category_id=drinks.id)

    renamed = client.patch(
        f"/api/v1/categories/{drinks.id}",
        json={"name": "  Soft drinks "},
        headers=business.headers(),
    )
    assert renamed.status_code == 200, renamed.json()
    assert renamed.json()["name"] == "Soft drinks"
    assert renamed.json()["product_count"] == 2
    assert _groups(client, business.headers())["Soft drinks"]["product_count"] == 2


def test_two_groups_cannot_share_a_name(client, business):
    drinks = business.db.query(Category).filter_by(tenant_id=business.tenant.id, name="Drinks").one()

    clash = client.patch(
        f"/api/v1/categories/{drinks.id}",
        json={"name": "electronics"},
        headers={**business.headers(), **AMHARIC},
    )
    assert clash.status_code == 409
    assert clash.json()["message"] == "በዚህ ስም ሌላ የዕቃ ዓይነት አለ።"

    blank = client.patch(
        f"/api/v1/categories/{drinks.id}", json={"name": " "}, headers=business.headers()
    )
    assert blank.status_code == 422


def test_removing_a_group_keeps_its_products(client, business):
    drinks = business.db.query(Category).filter_by(tenant_id=business.tenant.id, name="Drinks").one()
    water = business.add_product("Ambo water", category_id=drinks.id)

    removed = client.delete(f"/api/v1/categories/{drinks.id}", headers=business.headers())
    assert removed.status_code == 200
    assert removed.json() == {"removed": True, "products_ungrouped": 1}
    assert "Drinks" not in _groups(client, business.headers())

    product = client.get(f"/api/v1/products/{water.id}", headers=business.headers()).json()
    assert product["name"] == "Ambo water"
    assert product["category_id"] is None


def test_a_group_with_its_own_price_rule_is_not_removed(client, business):
    drinks = business.db.query(Category).filter_by(tenant_id=business.tenant.id, name="Drinks").one()
    business.db.add(
        PricingRule(
            tenant_id=business.tenant.id,
            scope=PricingScope.CATEGORY,
            category_id=drinks.id,
            basis=PricingBasis.MARKUP,
            rate=Decimal("0.20"),
        )
    )
    business.db.flush()

    refused = client.delete(
        f"/api/v1/categories/{drinks.id}", headers={**business.headers(), **AMHARIC}
    )
    assert refused.status_code == 409
    assert refused.json()["message"] == "ይህ የዕቃ ዓይነት የራሱ የዋጋ ደንብ አለው። መጀመሪያ ደንቡን ያጥፉ።"
    assert "Drinks" in _groups(client, business.headers())


def test_a_salesperson_cannot_change_the_groups(client, business):
    from app.core.permissions import RoleName

    seller, _ = business.add_user(RoleName.SALESPERSON)
    drinks = business.db.query(Category).filter_by(tenant_id=business.tenant.id, name="Drinks").one()

    assert client.patch(
        f"/api/v1/categories/{drinks.id}", json={"name": "Juice"}, headers=business.headers(seller)
    ).status_code == 403
    assert client.delete(
        f"/api/v1/categories/{drinks.id}", headers=business.headers(seller)
    ).status_code == 403


def test_another_shops_group_cannot_be_touched(client, business, other_business):
    theirs = (
        business.db.query(Category)
        .filter_by(tenant_id=other_business.tenant.id, name="Drinks")
        .one()
    )
    assert client.patch(
        f"/api/v1/categories/{theirs.id}", json={"name": "Mine now"}, headers=business.headers()
    ).status_code == 404
    assert client.delete(
        f"/api/v1/categories/{theirs.id}", headers=business.headers()
    ).status_code == 404


# --------------------------------------------------------------------------- #
# The walk-in customer
# --------------------------------------------------------------------------- #


def _walk_in(business):
    from app.models.contacts import Customer

    return (
        business.db.query(Customer)
        .filter_by(tenant_id=business.tenant.id, is_walk_in=True)
        .one()
    )


def test_a_walk_in_customer_buys_but_never_on_credit(client, business):
    product = business.add_product("Sugar 1kg", selling_price="120", opening_stock="10")
    walk_in = _walk_in(business)

    def sell(paid):
        return client.post(
            "/api/v1/sales",
            json={
                "customer_id": str(walk_in.id),
                "lines": [{"variant_id": str(product.default_variant.id), "quantity": "1"}],
                "payments": [{"method": "cash", "amount": paid}] if paid else [],
            },
            headers={**business.headers(), **AMHARIC},
        )

    assert sell("120.00").status_code == 201

    on_credit = sell(None)
    assert on_credit.status_code == 422
    assert on_credit.json()["code"] == "walk_in_no_credit"
    assert on_credit.json()["message"] == (
        "አላፊ ደንበኛ በዱቤ መግዛት አይችልም። መጀመሪያ የገዢውን ስምና ስልክ ያስገቡ።"
    )


def test_the_walk_in_customer_can_be_renamed_like_any_other(client, business):
    walk_in = _walk_in(business)
    renamed = client.patch(
        f"/api/v1/customers/{walk_in.id}",
        json={"name": "Cash buyer"},
        headers=business.headers(),
    )
    assert renamed.status_code == 200
    assert renamed.json()["name"] == "Cash buyer"
    assert renamed.json()["is_walk_in"] is True


# --------------------------------------------------------------------------- #
# What to do next
# --------------------------------------------------------------------------- #


def _steps(client, business):
    dashboard = client.get("/api/v1/dashboard", headers=business.headers()).json()
    return {step["key"]: step["done"] for step in dashboard["setup"]}


def test_the_checklist_asks_for_customers_until_one_is_added(client, business):
    steps = _steps(client, business)
    assert steps["first_product"] is False
    assert steps["first_customer"] is False, "the walk-in customer came with the shop"

    business.add_customer("Almaz Tadesse", phone="+251911000111")
    business.add_product("Teff flour 25kg")

    steps = _steps(client, business)
    assert steps["first_customer"] is True
    assert steps["first_product"] is True


def test_every_step_says_why_it_matters(client, business):
    setup = client.get("/api/v1/setup-progress", headers=business.headers()).json()
    assert setup and all(step["why"] for step in setup)
    customers = next(step for step in setup if step["key"] == "first_customer")
    assert customers["why"] == "Save the people who buy on credit, so you know who owes you."
    assert customers["action_url"] == "/contacts?add=1"
