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
