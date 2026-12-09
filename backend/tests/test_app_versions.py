"""The platform console says which phone app versions may still be used.

Below the minimum, or on a version it stops, the API refuses the phone app
and the app asks to be updated.  The web app and scripts are never stopped.
Builds from before the app said its version are stopped as an ended session,
the one refusal they handle without marking a queued sale as refused.
"""

from __future__ import annotations

import pytest

from app.core.app_version import Policy, parse_version
from app.models.platform import AuditEvent
from tests.test_platform_settings import admin_headers  # noqa: F401  (fixture)

OLD_BUILD = {"User-Agent": "Dart/3.6 (dart:io)"}


def _app(version: str) -> dict:
    return {"X-App-Version": version, "User-Agent": "Dart/3.6 (dart:io)"}


def _set(client, headers, **fields):
    return client.put("/api/v1/platform/app-versions", json=fields, headers=headers)


def _session(client, business, extra=None):
    return client.get("/api/v1/auth/session", headers={**business.headers(), **(extra or {})})


# --------------------------------------------------------------------------- #
# Reading versions
# --------------------------------------------------------------------------- #


@pytest.mark.parametrize(
    ("text", "expected"),
    [
        ("0.2.0+5", (0, 2, 0, 5)),
        ("1.2", (1, 2, 0, None)),
        ("v1.0.3", (1, 0, 3, None)),
        (" 2.10.1 ", (2, 10, 1, None)),
        ("dev", None),
        ("", None),
        (None, None),
        ("1.2.3.4", None),
    ],
)
def test_versions_are_read_as_numbers(text, expected):
    assert parse_version(text) == expected


def test_what_a_policy_refuses():
    nothing = Policy()
    assert not nothing.refuses("0.0.1") and not nothing.refuses(None)

    policy = Policy(minimum="0.2.0", latest="0.3.0", blocked=("0.2.4", "0.2.7+12"))
    assert policy.refuses("0.1.9+99")
    assert policy.refuses(None), "no version at all is as old as any"
    assert not policy.refuses("0.2.0+1")
    assert not policy.refuses("0.10.0"), "compared as numbers, not text"
    assert policy.refuses("0.2.4+1") and policy.refuses("0.2.4")
    assert policy.refuses("0.2.7+12") and not policy.refuses("0.2.7+13")

    assert policy.behind("0.2.9") and policy.behind(None)
    assert not policy.behind("0.3.0") and not Policy().behind("0.0.1")


# --------------------------------------------------------------------------- #
# The console and the API
# --------------------------------------------------------------------------- #


def test_nothing_is_refused_until_a_minimum_is_set(client, business):
    assert _session(client, business, _app("0.0.1")).status_code == 200
    assert _session(client, business, OLD_BUILD).status_code == 200


def test_a_minimum_stops_older_apps_and_says_where_to_update(
    client, business, db, admin_headers  # noqa: F811
):
    saved = _set(
        client,
        admin_headers,
        minimum_version="0.2.0",
        latest_version="0.3.0",
        download_url="https://suqe.et/app",
        reason="Packs need the new app",
    )
    assert saved.status_code == 200, saved.text
    assert saved.json()["minimum_version"] == "0.2.0"

    old = _session(client, business, _app("0.1.0+1"))
    assert old.status_code == 426
    assert old.json()["code"] == "app_update_required"
    assert old.json()["message"] == (
        "This version of Suqe can no longer be used. Update it from https://suqe.et/app"
    )
    amharic = _session(client, business, {**_app("0.1.0+1"), "Accept-Language": "am"})
    assert amharic.json()["message"] == "ይህ የሱቄ መተግበሪያ ያረጀ ነው። አዲሱን ከhttps://suqe.et/app ያውርዱ።"

    assert _session(client, business, _app("0.2.0+3")).status_code == 200
    # The web app and scripts send no version and are not the phone app.
    assert _session(client, business).status_code == 200

    (event,) = (
        db.query(AuditEvent)
        .filter(AuditEvent.entity_type == "app_version_policy")
        .all()
    )
    assert event.summary.startswith("Phone app: minimum none → 0.2.0")
    assert event.actor_platform_admin_id is not None


def test_an_old_build_is_signed_out_so_it_keeps_its_queued_sales(
    client, business, admin_headers  # noqa: F811
):
    _set(client, admin_headers, minimum_version="0.2.0")

    # Built before the app said its version: only an ended session makes it
    # keep a queued sale, and signing in again shows this sentence.
    refused = _session(client, business, OLD_BUILD)
    assert refused.status_code == 401
    assert refused.json()["code"] == "app_update_required"
    assert "Ask Suqe support for the new one" in refused.json()["message"]

    signing_in = client.post(
        "/api/v1/auth/login",
        json={"email": business.owner.email, "password": "whatever-it-is"},
        headers=OLD_BUILD,
    )
    assert signing_in.status_code == 401
    assert signing_in.json()["code"] == "app_update_required"


def test_a_stopped_version_is_refused_even_above_the_minimum(
    client, business, admin_headers  # noqa: F811
):
    _set(client, admin_headers, minimum_version="0.2.0", blocked_versions="0.2.4, 0.3.0+7")
    assert _session(client, business, _app("0.2.4+2")).status_code == 426
    assert _session(client, business, _app("0.3.0+7")).status_code == 426
    assert _session(client, business, _app("0.3.0+8")).status_code == 200


def test_the_app_can_always_ask_about_its_version(client, admin_headers):  # noqa: F811
    _set(
        client,
        admin_headers,
        minimum_version="0.2.0",
        latest_version="0.3.0",
        download_url="https://suqe.et/app",
    )
    refused = client.get("/api/v1/app/version", headers=_app("0.1.0+1"))
    assert refused.status_code == 200
    assert refused.json() == {
        "your_version": "0.1.0+1",
        "minimum_version": "0.2.0",
        "latest_version": "0.3.0",
        "download_url": "https://suqe.et/app",
        "update_required": True,
        "update_available": True,
    }
    nudged = client.get("/api/v1/app/version", headers=_app("0.2.5")).json()
    assert nudged["update_required"] is False and nudged["update_available"] is True
    current = client.get("/api/v1/app/version", headers=_app("0.3.0+1")).json()
    assert current["update_required"] is False and current["update_available"] is False


def test_clearing_the_minimum_lets_every_app_back_in(client, business, admin_headers):  # noqa: F811
    _set(client, admin_headers, minimum_version="0.2.0")
    assert _session(client, business, _app("0.1.0")).status_code == 426
    cleared = _set(client, admin_headers, minimum_version="", blocked_versions="")
    assert cleared.json()["minimum_version"] is None
    assert _session(client, business, _app("0.1.0")).status_code == 200
    assert _session(client, business, OLD_BUILD).status_code == 200


@pytest.mark.parametrize(
    ("fields", "says"),
    [
        ({"minimum_version": "soon"}, "is not a version like 1.2.0"),
        ({"blocked_versions": "0.2.0, later"}, "is not a version like 1.2.0"),
        ({"minimum_version": "0.4.0", "latest_version": "0.3.0"}, "cannot be newer"),
        ({"download_url": "suqe.et/app"}, "must start with https://"),
    ],
)
def test_the_console_refuses_what_it_cannot_enforce(client, admin_headers, fields, says):  # noqa: F811
    response = _set(client, admin_headers, **fields)
    assert response.status_code == 422, response.text
    assert says in response.json()["message"]


def test_only_platform_admins_set_versions(client, business):
    response = client.put(
        "/api/v1/platform/app-versions",
        json={"minimum_version": "9.0.0"},
        headers=business.headers(),
    )
    assert response.status_code in (401, 403)
