"""packs and measured units

Revision ID: a6d2c8f4e1b7
Revises: f3a9c6e1b4d2
Create Date: 2026-12-08 07:20:00.000000

A shop buys soap by the carton of 24 and sells it by the bar, or sugar by the
50 kg sack and sells it by the kg.  Stock stays counted in the product's own
unit; a pack is so many of it.

Additive.  Nothing existing changes shape or meaning:

* ``product_packs`` is new: the packs a product comes in, each with its size,
  and optionally its own barcode, a price for the whole pack and what one
  last cost to buy.
* Sale, return and purchase lines gain ``pack_name`` (empty: the product's own
  unit) and ``units_per_pack`` (1: the product's own unit).  Every line already
  recorded was in the product's own unit, which is exactly what those defaults
  say, so its quantity, price and stock all read as before.  The database
  default stays, as for the other columns added to tables that have rows, so
  the models declare it too and `alembic check` stays quiet.
"""

from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# Custom column types (GUID, UTCDateTime) live here.
import app.core.db

revision: str = 'a6d2c8f4e1b7'
down_revision: str | None = 'f3a9c6e1b4d2'
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None

LINE_TABLES = ('sale_lines', 'sale_return_lines', 'purchase_lines')


def upgrade() -> None:
    op.create_table(
        'product_packs',
        sa.Column('variant_id', app.core.db.GUID(), nullable=False),
        sa.Column('name', sa.String(length=120), nullable=False),
        sa.Column('units', sa.Numeric(precision=14, scale=3), nullable=False),
        sa.Column('barcode', sa.String(length=64), nullable=True),
        sa.Column('selling_price', sa.Numeric(precision=14, scale=2), nullable=True),
        sa.Column('purchase_price', sa.Numeric(precision=14, scale=2), nullable=True),
        sa.Column('sort_order', sa.Integer(), nullable=False),
        sa.Column('id', app.core.db.GUID(), nullable=False),
        sa.Column('created_at', app.core.db.UTCDateTime(), nullable=False),
        sa.Column('updated_at', app.core.db.UTCDateTime(), nullable=False),
        sa.Column('tenant_id', app.core.db.GUID(), nullable=False),
        sa.ForeignKeyConstraint(
            ['tenant_id'], ['tenants.id'],
            name=op.f('fk_product_packs_tenant_id_tenants'), ondelete='CASCADE',
        ),
        sa.ForeignKeyConstraint(
            ['variant_id'], ['product_variants.id'],
            name=op.f('fk_product_packs_variant_id_product_variants'), ondelete='CASCADE',
        ),
        sa.PrimaryKeyConstraint('id', name=op.f('pk_product_packs')),
    )
    op.create_index(op.f('ix_product_packs_tenant_id'), 'product_packs', ['tenant_id'], unique=False)
    op.create_index('ix_product_packs_variant', 'product_packs', ['variant_id'], unique=False)
    op.create_index(
        'uq_product_packs_tenant_barcode', 'product_packs', ['tenant_id', 'barcode'], unique=True
    )
    # New columns with a default are ones SQLite can add in place.
    for table in LINE_TABLES:
        op.add_column(table, sa.Column('pack_name', sa.String(length=120), nullable=True))
        op.add_column(
            table,
            sa.Column(
                'units_per_pack', sa.Numeric(precision=14, scale=3),
                server_default='1', nullable=False,
            ),
        )


def downgrade() -> None:
    for table in reversed(LINE_TABLES):
        with op.batch_alter_table(table) as batch_op:
            batch_op.drop_column('units_per_pack')
            batch_op.drop_column('pack_name')
    op.drop_index('uq_product_packs_tenant_barcode', table_name='product_packs')
    op.drop_index('ix_product_packs_variant', table_name='product_packs')
    op.drop_index(op.f('ix_product_packs_tenant_id'), table_name='product_packs')
    op.drop_table('product_packs')
