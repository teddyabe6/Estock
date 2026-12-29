"""The server's command line: how a live server gets its platform admin.

A live server has no demo data, so ``python -m app.manage`` is the only way
in to the console.  The demo data, whose passwords are in this repository,
is refused there.
"""

from __future__ import annotations

import io
from contextlib import contextmanager

import httpx
import pytest
from sqlalchemy import select

from app import manage
from app.core.config import settings
from app.models.platform import AuditEvent, PlatformAdmin

PASSWORD = "a-long-admin-password-1"


@contextmanager
def _test_session(db):
    """The command's session is the test's own, rolled back afterwards."""
    yield db


def _run(db, *argv, password=None):
    stdin = io.StringIO(f"{password}\n") if password is not None else None
    return manage.main(list(argv), session=lambda: _test_session(db), stdin=stdin)


def _create(db, email="hana@suqe.et", password=PASSWORD):
    return _run(
        db, "create-admin", "--email", email, "--name", "Hana Girma", "--password-stdin",
        password=password,
    )


def _sign_in(client, db, email="hana@suqe.et", password=PASSWORD):
    """The password and the second step, as the console asks for them."""
    from tests.conftest import operator_login

    return operator_login(client, db, email, password)


def _console(client, token):
    return client.get("/api/v1/platform/plans", headers={"Authorization": f"Bearer {token}"})


def test_the_first_admin_is_made_on_the_command_line_and_signs_in(client, db, capsys):
    assert _create(db, email="Hana@Suqe.ET") == 0

    assert "Created platform administrator hana@suqe.et" in capsys.readouterr().out
    signed_in = _sign_in(client, db)
    assert signed_in.status_code == 200, signed_in.text
    assert _console(client, signed_in.json()["access_token"]).status_code == 200
    kept = db.execute(
        select(AuditEvent).where(AuditEvent.action == "platform.admin_created")
    ).scalars().all()
    assert [event.summary for event in kept] == ["Platform administrator hana@suqe.et created"]


def test_a_short_password_and_a_second_account_for_one_email_are_refused(db, capsys):
    assert _create(db, password="too-short") == 1
    assert "at least 12 characters" in capsys.readouterr().err
    assert db.execute(select(PlatformAdmin)).first() is None

    assert _create(db) == 0
    assert _create(db, email="HANA@suqe.et") == 1
    assert "already a platform administrator" in capsys.readouterr().err


def test_a_new_password_ends_the_sessions_opened_with_the_old_one(client, db):
    _create(db)
    old_session = _sign_in(client, db).json()["access_token"]

    assert _run(db, "set-admin-password", "--email", "hana@suqe.et", "--password-stdin",
                password="another-long-password-2") == 0

    assert _console(client, old_session).status_code == 401
    assert _sign_in(client, db).status_code == 401
    fresh = _sign_in(client, db, password="another-long-password-2")
    assert fresh.status_code == 200
    assert _console(client, fresh.json()["access_token"]).status_code == 200


def test_a_disabled_admin_is_out_at_once(client, db, capsys):
    _create(db)
    session = _sign_in(client, db).json()["access_token"]

    assert _run(db, "disable-admin", "--email", "hana@suqe.et") == 0

    assert _console(client, session).status_code == 401
    assert _sign_in(client, db).status_code == 401
    assert _run(db, "list-admins") == 0
    assert "hana@suqe.et\tHana Girma\tdisabled" in capsys.readouterr().out


def test_the_password_is_typed_twice_and_must_match(db, monkeypatch, capsys):
    answers = iter([PASSWORD, PASSWORD + "x"])
    monkeypatch.setattr(manage.getpass, "getpass", lambda prompt="": next(answers))

    code = _run(db, "create-admin", "--email", "hana@suqe.et", "--name", "Hana Girma")

    assert code == 1
    assert "not the same" in capsys.readouterr().err
    assert db.execute(select(PlatformAdmin)).first() is None


def test_an_admin_nobody_has_is_said_so(db, capsys):
    assert _run(db, "disable-admin", "--email", "nobody@suqe.et") == 1
    assert "No platform administrator has the email" in capsys.readouterr().err


def test_demo_data_is_refused_on_a_live_server(monkeypatch):
    """Its owner and its platform admin have passwords anybody can read here."""
    from app import seed

    monkeypatch.setattr(settings, "environment", "production")

    with pytest.raises(SystemExit) as refused:
        seed.seed()
    assert "Refusing to load demo data" in str(refused.value)


