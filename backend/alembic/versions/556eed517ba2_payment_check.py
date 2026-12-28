"""payment check

Revision ID: 556eed517ba2
Revises: e6238b4dd021
Create Date: 2026-12-28 14:21:36.672883

Money that came in by the banks' messages, and the phones that pass it on
(docs/payment-check.md).  ``payment_phones``: which phone, which banks, and a
hash of its key.  ``money_arrivals``: how much came in, from whom, under
which number, and the one payment it was for.  ``payments.money_seen_at``:
when a payment's money was seen.  ``tenants.check_payments_at_till``: the
shop's switch, off.  ``app_version_policy.owner_download_url``: where the
owner's app is.

Additive, and reversible: two new tables and three new columns, empty or
off.  Nothing existing changes.
"""

from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# Custom column types (GUID, UTCDateTime) live here.
import app.core.db

revision: str = '556eed517ba2'
down_revision: str | None = 'e6238b4dd021'
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table('payment_phones',
    sa.Column('name', sa.String(length=120), nullable=False),
    sa.Column('key_hash', sa.String(length=64), nullable=False),
    sa.Column('banks_json', sa.Text(), nullable=False),
    sa.Column('app_version', sa.String(length=32), nullable=True),
    sa.Column('rules_version', sa.Integer(), nullable=True),
    sa.Column('last_seen_at', app.core.db.UTCDateTime(), nullable=True),
    sa.Column('stopped_at', app.core.db.UTCDateTime(), nullable=True),
    sa.Column('stopped_by_id', app.core.db.GUID(), nullable=True),
    sa.Column('id', app.core.db.GUID(), nullable=False),
    sa.Column('created_at', app.core.db.UTCDateTime(), nullable=False),
    sa.Column('updated_at', app.core.db.UTCDateTime(), nullable=False),
    sa.Column('tenant_id', app.core.db.GUID(), nullable=False),
    sa.Column('created_by_id', app.core.db.GUID(), nullable=True),
    sa.ForeignKeyConstraint(['created_by_id'], ['users.id'], name=op.f('fk_payment_phones_created_by_id_users'), ondelete='SET NULL'),
    sa.ForeignKeyConstraint(['tenant_id'], ['tenants.id'], name=op.f('fk_payment_phones_tenant_id_tenants'), ondelete='CASCADE'),
    sa.PrimaryKeyConstraint('id', name=op.f('pk_payment_phones')),
    sa.UniqueConstraint('key_hash', name=op.f('uq_payment_phones_key_hash'))
    )
    op.create_index(op.f('ix_payment_phones_tenant_id'), 'payment_phones', ['tenant_id'], unique=False)
    op.create_table('money_arrivals',
    sa.Column('phone_id', app.core.db.GUID(), nullable=True),
    sa.Column('bank', sa.String(length=32), nullable=True),
    sa.Column('method', sa.Enum('credit_note', 'cash', 'bank_transfer', 'telebirr', 'cbe_birr', 'mobile_money', 'card', 'cheque', 'other', name='paymentmethod', native_enum=False, length=48), nullable=False),
    sa.Column('amount', sa.Numeric(precision=14, scale=2), nullable=False),
    sa.Column('payer_name', sa.String(length=120), nullable=True),
    sa.Column('payer_number', sa.String(length=4), nullable=True),
    sa.Column('reference', sa.String(length=120), nullable=True),
    sa.Column('arrived_at', app.core.db.UTCDateTime(), nullable=False),
    sa.Column('sent_at', app.core.db.UTCDateTime(), nullable=True),
    sa.Column('fingerprint', sa.String(length=64), nullable=True),
    sa.Column('payment_id', app.core.db.GUID(), nullable=True),
    sa.Column('matched_how', sa.Enum('till', 'number', 'amount', 'person', 'seen', name='matchedhow', native_enum=False, length=48), nullable=True),
    sa.Column('matched_at', app.core.db.UTCDateTime(), nullable=True),
    sa.Column('matched_by_id', app.core.db.GUID(), nullable=True),
    sa.Column('set_aside_at', app.core.db.UTCDateTime(), nullable=True),
    sa.Column('set_aside_by_id', app.core.db.GUID(), nullable=True),
    sa.Column('id', app.core.db.GUID(), nullable=False),
    sa.Column('created_at', app.core.db.UTCDateTime(), nullable=False),
    sa.Column('updated_at', app.core.db.UTCDateTime(), nullable=False),
    sa.Column('tenant_id', app.core.db.GUID(), nullable=False),
    sa.ForeignKeyConstraint(['matched_by_id'], ['users.id'], name=op.f('fk_money_arrivals_matched_by_id_users'), ondelete='SET NULL'),
    sa.ForeignKeyConstraint(['payment_id'], ['payments.id'], name=op.f('fk_money_arrivals_payment_id_payments'), ondelete='SET NULL'),
    sa.ForeignKeyConstraint(['phone_id'], ['payment_phones.id'], name=op.f('fk_money_arrivals_phone_id_payment_phones'), ondelete='SET NULL'),
    sa.ForeignKeyConstraint(['set_aside_by_id'], ['users.id'], name=op.f('fk_money_arrivals_set_aside_by_id_users'), ondelete='SET NULL'),
    sa.ForeignKeyConstraint(['tenant_id'], ['tenants.id'], name=op.f('fk_money_arrivals_tenant_id_tenants'), ondelete='CASCADE'),
    sa.PrimaryKeyConstraint('id', name=op.f('pk_money_arrivals'))
    )
    op.create_index(op.f('ix_money_arrivals_payment_id'), 'money_arrivals', ['payment_id'], unique=False)
    op.create_index('ix_money_arrivals_tenant_arrived', 'money_arrivals', ['tenant_id', 'arrived_at'], unique=False)
    op.create_index(op.f('ix_money_arrivals_tenant_id'), 'money_arrivals', ['tenant_id'], unique=False)
    op.create_index('uq_money_arrivals_phone_message', 'money_arrivals', ['phone_id', 'fingerprint'], unique=True)
    op.create_index('uq_money_arrivals_tenant_reference', 'money_arrivals', ['tenant_id', 'bank', 'reference'], unique=True)
    op.add_column('app_version_policy', sa.Column('owner_download_url', sa.String(length=255), nullable=True))
    op.add_column('payments', sa.Column('money_seen_at', app.core.db.UTCDateTime(), nullable=True))
    op.add_column('tenants', sa.Column('check_payments_at_till', sa.Boolean(), server_default=sa.text('false'), nullable=False))


def downgrade() -> None:
    op.drop_column('tenants', 'check_payments_at_till')
    op.drop_column('payments', 'money_seen_at')
    op.drop_column('app_version_policy', 'owner_download_url')
    op.drop_index('uq_money_arrivals_tenant_reference', table_name='money_arrivals')
    op.drop_index('uq_money_arrivals_phone_message', table_name='money_arrivals')
    op.drop_index(op.f('ix_money_arrivals_tenant_id'), table_name='money_arrivals')
    op.drop_index('ix_money_arrivals_tenant_arrived', table_name='money_arrivals')
    op.drop_index(op.f('ix_money_arrivals_payment_id'), table_name='money_arrivals')
    op.drop_table('money_arrivals')
    op.drop_index(op.f('ix_payment_phones_tenant_id'), table_name='payment_phones')
    op.drop_table('payment_phones')
