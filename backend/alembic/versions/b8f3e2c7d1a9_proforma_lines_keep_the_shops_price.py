"""proforma lines keep the shop's price

Revision ID: b8f3e2c7d1a9
Revises: a6d2c8f4e1b7
Create Date: 2026-12-09 09:00:00.000000

A price typed below the shop's own now counts as a discount, held to the
product's discount limit, on proformas as on sales.  A proforma line is
checked when it is saved, and keeps the shop's price it was checked against;
turning the proforma into a sale honours the line as the customer was
promised it.

Additive.  ``quotation_lines.list_price`` is empty on every line already
recorded, which is exactly what it should say: those lines were never held to
the limit, so they are checked when they are sold.
"""

from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = 'b8f3e2c7d1a9'
down_revision: str | None = 'a6d2c8f4e1b7'
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column(
        'quotation_lines',
        sa.Column('list_price', sa.Numeric(precision=14, scale=2), nullable=True),
    )


def downgrade() -> None:
    with op.batch_alter_table('quotation_lines') as batch_op:
        batch_op.drop_column('list_price')
