"""Registration, sign-in and the current session."""

from __future__ import annotations

import uuid
from typing import Literal

from fastapi import APIRouter, Request, status
from pydantic import BaseModel, Field, field_validator
from sqlalchemy import select

from app.core.config import settings
from app.core.db import utcnow
from app.core.deps import (
    Ctx,
    CurrentUser,
    DbSession,
    Language,
    OwnUser,
    client_ip,
    login_limiter,
    phone_code_limiter,
    signup_limiter,
)
from app.core.errors import (
    AuthenticationError,
    ConflictError,
    PermissionDenied,
    RegistrationClosed,
    UnavailableError,
    ValidationError,
)
from app.core.phone import NOT_A_MOBILE, ethiopian_mobile
from app.core.security import create_access_token, password_fingerprint, verify_password
from app.core.tenancy import tenant_query
from app.models.access import MembershipStatus, TenantMembership, User
from app.models.organisation import Branch
from app.schemas.auth import (
    AcceptInviteRequest,
    BranchOut,
    LoginRequest,
    PasswordResetConfirm,
    PasswordResetRequest,
    RedeemCodeRequest,
    RegisterRequest,
    SessionOut,
    TokenResponse,
    UserOut,
)
from app.schemas.common import Message
from app.services import account_deletion, evening_message, payment_check, platform_settings
from app.services import subscription as subscription_service
from app.services.notifications import emails_reach_people
from app.services.onboarding import (
    WrongAccessCode,
    accept_invitation,
    can_reset_by_phone,
    invited_account_id,
    live_access_code,
    redeem_access_code,
    register_business,
    request_password_reset,
    reset_password,
    reset_password_by_phone,
)
from app.services.phone_codes import (
    REFUSALS,
    Checked,
    Sent,
    check_code,
    issue_token,
    phone_from_token,
    send_code,
)
from app.services.sms import codes_reach_people

router = APIRouter(prefix="/auth", tags=["auth"])


def session_token(user: User, tenant_id: uuid.UUID | None) -> str:
    """A session for this person: good until it runs out or their password changes."""
    return create_access_token(
        subject=user.id,
        tenant_id=tenant_id,
        extra_claims={"pwd": password_fingerprint(user.password_hash)},
    )


def required_mobile(value: str) -> str:
    """An Ethio Telecom or Safaricom mobile number; nothing typed is not one."""
    phone = ethiopian_mobile(value)
    if phone is None:
        raise ValueError(NOT_A_MOBILE)
    return phone


class PhoneCodeRequest(BaseModel):
    phone: str = Field(max_length=32)
    purpose: Literal["register"] = "register"

    @field_validator("phone")
    @classmethod
    def _mobile(cls, value: str) -> str:
        return required_mobile(value)


class PhoneCodeCheck(BaseModel):
    phone: str = Field(max_length=32)
    code: str = Field(min_length=4, max_length=10)
    purpose: Literal["register"] = "register"

    @field_validator("phone")
    @classmethod
    def _mobile(cls, value: str) -> str:
        return required_mobile(value)


class ResetCodeRequest(BaseModel):
    phone: str = Field(max_length=32)

    @field_validator("phone")
    @classmethod
    def _mobile(cls, value: str) -> str:
        return required_mobile(value)


class PhoneResetRequest(ResetCodeRequest):
    code: str = Field(min_length=4, max_length=10)
    password: str = Field(min_length=8, max_length=72)


CLOSED_TO_NEW_SHOPS = (
    "This platform is not accepting new businesses at the moment. "
    "Contact the operator to be set up."
)


@router.get("/register")
def sign_up_needs(db: DbSession) -> dict:
    """What the sign-up form has to ask for, before anybody fills it in.

    While new shops confirm their number by SMS, a mobile number is needed
    and an email alone does not open a shop; the form says so up front
    rather than after the person has typed everything.
    """
    return {
        "open": platform_settings.is_enabled(db, "registration_open"),
        "verify_phone": platform_settings.is_enabled(db, "verify_phone_at_signup"),
        # How long a new shop is free (DEFAULT_TRIAL_DAYS), so the form says
        # the real figure rather than one written into an app.
        "trial_days": settings.default_trial_days,
    }


