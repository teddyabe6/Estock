"""shop discount limit

Revision ID: d4e8b1f6a2c7
Revises: c9a4f7e2b5d3
Create Date: 2026-12-09 11:00:00.000000

A product's own discount limit could only be set through the API, so in
practice no shop had one and a salesperson could take anything off.  The owner
can now set one limit for the whole shop: the most staff may take off a price
— by a discount or by a lower price — without a manager.  A product's own
limit still wins where it has one.

Additive.  ``tenants.max_discount_percent`` starts empty on every shop, which
means no limit: exactly how every shop has worked until now.
"""

from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

revision: str = 'd4e8b1f6a2c7'
down_revision: str | None = 'c9a4f7e2b5d3'
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column(
        'tenants',
        sa.Column('max_discount_percent', sa.Numeric(precision=7, scale=4), nullable=True),
    )


def downgrade() -> None:
    with op.batch_alter_table('tenants') as batch_op:
        batch_op.drop_column('max_discount_percent')
