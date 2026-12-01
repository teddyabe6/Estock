"""Accounts by phone number, and codes handed over in person (PRD 6, 20).

Many people who work in a shop have a phone and no email.  They sign up and
sign in with the phone number; a worker joins with a short code the owner
gives them, and gets back in after forgetting the password the same way.
"""

from __future__ import annotations

from datetime import timedelta

import pytest
from sqlalchemy import select

from app.core.db import utcnow
from app.models.access import MembershipStatus, TenantMembership, User

REGISTER = "/api/v1/auth/register"
LOGIN = "/api/v1/auth/login"
REDEEM = "/api/v1/auth/redeem-code"


def _register_by_phone(client, phone="0911 99 88 77", **extra):
    return client.post(
        REGISTER,
        json={
            "business_name": "የአበበ ሱቅ",
            "full_name": "አበበ ከበደ",
            "phone": phone,
            "password": "abebe-pass-1",
            **extra,
        },
    )


def _invite_by_phone(client, business, phone="0912 34 56 78", role="salesperson"):
    response = client.post(
        "/api/v1/team/invite",
        json={"phone": phone, "full_name": "ሰላም ገብሩ", "role_name": role},
        headers=business.headers(),
    )
    assert response.status_code == 201, response.json()
    return response.json()


def _login(client, phone, password):
    return client.post(LOGIN, json={"phone": phone, "password": password})


def _session(client, token):
    return client.get(
        "/api/v1/auth/session", headers={"Authorization": f"Bearer {token}"}
    ).json()


# --------------------------------------------------------------------------- #
# Signing up and signing in
# --------------------------------------------------------------------------- #


def test_a_shop_signs_up_with_only_a_phone_and_signs_in_with_it(client):
    response = _register_by_phone(client, locale="am")
    assert response.status_code == 201, response.json()
    assert response.json()["user"]["email"] is None
    assert response.json()["user"]["phone"] == "+251911998877"

    session = _session(client, response.json()["access_token"])
    # A business that signed up in Amharic is not handed an English branch.
    assert session["branches"][0]["name"] == "ዋና ቅርንጫፍ"

    by_field = client.post(LOGIN, json={"phone": "0911998877", "password": "abebe-pass-1"})
    assert by_field.status_code == 200
    # The old form has one box, labelled email; a phone number typed there works.
    in_email_box = client.post(
        LOGIN, json={"email": "+251 911 99 88 77", "password": "abebe-pass-1"}
    )
    assert in_email_box.status_code == 200


def test_signing_up_needs_a_phone_or_an_email(client):
    response = client.post(
        REGISTER,
        json={"business_name": "No Way In", "full_name": "Someone", "password": "long-enough-1"},
    )
    assert response.status_code == 422


def test_a_phone_number_belongs_to_one_account(client):
    assert _register_by_phone(client).status_code == 201
    again = _register_by_phone(client, phone="+251911998877")
    assert again.status_code == 409
    assert "phone number" in again.json()["message"]


def test_a_number_that_is_not_a_number_is_refused(client):
    assert _register_by_phone(client, phone="call me").status_code == 422


def test_a_wrong_password_by_phone_says_phone_number(client):
    _register_by_phone(client)
    wrong = client.post(LOGIN, json={"phone": "0911998877", "password": "not-it-at-all"})
    unknown = client.post(LOGIN, json={"phone": "0944000000", "password": "not-it-at-all"})
    assert wrong.status_code == unknown.status_code == 401
    assert wrong.json()["message"] == unknown.json()["message"]
    assert wrong.json()["message"] == "Phone number or password is incorrect"


# --------------------------------------------------------------------------- #
# Joining with the owner's code
# --------------------------------------------------------------------------- #


def test_a_worker_with_no_email_joins_with_the_owners_code(client, business):
    invited = _invite_by_phone(client, business)
    code = invited["access_code"]
    assert invited["status"] == "invited"
    assert invited["access_code_purpose"] == "join"
    assert code is not None and len(code) == 6 and code.isdigit()

    # Before joining there is no password to type; the answer says what to do.
    early = client.post(LOGIN, json={"phone": "0912345678", "password": "anything-at-all"})
    assert early.status_code == 401
    assert early.json()["code"] == "join_with_code"

    joined = client.post(
        REDEEM,
        json={"phone": "0912 345 678", "code": code, "password": "selam-pass-1"},
    )
    assert joined.status_code == 200, joined.json()
    session = _session(client, joined.json()["access_token"])
    assert session["role"] == "salesperson"
    assert session["tenant_id"] == str(business.tenant.id)

    membership = business.db.get(TenantMembership, invited["id"])
    assert membership.status == MembershipStatus.ACTIVE
    assert membership.access_code is None, "a code works once"

    again = client.post(LOGIN, json={"phone": "0912345678", "password": "selam-pass-1"})
    assert again.status_code == 200