@router.post("/phone-code")
def send_phone_code(
    payload: PhoneCodeRequest, request: Request, db: DbSession, language: Language
) -> dict:
    """Send a code by SMS to the number a new shop signs up with.

    Answers ``{"required": false}`` and sends nothing while the platform does
    not ask new shops to confirm their number.  Nor does it send one while
    sign-up is closed: each SMS is paid for, and that one could open nothing.
    """
    if not platform_settings.is_enabled(db, "registration_open"):
        raise RegistrationClosed(CLOSED_TO_NEW_SHOPS)
    if not platform_settings.is_enabled(db, "verify_phone_at_signup"):
        return {"required": False}
    phone_code_limiter.check(client_ip(request), "send")
    if db.execute(select(User.id).where(User.phone == payload.phone)).first():
        raise ConflictError("An account with this phone number already exists")
    sent = send_code(
        db,
        phone=payload.phone,
        purpose=payload.purpose,
        language=language,
        ip=client_ip(request),
    )
    return sent.as_dict()


@router.post("/phone-code/verify")
def verify_phone_code(payload: PhoneCodeCheck, request: Request, db: DbSession) -> dict:
    """Check the code the person typed; the right one returns a phone token."""
    phone_code_limiter.check(client_ip(request), "verify")
    answer = check_code(db, phone=payload.phone, purpose=payload.purpose, code=payload.code)
    if answer != Checked.OK:
        # Keep the wrong try counted, whatever the refusal does to the rest.
        db.commit()
        raise ValidationError(REFUSALS[answer], code=f"phone_code_{answer}")
    return {"phone": payload.phone, "phone_token": issue_token(payload.phone, payload.purpose)}


@router.post("/register", response_model=TokenResponse, status_code=status.HTTP_201_CREATED)
def register(payload: RegisterRequest, db: DbSession, request: Request) -> TokenResponse:
    """Create the business, its first branch and the owner account (PRD 6).

    The platform owner can close self-registration, which is what makes the
    platform invitation-only without touching any shop that already exists
    (``services/platform_settings``).
    """
    if not platform_settings.is_enabled(db, "registration_open"):
        raise RegistrationClosed(CLOSED_TO_NEW_SHOPS)
    # Every try counts, so the form is no quick way to ask which emails and
    # numbers have accounts either.
    signup_limiter.check(client_ip(request))
    verified = False
    if platform_settings.is_enabled(db, "verify_phone_at_signup"):
        if not payload.phone:
            raise ValidationError("A mobile number is needed to open a shop")
        if phone_from_token(payload.phone_token, "register") != payload.phone:
            raise ValidationError(
                "Confirm your phone number with the code sent by SMS",
                code="phone_not_verified",
            )
        verified = True
    result = register_business(
        db,
        business_name=payload.business_name,
        full_name=payload.full_name,
        email=payload.email,
        password=payload.password,
        phone=payload.phone,
        branch_name=payload.branch_name,
        locale=payload.locale,
        phone_verified=verified,
    )
    db.flush()
    token = session_token(result.user, result.tenant.id)
    return TokenResponse(
        access_token=token,
        expires_in_minutes=settings.access_token_ttl_minutes,
        tenant_id=result.tenant.id,
        user=UserOut.model_validate(result.user),
    )


@router.post("/login", response_model=TokenResponse)
def login(payload: LoginRequest, db: DbSession, request: Request) -> TokenResponse:
    """Sign in with an email or a phone number, and the password."""
    kind, who = payload.identity()
    # Per address and per account, so a guessing run is stopped early (PRD 20).
    login_limiter.check(client_ip(request), who)
    column = User.email if kind == "email" else User.phone
    user = db.execute(select(User).where(column == who)).scalar_one_or_none()
    # Somebody invited by phone who has not yet used their code has no
    # password to type; saying so beats a wrong-password message they cannot
    # do anything about.
    if (
        user is not None
        and user.password_hash is None
        and any(live_access_code(m) for m in user.memberships)
    ):
        raise AuthenticationError(
            "You have not finished joining yet. Use the code your shop owner gave you.",
            code="join_with_code",
        )
    # Same message either way, so the endpoint never confirms an account exists.
    if user is None or not user.password_hash or not verify_password(payload.password, user.password_hash):
        raise AuthenticationError(
            "Email or password is incorrect"
            if kind == "email"
            else "Phone number or password is incorrect"
        )
    if not user.is_active:
        raise AuthenticationError("This account has been disabled")

    membership = db.execute(
        select(TenantMembership).where(
            TenantMembership.user_id == user.id,
            TenantMembership.status == MembershipStatus.ACTIVE,
        )
    ).scalars().first()
    user.last_login_at = utcnow()

    token = session_token(user, membership.tenant_id if membership else None)
    return TokenResponse(
        access_token=token,
        expires_in_minutes=settings.access_token_ttl_minutes,
        tenant_id=membership.tenant_id if membership else None,
        user=UserOut.model_validate(user),
    )


