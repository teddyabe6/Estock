"""Which versions of the phone app may still use the API.

The phone app sends ``X-App-Version`` — ``0.2.0+5``, its version and build —
on every request.  The platform console keeps one
:class:`~app.models.platform.AppVersionPolicy`: below its minimum, or on a
version it blocks, the API refuses the request and the app shows its update
screen.  Nothing else is checked.  A browser or a script sends no version and
is not the phone app, so the web app is never stopped here.

Builds made before the app said its version send none.  They are recognised
by the ``User-Agent`` Dart gives every request, and count as the oldest
version there is, so a minimum stops them too.  They are told in the one way
they already handle without losing work: as a session that has ended.  Those
builds keep every queued sale through signing out, and show the server's own
sentence when signing back in fails — this one, saying to update.  Any other
refusal would make them mark a queued sale as refused.
"""

from __future__ import annotations

import re
import time
from dataclasses import dataclass

from fastapi import Request
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.deps import DbSession
from app.core.errors import AuthenticationError, DomainError
from app.models.platform import AppVersionPolicy

VERSION_HEADER = "X-App-Version"
#: The owner's app says ``owner`` here.  It is the same app, which also reads
#: the bank's messages (docs/payment-check.md), and it updates itself from a
#: link of its own.
EDITION_HEADER = "X-App-Edition"
OWNER_EDITION = "owner"
#: How long one server process trusts what it last read.  A change made in
#: the console reaches every phone within this.
CACHE_SECONDS = 30

_VERSION = re.compile(r"\s*v?(\d{1,4})\.(\d{1,4})(?:\.(\d{1,4}))?(?:\+(\d{1,9}))?\s*")

#: major, minor, patch, and the build when one was given.
Version = tuple[int, int, int, int | None]


class UpdateRequired(DomainError):
    """The phone app is too old, or a version that has been stopped."""

    status_code = 426
    code = "app_update_required"


def parse_version(text: str | None) -> Version | None:
    """``0.2.0+5`` as numbers; None for anything that is not a version."""
    if not text:
        return None
    match = _VERSION.fullmatch(text)
    if match is None:
        return None
    major, minor, patch, build = match.groups()
    return int(major), int(minor), int(patch or 0), int(build) if build is not None else None


def _order(version: Version) -> tuple[int, int, int, int]:
    return version[0], version[1], version[2], version[3] or 0


def split_versions(text: str | None) -> tuple[str, ...]:
    return tuple(part.strip() for part in (text or "").split(",") if part.strip())


@dataclass(frozen=True, slots=True)
class Policy:
    minimum: str | None = None
    latest: str | None = None
    blocked: tuple[str, ...] = ()
    download_url: str | None = None
    owner_download_url: str | None = None

    def link_for(self, edition: str | None) -> str | None:
        """Where this kind of the app gets its next version."""
        if edition == OWNER_EDITION and self.owner_download_url:
            return self.owner_download_url
        return self.download_url

    def refuses(self, sent: str | None) -> bool:
        """Whether an app that says ``sent`` must be updated before it is used."""
        version = parse_version(sent)
        minimum = parse_version(self.minimum)
        if version is None:
            # No version, or one that cannot be read: as old as any.
            return minimum is not None
        if minimum is not None and _order(version) < _order(minimum):
            return True
        for text in self.blocked:
            stopped = parse_version(text)
            if stopped is None or version[:3] != stopped[:3]:
                continue
            # "0.3.0" stops every build of it; "0.3.0+7" only that build.
            if stopped[3] is None or stopped[3] == (version[3] or 0):
                return True
        return False

    def behind(self, sent: str | None) -> bool:
        """Whether a newer release than ``sent`` is waiting for it."""
        latest = parse_version(self.latest)
        if latest is None:
            return False
        version = parse_version(sent)
        return version is None or _order(version) < _order(latest)


def policy_of(row: AppVersionPolicy | None) -> Policy:
    if row is None:
        return Policy()
    return Policy(
        minimum=row.minimum_version or None,
        latest=row.latest_version or None,
        blocked=split_versions(row.blocked_versions),
        download_url=row.download_url or None,
        owner_download_url=row.owner_download_url or None,
    )


_cached: tuple[float, Policy] | None = None


def current_policy(db: Session) -> Policy:
    global _cached
    now = time.monotonic()
    if _cached is not None and now - _cached[0] < CACHE_SECONDS:
        return _cached[1]
    row = db.execute(
        select(AppVersionPolicy).order_by(AppVersionPolicy.created_at).limit(1)
    ).scalar_one_or_none()
    policy = policy_of(row)
    _cached = (now, policy)
    return policy


def forget_policy() -> None:
    """Read the policy afresh on the next request, after the console changed it."""
    global _cached
    _cached = None


def update_sentence(policy: Policy, edition: str | None = None) -> str:
    download_url = policy.link_for(edition)
    if download_url:
        return f"This version of Suqe can no longer be used. Update it from {download_url}"
    return "This version of Suqe can no longer be used. Ask Suqe support for the new one"


def is_phone_app(request: Request) -> bool:
    return VERSION_HEADER.lower() in request.headers or request.headers.get(
        "user-agent", ""
    ).startswith("Dart/")


def require_supported_app(request: Request, db: DbSession) -> None:
    """Refuse a phone app the console has said must be updated first."""
    if not is_phone_app(request):
        return
    sent = request.headers.get(VERSION_HEADER)
    policy = current_policy(db)
    if not policy.refuses(sent):
        return
    if sent is None:
        raise AuthenticationError(update_sentence(policy), code=UpdateRequired.code)
    raise UpdateRequired(update_sentence(policy, request.headers.get(EDITION_HEADER)))
