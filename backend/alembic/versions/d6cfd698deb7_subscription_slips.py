"""subscription slips

Revision ID: d6cfd698deb7
Revises: a6d3f9b2c8e1
Create Date: 2026-12-14 09:44:26.772862

A shop can now choose a plan and send the slip for it, and the platform owner
approves or rejects it.  Plans gain what is shown on their cards (the points
they include, their order, the one marked most chosen), and one settings row
says where shops send the money.

Additive.  Existing plans get no points, order 0 and are not featured; the
settings row starts absent, and a shop is then told to ask Suqe how to pay.
"""

from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# Custom column types (GUID, UTCDateTime) live here.
import app.core.db

revision: str = 'd6cfd698deb7'
down_revision: str | None = 'a6d3f9b2c8e1'
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table('billing_settings',
    sa.Column('payment_accounts', sa.Text(), nullable=True),
    sa.Column('payment_note', sa.Text(), nullable=True),
    sa.Column('updated_by_admin_id', app.core.db.GUID(), nullable=True),
    sa.Column('id', app.core.db.GUID(), nullable=False),
    sa.Column('created_at', app.core.db.UTCDateTime(), nullable=False),
    sa.Column('updated_at', app.core.db.UTCDateTime(), nullable=False),
    sa.PrimaryKeyConstraint('id', name=op.f('pk_billing_settings'))
    )
    op.create_table('subscription_slips',
    sa.Column('tenant_id', app.core.db.GUID(), nullable=False),
    sa.Column('plan_id', app.core.db.GUID(), nullable=True),
    sa.Column('plan_code', sa.String(length=64), nullable=True),
    sa.Column('plan_name', sa.String(length=120), nullable=True),
    sa.Column('amount', sa.Numeric(precision=14, scale=2), nullable=False),
    sa.Column('currency', sa.String(length=3), nullable=False),
    sa.Column('file_asset_id', app.core.db.GUID(), nullable=False),
    sa.Column('reference', sa.String(length=120), nullable=True),
    sa.Column('paid_on', sa.Date(), nullable=True),
    sa.Column('note', sa.Text(), nullable=True),
    sa.Column('submitted_by_user_id', app.core.db.GUID(), nullable=True),
    sa.Column('status', sa.Enum('submitted', 'approved', 'rejected', name='subscriptionslipstatus', native_enum=False, length=48), nullable=False),
    sa.Column('reviewed_at', app.core.db.UTCDateTime(), nullable=True),
    sa.Column('reviewed_by_admin_id', app.core.db.GUID(), nullable=True),
    sa.Column('review_note', sa.Text(), nullable=True),
    sa.Column('invoice_id', app.core.db.GUID(), nullable=True),
    sa.Column('id', app.core.db.GUID(), nullable=False),
    sa.Column('created_at', app.core.db.UTCDateTime(), nullable=False),
    sa.Column('updated_at', app.core.db.UTCDateTime(), nullable=False),
    sa.ForeignKeyConstraint(['file_asset_id'], ['file_assets.id'], name=op.f('fk_subscription_slips_file_asset_id_file_assets'), ondelete='CASCADE'),
    sa.ForeignKeyConstraint(['invoice_id'], ['subscription_invoices.id'], name=op.f('fk_subscription_slips_invoice_id_subscription_invoices'), ondelete='SET NULL'),
    sa.ForeignKeyConstraint(['plan_id'], ['subscription_plans.id'], name=op.f('fk_subscription_slips_plan_id_subscription_plans'), ondelete='SET NULL'),
    sa.ForeignKeyConstraint(['submitted_by_user_id'], ['users.id'], name=op.f('fk_subscription_slips_submitted_by_user_id_users'), ondelete='SET NULL'),
    sa.ForeignKeyConstraint(['tenant_id'], ['tenants.id'], name=op.f('fk_subscription_slips_tenant_id_tenants'), ondelete='CASCADE'),
    sa.PrimaryKeyConstraint('id', name=op.f('pk_subscription_slips'))
    )
    op.create_index('ix_subscription_slips_status_created', 'subscription_slips', ['status', 'created_at'], unique=False)
    op.create_index('ix_subscription_slips_tenant_status', 'subscription_slips', ['tenant_id', 'status'], unique=False)
    op.add_column('subscription_plans', sa.Column('features', sa.Text(), nullable=True))
    op.add_column('subscription_plans', sa.Column('sort_order', sa.Integer(), server_default='0', nullable=False))
    op.add_column('subscription_plans', sa.Column('is_featured', sa.Boolean(), server_default=sa.text('false'), nullable=False))


def downgrade() -> None:
    op.drop_column('subscription_plans', 'is_featured')
    op.drop_column('subscription_plans', 'sort_order')
    op.drop_column('subscription_plans', 'features')
    op.drop_index('ix_subscription_slips_tenant_status', table_name='subscription_slips')
    op.drop_index('ix_subscription_slips_status_created', table_name='subscription_slips')
    op.drop_table('subscription_slips')
    op.drop_table('billing_settings')
