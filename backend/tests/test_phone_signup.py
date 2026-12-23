"""A new shop confirms its phone number with a code sent by SMS.

Only Ethio Telecom (09…) and Safaricom (07…) mobile numbers are accepted:
the only kind an SMS reaches.  While the platform asks new shops to confirm
their number, sign-up needs the proof that the right code was typed.
"""

from __future__ import annotations

import logging
import re
from datetime import timedelta

import httpx
import pytest

from app.core.db import utcnow
from app.core.phone import ethiopian_mobile, masked, mobile_operator
from app.models.access import PhoneVerification, User
from app.models.platform import FeatureFlag
from app.services.sms import LogSmsSender, SmsSender, set_sms_sender
from tests.test_platform_settings import admin_headers  # noqa: F401  (fixture)

PHONE = "0911 22 33 77"
STORED = "+251911223377"


@pytest.fixture()
def verifying(db):
    """The platform asks new shops to confirm their number."""
    db.add(FeatureFlag(key="verify_phone_at_signup", tenant_id=None, enabled=True))
    db.flush()


def _send(client, phone=PHONE, **headers):
    return client.post("/api/v1/auth/phone-code", json={"phone": phone}, headers=headers)


def _last_code() -> str:
    to, text = LogSmsSender.sent[-1]
    return re.search(r"\b(\d{6})\b", text).group(1)


def _verify(client, code, phone=PHONE):
    return client.post("/api/v1/auth/phone-code/verify", json={"phone": phone, "code": code})


def _register(client, *, phone=PHONE, token=None, email=None):
    return client.post(
        "/api/v1/auth/register",
        json={
            "business_name": "Abeba Suq",
            "full_name": "Abeba Tesfaye",
            "phone": phone,
            "email": email,
            "password": "a-good-password",
            "phone_token": token,
        },
    )


# --------------------------------------------------------------------------- #
# Which numbers are mobile numbers
# --------------------------------------------------------------------------- #


@pytest.mark.parametrize(
    ("typed", "stored", "network"),
    [
        ("0911223344", "+251911223344", "Ethio Telecom"),
        ("+251 911 22 33 44", "+251911223344", "Ethio Telecom"),
        ("251-911-223344", "+251911223344", "Ethio Telecom"),
        ("911223344", "+251911223344", "Ethio Telecom"),
        ("0711 22 33 44", "+251711223344", "Safaricom"),
        ("+251700123456", "+251700123456", "Safaricom"),
    ],
)
def test_ethio_telecom_and_safaricom_numbers_are_mobiles(typed, stored, network):
    assert ethiopian_mobile(typed) == stored
    assert mobile_operator(stored) == network


@pytest.mark.parametrize(
    "typed",
    [
        "0111 23 45 67",  # an Addis Ababa landline
        "0581 12 34 56",  # a Bahir Dar landline
        "+254712345678",  # a Kenyan Safaricom number
        "0811223344",
        "091122334",  # a digit short
        "09112233445",  # a digit long
        "ninety one",
    ],
)
def test_anything_else_is_refused(typed):
    with pytest.raises(ValueError, match="Ethio Telecom"):
        ethiopian_mobile(typed)


def test_a_number_is_shown_half_hidden():
    assert masked("+251911223344") == "0911 •• •• 44"


# --------------------------------------------------------------------------- #
# Sign-up while the platform does not ask
# --------------------------------------------------------------------------- #


def test_without_the_switch_nothing_is_sent_and_sign_up_works_as_before(client):
    answer = _send(client)
    assert answer.status_code == 200
    assert answer.json() == {"required": False}
    assert LogSmsSender.sent == []

    created = _register(client)
    assert created.status_code == 201, created.text
    assert created.json()["user"]["phone"] == STORED


def test_sign_up_refuses_a_number_no_sms_can_reach(client):
    landline = _register(client, phone="0111 23 45 67")
    assert landline.status_code == 422
    assert "Ethio Telecom (09…) or Safaricom (07…)" in landline.json()["message"]

    amharic = client.post(
        "/api/v1/auth/register",
        json={
            "business_name": "Abeba Suq",
            "full_name": "Abeba Tesfaye",
            "phone": "+254712345678",
            "password": "a-good-password",
        },
        headers={"Accept-Language": "am"},
    )
    assert amharic.json()["message"].startswith("የኢትዮ ቴሌኮም (09…) ወይም የሳፋሪኮም (07…)")


# --------------------------------------------------------------------------- #
# Sign-up while the platform asks
# --------------------------------------------------------------------------- #


