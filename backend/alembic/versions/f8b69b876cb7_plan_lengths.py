"""plan lengths

Revision ID: f8b69b876cb7
Revises: d6cfd698deb7
Create Date: 2026-12-14 13:30:40.837943

A plan can now be paid for 3 or 6 months, or a year, at once, at prices the
platform owner sets.  A slip says how many months it pays for, and a
subscription keeps the length last paid, which its next invoice asks for again.

Additive.  Existing plans offer a month only, as before; existing slips and
subscriptions are for one month.
"""

from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# Custom column types (GUID, UTCDateTime) live here.
import app.core.db

revision: str = 'f8b69b876cb7'
down_revision: str | None = 'd6cfd698deb7'
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.add_column('subscription_plans', sa.Column('price_3_months', sa.Numeric(precision=14, scale=2), nullable=True))
    op.add_column('subscription_plans', sa.Column('price_6_months', sa.Numeric(precision=14, scale=2), nullable=True))
    op.add_column('subscription_plans', sa.Column('price_12_months', sa.Numeric(precision=14, scale=2), nullable=True))
    op.add_column('subscription_slips', sa.Column('months', sa.Integer(), server_default='1', nullable=False))
    op.add_column('subscriptions', sa.Column('period_months', sa.Integer(), server_default='1', nullable=False))


def downgrade() -> None:
    op.drop_column('subscriptions', 'period_months')
    op.drop_column('subscription_slips', 'months')
    op.drop_column('subscription_plans', 'price_12_months')
    op.drop_column('subscription_plans', 'price_6_months')
    op.drop_column('subscription_plans', 'price_3_months')