def test_a_shop_is_erased_from_the_command_line_with_a_reason(db, business, capsys):
    slug, tenant_id = business.tenant.slug, business.tenant.id
    stdin = io.StringIO(f"{slug}\n")
    code = manage.main(
        ["erase-shop", "--slug", slug, "--reason", "owner asked by phone"],
        session=lambda: _test_session(db),
        stdin=stdin,
    )
    assert code == 0, capsys.readouterr().err
    db.expire_all()
    from app.models.platform import Tenant

    assert db.get(Tenant, tenant_id) is None
    record = db.execute(
        select(AuditEvent).where(AuditEvent.action == "tenant.erased")
    ).scalar_one()
    assert record.actor_label == "server command"
    assert "owner asked by phone" in record.summary


def test_erasing_asks_for_the_link_name_again(db, business, capsys):
    stdin = io.StringIO("not-the-same\n")
    code = manage.main(
        ["erase-shop", "--slug", business.tenant.slug, "--reason", "test"],
        session=lambda: _test_session(db),
        stdin=stdin,
    )
    assert code == 1
    assert "Nothing was erased" in capsys.readouterr().err
    from app.models.platform import Tenant

    assert db.get(Tenant, business.tenant.id) is not None


def test_erasing_a_shop_nobody_has_says_so(db, capsys):
    code = _run(db, "erase-shop", "--slug", "no-such-shop", "--reason", "test", "--yes")
    assert code == 1
    assert "No shop has the link name" in capsys.readouterr().err


def test_a_lost_phone_is_a_fresh_second_step_and_ends_open_sessions(client, db, capsys):
    _create(db)
    session = _sign_in(client, db).json()["access_token"]
    assert _console(client, session).status_code == 200

    assert _run(db, "reset-second-step", "--email", "hana@suqe.et") == 0
    assert "Cleared the second step for hana@suqe.et" in capsys.readouterr().out

    assert _console(client, session).status_code == 401
    again = client.post(
        "/api/v1/platform/login", json={"email": "hana@suqe.et", "password": PASSWORD}
    )
    assert again.json()["second_step"] == "setup"
    kept = db.execute(
        select(AuditEvent).where(AuditEvent.action == "platform.admin_second_step_reset")
    ).scalars().all()
    assert len(kept) == 1


# --------------------------------------------------------------------------- #
# deploy/app.sh says which phone app it has put on the server
# --------------------------------------------------------------------------- #


def _announce(db, version, link="https://suqe.et/suqe.apk"):
    return _run(db, "announce-app", "--version", version, "--link", link)


def _told(client, version):
    """What a phone with this version of the app hears."""
    said = client.get("/api/v1/app/version", headers={"X-App-Version": version}).json()
    return said["update_available"], said["update_required"], said["download_url"]


def _announced(db):
    return [
        event.summary
        for event in db.execute(
            select(AuditEvent).where(AuditEvent.entity_type == "app_version_policy")
        ).scalars()
    ]


def test_phones_hear_of_the_app_put_on_the_server(client, db, capsys):
    assert _told(client, "0.3.0+7") == (False, False, None)

    assert _announce(db, "0.4.0+20") == 0

    assert "latest none → 0.4.0+20" in capsys.readouterr().out
    assert _told(client, "0.3.0+7") == (True, False, "https://suqe.et/suqe.apk")
    assert _told(client, "0.4.0+20") == (False, False, "https://suqe.et/suqe.apk")
    # Said again at every update of the server, kept in the log once.
    assert _announce(db, "0.4.0+20") == 0
    assert "nothing new" in capsys.readouterr().out
    assert len(_announced(db)) == 1


def test_announcing_an_app_does_not_undo_what_the_console_chose(client, db):
    from app.core import app_version
    from app.models.platform import AppVersionPolicy

    store = "https://play.google.com/store/apps/details?id=et.suqe.app"
    db.add(AppVersionPolicy(latest_version="0.5.0", minimum_version="0.3.0", download_url=store))
    db.flush()
    app_version.forget_policy()

    assert _announce(db, "0.4.0+20") == 0

    assert _told(client, "0.4.0+20") == (True, False, store)
    assert _told(client, "0.2.0+1") == (True, True, store)
    assert _announced(db) == []


