"""what the inviter typed

Revision ID: a6d3f9b2c8e1
Revises: e2a7c5d9f1b3
Create Date: 2026-12-12 10:00:00.000000

An invitation is matched to an account by email or phone number, and that
account may already be somebody else's.  The team list used to show the
account's own name, email and number straight away, so inviting a phone
number was a way to look up who it belongs to.  The invitation now keeps
what the inviter typed, and the list shows that until the person accepts.

Invitations made before now have nothing here; the list falls back to the
account only when nobody has claimed it yet.
"""

from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = 'a6d3f9b2c8e1'
down_revision: str | None = 'e2a7c5d9f1b3'
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    # Nullable columns with no default: SQLite can add these in place.
    op.add_column('tenant_memberships', sa.Column('invited_name', sa.String(120), nullable=True))
    op.add_column('tenant_memberships', sa.Column('invited_email', sa.String(255), nullable=True))
    op.add_column('tenant_memberships', sa.Column('invited_phone', sa.String(32), nullable=True))


def downgrade() -> None:
    with op.batch_alter_table('tenant_memberships') as batch_op:
        batch_op.drop_column('invited_phone')
        batch_op.drop_column('invited_email')
        batch_op.drop_column('invited_name')
