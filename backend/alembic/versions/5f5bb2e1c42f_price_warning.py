"""price warning

What a shop sells too cheaply since it last bought (``services/price_warning``,
docs/price-warning.md).

``priced_at_cost`` on a product and on a pack is what it cost when its price
was last set, and ``price_kept_at_cost`` what it cost when somebody said to
leave the price as it is.  Prices that are there already count as set at the
cost of today: what became dearer before this is not brought up.

``price_raises`` and ``price_raise_lines`` keep the prices that were raised in
one go, so that they can be put back.

Additive, and reversible: going back drops both and the columns.

Revision ID: 5f5bb2e1c42f
Revises: 2de31db30b53
Create Date: 2026-12-30 11:22:56.763422
"""

from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# Custom column types (GUID, UTCDateTime) live here.
import app.core.db

revision: str = '5f5bb2e1c42f'
down_revision: str | None = '2de31db30b53'
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

# "1.0 *", because SQLite divides two whole numbers into a whole one.
_PRODUCTS_AS_THEY_ARE = """
UPDATE product_variants
SET priced_at_cost = ROUND(
    purchase_price + COALESCE(transport_cost, 0) + COALESCE(other_costs, 0), 2)
WHERE purchase_price IS NOT NULL AND selling_price IS NOT NULL
"""
#: As ``models/catalogue.cost_of_pack`` works it out.
_PACKS_AS_THEY_ARE = """
UPDATE product_packs
SET priced_at_cost = (
    SELECT ROUND(
        CASE
            WHEN ABS(1.0 * product_packs.purchase_price / product_packs.units
                     - v.purchase_price) <= 0.005
            THEN product_packs.purchase_price
            ELSE v.purchase_price * product_packs.units
        END
        + (COALESCE(v.transport_cost, 0) + COALESCE(v.other_costs, 0)) * product_packs.units, 2)
    FROM product_variants v
    WHERE v.id = product_packs.variant_id)
WHERE selling_price IS NOT NULL AND units > 0
"""


