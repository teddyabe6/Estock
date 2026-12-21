"""The operator console's second step after the password (PRD 5.2).

The console reaches every shop.  After the password comes the six-digit code
from an authenticator app, set up at the first sign-in; recovery codes, each
good once, are for a lost phone.  A session opened without the second step,
or before it was cleared, is refused.
"""

from __future__ import annotations

import base64
import json

import pytest
from sqlalchemy import select

from app.core import second_step
from app.core.config import settings
from app.core.security import create_access_token, hash_password, password_fingerprint
from app.models.platform import AuditEvent, PlatformAdmin

EMAIL = "ops@suqe.et"
PASSWORD = "a-long-operator-password"


@pytest.fixture()
def operator(db) -> PlatformAdmin:
    admin = PlatformAdmin(email=EMAIL, full_name="Operator", password_hash=hash_password(PASSWORD))
    db.add(admin)
    db.flush()
    return admin


def _login(client, **extra):
    return client.post(
        "/api/v1/platform/login", json={"email": EMAIL, "password": PASSWORD, **extra}
    )


def _set_up(client):
    """First sign-in: scan, then confirm one code."""
    first = _login(client).json()
    code = second_step.code_at(first["secret"], second_step.current_step())
    done = client.post(
        "/api/v1/platform/login/second-step",
        json={"setup_token": first["setup_token"], "code": code},
    )
    assert done.status_code == 200, done.text
    return first, done.json()


def _console(client, token):
    return client.get("/api/v1/platform/plans", headers={"Authorization": f"Bearer {token}"})


# --------------------------------------------------------------------------- #
# The codes themselves
# --------------------------------------------------------------------------- #

RFC_SECRET = base64.b32encode(b"12345678901234567890").decode().rstrip("=")