def test_the_link_follows_the_server_to_its_own_domain(client, db):
    _announce(db, "0.4.0+20", "https://vmi123456.contaboserver.net/suqe.apk")
    _announce(db, "0.4.0+20", "https://suqe.et/suqe.apk")

    assert _told(client, "0.4.0+20") == (False, False, "https://suqe.et/suqe.apk")


def _told_owner(client, version):
    """What the owner's app hears, which also reads the bank's messages."""
    headers = {"X-App-Version": version, "X-App-Edition": "owner"}
    return client.get("/api/v1/app/version", headers=headers).json()["download_url"]


def test_the_owners_app_updates_from_its_own_link(client, db, capsys):
    from app.core import app_version
    from app.models.platform import AppVersionPolicy

    _announce(db, "0.4.0+20")
    # A server that has no owner's app yet: the usual one is better than none.
    assert _told_owner(client, "0.3.0+7") == "https://suqe.et/suqe.apk"

    link = "https://suqe.et/suqe-owner.apk"
    args = ("--link", "https://suqe.et/suqe.apk", "--owner-link", link)
    assert _run(db, "announce-app", "--version", "0.4.0+20", *args) == 0
    assert f"owner's link none → {link}" in capsys.readouterr().out
    assert _told_owner(client, "0.3.0+7") == link
    assert _told(client, "0.3.0+7") == (True, False, "https://suqe.et/suqe.apk")

    # Told to update, it is told of its own link too.
    row = db.execute(select(AppVersionPolicy)).scalar_one()
    row.minimum_version = "0.4.0"
    db.flush()
    app_version.forget_policy()
    refused = client.post(
        "/api/v1/auth/login",
        json={"email": "a@b.et", "password": "x"},
        headers={"X-App-Version": "0.3.0+7", "X-App-Edition": "owner"},
    )
    assert refused.status_code == 426
    assert link in refused.json()["message"]


@pytest.mark.parametrize(
    ("version", "link"),
    [("newest", "https://suqe.et/suqe.apk"), ("0.4.0", "http://suqe.et/suqe.apk")],
)
def test_an_app_that_cannot_be_announced_changes_nothing(client, db, capsys, version, link):
    assert _announce(db, version, link) == 1
    assert capsys.readouterr().err
    assert _told(client, "0.3.0+7") == (False, False, None)


# --------------------------------------------------------------------------- #
# deploy/sms.sh tries the SMS account with one real message
# --------------------------------------------------------------------------- #


def _afromessage(monkeypatch, answer):
    """AfroMessage as set up on a server, giving ``answer``; what it was asked."""
    from app.services import sms

    asked = []

    def get(url, *, params, headers, timeout):
        asked.append((url, params, headers))
        return answer() if callable(answer) else answer

    monkeypatch.setattr(settings, "sms_provider", "afromessage")
    monkeypatch.setattr(settings, "afromessage_token", "a-token")
    monkeypatch.setattr(settings, "afromessage_identifier_id", "an-identifier")
    monkeypatch.setattr(settings, "afromessage_sender_name", "Suqe")
    monkeypatch.setattr(sms.httpx, "get", get)
    return asked


def test_a_test_message_goes_out_as_afromessage_wants_it(db, monkeypatch, capsys):
    taken = httpx.Response(200, json={"acknowledge": "success", "response": {"status": "sent"}})
    asked = _afromessage(monkeypatch, taken)

    assert _run(db, "test-sms", "--to", "0911 22 33 44") == 0

    assert "took a message for +251911223344" in capsys.readouterr().out
    (url, params, headers), = asked
    assert url == "https://api.afromessage.com/api/send"
    assert headers == {"Authorization": "Bearer a-token"}
    assert params == {
        "to": "+251911223344",
        "message": "ሱቄ፦ ኮድዎ 123456 ነው። ለ10 ደቂቃ ይሰራል። ለማንም አያጋሩ።",
        "from": "an-identifier",
        "sender": "Suqe",
    }


def _unreachable():
    raise httpx.ConnectTimeout("timed out")


@pytest.mark.parametrize(
    ("answer", "said"),
    [
        # Refused with a 200, as AfroMessage does, and in other ways.
        (
            httpx.Response(
                200, json={"acknowledge": "error", "response": {"errors": ["Sender not verified"]}}
            ),
            "take the message: Sender not verified (HTTP 200)",
        ),
        (httpx.Response(401, json={"message": "Unauthenticated."}), "401"),
        (httpx.Response(502, text="<html>Bad gateway</html>"), "Bad gateway"),
        (httpx.Response(200, json=["odd"]), "odd"),
        (_unreachable, "timed out"),
    ],
)
def test_a_test_message_that_is_refused_says_why(db, monkeypatch, capsys, answer, said):
    _afromessage(monkeypatch, answer)

    assert _run(db, "test-sms", "--to", "0911223344") == 1

    heard = capsys.readouterr().err
    assert "did not take the message" in heard and said in heard
    assert "a-token" not in heard


