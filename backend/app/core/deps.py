"""FastAPI dependencies: authentication, tenant context and permission guards."""

from __future__ import annotations

import hmac
import ipaddress
import uuid
from typing import Annotated

from fastapi import Depends, Header, Request
from sqlalchemy.orm import Session

from app.core.config import settings
from app.core.db import get_db
from app.core.errors import AuthenticationError, PermissionDenied, SubscriptionInactive
from app.core.language import language_of
from app.core.permissions import Permission
from app.core.ratelimit import RateLimiter
from app.core.second_step import session_mark
from app.core.security import decode_access_token, password_fingerprint
from app.core.tenancy import AuthContext
from app.models.access import User
from app.models.platform import PlatformAdmin

#: Committed when the route returns and before its answer is sent, so a
#: commit the database refuses is reported as an error rather than a success
#: (FastAPI's default runs that step after the answer has gone).
DbSession = Annotated[Session, Depends(get_db, scope="function")]


def _bearer_token(authorization: str | None) -> str:
    if not authorization or not authorization.lower().startswith("bearer "):
        raise AuthenticationError("Sign in to continue")
    return authorization.split(" ", 1)[1].strip()


def _account_id(payload: dict) -> uuid.UUID:
    """Whose session a token is.

    Other tokens are signed with the same key — the one that proves a phone
    number, for one — and they are not sessions.
    """
    if payload.get("typ") not in (None, "access"):
        raise AuthenticationError("Invalid authentication token")
    try:
        return uuid.UUID(str(payload.get("sub")))
    except ValueError as exc:
        raise AuthenticationError("Invalid authentication token") from exc


def get_current_user(
    db: DbSession,
    authorization: Annotated[str | None, Header()] = None,
) -> User:
    payload = decode_access_token(_bearer_token(authorization))
    if payload.get("pa"):
        raise AuthenticationError("Use the platform admin API with this token")
    user = db.get(User, _account_id(payload))
    if user is None or not user.is_active:
        raise AuthenticationError("This account is no longer active")
    # A session carries a mark of the password it was opened with.  A new
    # password ends it, which is what somebody who lost a phone expects.
    # Sessions from before the mark existed run out on their own.
    opened_with = payload.get("pwd")
    if opened_with is not None and not hmac.compare_digest(
        str(opened_with), password_fingerprint(user.password_hash)
    ):
        raise AuthenticationError("Session expired, please sign in again")
    return user


CurrentUser = Annotated[User, Depends(get_current_user)]


def get_own_user(
    user: CurrentUser, authorization: Annotated[str | None, Header()] = None
) -> User:
    """The signed-in person acting for themselves, never support looking in."""
    if decode_access_token(_bearer_token(authorization)).get("support"):
        raise PermissionDenied("Support access is read-only")
    return user


OwnUser = Annotated[User, Depends(get_own_user)]


def get_auth_context(
    db: DbSession,
    user: CurrentUser,
    authorization: Annotated[str | None, Header()] = None,
    x_tenant_id: Annotated[str | None, Header()] = None,
) -> AuthContext:
    """Resolve the business this request acts on, and the caller's authority.

    The tenant comes from the signed token; the ``X-Tenant-Id`` header may only
    select among businesses the user is actually a member of.
    """
    from app.services.onboarding import load_auth_context

    payload = decode_access_token(_bearer_token(authorization))
    tenant_id = payload.get("tid")
    support = bool(payload.get("support"))
    # A support grant is for one business only; the header cannot widen it.
    if x_tenant_id and not support:
        tenant_id = x_tenant_id
    if not tenant_id:
        raise PermissionDenied("No business selected")
    try:
        tenant_uuid = uuid.UUID(str(tenant_id))
    except ValueError as exc:
        raise PermissionDenied("No business selected") from exc
    return load_auth_context(db, user, tenant_uuid, support=support)


Ctx = Annotated[AuthContext, Depends(get_auth_context)]


def request_language(request: Request) -> str:
    """The language the client asked to be answered in: ``am`` or ``en``."""
    return language_of(request.headers.get("accept-language"))


Language = Annotated[str, Depends(request_language)]


def require_permissions(*permissions: Permission):
    """Route guard: ``dependencies=[Depends(require_permissions(...))]``."""

    def guard(ctx: Ctx) -> AuthContext:
        ctx.require(*permissions)
        return ctx

    return guard


