"""Passwords and the sessions opened with them."""

from __future__ import annotations

from decimal import Decimal

from app.core.security import hash_password, verify_password
from app.services.phone_codes import issue_token

API = "/api/v1"

#: Thirty Amharic letters: thirty characters, ninety bytes.
LONG_AMHARIC = "የሱቄ ሱቅ ባለቤት ረጅም የይለፍ ቃል ነው እሺ"


def _bearer(token: str) -> dict:
    return {"Authorization": f"Bearer {token}"}


def test_a_long_password_in_amharic_opens_a_shop_and_signs_in(client):
    """An Amharic letter is three bytes; twenty-five of them once crashed sign-up."""
    assert len(LONG_AMHARIC) <= 72 < len(LONG_AMHARIC.encode("utf-8"))
    opened = client.post(
        f"{API}/auth/register",
        json={
            "business_name": "ረጅም ቃል ሱቅ",
            "full_name": "Almaz",
            "email": "almaz@example.com",
            "password": LONG_AMHARIC,
        },
    )
    assert opened.status_code == 201, opened.text

    signed_in = client.post(
        f"{API}/auth/login", json={"email": "almaz@example.com", "password": LONG_AMHARIC}
    )
    assert signed_in.status_code == 200, signed_in.text


def test_every_letter_of_a_long_password_counts():
    """Two long passwords that start the same are still two passwords."""
    stored = hash_password(LONG_AMHARIC)
    assert verify_password(LONG_AMHARIC, stored)
    assert not verify_password(LONG_AMHARIC[:-1] + "ሀ", stored)
    assert not verify_password(LONG_AMHARIC[:24], stored)


def test_a_short_password_is_stored_as_it_always_was():
    """Passwords already saved must go on working."""
    import bcrypt

    stored = bcrypt.hashpw(b"test-password-123", bcrypt.gensalt()).decode()
    assert verify_password("test-password-123", stored)
    assert not verify_password("test-password-124", stored)


def test_a_token_that_is_not_a_session_is_refused_not_a_crash(client):
    """The token that proves a phone number is signed with the same key."""
    phone_token = issue_token("+251911000001", "register")
    for path in ("/auth/session", "/auth/memberships", "/products"):
        refused = client.get(f"{API}{path}", headers=_bearer(phone_token))
        assert refused.status_code == 401, (path, refused.text)


def test_a_new_password_ends_the_sessions_opened_with_the_old_one(client, business):
    """Somebody who changes their password after losing a phone expects this."""
    old = client.post(
        f"{API}/auth/login",
        json={"email": business.owner.email, "password": "test-password-123"},
    ).json()["access_token"]
    assert client.get(f"{API}/team", headers=_bearer(old)).status_code == 200

    client.post(f"{API}/auth/password-reset/request", json={"email": business.owner.email})
    business.db.refresh(business.owner)
    changed = client.post(
        f"{API}/auth/password-reset/confirm",
        json={"token": business.owner.password_reset_token, "password": "a-brand-new-password-1"},
    )
    assert changed.status_code == 200, changed.text

    assert client.get(f"{API}/team", headers=_bearer(old)).status_code == 401
    assert client.get(f"{API}/auth/memberships", headers=_bearer(old)).status_code == 401

    new = client.post(
        f"{API}/auth/login",
        json={"email": business.owner.email, "password": "a-brand-new-password-1"},
    ).json()["access_token"]
    assert client.get(f"{API}/team", headers=_bearer(new)).status_code == 200


def test_a_session_from_before_this_check_still_works_until_it_runs_out(client, business):
    """Phones keep their token; a release must not sign everybody out."""
    from app.core.security import create_access_token

    older = create_access_token(subject=business.owner.id, tenant_id=business.tenant.id)
    assert client.get(f"{API}/team", headers=_bearer(older)).status_code == 200


def test_the_session_says_what_tax_the_shop_adds(client, business):
    """A till shows the total before the sale is sent, so it needs the rate."""
    session = client.get("/api/v1/auth/session", headers=business.headers()).json()
    assert session["default_tax_rate"] is None

    business.tenant.default_tax_rate = Decimal("0.15")
    business.db.flush()
    session = client.get("/api/v1/auth/session", headers=business.headers()).json()
    assert Decimal(session["default_tax_rate"]) == Decimal("0.15")
