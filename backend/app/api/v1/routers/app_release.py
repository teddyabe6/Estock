"""What the phone app needs to know about its own version."""

from __future__ import annotations

from fastapi import APIRouter, Request

from app.core.app_version import VERSION_HEADER, current_policy
from app.core.deps import DbSession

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
        "download_url": policy.download_url,
        "update_required": policy.refuses(sent),
        "update_available": policy.behind(sent),
    }