def test_a_code_goes_by_sms_and_the_right_one_opens_the_shop(client, db, verifying):
    sent = _send(client)
    assert sent.status_code == 200, sent.text
    assert sent.json() == {
        "required": True,
        "sent_to": "0911 •• •• 77",
        "operator": "Ethio Telecom",
        "expires_in_seconds": 600,
        "resend_in_seconds": 60,
    }
    to, text = LogSmsSender.sent[-1]
    assert to == STORED
    assert text.startswith("Suqe: your code is ")
    stored = db.query(PhoneVerification).one()
    assert _last_code() not in stored.code_hash, "only a keyed hash is kept"

    confirmed = _verify(client, _last_code())
    assert confirmed.status_code == 200, confirmed.text
    token = confirmed.json()["phone_token"]

    created = _register(client, token=token)
    assert created.status_code == 201, created.text
    owner = db.query(User).filter(User.phone == STORED).one()
    assert owner.phone_verified_at is not None


def test_sign_up_without_the_code_is_refused(client, verifying):
    refused = _register(client)
    assert refused.status_code == 422
    assert refused.json()["code"] == "phone_not_verified"

    no_phone = _register(client, phone=None, email="abeba@example.com")
    assert no_phone.status_code == 422
    assert "mobile number is needed" in no_phone.json()["message"]


def test_a_token_for_one_number_does_not_open_a_shop_for_another(client, verifying):
    _send(client)
    token = _verify(client, _last_code()).json()["phone_token"]
    other = _register(client, phone="0911 99 88 66", token=token)
    assert other.status_code == 422
    assert other.json()["code"] == "phone_not_verified"


def test_wrong_codes_count_and_five_stop_the_code(client, db, verifying):
    _send(client)
    right = _last_code()
    wrong = "000000" if right != "000000" else "111111"

    for _ in range(4):
        answer = _verify(client, wrong)
        assert answer.status_code == 422
        assert answer.json()["code"] == "phone_code_wrong"
    assert db.query(PhoneVerification).one().attempts == 4, "kept despite the refusal"

    fifth = _verify(client, wrong)
    assert fifth.json()["code"] == "phone_code_locked"
    # Even the right code no longer works: a new one has to be asked for.
    assert _verify(client, right).json()["code"] == "phone_code_locked"


def test_an_old_code_has_expired(client, db, verifying):
    _send(client)
    entry = db.query(PhoneVerification).one()
    entry.expires_at = utcnow() - timedelta(seconds=1)
    db.flush()
    answer = _verify(client, _last_code())
    assert answer.status_code == 422
    assert answer.json()["code"] == "phone_code_expired"


def test_a_code_works_once(client, verifying):
    _send(client)
    code = _last_code()
    assert _verify(client, code).status_code == 200
    again = _verify(client, code)
    assert again.json()["code"] == "phone_code_none"


def test_codes_are_rationed_per_number(client, db, verifying):
    assert _send(client).status_code == 200
    too_soon = _send(client)
    assert too_soon.status_code == 429
    assert "Wait a minute" in too_soon.json()["message"]

    # Four more, each a minute apart: the sixth in a day is refused.
    for _ in range(4):
        for entry in db.query(PhoneVerification).all():
            entry.created_at = entry.created_at - timedelta(minutes=2)
        db.flush()
        assert _send(client).status_code == 200
    for entry in db.query(PhoneVerification).all():
        entry.created_at = entry.created_at - timedelta(minutes=2)
    db.flush()
    sixth = _send(client)
    assert sixth.status_code == 429
    assert "Too many codes for this number today" in sixth.json()["message"]


def test_a_number_that_already_has_an_account_gets_no_code(client, verifying):
    _send(client)
    token = _verify(client, _last_code()).json()["phone_token"]
    assert _register(client, token=token).status_code == 201

    again = _send(client)
    assert again.status_code == 409
    assert "already exists" in again.json()["message"]


def test_the_sms_is_in_amharic_when_the_app_is(client, verifying):
    _send(client, **{"Accept-Language": "am"})
    _to, text = LogSmsSender.sent[-1]
    assert text.startswith("ሱቄ፦ ኮድዎ ")
    assert re.search(r"\d{6}", text)


def test_a_provider_that_fails_says_so(client, verifying):
    class Down(SmsSender):
        def send(self, to: str, message: str) -> bool:
            return False

    set_sms_sender(Down())
    try:
        answer = _send(client)
    finally:
        set_sms_sender(None)
    assert answer.status_code == 503
    assert "could not be sent" in answer.json()["message"]


# --------------------------------------------------------------------------- #
# What the form asks for
# --------------------------------------------------------------------------- #


def test_the_form_learns_up_front_whether_a_mobile_number_is_needed(client, db):
    needs = client.get("/api/v1/auth/register").json()
    assert (needs["open"], needs["verify_phone"]) == (True, False)

    db.add(FeatureFlag(key="verify_phone_at_signup", tenant_id=None, enabled=True))
    db.flush()

    needs = client.get("/api/v1/auth/register").json()
    assert (needs["open"], needs["verify_phone"]) == (True, True)


