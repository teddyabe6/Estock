"""Every migration runs on SQLite, the database the demo uses.

The rest of the suite builds its tables straight from the models, so a
migration that only works on PostgreSQL passes every other test and still
stops ``./scripts/demo.sh`` at "migrations failed".  SQLite cannot change a
column in place; a migration that does must use ``op.batch_alter_table``.
"""

from __future__ import annotations

import os
import sqlite3
import subprocess
import sys
import uuid
from pathlib import Path

import pytest

BACKEND = Path(__file__).resolve().parents[1]
#: The last revision before accounts could be a phone number alone.
BEFORE_PHONE_ACCOUNTS = "1e24403bb2a7"


def _alembic(db: Path, *args: str) -> None:
    env = {**os.environ, "DATABASE_URL": f"sqlite:///{db}", "SECRET_KEY": "migration-test"}
    result = subprocess.run(
        [sys.executable, "-m", "alembic", *args],
        cwd=BACKEND,
        env=env,
        capture_output=True,
        text=True,
        timeout=300,
    )
    assert result.returncode == 0, f"alembic {' '.join(args)}:\n{result.stderr[-4000:]}"


def test_every_migration_runs_on_sqlite_and_the_last_one_back(tmp_path):
    db = tmp_path / "demo.db"
    _alembic(db, "upgrade", "head")
    _alembic(db, "downgrade", BEFORE_PHONE_ACCOUNTS)
    _alembic(db, "upgrade", "head")


def test_a_demo_database_from_before_phone_accounts_keeps_its_people(tmp_path):
    db = tmp_path / "demo.db"
    _alembic(db, "upgrade", BEFORE_PHONE_ACCOUNTS)
    with sqlite3.connect(db) as conn:
        for email, phone, when in [
            ("first@shop.et", "+251 913 00 00 01", "2026-11-01 10:00:00"),
            ("later@shop.et", "0913000001", "2026-11-02 10:00:00"),
            ("spaces@shop.et", "0912 34 56 78", "2026-11-03 10:00:00"),
            ("none@shop.et", None, "2026-11-04 10:00:00"),
        ]:
            conn.execute(
                "INSERT INTO users (id, email, phone, full_name, locale, is_active,"
                " created_at, updated_at) VALUES (?, ?, ?, ?, 'en', 1, ?, ?)",
                (str(uuid.uuid4()), email, phone, email.split("@")[0], when, when),
            )

    _alembic(db, "upgrade", "head")

    with sqlite3.connect(db) as conn:
        assert dict(conn.execute("SELECT email, phone FROM users")) == {
            "first@shop.et": "+251913000001",
            # The same number again: the account made first keeps it.
            "later@shop.et": None,
            "spaces@shop.et": "+251912345678",
            "none@shop.et": None,
        }
        with pytest.raises(sqlite3.IntegrityError):
            conn.execute("UPDATE users SET phone = '+251912345678' WHERE email = 'none@shop.et'")
        # An account no longer needs an email.
        conn.execute("UPDATE users SET email = NULL WHERE email = 'none@shop.et'")
