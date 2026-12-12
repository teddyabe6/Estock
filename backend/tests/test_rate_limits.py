"""Whose address a limit counts against, and the limit on new shops (PRD 20)."""

from __future__ import annotations

from types import SimpleNamespace

from app.core.config import settings
from app.core.deps import client_ip

API = "/api/v1"


def _request(peer: str | None, forwarded: str | None = None):
    """As much of a request as ``client_ip`` reads."""
    return SimpleNamespace(
        client=SimpleNamespace(host=peer) if peer else None,
        headers={"x-forwarded-for": forwarded} if forwarded else {},
    )


def test_a_made_up_address_does_not_buy_more_tries_at_a_password(client, business):
    """The header is whatever the caller types; it must not reset the count."""
    wrong = {"email": business.owner.email, "password": "not-the-password"}
    answers = [
        client.post(
            f"{API}/auth/login", json=wrong, headers={"X-Forwarded-For": f"10.9.0.{n}"}
        ).status_code
        for n in range(12)
    ]
    assert answers[:10] == [401] * 10
    assert answers[10:] == [429, 429]


def test_a_caller_on_a_public_address_cannot_choose_another(monkeypatch):
    monkeypatch.setattr(settings, "trusted_proxy_hops", None)
    assert client_ip(_request("203.0.113.9", "10.0.0.1")) == "203.0.113.9"
    assert client_ip(_request("203.0.113.9")) == "203.0.113.9"
    assert client_ip(_request(None)) is None


def test_behind_a_proxy_the_address_the_proxy_added_is_the_one_counted(monkeypatch):
    """The proxy adds the caller at the end; the caller can only add in front."""
    monkeypatch.setattr(settings, "trusted_proxy_hops", None)
    assert client_ip(_request("172.18.0.5", "198.51.100.7")) == "198.51.100.7"
    assert client_ip(_request("172.18.0.5", "1.2.3.4, 198.51.100.7")) == "198.51.100.7"
    assert client_ip(_request("127.0.0.1", "made-up, 198.51.100.7")) == "198.51.100.7"
    # A proxy that sent no header at all: count the proxy rather than nobody.
    assert client_ip(_request("172.18.0.5")) == "172.18.0.5"


def test_the_number_of_proxies_can_be_set(monkeypatch):
    monkeypatch.setattr(settings, "trusted_proxy_hops", 0)
    assert client_ip(_request("172.18.0.5", "198.51.100.7")) == "172.18.0.5"

    # Two proxies, say a content network and then our own.
    monkeypatch.setattr(settings, "trusted_proxy_hops", 2)
    assert client_ip(_request("172.18.0.5", "made-up, 198.51.100.7, 104.16.0.1")) == "198.51.100.7"
    assert client_ip(_request("203.0.113.9", "198.51.100.7, 104.16.0.1")) == "198.51.100.7"
    # Fewer entries than proxies: the one nearest the caller.
    assert client_ip(_request("172.18.0.5", "198.51.100.7")) == "198.51.100.7"


def test_new_shops_from_one_address_are_limited(client):
    """Opening a shop is free, and each one can send invitations and enquiries."""

    def open_a_shop(n: int) -> int:
        return client.post(
            f"{API}/auth/register",
            json={
                "business_name": f"Shop {n}",
                "full_name": "Some Owner",
                "email": f"owner{n}@example.com",
                "password": "owner-password-1",
            },
        ).status_code

    answers = [open_a_shop(n) for n in range(12)]
    assert answers[:10] == [201] * 10
    assert answers[10:] == [429, 429]


def test_asking_which_emails_have_accounts_is_limited_too(client, business):
    """A sign-up that fails still counts as a try."""
    taken = {
        "business_name": "Probe",
        "full_name": "Probe Owner",
        "email": business.owner.email,
        "password": "whatever-123",
    }
    answers = [client.post(f"{API}/auth/register", json=taken).status_code for _ in range(12)]
    assert answers[:10] == [409] * 10
    assert answers[10:] == [429, 429]