def test_the_form_says_how_long_a_new_shop_is_free_and_it_is_that_long(client, db, monkeypatch):
    """Three months free at launch: the form and the shop's trial agree."""
    from datetime import timedelta

    from sqlalchemy import select

    from app.core.clock import local_today
    from app.core.config import settings
    from app.models.platform import Subscription, Tenant

    monkeypatch.setattr(settings, "default_trial_days", 90)

    assert client.get("/api/v1/auth/register").json()["trial_days"] == 90
    opened = client.post(
        "/api/v1/auth/register",
        json={
            "business_name": "Launch Shop",
            "full_name": "Hirut Alemu",
            "phone": "0911556677",
            "password": "a-good-password-1",
        },
    )
    assert opened.status_code == 201, opened.text
    tenant = db.execute(select(Tenant).where(Tenant.name == "Launch Shop")).scalar_one()
    subscription = db.execute(
        select(Subscription).where(Subscription.tenant_id == tenant.id)
    ).scalar_one()
    assert subscription.trial_ends_on == local_today(tenant.timezone) + timedelta(days=90)


def test_with_the_switch_on_an_email_alone_does_not_open_a_shop(client, verifying):
    response = _register(client, phone=None, email="abeba@example.com")

    assert response.status_code == 422
    assert "A mobile number is needed to open a shop" in str(response.json())


def test_no_sms_is_paid_for_while_sign_up_is_closed(client, db, verifying):
    db.add(FeatureFlag(key="registration_open", tenant_id=None, enabled=False))
    db.flush()

    assert client.get("/api/v1/auth/register").json()["open"] is False
    response = _send(client)

    assert response.status_code == 403
    assert LogSmsSender.sent == []


@pytest.mark.parametrize(
    ("provider", "token", "sends"),
    [
        ("log", None, False),
        ("afromessage", None, False),
        ("afromessage", "a-token", True),
        ("afromesage", "a-token", False),
    ],
)
def test_codes_start_on_only_when_an_sms_can_really_leave(monkeypatch, provider, token, sends):
    from app.core.config import settings
    from app.services import sms

    monkeypatch.setattr(settings, "sms_provider", provider)
    monkeypatch.setattr(settings, "afromessage_token", token)

    assert sms.provider_configured() is sends


# --------------------------------------------------------------------------- #
# When AfroMessage does not take a code
# --------------------------------------------------------------------------- #


@pytest.fixture()
def afromessage(monkeypatch):
    """AfroMessage as a live server has it, but answering ``answers`` in turn.

    Through httpx itself, so that what httpx writes in the log is seen too.
    """
    from app.core.config import settings
    from app.services import sms

    answers, asked = [], []

    def answer(request):
        asked.append(request)
        return answers.pop(0)

    transport = httpx.MockTransport(answer)

    def get(url, **options):
        with httpx.Client(transport=transport) as client:
            return client.get(url, **options)

    monkeypatch.setattr(settings, "sms_provider", "afromessage")
    monkeypatch.setattr(settings, "afromessage_token", "a-token")
    monkeypatch.setattr(sms.httpx, "get", get)
    return answers, asked


def _refused(why):
    return httpx.Response(200, json={"acknowledge": "error", "response": {"errors": [why]}})


def _taken():
    return httpx.Response(200, json={"acknowledge": "success", "response": {"status": "sent"}})


def test_a_refused_code_is_explained_to_the_operator_and_costs_nothing(
    client, db, verifying, afromessage, admin_headers  # noqa: F811
):
    answers, asked = afromessage
    answers += [_refused("Your account may send to its own number only"), _taken()]

    refused = _send(client)

    assert refused.status_code == 503
    assert refused.json()["code"] == "sms_not_sent"
    assert "own number" not in refused.text, "the reason is for the operator"
    rows = client.get("/api/v1/platform/audit-events", headers=admin_headers).json()["items"]
    (row,) = [row for row in rows if row["action"] == "platform.sms_not_sent"]
    assert row["summary"] == (
        "The code for 0911 •• •• 77 was not sent: "
        "Your account may send to its own number only (HTTP 200)"
    )
    # Nobody got it, so there is no minute to wait before the next one.
    assert _send(client).status_code == 200
    assert len(asked) == 2


def test_a_code_never_reaches_the_log(client, verifying, afromessage, caplog):
    answers, asked = afromessage
    answers += [_taken(), _refused("Sender not verified")]
    caplog.set_level(logging.DEBUG)

    assert _send(client).status_code == 200
    assert _send(client, "0711 22 33 88").status_code == 503

    codes = [re.search(r"\b(\d{6})\b", request.url.params["message"]).group(1) for request in asked]
    assert len(codes) == 2
    for code in codes:
        assert code not in caplog.text
    assert "Sender not verified" in caplog.text
