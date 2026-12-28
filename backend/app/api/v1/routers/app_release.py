"""What the phone app needs to know about its own version."""

from __future__ import annotations

from fastapi import APIRouter, Request

from app.core.app_version import EDITION_HEADER, VERSION_HEADER, current_policy
from app.core.deps import DbSession
from app.services.platform_profile import public_profile

router = APIRouter(prefix="/app", tags=["app"])


@router.get("/version")
def app_version(request: Request, db: DbSession) -> dict:
    """Whether this app must be updated, or may be, and where from.

    Answered for every version, refused or not: an app that has been told to
    update still needs to find out where to get the new one.
    """
    sent = request.headers.get(VERSION_HEADER)
    policy = current_policy(db)
    return {
        "your_version": sent,
        "minimum_version": policy.minimum,
        "latest_version": policy.latest,
        "download_url": policy.link_for(request.headers.get(EDITION_HEADER)),
        "update_required": policy.refuses(sent),
        "update_available": policy.behind(sent),
    }


@router.get("/about")
def about(db: DbSession) -> dict:
    """Who runs Suqe and how to reach them, and whether receipts carry the
    tax notice.

    Here, with the version, because it has to answer every version of the
    app and nobody signed in: a person locked out of their account is the
    one who most needs the support number.
    """
    return public_profile(db)
