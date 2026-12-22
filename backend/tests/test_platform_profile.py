"""Who runs Suqe, how to reach support, and the receipt notice.

Set in the platform console and shown to everybody: a person locked out of
their account is the one who most needs the support number, so the details
are public and need nobody signed in.  Receipts and proformas say they are
not tax documents until the platform owner turns that off, which they do once
an accountant has said what an Ethiopian receipt must carry.
"""

from __future__ import annotations

from app.core.config import settings
from app.models.platform import AuditEvent
from tests.test_platform_settings import admin_headers  # noqa: F401  (fixture)

ABOUT = "/api/v1/app/about"
PROFILE = "/api/v1/platform/profile"


def test_with_nothing_set_it_says_suqe_and_shows_the_notice(client):
    about = client.get(ABOUT)
    assert about.status_code == 200
    assert about.json() == {
        "operator_name": "Suqe",
        "support": {"phone": None, "telegram": None, "email": None},
        "tax_notice": True,
        "links": {
            "guide": f"{settings.public_base_url}/guide",
            "privacy": f"{settings.public_base_url}/privacy",
            "terms": f"{settings.public_base_url}/terms",
            "delete_account": f"{settings.public_base_url}/delete-account",
        },
    }


def test_the_console_sets_the_support_contact(client, db, admin_headers):  # noqa: F811
    saved = client.put(
        PROFILE,
        json={
            "operator_name": "Suqe Technologies PLC",
            "support_phone": "0911 22 33 44",
            "support_telegram": "https://t.me/suqe_support",
            "support_email": "help@suqe.et",
            "show_tax_notice": True,
            "reason": "Go-live",
        },
        headers=admin_headers,
    )
    assert saved.status_code == 200, saved.json()
    assert saved.json()["support_phone"] == "+251911223344"
    assert saved.json()["support_telegram"] == "suqe_support"

    about = client.get(ABOUT).json()
    assert about["operator_name"] == "Suqe Technologies PLC"
    assert about["support"] == {
        "phone": "+251911223344",
        "telegram": "suqe_support",
        "email": "help@suqe.et",
    }
    audit = db.query(AuditEvent).filter(AuditEvent.entity_type == "platform_profile").one()
    assert audit.actor_label is not None


def test_what_is_not_a_contact_is_refused(client, admin_headers):  # noqa: F811
    for fields in (
        {"support_telegram": "@ab"},
        {"support_email": "not an address"},
        {"support_phone": "call me"},
    ):
        response = client.put(PROFILE, json=fields, headers=admin_headers)
        assert response.status_code == 422, (fields, response.json())


def test_only_the_console_may_change_it(client, business):
    response = client.put(
        PROFILE, json={"support_phone": "0911223344"}, headers=business.headers()
    )
    assert response.status_code in (401, 403)


def test_turning_the_notice_off_takes_it_off_receipts_and_proformas(
    client, business, admin_headers  # noqa: F811
):
    product = business.add_product("Sugar", selling_price="100", opening_stock="5")
    sale = business.sell(product).sale
    receipt = client.get(f"/api/v1/sales/{sale.id}/receipt", headers=business.headers()).json()
    assert receipt["tax_notice"] is True

    client.put(PROFILE, json={"show_tax_notice": False}, headers=admin_headers)

    receipt = client.get(f"/api/v1/sales/{sale.id}/receipt", headers=business.headers()).json()
    assert receipt["tax_notice"] is False
    assert client.get(ABOUT).json()["tax_notice"] is False
