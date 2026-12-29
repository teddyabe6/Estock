"""debt pages

A page of their own for each customer who owes (``services/debt_page``), and
money that pays what its sender owes (``services/debt_closing``).

``customers.page_token`` is the secret end of the page's address, empty until
somebody wants to send it; ``page_opened_at`` when the customer last looked,
and ``page_language`` the language they were last written to in.

``credit_transactions.what_for`` says what an old debt from the paper notebook
was for, and ``idempotency_key`` keeps one written down twice from being two.

``payments.handover_id`` is the same on every payment that one handing over of
money was split into.  ``money_arrivals.let_go_at`` is when money was last
taken apart from a payment, so that it is not tied straight back.

``tenants.pay_to_json`` is where customers pay the shop, and the two
``reminder_words`` its own words at the end of a reminder.

``payment_claims`` is what customers say on their page that they have paid.

Additive, and reversible: going back drops the pages, the claims and the old
debts' descriptions, and leaves every debt and payment as it is.

Revision ID: a3c1d3f0db9c
Revises: 556eed517ba2
Create Date: 2026-12-29 06:43:38.136353
"""

from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# Custom column types (GUID, UTCDateTime) live here.
import app.core.db

revision: str = 'a3c1d3f0db9c'
down_revision: str | None = '556eed517ba2'
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table('payment_claims',
    sa.Column('customer_id', app.core.db.GUID(), nullable=False),
    sa.Column('amount', sa.Numeric(precision=14, scale=2), nullable=False),
    sa.Column('method', sa.Enum('credit_note', 'cash', 'bank_transfer', 'telebirr', 'cbe_birr', 'mobile_money', 'card', 'cheque', 'other', name='paymentmethod', native_enum=False, length=48), nullable=False),
    sa.Column('reference', sa.String(length=120), nullable=False),
    sa.Column('state', sa.Enum('waiting', 'taken', 'refused', name='claimstate', native_enum=False, length=48), nullable=False),
    sa.Column('payment_id', app.core.db.GUID(), nullable=True),
    sa.Column('answered_at', app.core.db.UTCDateTime(), nullable=True),
    sa.Column('answered_by_id', app.core.db.GUID(), nullable=True),
    sa.Column('id', app.core.db.GUID(), nullable=False),
    sa.Column('created_at', app.core.db.UTCDateTime(), nullable=False),
    sa.Column('updated_at', app.core.db.UTCDateTime(), nullable=False),
    sa.Column('tenant_id', app.core.db.GUID(), nullable=False),
    sa.ForeignKeyConstraint(['answered_by_id'], ['users.id'], name=op.f('fk_payment_claims_answered_by_id_users'), ondelete='SET NULL'),
    sa.ForeignKeyConstraint(['customer_id'], ['customers.id'], name=op.f('fk_payment_claims_customer_id_customers'), ondelete='CASCADE'),
    sa.ForeignKeyConstraint(['payment_id'], ['payments.id'], name=op.f('fk_payment_claims_payment_id_payments'), ondelete='SET NULL'),
    sa.ForeignKeyConstraint(['tenant_id'], ['tenants.id'], name=op.f('fk_payment_claims_tenant_id_tenants'), ondelete='CASCADE'),
    sa.PrimaryKeyConstraint('id', name=op.f('pk_payment_claims'))
    )
    op.create_index('ix_payment_claims_customer_state', 'payment_claims', ['customer_id', 'state'], unique=False)
    op.create_index(op.f('ix_payment_claims_tenant_id'), 'payment_claims', ['tenant_id'], unique=False)
    op.create_index('ix_payment_claims_tenant_reference', 'payment_claims', ['tenant_id', 'reference'], unique=False)
    # Through a batch where a constraint is added: SQLite, which the demo runs
    # on, can only do that by building the table again.
    with op.batch_alter_table('credit_transactions') as batch_op:
        batch_op.add_column(sa.Column('what_for', sa.String(length=255), nullable=True))
        batch_op.add_column(sa.Column('idempotency_key', sa.String(length=80), nullable=True))
        batch_op.create_unique_constraint('uq_credit_transactions_tenant_idempotency', ['tenant_id', 'idempotency_key'])
    with op.batch_alter_table('customers') as batch_op:
        batch_op.add_column(sa.Column('page_token', sa.String(length=32), nullable=True))
        batch_op.add_column(sa.Column('page_opened_at', app.core.db.UTCDateTime(), nullable=True))
        batch_op.add_column(sa.Column('page_language', sa.String(length=2), nullable=True))
        batch_op.create_unique_constraint(op.f('uq_customers_page_token'), ['page_token'])
    op.add_column('money_arrivals', sa.Column('let_go_at', app.core.db.UTCDateTime(), nullable=True))
    op.add_column('payments', sa.Column('handover_id', app.core.db.GUID(), nullable=True))
    op.create_index(op.f('ix_payments_handover_id'), 'payments', ['handover_id'], unique=False)
    op.add_column('tenants', sa.Column('pay_to_json', sa.Text(), nullable=True))
    op.add_column('tenants', sa.Column('reminder_words_en', sa.String(length=255), nullable=True))
    op.add_column('tenants', sa.Column('reminder_words_am', sa.String(length=255), nullable=True))


def downgrade() -> None:
    op.drop_column('tenants', 'reminder_words_am')
    op.drop_column('tenants', 'reminder_words_en')
    op.drop_column('tenants', 'pay_to_json')
    op.drop_index(op.f('ix_payments_handover_id'), table_name='payments')
    op.drop_column('payments', 'handover_id')
    op.drop_column('money_arrivals', 'let_go_at')
    with op.batch_alter_table('customers') as batch_op:
        batch_op.drop_constraint(op.f('uq_customers_page_token'), type_='unique')
        batch_op.drop_column('page_language')
        batch_op.drop_column('page_opened_at')
        batch_op.drop_column('page_token')
    with op.batch_alter_table('credit_transactions') as batch_op:
        batch_op.drop_constraint('uq_credit_transactions_tenant_idempotency', type_='unique')
        batch_op.drop_column('idempotency_key')
        batch_op.drop_column('what_for')
    op.drop_index('ix_payment_claims_tenant_reference', table_name='payment_claims')
    op.drop_index(op.f('ix_payment_claims_tenant_id'), table_name='payment_claims')
    op.drop_index('ix_payment_claims_customer_state', table_name='payment_claims')
    op.drop_table('payment_claims')
