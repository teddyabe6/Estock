"""Choosing a new password with a code sent by SMS, and email reset told honestly.

Most people who use a shop's account have a phone and no email, and the
server may have no email set up at all.  A code by SMS to the number on the
account lets them choose a new password themselves.  Where neither SMS nor
email can reach anybody, the forms are told so and point to support.
"""

from __future__ import annotations

import logging
import re

import pytest
from sqlalchemy import select

from app.core.config import settings
from app.models.access import PhoneVerification
from app.services.phone_codes import send_code
from app.services.sms import LogSmsSender

WAYS = "/api/v1/auth/password-reset"
SEND = "/api/v1/auth/password-reset/phone-code"
RESET = "/api/v1/auth/password-reset/phone"
EMAIL = "/api/v1/auth/password-reset/request"
LOGIN = "/api/v1/auth/login"
OWNER_PHONE = "0911 22 33 44"
OWNER_STORED = "+251911223344"
NEW_PASSWORD = "a-brand-new-password"


def _last_code() -> str:
    _, text = LogSmsSender.sent[-1]
    return re.search(r"\b(\d{6})\b", text).group(1)


def _reset(client, code, phone=OWNER_PHONE, password=NEW_PASSWORD):
    return client.post(RESET, json={"phone": phone, "code": code, "password": password})


@pytest.fixture()
def live_server(monkeypatch):
    """A real deployment with neither an SMS provider nor SMTP set up."""
    monkeypatch.setattr(settings, "environment", "production")
    monkeypatch.setattr(settings, "sms_provider", "log")
    monkeypatch.setattr(settings, "smtp_host", None)


def test_an_owner_chooses_a_new_password_with_a_code_by_sms(client, business, db):
    signed_in = client.post(LOGIN, json={"phone": OWNER_PHONE, "password": "test-password-123"})
    old_headers = {"Authorization": f"Bearer {signed_in.json()['access_token']}"}
    assert client.get("/api/v1/auth/session", headers=old_headers).status_code == 200
    sent = client.post(SEND, json={"phone": OWNER_PHONE})
    assert sent.status_code == 200, sent.json()
    assert sent.json()["sent_to"].endswith("44")
    assert LogSmsSender.sent[-1][0] == OWNER_STORED

    changed = _reset(client, _last_code())
    assert changed.status_code == 200, changed.json()

    old = client.post(LOGIN, json={"phone": OWNER_PHONE, "password": "test-password-123"})
    new = client.post(LOGIN, json={"phone": OWNER_PHONE, "password": NEW_PASSWORD})
    assert old.status_code == 401
    assert new.status_code == 200
    # Every session signed in with the old password has ended.
    assert client.get("/api/v1/auth/session", headers=old_headers).status_code == 401
    assert business.owner.phone_verified_at is not None


def test_a_code_works_once(client, business):
    client.post(SEND, json={"phone": OWNER_PHONE})
    code = _last_code()
    assert _reset(client, code).status_code == 200
    again = _reset(client, code, password="yet-another-password")
    assert again.status_code == 422
    assert again.json()["code"] == "phone_code_none"


def test_a_number_without_an_account_gets_the_same_reply_and_no_sms(client, business):
    known = client.post(SEND, json={"phone": OWNER_PHONE}).json()
    LogSmsSender.sent.clear()
    unknown = client.post(SEND, json={"phone": "0944 00 00 00"})
    assert unknown.status_code == 200
    assert set(unknown.json()) == set(known)
    assert LogSmsSender.sent == []


def test_somebody_who_has_not_joined_is_told_to_use_the_owners_code(client, business):
    invited = client.post(
        "/api/v1/team/invite",
        json={"phone": "0912 34 56 78", "full_name": "Selam Gebru", "role_name": "salesperson"},
        headers=business.headers(),
    )
    assert invited.status_code == 201, invited.json()
    refused = client.post(SEND, json={"phone": "0912 34 56 78"})
    assert refused.status_code == 422
    assert refused.json()["code"] == "join_with_code"
    assert LogSmsSender.sent == []


def test_a_disabled_account_is_sent_no_code(client, business, db):
    business.owner.is_active = False
    db.flush()
    answer = client.post(SEND, json={"phone": OWNER_PHONE})
    assert answer.status_code == 200
    assert LogSmsSender.sent == []


def test_wrong_codes_are_counted_and_then_the_code_stops_working(client, business, db):
    client.post(SEND, json={"phone": OWNER_PHONE})
    right = _last_code()
    wrong = "000000" if right != "000000" else "111111"
    answers = [_reset(client, wrong).json()["code"] for _ in range(5)]
    assert answers == ["phone_code_wrong"] * 4 + ["phone_code_locked"]
    assert _reset(client, right).json()["code"] == "phone_code_locked"
    assert client.post(
        LOGIN, json={"phone": OWNER_PHONE, "password": "test-password-123"}
    ).status_code == 200


