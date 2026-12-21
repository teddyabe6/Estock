"""The server's command line: how a live server gets its platform admin.

A live server has no demo data, so ``python -m app.manage`` is the only way
in to the console.  The demo data, whose passwords are in this repository,
is refused there.
"""

from __future__ import annotations

import io
from contextlib import contextmanager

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
