"""Who runs Suqe, and how people reach them.

One row, edited in the platform console.  Everything here is public: it is
shown on the sign-in and password pages, in the apps' help, on receipts (the
tax notice) and in the privacy policy and terms, so a person stuck at any of
those has a number to call.
"""

from __future__ import annotations

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.config import settings
from app.models.platform import PlatformProfile

#: Named where the platform owner has not given their own name yet.
DEFAULT_OPERATOR = "Suqe"


def profile(db: Session) -> PlatformProfile | None:
    return db.execute(
        select(PlatformProfile).order_by(PlatformProfile.created_at).limit(1)
    ).scalar_one_or_none()


def tax_notice(db: Session) -> bool:
    """Whether receipts and proformas say they are not tax documents.

    On with no row at all: until an accountant has said what an Ethiopian
    receipt must carry, a paper from Suqe must not pass for one.
    """
    row = profile(db)
    return True if row is None else bool(row.show_tax_notice)


def public_profile(db: Session) -> dict:
    """What anybody may know: who runs Suqe and how to reach them."""
    row = profile(db)
    return {
        "operator_name": (row.operator_name if row else None) or DEFAULT_OPERATOR,
        "support": {
            "phone": row.support_phone if row else None,
            "telegram": row.support_telegram if row else None,
            "email": row.support_email if row else None,
        },
        "tax_notice": tax_notice(db),
        # The pages the web app serves, for the phone app to open.
        "links": {
            # How to use Suqe, step by step (web/src/lib/guide).  The phone
            # adds a topic to it: /guide/sell.
            "guide": f"{settings.public_base_url}/guide",
            "privacy": f"{settings.public_base_url}/privacy",
            "terms": f"{settings.public_base_url}/terms",
            "delete_account": f"{settings.public_base_url}/delete-account",
        },
    }