@router.post("/accept-invitation", response_model=TokenResponse)
def accept_invite(payload: AcceptInviteRequest, db: DbSession, request: Request) -> TokenResponse:
    # An invitation to somebody who already has an account asks for their
    # password, so it is limited as sign-in is: per address and per account,
    # however many invitations point at that account.
    account = invited_account_id(db, payload.token)
    login_limiter.check(client_ip(request), "invitation", str(account) if account else None)
    membership = accept_invitation(
        db, token=payload.token, password=payload.password, full_name=payload.full_name
    )
    token = session_token(membership.user, membership.tenant_id)
    return TokenResponse(
        access_token=token,
        expires_in_minutes=settings.access_token_ttl_minutes,
        tenant_id=membership.tenant_id,
        user=UserOut.model_validate(membership.user),
    )


@router.post("/redeem-code", response_model=TokenResponse)
def redeem_code(payload: RedeemCodeRequest, db: DbSession, request: Request) -> TokenResponse:
    """Join a business, or choose a new password, with a code from its owner."""
    login_limiter.check(client_ip(request), "code", payload.phone.strip())
    try:
        membership = redeem_access_code(
            db,
            phone=payload.phone,
            code=payload.code,
            password=payload.password,
            full_name=payload.full_name,
        )
    except WrongAccessCode:
        # Keep the count of wrong tries, which the error would otherwise undo.
        db.commit()
        raise
    token = session_token(membership.user, membership.tenant_id)
    return TokenResponse(
        access_token=token,
        expires_in_minutes=settings.access_token_ttl_minutes,
        tenant_id=membership.tenant_id,
        user=UserOut.model_validate(membership.user),
    )


@router.post("/password-reset/request", response_model=Message)
def password_reset_request(
    payload: PasswordResetRequest, db: DbSession, request: Request
) -> Message:
    """Start account recovery.  The reply never says whether the address exists.

    Refused outright where email is not set up (SMTP_HOST): saying a link is
    on its way when none can be sent leaves somebody waiting for nothing.
    """
    if not emails_reach_people():
        raise UnavailableError(
            "Reset links cannot be sent by email yet. Use your phone number, or call support.",
            code="email_unavailable",
        )
    login_limiter.check(client_ip(request), "reset", payload.email.strip().lower())
    request_password_reset(db, email=payload.email)
    return Message(
        message="If that address has an account, a reset link is on its way.",
        detail=f"The link works once and expires in {settings.password_reset_ttl_minutes} minutes.",
    )


@router.post("/password-reset/confirm", response_model=Message)
def password_reset_confirm(payload: PasswordResetConfirm, db: DbSession, request: Request) -> Message:
    login_limiter.check(client_ip(request), "reset-confirm")
    reset_password(db, token=payload.token, password=payload.password)
    return Message(message="Your password has been changed. Sign in with the new one.")


@router.get("/password-reset")
def password_reset_ways() -> dict:
    """Which ways of choosing a new password work here, so a form offers only those.

    SMS needs a provider (SMS_PROVIDER) and email an SMTP server
    (SMTP_HOST); on a developer's machine both go to the server log.
    """
    return {"sms": codes_reach_people(), "email": emails_reach_people()}


@router.post("/password-reset/phone-code")
def password_reset_phone_code(
    payload: ResetCodeRequest, request: Request, db: DbSession, language: Language
) -> dict:
    """Send a code by SMS to choose a new password with.

    The reply is the same whether or not the number has an account, and a
    code goes only to an account somebody can sign in to.  Somebody invited
    who has not joined yet is told to use the owner's code, as sign-in
    already tells them.
    """
    if not codes_reach_people():
        raise UnavailableError(
            "Codes cannot be sent by SMS yet. Call support to reset your password.",
            code="sms_unavailable",
        )
    # Its own count, so people resetting never use up sign-up's codes.
    phone_code_limiter.check(client_ip(request), "reset-send")
    user = db.execute(select(User).where(User.phone == payload.phone)).scalar_one_or_none()
    if (
        user is not None
        and user.password_hash is None
        and any(live_access_code(m) for m in user.memberships)
    ):
        raise ValidationError(
            "You have not finished joining yet. Use the code your shop owner gave you.",
            code="join_with_code",
        )
    if can_reset_by_phone(user):
        send_code(
            db,
            phone=payload.phone,
            purpose="reset",
            language=language,
            ip=client_ip(request),
        )
    return Sent(payload.phone).as_dict()


