"""A request's changes are committed before its answer is sent.

``get_db`` commits after the route returns.  If that commit fails — a
constraint only the database checks, a lost connection — the caller must be
told it failed.  Were the answer sent first, a till would be told a sale was
saved that the database refused, and would never send it again.
"""

from __future__ import annotations

from fastapi import FastAPI
from fastapi.testclient import TestClient

from app.core.db import get_db
from app.core.deps import DbSession


def _app_whose_commit_fails() -> FastAPI:
    """One route that takes the session the way every real route does."""
    app = FastAPI()

    @app.post("/write")
    def write(db: DbSession) -> dict:
        return {"saved": True}

    def commit_refused():
        yield object()
        # What get_db does after the route: commit, here refused.
        raise RuntimeError("the database refused the commit")

    app.dependency_overrides[get_db] = commit_refused
    return app


def test_a_commit_the_database_refuses_is_an_error_not_a_success():
    with TestClient(_app_whose_commit_fails(), raise_server_exceptions=False) as client:
        response = client.post("/write")

    assert response.status_code == 500
    assert "saved" not in response.text
