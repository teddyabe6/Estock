"""app version policy

Revision ID: c9a4f7e2b5d3
Revises: b8f3e2c7d1a9
Create Date: 2026-12-09 10:00:00.000000

The platform console can now say which versions of the phone app may still
be used: a minimum, a newest release to nudge towards, versions to stop
outright, and where to get the new one.

Additive.  The table starts empty, and an empty policy refuses nothing, so
every app in people's hands carries on exactly as before until somebody sets
a minimum.
"""

from __future__ import annotations

from collections.abc import Sequence

import sqlalchemy as sa
from alembic import op

# Custom column types (GUID, UTCDateTime) live here.
import app.core.db

revision: str = 'c9a4f7e2b5d3'
down_revision: str | None = 'b8f3e2c7d1a9'
branch_labels: str | Sequence[str] | None = None
depends_on: str | Sequence[str] | None = None


def upgrade() -> None:
    op.create_table(
        'app_version_policy',
        sa.Column('minimum_version', sa.String(length=32), nullable=True),
        sa.Column('latest_version', sa.String(length=32), nullable=True),
        sa.Column('blocked_versions', sa.Text(), nullable=True),
        sa.Column('download_url', sa.String(length=255), nullable=True),
        sa.Column('updated_by_admin_id', app.core.db.GUID(), nullable=True),
        sa.Column('id', app.core.db.GUID(), nullable=False),
        sa.Column('created_at', app.core.db.UTCDateTime(), nullable=False),
        sa.Column('updated_at', app.core.db.UTCDateTime(), nullable=False),
        sa.PrimaryKeyConstraint('id', name=op.f('pk_app_version_policy')),
    )


def downgrade() -> None:
    op.drop_table('app_version_policy')