def upgrade() -> None:
    op.create_table('price_raises',
    sa.Column('made_at', app.core.db.UTCDateTime(), nullable=False),
    sa.Column('scope', sa.Enum('picked', 'kind', 'no_kind', 'all', name='raisescope', native_enum=False, length=48), nullable=False),
    sa.Column('category_id', app.core.db.GUID(), nullable=True),
    sa.Column('rate', sa.Numeric(precision=7, scale=4), nullable=True),
    sa.Column('idempotency_key', sa.String(length=80), nullable=True),
    sa.Column('put_back_at', app.core.db.UTCDateTime(), nullable=True),
    sa.Column('put_back_by_id', app.core.db.GUID(), nullable=True),
    sa.Column('id', app.core.db.GUID(), nullable=False),
    sa.Column('tenant_id', app.core.db.GUID(), nullable=False),
    sa.Column('created_by_id', app.core.db.GUID(), nullable=True),
    sa.ForeignKeyConstraint(['category_id'], ['categories.id'], name=op.f('fk_price_raises_category_id_categories'), ondelete='SET NULL'),
    sa.ForeignKeyConstraint(['created_by_id'], ['users.id'], name=op.f('fk_price_raises_created_by_id_users'), ondelete='SET NULL'),
    sa.ForeignKeyConstraint(['put_back_by_id'], ['users.id'], name=op.f('fk_price_raises_put_back_by_id_users'), ondelete='SET NULL'),
    sa.ForeignKeyConstraint(['tenant_id'], ['tenants.id'], name=op.f('fk_price_raises_tenant_id_tenants'), ondelete='CASCADE'),
    sa.PrimaryKeyConstraint('id', name=op.f('pk_price_raises'))
    )
    op.create_index(op.f('ix_price_raises_tenant_id'), 'price_raises', ['tenant_id'], unique=False)
    op.create_index('ix_price_raises_tenant_made', 'price_raises', ['tenant_id', 'made_at'], unique=False)
    op.create_index('uq_price_raises_tenant_key', 'price_raises', ['tenant_id', 'idempotency_key'], unique=True)
    op.create_table('price_raise_lines',
    sa.Column('raise_id', app.core.db.GUID(), nullable=False),
    sa.Column('variant_id', app.core.db.GUID(), nullable=False),
    sa.Column('pack_id', app.core.db.GUID(), nullable=True),
    sa.Column('old_price', sa.Numeric(precision=14, scale=2), nullable=False),
    sa.Column('new_price', sa.Numeric(precision=14, scale=2), nullable=False),
    sa.Column('old_priced_at_cost', sa.Numeric(precision=14, scale=2), nullable=True),
    sa.Column('old_kept_at_cost', sa.Numeric(precision=14, scale=2), nullable=True),
    sa.Column('id', app.core.db.GUID(), nullable=False),
    sa.Column('tenant_id', app.core.db.GUID(), nullable=False),
    sa.ForeignKeyConstraint(['pack_id'], ['product_packs.id'], name=op.f('fk_price_raise_lines_pack_id_product_packs'), ondelete='CASCADE'),
    sa.ForeignKeyConstraint(['raise_id'], ['price_raises.id'], name=op.f('fk_price_raise_lines_raise_id_price_raises'), ondelete='CASCADE'),
    sa.ForeignKeyConstraint(['tenant_id'], ['tenants.id'], name=op.f('fk_price_raise_lines_tenant_id_tenants'), ondelete='CASCADE'),
    sa.ForeignKeyConstraint(['variant_id'], ['product_variants.id'], name=op.f('fk_price_raise_lines_variant_id_product_variants'), ondelete='CASCADE'),
    sa.PrimaryKeyConstraint('id', name=op.f('pk_price_raise_lines'))
    )
    op.create_index('ix_price_raise_lines_pack', 'price_raise_lines', ['pack_id'], unique=False)
    op.create_index('ix_price_raise_lines_raise', 'price_raise_lines', ['raise_id'], unique=False)
    op.create_index(op.f('ix_price_raise_lines_tenant_id'), 'price_raise_lines', ['tenant_id'], unique=False)
    op.create_index('ix_price_raise_lines_variant', 'price_raise_lines', ['variant_id'], unique=False)
    op.add_column('product_packs', sa.Column('priced_at_cost', sa.Numeric(precision=14, scale=2), nullable=True))
    op.add_column('product_packs', sa.Column('price_kept_at_cost', sa.Numeric(precision=14, scale=2), nullable=True))
    op.add_column('product_variants', sa.Column('priced_at_cost', sa.Numeric(precision=14, scale=2), nullable=True))
    op.add_column('product_variants', sa.Column('price_kept_at_cost', sa.Numeric(precision=14, scale=2), nullable=True))
    op.execute(_PRODUCTS_AS_THEY_ARE)
    op.execute(_PACKS_AS_THEY_ARE)


def downgrade() -> None:
    op.drop_column('product_variants', 'price_kept_at_cost')
    op.drop_column('product_variants', 'priced_at_cost')
    op.drop_column('product_packs', 'price_kept_at_cost')
    op.drop_column('product_packs', 'priced_at_cost')
    op.drop_index('ix_price_raise_lines_variant', table_name='price_raise_lines')
    op.drop_index(op.f('ix_price_raise_lines_tenant_id'), table_name='price_raise_lines')
    op.drop_index('ix_price_raise_lines_raise', table_name='price_raise_lines')
    op.drop_index('ix_price_raise_lines_pack', table_name='price_raise_lines')
    op.drop_table('price_raise_lines')
    op.drop_index('uq_price_raises_tenant_key', table_name='price_raises')
    op.drop_index('ix_price_raises_tenant_made', table_name='price_raises')
    op.drop_index(op.f('ix_price_raises_tenant_id'), table_name='price_raises')
    op.drop_table('price_raises')
