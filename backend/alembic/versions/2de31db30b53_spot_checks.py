"""spot checks

Five goods a day that the app picks, counted against the books
(``services/spot_check``, docs/five-items.md).

``spot_checks`` is one branch's count on one day: who began it and when it was
last counted.  ``spot_check_items`` are the goods in it: what was counted, what
the books said just then, and whether the books were put right afterwards.

``evening_readers.goods_told_at`` remembers up to when whoever reads the
evening message was told of such counts.

Additive, and reversible: going back drops both and the column.

Revision ID: 2de31db30b53
Revises: 94d9abd1ff8e
Create Date: 2026-12-30 06:51:38.169565
"""

from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# Custom column types (GUID, UTCDateTime) live here.
import app.core.db

revision: str = '2de31db30b53'
down_revision: str | None = '94d9abd1ff8e'
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table('spot_checks',
    sa.Column('branch_id', app.core.db.GUID(), nullable=False),
    sa.Column('location_id', app.core.db.GUID(), nullable=False),
    sa.Column('day', sa.Date(), nullable=False),
    sa.Column('started_at', app.core.db.UTCDateTime(), nullable=False),
    sa.Column('counted_at', app.core.db.UTCDateTime(), nullable=True),
    sa.Column('rests_at', app.core.db.UTCDateTime(), nullable=False),
    sa.Column('counted_by_id', app.core.db.GUID(), nullable=True),
    sa.Column('id', app.core.db.GUID(), nullable=False),
    sa.Column('created_at', app.core.db.UTCDateTime(), nullable=False),
    sa.Column('updated_at', app.core.db.UTCDateTime(), nullable=False),
    sa.Column('tenant_id', app.core.db.GUID(), nullable=False),
    sa.Column('created_by_id', app.core.db.GUID(), nullable=True),
    sa.ForeignKeyConstraint(['branch_id'], ['branches.id'], name=op.f('fk_spot_checks_branch_id_branches'), ondelete='CASCADE'),
    sa.ForeignKeyConstraint(['counted_by_id'], ['users.id'], name=op.f('fk_spot_checks_counted_by_id_users'), ondelete='SET NULL'),
    sa.ForeignKeyConstraint(['created_by_id'], ['users.id'], name=op.f('fk_spot_checks_created_by_id_users'), ondelete='SET NULL'),
    sa.ForeignKeyConstraint(['location_id'], ['stock_locations.id'], name=op.f('fk_spot_checks_location_id_stock_locations'), ondelete='CASCADE'),
    sa.ForeignKeyConstraint(['tenant_id'], ['tenants.id'], name=op.f('fk_spot_checks_tenant_id_tenants'), ondelete='CASCADE'),
    sa.PrimaryKeyConstraint('id', name=op.f('pk_spot_checks'))
    )
    op.create_index(op.f('ix_spot_checks_tenant_id'), 'spot_checks', ['tenant_id'], unique=False)
    op.create_index('uq_spot_checks_branch_day', 'spot_checks', ['tenant_id', 'branch_id', 'day'], unique=True)
    op.create_table('spot_check_items',
    sa.Column('check_id', app.core.db.GUID(), nullable=False),
    sa.Column('product_id', app.core.db.GUID(), nullable=False),
    sa.Column('variant_id', app.core.db.GUID(), nullable=False),
    sa.Column('position', sa.Integer(), nullable=False),
    sa.Column('tries', sa.Integer(), nullable=False),
    sa.Column('first_counted', sa.Numeric(precision=14, scale=3), nullable=True),
    sa.Column('counted', sa.Numeric(precision=14, scale=3), nullable=True),
    sa.Column('expected', sa.Numeric(precision=14, scale=3), nullable=True),
    sa.Column('counted_at', app.core.db.UTCDateTime(), nullable=True),
    sa.Column('counted_by_id', app.core.db.GUID(), nullable=True),
    sa.Column('told_counted', sa.Numeric(precision=14, scale=3), nullable=True),
    sa.Column('told_expected', sa.Numeric(precision=14, scale=3), nullable=True),
    sa.Column('note', sa.Text(), nullable=True),
    sa.Column('put_right_at', app.core.db.UTCDateTime(), nullable=True),
    sa.Column('put_right_by_id', app.core.db.GUID(), nullable=True),
    sa.Column('id', app.core.db.GUID(), nullable=False),
    sa.Column('tenant_id', app.core.db.GUID(), nullable=False),
    sa.ForeignKeyConstraint(['check_id'], ['spot_checks.id'], name=op.f('fk_spot_check_items_check_id_spot_checks'), ondelete='CASCADE'),
    sa.ForeignKeyConstraint(['counted_by_id'], ['users.id'], name=op.f('fk_spot_check_items_counted_by_id_users'), ondelete='SET NULL'),
    sa.ForeignKeyConstraint(['product_id'], ['products.id'], name=op.f('fk_spot_check_items_product_id_products'), ondelete='CASCADE'),
    sa.ForeignKeyConstraint(['put_right_by_id'], ['users.id'], name=op.f('fk_spot_check_items_put_right_by_id_users'), ondelete='SET NULL'),
    sa.ForeignKeyConstraint(['tenant_id'], ['tenants.id'], name=op.f('fk_spot_check_items_tenant_id_tenants'), ondelete='CASCADE'),
    sa.ForeignKeyConstraint(['variant_id'], ['product_variants.id'], name=op.f('fk_spot_check_items_variant_id_product_variants'), ondelete='CASCADE'),
    sa.PrimaryKeyConstraint('id', name=op.f('pk_spot_check_items')),
    sa.UniqueConstraint('check_id', 'variant_id', name='uq_spot_check_items_check_variant')
    )
    op.create_index(op.f('ix_spot_check_items_tenant_id'), 'spot_check_items', ['tenant_id'], unique=False)
    op.create_index('ix_spot_check_items_variant', 'spot_check_items', ['tenant_id', 'variant_id'], unique=False)
    op.add_column('evening_readers', sa.Column('goods_told_at', app.core.db.UTCDateTime(), nullable=True))


def downgrade() -> None:
    op.drop_column('evening_readers', 'goods_told_at')
    op.drop_index('ix_spot_check_items_variant', table_name='spot_check_items')
    op.drop_index(op.f('ix_spot_check_items_tenant_id'), table_name='spot_check_items')
    op.drop_table('spot_check_items')
    op.drop_index('uq_spot_checks_branch_day', table_name='spot_checks')
    op.drop_index(op.f('ix_spot_checks_tenant_id'), table_name='spot_checks')
    op.drop_table('spot_checks')