def test_a_sign_up_code_does_not_reset_a_password(client, business, db):
    send_code(db, phone=OWNER_STORED, purpose="register", language="en")
    db.flush()
    answer = _reset(client, _last_code())
    assert answer.status_code == 422
    assert answer.json()["code"] == "phone_code_none"
    purposes = db.execute(
        select(PhoneVerification.purpose).where(PhoneVerification.phone == OWNER_STORED)
    ).scalars().all()
    assert purposes == ["register"]


def test_the_number_must_be_a_mobile(client, business):
    answer = client.post(SEND, json={"phone": "011 551 2233"})
    assert answer.status_code == 422
    assert LogSmsSender.sent == []


def test_the_forms_are_told_which_ways_work(client, live_server, monkeypatch):
    assert client.get(WAYS).json() == {"sms": False, "email": False}
    monkeypatch.setattr(settings, "sms_provider", "afromessage")
    monkeypatch.setattr(settings, "afromessage_token", "a-token")
    monkeypatch.setattr(settings, "smtp_host", "smtp.example.com")
    assert client.get(WAYS).json() == {"sms": True, "email": True}


def test_on_a_developers_machine_both_ways_go_to_the_log(client):
    assert client.get(WAYS).json() == {"sms": True, "email": True}


def test_without_an_sms_provider_the_form_says_to_call_support(client, business, live_server):
    english = client.post(SEND, json={"phone": OWNER_PHONE})
    amharic = client.post(SEND, json={"phone": OWNER_PHONE}, headers={"Accept-Language": "am"})
    assert english.status_code == 503
    assert english.json()["code"] == "sms_unavailable"
    assert "support" in english.json()["message"]
    assert "ድጋፍ" in amharic.json()["message"]
    assert LogSmsSender.sent == []


def test_without_smtp_an_email_reset_is_refused_rather_than_promised(client, business, live_server):
    answer = client.post(EMAIL, json={"email": business.owner.email})
    assert answer.status_code == 503
    assert answer.json()["code"] == "email_unavailable"
    assert business.owner.password_reset_token is None


def test_a_live_servers_log_never_holds_a_reset_link(client, business, monkeypatch, caplog):
    monkeypatch.setattr(settings, "environment", "production")
    monkeypatch.setattr(settings, "smtp_host", "smtp.example.com")
    monkeypatch.setattr("app.services.notifications.email_configured", lambda: False)
    monkeypatch.setattr("app.services.notifications.emails_reach_people", lambda: True)
    monkeypatch.setattr("app.api.v1.routers.auth.emails_reach_people", lambda: True)
    with caplog.at_level(logging.INFO):
        assert client.post(EMAIL, json={"email": business.owner.email}).status_code == 200
    token = business.owner.password_reset_token
    assert token
    assert token not in caplog.text


class _FakeSmtp:
    """Stands in for smtplib.SMTP and remembers what it was asked to do."""

    last: _FakeSmtp | None = None

    def __init__(self, host, port, timeout=None):
        self.host, self.port, self.steps, self.sent = host, port, [], []
        _FakeSmtp.last = self

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        self.steps.append("quit")

    def starttls(self, context=None):
        self.steps.append("starttls")

    def login(self, username, password):
        self.steps.append(f"login:{username}")

    def send_message(self, message):
        self.sent.append(message)


def test_with_smtp_set_up_the_reset_link_is_emailed(client, business, monkeypatch):
    monkeypatch.setattr(settings, "environment", "production")
    monkeypatch.setattr(settings, "smtp_host", "smtp.example.com")
    monkeypatch.setattr(settings, "smtp_username", "mailer")
    monkeypatch.setattr(settings, "smtp_password", "secret")
    monkeypatch.setattr(settings, "smtp_from", "Suqe <no-reply@suqe.et>")
    monkeypatch.setattr("app.services.notifications.smtplib.SMTP", _FakeSmtp)

    answer = client.post(EMAIL, json={"email": business.owner.email})
    assert answer.status_code == 200
    smtp = _FakeSmtp.last
    assert (smtp.host, smtp.port) == ("smtp.example.com", 587)
    assert smtp.steps == ["starttls", "login:mailer", "quit"]
    [message] = smtp.sent
    assert message["To"] == business.owner.email
    assert message["From"] == "Suqe <no-reply@suqe.et>"
    assert business.owner.password_reset_token in message.get_content()