def test_a_test_message_needs_a_mobile_number_and_an_account(db, monkeypatch, capsys):
    assert _run(db, "test-sms", "--to", "0911223344") == 1
    assert "No SMS account is set up" in capsys.readouterr().err

    asked = _afromessage(monkeypatch, httpx.Response(200, json={"acknowledge": "success"}))
    assert _run(db, "test-sms", "--to", "0115512345") == 1
    assert "mobile number" in capsys.readouterr().err
    assert asked == []


# --------------------------------------------------------------------------- #
# The Telegram bot
# --------------------------------------------------------------------------- #

BOT_KEY = "7300000001:" + "k" * 35


def _telegram(monkeypatch, answer, key=BOT_KEY):
    """The server's key, and what Telegram says when it is asked about it."""
    from app.services.telegram import Telegram

    def _handle(request):
        return answer(request) if callable(answer) else answer

    def _bot(key):
        bot = Telegram(key)
        bot._client = httpx.Client(transport=httpx.MockTransport(_handle))
        return bot

    monkeypatch.setattr(settings, "telegram_bot_token", key)
    monkeypatch.setattr(manage, "Telegram", _bot)


def test_whose_bot_the_key_is(db, monkeypatch, capsys):
    _telegram(
        monkeypatch,
        httpx.Response(200, json={"ok": True, "result": {"id": 7300000001, "username": "suqe_bot"}}),
    )
    assert _run(db, "check-telegram") == 0
    # The username alone: deploy/telegram.sh reads it.
    assert capsys.readouterr().out == "suqe_bot\n"


def _no_way_out(request):
    raise httpx.ConnectTimeout(f"timed out: {request.url}", request=request)


@pytest.mark.parametrize(
    ("key", "answer", "said"),
    [
        (None, None, "No Telegram bot is set up"),
        ("7300000001:short", None, "not a whole key"),
        (
            BOT_KEY,
            httpx.Response(401, json={"ok": False, "error_code": 401, "description": "Unauthorized"}),
            "Telegram does not know this key.",
        ),
        (BOT_KEY, _no_way_out, "Telegram could not be reached: ConnectTimeout"),
    ],
)
def test_a_key_that_is_no_bots_is_said_without_showing_it(
    db, monkeypatch, capsys, key, answer, said
):
    _telegram(monkeypatch, answer, key)
    assert _run(db, "check-telegram") == 1
    heard = capsys.readouterr()
    assert said in heard.err and heard.out == ""
    assert "kkkk" not in heard.err


def test_whether_the_worker_reached_telegram_since(db, monkeypatch, capsys):
    from datetime import UTC, datetime, timedelta

    from app.core.db import utcnow
    from app.services import telegram

    monkeypatch.setattr(settings, "telegram_bot_token", BOT_KEY)
    before = utcnow() - timedelta(seconds=5)

    def _asked(since):
        done = _run(db, "check-telegram", "--worker-after", since.isoformat())
        heard = capsys.readouterr()
        return done, (heard.out or heard.err).strip()

    assert _asked(before) == (1, "The worker has not heard from Telegram yet.")
    telegram.keep_bot(db, {"id": 7300000001, "username": "suqe_bot", "first_name": "Suqe"})
    assert _asked(before) == (0, "suqe_bot")
    # What was heard before it was started again does not count.
    assert _asked(utcnow() + timedelta(seconds=1))[0] == 1
    # A time without its zone is UTC, as the script writes it.
    assert _run(
        db, "check-telegram", "--worker-after", f"{before.astimezone(UTC):%Y-%m-%dT%H:%M:%S}Z"
    ) == 0
    capsys.readouterr()
    telegram.keep_trouble(db, 7300000001, "Conflict: another one listens (409)")
    done, said = _asked(before)
    assert done == 1 and "another one listens" in said
    with pytest.raises(SystemExit):
        _run(db, "check-telegram", "--worker-after", "yesterday")
    assert datetime.now(UTC) > before