@router.post("/password-reset/phone", response_model=Message)
def password_reset_by_phone(
    payload: PhoneResetRequest, request: Request, db: DbSession
) -> Message:
    """Choose a new password with the code sent by SMS, then sign in with it."""
    phone_code_limiter.check(client_ip(request), "reset-verify")
    answer = check_code(db, phone=payload.phone, purpose="reset", code=payload.code)
    if answer != Checked.OK:
        # Keep the wrong try counted, whatever the refusal does to the rest.
        db.commit()
        raise ValidationError(REFUSALS[answer], code=f"phone_code_{answer}")
    reset_password_by_phone(db, phone=payload.phone, password=payload.password)
    return Message(message="Your password has been changed. Sign in with the new one.")


@router.get("/session", response_model=SessionOut)
def current_session(ctx: Ctx, db: DbSession, language: Language) -> SessionOut:
    """Everything the client needs to render only what this user may see."""
    branches = db.execute(
        tenant_query(Branch, ctx.tenant_id).order_by(Branch.is_default.desc(), Branch.name)
    ).scalars().all()
    if not ctx.all_branches:
        branches = [b for b in branches if b.id in ctx.assigned_branch_ids]

    return SessionOut(
        user=UserOut.model_validate(ctx.user),
        tenant_id=ctx.tenant_id,
        tenant_name=ctx.tenant.name,
        currency=ctx.tenant.currency,
        locale=ctx.tenant.locale,
        role=ctx.membership.role.name,
        permissions=sorted(str(p) for p in ctx.permissions),
        all_branches=ctx.all_branches,
        branches=[BranchOut.model_validate(b) for b in branches],
        subscription=subscription_service.describe(db, ctx.tenant).as_dict(language),
        timezone=ctx.tenant.timezone,
        default_tax_rate=ctx.tenant.default_tax_rate,
        related_at_till=ctx.tenant.show_related_at_till,
        payment_check=payment_check.for_session(db, ctx.tenant),
        evening_message=evening_message.for_session(db, ctx),
        is_support=ctx.is_support,
        deletion_due_on=ctx.tenant.deletion_due_on,
    )


@router.get("/memberships")
def my_businesses(user: CurrentUser, db: DbSession) -> list[dict]:
    """Businesses this user belongs to, for an account-switcher."""
    memberships = db.execute(
        select(TenantMembership).where(
            TenantMembership.user_id == user.id,
            TenantMembership.status == MembershipStatus.ACTIVE,
        )
    ).scalars()
    return [
        {
            "tenant_id": str(m.tenant_id),
            "role": m.role.name,
            "all_branches": m.has_all_branches,
        }
        for m in memberships
    ]


# --------------------------------------------------------------------------- #
# Deleting an account (Google Play; Proclamation 1321/2024)
# --------------------------------------------------------------------------- #


class DeleteAccountRequest(BaseModel):
    password: str = Field(min_length=1, max_length=72)


@router.get("/account/deletion")
def account_deletion_preview(user: OwnUser, db: DbSession) -> dict:
    """What deleting this account would take with it, for the form to say first."""
    return {
        "grace_days": account_deletion.GRACE_DAYS,
        "shops": [shop.as_dict() for shop in account_deletion.shops_erased_with(db, user)],
    }


@router.post("/account/delete")
def delete_account(
    payload: DeleteAccountRequest, user: OwnUser, db: DbSession, request: Request
) -> dict:
    """Delete the signed-in account, with the password as proof it is theirs.

    Somebody who works in a shop is erased at once and signed out.  A shop's
    only owner has the shop erased after the wait, and keeps their account
    until then so they can change their mind.
    """
    login_limiter.check(client_ip(request), "delete-account", str(user.id))
    outcome = account_deletion.request_account_deletion(
        db, user, password=payload.password, ip=client_ip(request)
    )
    return outcome.as_dict()


@router.post("/account/deletion/cancel", response_model=Message)
def keep_shop(ctx: Ctx, db: DbSession) -> Message:
    """Keep a shop its owner had asked to delete."""
    if ctx.is_support:
        raise PermissionDenied("Support access is read-only")
    account_deletion.cancel_shop_deletion(
        db, tenant=ctx.tenant, user=ctx.user, is_owner=ctx.membership.role.is_owner_role
    )
    return Message(
        message="The shop will not be deleted.",
        detail="Its online shop is closed. Open it again from Online shop.",
    )