def test_codes_are_the_ones_every_authenticator_app_shows():
    """RFC 6238's own examples, cut to six digits as the apps show them."""
    assert second_step.code_at(RFC_SECRET, 59 // 30) == "287082"
    assert second_step.code_at(RFC_SECRET, 1111111109 // 30) == "081804"
    assert second_step.code_at(RFC_SECRET, 2000000000 // 30) == "279037"


def test_a_code_from_just_before_or_after_is_taken_and_no_further():
    now = 1_800_000_000
    here = second_step.current_step(now)
    for drift, taken in ((-1, True), (0, True), (1, True), (-2, False), (2, False)):
        code = second_step.code_at(RFC_SECRET, here + drift)
        assert (second_step.matching_step(RFC_SECRET, code, now=now) is not None) is taken
    assert second_step.matching_step(RFC_SECRET, "12345", now=now) is None
    assert second_step.matching_step(RFC_SECRET, "abcdef", now=now) is None


def test_the_secret_is_sealed_with_the_servers_key(monkeypatch):
    secret = second_step.new_secret()
    sealed = second_step.seal(secret)
    assert secret not in sealed
    assert second_step.unseal(sealed) == secret

    raw = bytearray(base64.urlsafe_b64decode(sealed))
    raw[20] ^= 1
    with pytest.raises(ValueError):
        second_step.unseal(base64.urlsafe_b64encode(bytes(raw)).decode())
    monkeypatch.setattr(settings, "secret_key", settings.secret_key + "-another")
    with pytest.raises(ValueError):
        second_step.unseal(sealed)


# --------------------------------------------------------------------------- #
# Signing in
# --------------------------------------------------------------------------- #


def test_the_first_sign_in_sets_the_app_up_before_anything_opens(client, db, operator):
    first = _login(client)

    assert first.status_code == 200
    body = first.json()
    assert body["second_step"] == "setup"
    assert "access_token" not in body
    assert body["otpauth_uri"].startswith("otpauth://totp/Suqe%3Aops%40suqe.et?secret=")
    assert "issuer=Suqe" in body["otpauth_uri"]
    assert body["qr_svg"].startswith("data:image/svg+xml")
    # Nothing is kept until the app has shown it can make a code.
    assert operator.second_step_since is None

    # The setup token is not a session, for the console or anything else.
    assert _console(client, body["setup_token"]).status_code in (401, 403)

    wrong = client.post(
        "/api/v1/platform/login/second-step",
        json={"setup_token": body["setup_token"], "code": "000000"},
    )
    assert wrong.status_code == 401
    assert wrong.json()["code"] == "second_step_wrong"
    assert operator.second_step_since is None


def test_one_code_from_the_app_turns_it_on_with_recovery_codes(client, db, operator):
    _, done = _set_up(client)

    assert _console(client, done["access_token"]).status_code == 200
    assert len(done["recovery_codes"]) == 8
    assert len(set(done["recovery_codes"])) == 8
    assert operator.second_step_since is not None
    # Kept sealed, and of the recovery codes only a digest.
    assert done["recovery_codes"][0] not in (operator.recovery_codes or "")
    assert second_step.unseal(operator.second_step_secret)
    kept = db.execute(
        select(AuditEvent).where(AuditEvent.action == "platform.admin_second_step_set")
    ).scalars().all()
    assert len(kept) == 1

    # Once on, it cannot be set up over the top with a second token.
    again = _login(client)
    assert again.json() == {"second_step": "code"}


def test_after_that_the_password_alone_opens_nothing(client, db, operator):
    first, _ = _set_up(client)
    operator.second_step_last = None  # a later code, as a later day would bring
    db.flush()

    asked = _login(client)
    assert asked.status_code == 200
    assert asked.json() == {"second_step": "code"}

    code = second_step.code_at(first["secret"], second_step.current_step() + 1)
    opened = _login(client, code=code)
    assert opened.status_code == 200, opened.text
    assert _console(client, opened.json()["access_token"]).status_code == 200

    # The same code twice is somebody who saw it over a shoulder.
    replayed = _login(client, code=code)
    assert replayed.status_code == 401
    assert _login(client, code="123456").status_code == 401


def test_a_wrong_password_says_nothing_about_the_second_step(client, operator):
    _set_up(client)
    answer = client.post(
        "/api/v1/platform/login",
        json={"email": EMAIL, "password": "not-the-password", "code": "123456"},
    )
    assert answer.status_code == 401
    assert answer.json()["message"] == "Email or password is incorrect"


def test_a_recovery_code_opens_the_console_once(client, db, operator):
    _, done = _set_up(client)
    spare = done["recovery_codes"][3]

    opened = _login(client, code=spare.lower())
    assert opened.status_code == 200, opened.text
    assert _login(client, code=spare).status_code == 401
    assert len(json.loads(operator.recovery_codes)) == 7
    used = db.execute(
        select(AuditEvent).where(AuditEvent.action == "platform.admin_recovery_code_used")
    ).scalars().all()
    assert [event.summary for event in used] == [f"{EMAIL} signed in with a recovery code; 7 left"]


def test_a_session_without_the_second_step_is_refused(client, db, operator):
    _set_up(client)
    # A token as the console gave them before there was a second step.
    old = create_access_token(
        subject=operator.id,
        tenant_id=None,
        is_platform_admin=True,
        extra_claims={"pwd": password_fingerprint(operator.password_hash)},
    )

    answer = _console(client, old)

    assert answer.status_code == 401
    assert answer.json()["code"] == "second_step_required"


def test_an_operator_who_never_set_it_up_has_no_session_at_all(client, operator):
    token = create_access_token(
        subject=operator.id,
        tenant_id=None,
        is_platform_admin=True,
        extra_claims={"pwd": password_fingerprint(operator.password_hash), "mfa": None},
    )
    assert _console(client, token).status_code == 401


def test_a_setup_started_before_a_new_password_is_void(client, db, operator):
    first = _login(client).json()
    operator.password_hash = hash_password("a-brand-new-long-password")
    db.flush()

    code = second_step.code_at(first["secret"], second_step.current_step())
    answer = client.post(
        "/api/v1/platform/login/second-step",
        json={"setup_token": first["setup_token"], "code": code},
    )
    assert answer.status_code == 401
    assert operator.second_step_since is None
