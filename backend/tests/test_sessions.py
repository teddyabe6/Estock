"""Passwords and the sessions opened with them."""

from __future__ import annotations

from app.core.security import hash_password, verify_password

API = "/api/v1"

#: Thirty Amharic letters: thirty characters, ninety bytes.
LONG_AMHARIC = "የሱቄ ሱቅ ባለቤት ረጅም የይለፍ ቃል ነው እሺ"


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
