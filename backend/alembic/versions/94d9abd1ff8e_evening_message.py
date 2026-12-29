"""evening message

One message every evening on Telegram that says how the day went at a shop
(``services/evening_message``, docs/evening-message.md).

``telegram_bots`` is what is known of the bot this server was given the key
of: its name, for people to find it, and whether Telegram answers.  The key is
in the server's settings and never here.

``evening_readers`` is who gets the message: one person in one shop, their
chat with the bot, when they want it and in which language, and what they were
last told.  The number that connects a chat is kept only as a keyed hash.

Additive, and reversible: going back drops both, and whoever got the message
has to connect again.

Revision ID: 94d9abd1ff8e
Revises: a3c1d3f0db9c
Create Date: 2026-12-29 13:59:43.407294
"""

from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# Custom column types (GUID, UTCDateTime) live here.
import app.core.db

revision: str = '94d9abd1ff8e'
down_revision: str | None = 'a3c1d3f0db9c'
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table('telegram_bots',
    sa.Column('id', sa.BigInteger(), autoincrement=False, nullable=False),
    sa.Column('username', sa.String(length=64), nullable=False),
    sa.Column('name', sa.String(length=120), nullable=True),
    sa.Column('heard_at', app.core.db.UTCDateTime(), nullable=True),
    sa.Column('trouble', sa.Text(), nullable=True),
    sa.Column('trouble_since', app.core.db.UTCDateTime(), nullable=True),
    sa.Column('created_at', app.core.db.UTCDateTime(), nullable=False),
    sa.Column('updated_at', app.core.db.UTCDateTime(), nullable=False),
    sa.PrimaryKeyConstraint('id', name=op.f('pk_telegram_bots'))
    )
    op.create_table('evening_readers',
    sa.Column('user_id', app.core.db.GUID(), nullable=False),
    sa.Column('code_hash', sa.String(length=64), nullable=True),
    sa.Column('code_until', app.core.db.UTCDateTime(), nullable=True),
    sa.Column('chat_id', sa.BigInteger(), nullable=True),
    sa.Column('bot_id', sa.BigInteger(), nullable=True),
    sa.Column('chat_name', sa.String(length=120), nullable=True),
    sa.Column('linked_at', app.core.db.UTCDateTime(), nullable=True),
    sa.Column('language', sa.String(length=2), nullable=False),
    sa.Column('send_at', sa.Integer(), nullable=False),
    sa.Column('next_at', app.core.db.UTCDateTime(), nullable=True),
    sa.Column('tries', sa.Integer(), nullable=False),
    sa.Column('stopped_at', app.core.db.UTCDateTime(), nullable=True),
    sa.Column('was_blocked', sa.Boolean(), nullable=False),
    sa.Column('told_day', sa.Date(), nullable=True),
    sa.Column('told_at', app.core.db.UTCDateTime(), nullable=True),
    sa.Column('counts_told_at', app.core.db.UTCDateTime(), nullable=True),
    sa.Column('empty_days', sa.Integer(), nullable=False),
    sa.Column('told_unpaid', sa.Boolean(), nullable=False),
    sa.Column('id', app.core.db.GUID(), nullable=False),
    sa.Column('created_at', app.core.db.UTCDateTime(), nullable=False),
    sa.Column('updated_at', app.core.db.UTCDateTime(), nullable=False),
    sa.Column('tenant_id', app.core.db.GUID(), nullable=False),
    sa.ForeignKeyConstraint(['tenant_id'], ['tenants.id'], name=op.f('fk_evening_readers_tenant_id_tenants'), ondelete='CASCADE'),
    sa.ForeignKeyConstraint(['user_id'], ['users.id'], name=op.f('fk_evening_readers_user_id_users'), ondelete='CASCADE'),
    sa.PrimaryKeyConstraint('id', name=op.f('pk_evening_readers')),
    sa.UniqueConstraint('code_hash', name=op.f('uq_evening_readers_code_hash')),
    sa.UniqueConstraint('tenant_id', 'user_id', name='uq_evening_readers_tenant_user')
    )
    op.create_index('ix_evening_readers_chat', 'evening_readers', ['chat_id'], unique=False)
    op.create_index('ix_evening_readers_next', 'evening_readers', ['next_at'], unique=False)
    op.create_index(op.f('ix_evening_readers_tenant_id'), 'evening_readers', ['tenant_id'], unique=False)
    op.create_index(op.f('ix_evening_readers_user_id'), 'evening_readers', ['user_id'], unique=False)


def downgrade() -> None:
    op.drop_index(op.f('ix_evening_readers_user_id'), table_name='evening_readers')
    op.drop_index(op.f('ix_evening_readers_tenant_id'), table_name='evening_readers')
    op.drop_index('ix_evening_readers_next', table_name='evening_readers')
    op.drop_index('ix_evening_readers_chat', table_name='evening_readers')
    op.drop_table('evening_readers')
    op.drop_table('telegram_bots')
