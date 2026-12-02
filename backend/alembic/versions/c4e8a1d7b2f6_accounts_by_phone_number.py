"""accounts by phone number

Revision ID: c4e8a1d7b2f6
Revises: 1e24403bb2a7
Create Date: 2026-12-01 11:00:00.000000

Many people who work in a shop have a phone and no email, so an account no
longer needs one:

* ``users.email`` may be empty.  It stays unique where it is set.
* ``users.phone`` becomes something to sign in with, so it is written the one
  way the rest of the system compares it (``+251...``) and may belong to one
  account only.  Until now it was only a contact detail, saved as typed; where
  two accounts carry the same number, the account created first keeps it and
  the others lose it (they still sign in with their email, as before).
* ``tenant_memberships`` gains a short access code the owner hands over in
  person — to join the business, or to choose a new password — with its
  purpose, expiry and a count of wrong tries.

Downgrading needs every account to have an email again; it refuses otherwise
rather than inventing addresses.
"""

from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa

# Custom column types (GUID, UTCDateTime) live here.
import app.core.db
from alembic import op
from app.core.phone import normalise_et_phone

revision: str = 'c4e8a1d7b2f6'
down_revision: str | None = '1e24403bb2a7'
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    conn = op.get_bind()
    # Numbers first, so the constraint below finds them tidy.
    rows = conn.execute(
        sa.text(
            "SELECT id, phone FROM users WHERE phone IS NOT NULL "
            "ORDER BY created_at, id"
        )
    ).all()
    seen: set[str] = set()
    for user_id, phone in rows:
        normal = normalise_et_phone(phone)
        if normal is None or normal in seen:
            normal = None
        else:
            seen.add(normal)
        if normal != phone:
            conn.execute(
                sa.text("UPDATE users SET phone = :phone WHERE id = :id"),
                {"phone": normal, "id": user_id},
            )

    # In batches, because SQLite (the demo database) cannot change a column
    # in place: there the table is copied with the change; PostgreSQL alters
    # it as usual.
    with op.batch_alter_table('users') as batch_op:
        batch_op.alter_column('email', existing_type=sa.String(length=255), nullable=True)
        batch_op.create_unique_constraint(batch_op.f('uq_users_phone'), ['phone'])

    with op.batch_alter_table('tenant_memberships') as batch_op:
        batch_op.add_column(sa.Column('access_code', sa.String(length=12), nullable=True))
        batch_op.add_column(sa.Column('access_code_purpose', sa.String(length=16), nullable=True))
        batch_op.add_column(
            sa.Column('access_code_expires_at', app.core.db.UTCDateTime(), nullable=True)
        )
        batch_op.add_column(
            sa.Column('access_code_attempts', sa.Integer(), nullable=False, server_default='0')
        )
    # The default only fills the rows already there; the model sets it after.
    with op.batch_alter_table('tenant_memberships') as batch_op:
        batch_op.alter_column(
            'access_code_attempts',
            existing_type=sa.Integer(),
            existing_nullable=False,
            server_default=None,
        )


def downgrade() -> None:
    # Checked before anything changes, so a refusal leaves the database as it was.
    missing = op.get_bind().execute(
        sa.text("SELECT count(*) FROM users WHERE email IS NULL")
    ).scalar_one()
    if missing:
        raise RuntimeError(
            f"{missing} account(s) have no email; give them one before downgrading."
        )
    with op.batch_alter_table('tenant_memberships') as batch_op:
        batch_op.drop_column('access_code_attempts')
        batch_op.drop_column('access_code_expires_at')
        batch_op.drop_column('access_code_purpose')
        batch_op.drop_column('access_code')
    with op.batch_alter_table('users') as batch_op:
        batch_op.drop_constraint(batch_op.f('uq_users_phone'), type_='unique')
        batch_op.alter_column('email', existing_type=sa.String(length=255), nullable=False)
