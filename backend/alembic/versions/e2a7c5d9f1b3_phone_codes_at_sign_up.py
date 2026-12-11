"""phone codes at sign-up

Revision ID: e2a7c5d9f1b3
Revises: d4e8b1f6a2c7
Create Date: 2026-12-11 09:00:00.000000

A new shop can be asked to confirm its phone number with a code sent by SMS
before the shop is created, so nobody signs up with a number that is not
theirs.

Additive.  ``phone_verifications`` is new and starts empty; every existing
account keeps an empty ``users.phone_verified_at``, which is the truth: none
of them was asked.
"""

from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# Custom column types (GUID, UTCDateTime) live here.
import app.core.db

revision: str = 'e2a7c5d9f1b3'
down_revision: str | None = 'd4e8b1f6a2c7'
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table(
        'phone_verifications',
        sa.Column('phone', sa.String(length=32), nullable=False),
        sa.Column('purpose', sa.String(length=24), nullable=False),
        sa.Column('code_hash', sa.String(length=64), nullable=False),
        sa.Column('expires_at', app.core.db.UTCDateTime(), nullable=False),
        sa.Column('attempts', sa.Integer(), nullable=False),
        sa.Column('verified_at', app.core.db.UTCDateTime(), nullable=True),
        sa.Column('ip_address', sa.String(length=64), nullable=True),
        sa.Column('id', app.core.db.GUID(), nullable=False),
        sa.Column('created_at', app.core.db.UTCDateTime(), nullable=False),
        sa.Column('updated_at', app.core.db.UTCDateTime(), nullable=False),
        sa.PrimaryKeyConstraint('id', name=op.f('pk_phone_verifications')),
    )
    op.create_index(
        op.f('ix_phone_verifications_phone'), 'phone_verifications', ['phone'], unique=False
    )
    op.add_column('users', sa.Column('phone_verified_at', app.core.db.UTCDateTime(), nullable=True))


def downgrade() -> None:
    with op.batch_alter_table('users') as batch_op:
        batch_op.drop_column('phone_verified_at')
    op.drop_index(op.f('ix_phone_verifications_phone'), table_name='phone_verifications')
    op.drop_table('phone_verifications')