def require_writable(ctx: Ctx) -> AuthContext:
    """Block posting operations for a restricted or suspended account (PRD 17)."""
    if ctx.is_support:
        raise PermissionDenied("Support access is read-only")
    if ctx.tenant.is_read_only:
        raise SubscriptionInactive(
            "This account is read-only. Your data is safe — subscribe to continue "
            "recording new transactions."
        )
    return ctx


WritableCtx = Annotated[AuthContext, Depends(require_writable)]


def get_platform_admin(
    db: DbSession,
    authorization: Annotated[str | None, Header()] = None,
) -> PlatformAdmin:
    """Separate identity boundary from tenant users (PRD 5.2)."""
    payload = decode_access_token(_bearer_token(authorization))
    if not payload.get("pa"):
        raise PermissionDenied("Platform administrator access is required")
    admin = db.get(PlatformAdmin, _account_id(payload))
    if admin is None or not admin.is_active:
        raise AuthenticationError("This administrator account is no longer active")
    # As for shop accounts: a new password ends the sessions opened with the
    # old one, which matters most for an account that reaches every shop.
    opened_with = payload.get("pwd")
    if opened_with is not None and not hmac.compare_digest(
        str(opened_with), password_fingerprint(admin.password_hash)
    ):
        raise AuthenticationError("Session expired, please sign in again")
    # Only a session opened with the second step, and with the one set up
    # now: one from before it, or from before a reset, has ended.
    mark = session_mark(admin.second_step_secret)
    if mark is None or not hmac.compare_digest(str(payload.get("mfa") or ""), mark):
        raise AuthenticationError(
            "Sign in again with the code from your authenticator app",
            code="second_step_required",
        )
    return admin


PlatformAdminUser = Annotated[PlatformAdmin, Depends(get_platform_admin)]


#: Where a proxy in front of this server would be calling from: this
#: machine, or a network that is not reachable from the internet.  Spelled
#: out, because ``ipaddress.is_private`` also covers ranges that are merely
#: reserved.
_PRIVATE_NETWORKS = tuple(
    ipaddress.ip_network(network)
    for network in (
        "127.0.0.0/8",
        "10.0.0.0/8",
        "172.16.0.0/12",
        "192.168.0.0/16",
        "169.254.0.0/16",
        "100.64.0.0/10",
        "::1/128",
        "fc00::/7",
        "fe80::/10",
    )
)


def _on_a_private_network(host: str | None) -> bool:
    try:
        address = ipaddress.ip_address(host or "")
    except ValueError:
        return False
    if isinstance(address, ipaddress.IPv6Address) and address.ipv4_mapped:
        address = address.ipv4_mapped
    return any(
        address.version == network.version and address in network
        for network in _PRIVATE_NETWORKS
    )


def client_ip(request: Request) -> str | None:
    """The address a rate limit is counted against.

    ``X-Forwarded-For`` is only as good as whoever wrote it.  A proxy adds
    the address it heard from at the end; everything before that came with
    the request, so a caller can put anything there.  Reading the first
    entry, as this once did, let anybody get a fresh allowance for every
    request by making an address up.  So: count back from the end by the
    number of proxies we stand behind, and with none, ignore the header.
    """
    peer = request.client.host if request.client else None
    hops = settings.trusted_proxy_hops
    if hops is None:
        # A caller on a private network is a proxy in front of us (or a
        # developer's own machine); a public address is the caller itself.
        hops = 1 if _on_a_private_network(peer) else 0
    if hops <= 0:
        return peer
    forwarded = [
        part.strip()
        for part in request.headers.get("x-forwarded-for", "").split(",")
        if part.strip()
    ]
    if not forwarded:
        return peer
    return forwarded[-hops] if len(forwarded) >= hops else forwarded[0]


#: Sign-in and password-reset attempts, per address and account (PRD 20).
login_limiter = RateLimiter(
    "login", limit=settings.login_rate_limit, window_seconds=settings.login_rate_window_seconds
)
#: Anonymous storefront submissions, per address.
#: Codes by SMS cost money and reach a stranger's phone: a few an hour from
#: any one address, on top of the per-number limits.
phone_code_limiter = RateLimiter("phone-code", limit=10, window_seconds=3600)
#: New shops, per address.  Opening one is free, and each is a place to
#: send invitations and enquiries from, so they are not handed out without end.
signup_limiter = RateLimiter("signup", limit=settings.signup_rate_limit, window_seconds=3600)

public_limiter = RateLimiter(
    "public", limit=settings.public_rate_limit, window_seconds=settings.public_rate_window_seconds
)


def limit_public_requests(request: Request) -> None:
    """Route dependency for unauthenticated endpoints that write something."""
    public_limiter.check(client_ip(request))
