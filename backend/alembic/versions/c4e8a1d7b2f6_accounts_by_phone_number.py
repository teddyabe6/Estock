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
from alembic import op

# Custom column types (GUID, UTCDateTime) live here.
import app.core.db
from app.core.phone import normalise_et_phone

revision: str = 'c4e8a1d7b2f6'
down_revision: str | None = '1e24403bb2a7'
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.alter_column('users', 'email', existing_type=sa.String(length=255), nullable=True)

    conn = op.get_bind()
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
    op.create_unique_constraint(op.f('uq_users_phone'), 'users', ['phone'])

    op.add_column('tenant_memberships', sa.Column('access_code', sa.String(length=12), nullable=True))
    op.add_column(
        'tenant_memberships', sa.Column('access_code_purpose', sa.String(length=16), nullable=True)
    )
    op.add_column(
        'tenant_memberships',
        sa.Column('access_code_expires_at', app.core.db.UTCDateTime(), nullable=True),
    )
    op.add_column(
        'tenant_memberships',
        sa.Column('access_code_attempts', sa.Integer(), nullable=False, server_default='0'),
    )
    # The default only fills the rows already there; the model sets it after.
    op.alter_column('tenant_memberships', 'access_code_attempts', server_default=None)


def downgrade() -> None:
    op.drop_column('tenant_memberships', 'access_code_attempts')
    op.drop_column('tenant_memberships', 'access_code_expires_at')
    op.drop_column('tenant_memberships', 'access_code_purpose')
    op.drop_column('tenant_memberships', 'access_code')
    op.drop_constraint(op.f('uq_users_phone'), 'users', type_='unique')
    missing = op.get_bind().execute(
        sa.text("SELECT count(*) FROM users WHERE email IS NULL")
    ).scalar_one()
    if missing:
        raise RuntimeError(
            f"{missing} account(s) have no email; give them one before downgrading."
        )
    op.alter_column('users', 'email', existing_type=sa.String(length=255), nullable=False)