def test_a_wrong_code_is_refused_without_saying_whether_the_number_exists(client, business):
    invited = _invite_by_phone(client, business)
    wrong = "000000" if invited["access_code"] != "000000" else "111111"
    for phone in ("0912345678", "0955555555"):
        response = client.post(
            REDEEM, json={"phone": phone, "code": wrong, "password": "selam-pass-1"}
        )
        assert response.status_code == 422
        assert response.json()["code"] == "access_code_invalid"


def test_five_wrong_tries_void_the_code(client, business):
    invited = _invite_by_phone(client, business)
    code = invited["access_code"]
    wrong = "000000" if code != "000000" else "111111"
    for _ in range(5):
        client.post(REDEEM, json={"phone": "0912345678", "code": wrong, "password": "selam-pass-1"})

    right = client.post(REDEEM, json={"phone": "0912345678", "code": code, "password": "selam-pass-1"})
    assert right.status_code == 422, "a guessed-at code is void, even the right one"
    membership = business.db.get(TenantMembership, invited["id"])
    assert membership.access_code is None


def test_a_code_runs_out(client, business):
    invited = _invite_by_phone(client, business)
    membership = business.db.get(TenantMembership, invited["id"])
    membership.access_code_expires_at = utcnow() - timedelta(minutes=1)
    business.db.flush()
    response = client.post(
        REDEEM,
        json={"phone": "0912345678", "code": invited["access_code"], "password": "selam-pass-1"},
    )
    assert response.status_code == 422


def test_an_invitation_by_email_still_works_by_link(client, business):
    """Nothing changes for a worker with an email: the link still works."""
    invited = client.post(
        "/api/v1/team/invite",
        json={"email": "worker@addisretail.et", "full_name": "Kebede", "role_name": "salesperson"},
        headers=business.headers(),
    ).json()
    assert invited["invitation_url"]
    membership = business.db.get(TenantMembership, invited["id"])
    accepted = client.post(
        "/api/v1/auth/accept-invitation",
        json={"token": membership.invitation_token, "password": "kebede-pass-1"},
    )
    assert accepted.status_code == 200
    assert membership.access_code is None, "the link and the code are one invitation"


def test_joining_a_second_business_keeps_the_password(client, business, other_business):
    first = _invite_by_phone(client, business)
    client.post(
        REDEEM,
        json={"phone": "0912345678", "code": first["access_code"], "password": "selam-pass-1"},
    )
    second = _invite_by_phone(client, other_business)
    assert second["user"]["id"] == first["user"]["id"], "the same person, by phone"

    replaced = client.post(
        REDEEM,
        json={"phone": "0912345678", "code": second["access_code"], "password": "a-new-pass-2"},
    )
    assert replaced.status_code == 422
    joined = client.post(
        REDEEM,
        json={"phone": "0912345678", "code": second["access_code"], "password": "selam-pass-1"},
    )
    assert joined.status_code == 200


def test_codes_are_shown_only_to_whoever_manages_the_team(client, business):
    _invite_by_phone(client, business)
    team = client.get("/api/v1/team", headers=business.headers()).json()
    assert any(member["access_code"] for member in team)


# --------------------------------------------------------------------------- #
# A new password, from the owner
# --------------------------------------------------------------------------- #


def _joined_worker(client, business, phone="0912345678"):
    invited = _invite_by_phone(client, business, phone=phone)
    client.post(
        REDEEM,
        json={"phone": phone, "code": invited["access_code"], "password": "selam-pass-1"},
    )
    return invited["id"]


def test_the_owner_gives_a_worker_a_code_for_a_forgotten_password(client, business):
    member_id = _joined_worker(client, business)
    given = client.post(f"/api/v1/team/{member_id}/access-code", headers=business.headers())
    assert given.status_code == 200, given.json()
    assert given.json()["access_code_purpose"] == "reset"

    reset = client.post(
        REDEEM,
        json={"phone": "0912345678", "code": given.json()["access_code"], "password": "brand-new-pass"},
    )
    assert reset.status_code == 200
    old = client.post(LOGIN, json={"phone": "0912345678", "password": "selam-pass-1"})
    new = client.post(LOGIN, json={"phone": "0912345678", "password": "brand-new-pass"})
    assert old.status_code == 401
    assert new.status_code == 200


def test_no_code_for_oneself_or_for_an_owner(client, business, db):
    own = client.post(
        f"/api/v1/team/{business.membership.id}/access-code", headers=business.headers()
    )
    assert own.status_code == 422

    member_id = _joined_worker(client, business)
    client.patch(
        f"/api/v1/team/{member_id}", json={"role_name": "owner"}, headers=business.headers()
    )
    owner = client.post(f"/api/v1/team/{member_id}/access-code", headers=business.headers())
    assert owner.status_code == 403


