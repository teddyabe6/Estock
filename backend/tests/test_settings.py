"""What the server refuses to start with (PRD 20)."""

from __future__ import annotations

import secrets

import pytest
from pydantic import ValidationError

from app.core.config import Settings


def _settings(**values) -> Settings:
    # No .env file: the test says everything it depends on.
    return Settings(_env_file=None, **values)


@pytest.mark.parametrize(
    "published",
    [
        "dev-only-insecure-secret-change-me",
        "development-only-secret-change-me",
        "change-me-before-any-deployment",
        "demo-only-not-for-deployment",
        "ci-only-secret-not-used-anywhere-else",
    ],
)
def test_a_real_deployment_does_not_start_with_a_key_from_the_repository(published):
    """Whoever knows the key can sign a session for any account."""
    with pytest.raises(ValidationError) as refused:
        _settings(environment="production", secret_key=published)
    assert "SECRET_KEY is not safe" in str(refused.value)


def test_a_real_deployment_does_not_start_with_a_short_key():
    with pytest.raises(ValidationError):
        _settings(environment="production", secret_key="short-key")


def test_any_name_that_is_not_a_development_one_counts_as_real():
    with pytest.raises(ValidationError):
        _settings(environment="staging", secret_key="dev-only-insecure-secret-change-me")


def test_a_real_deployment_starts_with_a_key_of_its_own():
    key = secrets.token_urlsafe(48)
    assert _settings(environment="production", secret_key=key).secret_key == key


@pytest.mark.parametrize("name", ["development", "test", "ci", "Development"])
def test_development_still_runs_on_the_example_key(name):
    settings = _settings(environment=name, secret_key="dev-only-insecure-secret-change-me")
    assert settings.environment == name


def _app_on(monkeypatch, environment, api_docs=None):
    from fastapi.testclient import TestClient

    from app.core.config import settings
    from app.main import create_app

    monkeypatch.setattr(settings, "environment", environment)
    monkeypatch.setattr(settings, "api_docs", api_docs)
    return TestClient(create_app())


def test_a_live_server_does_not_hand_out_a_map_of_its_api(monkeypatch):
    client = _app_on(monkeypatch, "production")

    for path in ("/docs", "/redoc", "/api/v1/openapi.json"):
        assert client.get(path).status_code == 404, path
    assert client.get("/health").status_code == 200


def test_the_map_can_be_turned_on_and_is_on_in_development(monkeypatch):
    assert _app_on(monkeypatch, "production", api_docs=True).get("/docs").status_code == 200
    assert _app_on(monkeypatch, "development").get("/api/v1/openapi.json").status_code == 200
