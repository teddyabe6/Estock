"""the walk-in customer

Revision ID: f3a9c6e1b4d2
Revises: e7b1d4a8c2f9
Create Date: 2026-12-02 14:00:00.000000

Every new shop starts with one customer for people who buy and go: a sale
may name it, but nobody may owe money under it, because nobody could be
asked to pay.  Shops made before now have no such customer and need none.
"""

from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = 'f3a9c6e1b4d2'
down_revision: str | None = 'e7b1d4a8c2f9'
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    # A new column with a default is one SQLite can add in place.
    op.add_column(
        'customers',
        sa.Column('is_walk_in', sa.Boolean(), nullable=False, server_default=sa.false()),
    )


def downgrade() -> None:
    with op.batch_alter_table('customers') as batch_op:
        batch_op.drop_column('is_walk_in')