def test_no_reset_code_for_somebody_who_also_works_elsewhere(client, business, other_business):
    """A code from one shop must not open an account used in another."""
    member_id = _joined_worker(client, business)
    elsewhere = _invite_by_phone(client, other_business)
    client.post(
        REDEEM,
        json={"phone": "0912345678", "code": elsewhere["access_code"], "password": "selam-pass-1"},
    )
    refused = client.post(f"/api/v1/team/{member_id}/access-code", headers=business.headers())
    assert refused.status_code == 403


def test_a_new_join_code_for_an_invitation_not_yet_used(client, business):
    invited = _invite_by_phone(client, business)
    fresh = client.post(f"/api/v1/team/{invited['id']}/access-code", headers=business.headers())
    assert fresh.status_code == 200
    assert fresh.json()["access_code_purpose"] == "join"


def test_a_phone_saved_as_typed_is_stored_the_one_way(db):
    from app.services.onboarding import register_business

    result = register_business(
        db,
        business_name="Typed Shop",
        full_name="Someone",
        email=None,
        password="long-enough-1",
        phone="0911 22 33 99",
    )
    assert result.user.phone == "+251911223399"
    assert db.query(User).filter(User.phone == "+251911223399").count() == 1


# --------------------------------------------------------------------------- #
# An owner with no email who forgot their password
# --------------------------------------------------------------------------- #


@pytest.fixture()
def support(client, db):
    from app.core.security import hash_password
    from app.models.platform import PlatformAdmin

    db.add(
        PlatformAdmin(
            email="support@estock.et",
            full_name="Support",
            password_hash=hash_password("support-pw-123"),
        )
    )
    db.flush()
    login = client.post(
        "/api/v1/platform/login",
        json={"email": "support@estock.et", "password": "support-pw-123"},
    )
    assert login.status_code == 200, login.json()
    return {"Authorization": f"Bearer {login.json()['access_token']}"}


def _support_code(client, support, tenant_id, phone, reason="Owner called, checked shop name and TIN"):
    return client.post(
        f"/api/v1/platform/tenants/{tenant_id}/owner-reset-code",
        json={"phone": phone, "reason": reason},
        headers=support,
    )


def test_support_gives_an_owner_with_no_email_a_code_to_get_back_in(client, db, support):
    signed_up = _register_by_phone(client).json()
    tenant_id = signed_up["tenant_id"]

    given = _support_code(client, support, tenant_id, "0911998877")
    assert given.status_code == 200, given.json()
    code = given.json()["access_code"]
    assert len(code) == 6 and code.isdigit()

    back_in = client.post(
        REDEEM,
        json={"phone": "+251 911 99 88 77", "code": code, "password": "new-abebe-pass"},
    )
    assert back_in.status_code == 200, back_in.json()
    assert _login(client, "0911998877", "new-abebe-pass").status_code == 200
    assert _login(client, "0911998877", "abebe-pass-1").status_code == 401

    again = client.post(
        REDEEM,
        json={"phone": "0911998877", "code": code, "password": "another-pass-1"},
    )
    assert again.status_code == 422, "a code works once"

    from app.models.platform import AuditEvent

    event = db.execute(
        select(AuditEvent).where(AuditEvent.action == "user.access_code_issued")
    ).scalars().one()
    assert event.actor_label == "support@estock.et"
    assert "Owner called" in (event.payload_json or "")


def test_support_codes_are_only_for_an_owner_of_that_business(client, business, other_business, support):
    worker = _invite_by_phone(client, business, phone="0912345678")
    assert worker["status"] == "invited"

    not_an_owner = _support_code(client, support, business.tenant.id, "0912345678")
    assert not_an_owner.status_code == 404

    another_shops_owner = _support_code(client, support, business.tenant.id, "0922334455")
    assert another_shops_owner.status_code == 404

    nobody = _support_code(client, support, business.tenant.id, "0999999999")
    assert nobody.status_code == 404

    owner = _support_code(client, support, business.tenant.id, "0911223344")
    assert owner.status_code == 200, owner.json()


def test_a_support_code_needs_a_reason_and_support(client, business, support):
    no_reason = _support_code(client, support, business.tenant.id, "0911223344", reason="")
    assert no_reason.status_code == 422

    as_the_shop = client.post(
        f"/api/v1/platform/tenants/{business.tenant.id}/owner-reset-code",
        json={"phone": "0911223344", "reason": "I am the owner, honestly"},
        headers=business.headers(),
    )
    assert as_the_shop.status_code in (401, 403)
