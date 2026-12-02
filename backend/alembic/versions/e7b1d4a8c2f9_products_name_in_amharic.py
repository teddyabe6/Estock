"""a product's name in Amharic

Revision ID: e7b1d4a8c2f9
Revises: c4e8a1d7b2f6
Create Date: 2026-12-02 10:00:00.000000

Somebody who types ጤፍ should find "Teff flour".  A product may now carry its
name in Amharic beside its name; every product search matches either.  Empty
for every product until a shop gives one.
"""

from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = 'e7b1d4a8c2f9'
down_revision: str | None = 'c4e8a1d7b2f6'
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    # Adding a column is one SQLite can do in place; no table copy needed.
    op.add_column('products', sa.Column('local_name', sa.String(length=120), nullable=True))


def downgrade() -> None:
    with op.batch_alter_table('products') as batch_op:
        batch_op.drop_column('local_name')
