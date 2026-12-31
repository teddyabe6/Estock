"""Platform administration (PRD 5.2, 17).

A separate identity and permission boundary from tenant users.  There is no
hidden impersonation: support access to a tenant is explicit, time-bound and
audited.
"""

from __future__ import annotations

import hmac
import json
import re
import uuid
from datetime import date, timedelta
from decimal import Decimal

from fastapi import APIRouter, Query, Request, Response, status
from pydantic import BaseModel, EmailStr, Field
from sqlalchemy import func, select

from app.core import app_version, second_step
from app.core.audit import AuditAction, record_audit
from app.core.clock import local_today
from app.core.config import settings
from app.core.db import utcnow
from app.core.deps import DbSession, PlatformAdminUser, client_ip, login_limiter
from app.core.errors import AuthenticationError, ConflictError, NotFoundError, ValidationError
from app.core.phone import normalise_et_phone, telegram_username
from app.core.security import (
    create_access_token,
    decode_access_token,
    password_fingerprint,
    verify_password,
)
from app.models.access import MembershipStatus, TenantMembership
from app.models.catalogue import Product
from app.models.platform import (
    AppVersionPolicy,
    AuditEvent,
    BillingSettings,
    FeatureFlag,
    PlatformAdmin,
    PlatformProfile,
    Subscription,
    SubscriptionInvoice,
    SubscriptionInvoiceStatus,
    SubscriptionPlan,
    SubscriptionSlip,
    SubscriptionSlipStatus,
    Tenant,
    TenantStatus,
)
from app.models.sales import PaymentMethod, Sale
from app.models.system import FileAsset
from app.schemas.common import Page
from app.services import billing, evening_message, platform_settings
from app.services import platform_profile as profile_service
from app.services import subscription as subscription_service
from app.services import subscription_slips as slips
from app.services.account_deletion import erase_due_shops
from app.services.onboarding import support_reset_code
from app.services.pricing import quantize_money
from app.services.storage import get_storage

router = APIRouter(prefix="/platform", tags=["platform admin"])

#: Support access grants are short-lived by design (PRD 5.2).
SUPPORT_TOKEN_MINUTES = 60


class AdminLogin(BaseModel):
    email: EmailStr
    password: str
    #: The six digits the authenticator app shows, or one of the recovery codes.
    code: str | None = Field(None, max_length=32)


class SecondStepSetup(BaseModel):
    setup_token: str
    code: str = Field(max_length=32)


#: How long the square to scan stays good once the password was right.
SETUP_MINUTES = 15


def _admin_by_email(db, email: str) -> PlatformAdmin | None:
    return db.execute(
        select(PlatformAdmin).where(PlatformAdmin.email == email.strip().lower())
    ).scalar_one_or_none()


def _console_session(admin: PlatformAdmin) -> dict:
    """A console session: opened with the password and the second step."""
    admin.last_login_at = utcnow()
    token = create_access_token(
        subject=admin.id,
        tenant_id=None,
        is_platform_admin=True,
        extra_claims={
            # A new password, set with `python -m app.manage`, ends this session;
            # so does clearing the second step.
            "pwd": password_fingerprint(admin.password_hash),
            "mfa": second_step.session_mark(admin.second_step_secret),
        },
    )
    return {
        "access_token": token,
        "token_type": "bearer",
        "expires_in_minutes": settings.access_token_ttl_minutes,
        "admin": {"id": str(admin.id), "email": admin.email, "full_name": admin.full_name},
    }


def _code_is_good(db, admin: PlatformAdmin, code: str) -> bool:
    """The app's code for now — never one already taken — or an unused recovery code."""
    try:
        secret = second_step.unseal(admin.second_step_secret or "")
    except ValueError:
        secret = None
    if secret is not None:
        step = second_step.matching_step(secret, code)
        if step is not None:
            if admin.second_step_last is not None and step <= admin.second_step_last:
                return False
            admin.second_step_last = step
            return True
    left = json.loads(admin.recovery_codes or "[]")
    digest = second_step.recovery_digest(code)
    if digest not in left:
        return False
    left.remove(digest)
    admin.recovery_codes = json.dumps(left)
    record_audit(
        db,
        action=AuditAction.PLATFORM_ADMIN_RECOVERY_CODE_USED,
        actor_platform_admin_id=admin.id,
        entity_type="platform_admin",
        entity_id=admin.id,
        summary=f"{admin.email} signed in with a recovery code; {len(left)} left",
    )
    return True


@router.post("/login")
def login(payload: AdminLogin, db: DbSession, request: Request) -> dict:
    """The password, then the second step.

    Right password, second step not set up yet: what the authenticator app
    scans, and a short-lived token to finish setting it up with.  Set up, and
    no code given: ``{"second_step": "code"}``.  A session only with both.
    """
    login_limiter.check(client_ip(request), "platform", payload.email.strip().lower())
    admin = _admin_by_email(db, payload.email)
    if admin is None or not verify_password(payload.password, admin.password_hash):
        raise AuthenticationError("Email or password is incorrect")
    if not admin.is_active:
        raise AuthenticationError("This administrator account is disabled")

    if admin.second_step_since is None or not admin.second_step_secret:
        secret = second_step.new_secret()
        uri = second_step.provisioning_uri(secret, admin.email)
        setup_token = create_access_token(
            subject=admin.id,
            tenant_id=None,
            expires_minutes=SETUP_MINUTES,
            extra_claims={
                "typ": "second_step_setup",
                "sealed": second_step.seal(secret),
                "pwd": password_fingerprint(admin.password_hash),
            },
        )
        return {
            "second_step": "setup",
            "setup_token": setup_token,
            "secret": secret,
            "otpauth_uri": uri,
            "qr_svg": second_step.qr_svg(uri),
        }
    if not payload.code:
        return {"second_step": "code"}
    if not _code_is_good(db, admin, payload.code):
        raise AuthenticationError(
            "That code is not right. Use the newest code in the app.",
            code="second_step_wrong",
        )
    return _console_session(admin)


@router.post("/login/second-step")
def finish_second_step(payload: SecondStepSetup, db: DbSession, request: Request) -> dict:
    """Confirm the app with one code: the second step is on, and a session opens.

    The recovery codes are in this answer and nowhere else, ever again.
    """
    claims = decode_access_token(payload.setup_token)
    if claims.get("typ") != "second_step_setup":
        raise AuthenticationError("Invalid authentication token")
    admin = db.get(PlatformAdmin, uuid.UUID(str(claims.get("sub"))))
    if admin is None or not admin.is_active:
        raise AuthenticationError("This administrator account is no longer active")
    login_limiter.check(client_ip(request), "platform-second-step", admin.email)
    if not hmac.compare_digest(
        str(claims.get("pwd") or ""), password_fingerprint(admin.password_hash)
    ):
        raise AuthenticationError("Session expired, please sign in again")
    if admin.second_step_since is not None:
        raise ConflictError("The second step is already set up. Sign in with its code.")
    sealed = str(claims.get("sealed") or "")
    try:
        secret = second_step.unseal(sealed)
    except ValueError as exc:
        raise AuthenticationError("Invalid authentication token") from exc
    step = second_step.matching_step(secret, payload.code)
    if step is None:
        raise AuthenticationError(
            "That code is not right. Use the newest code in the app.",
            code="second_step_wrong",
        )

    codes = second_step.new_recovery_codes()
    admin.second_step_secret = sealed
    admin.second_step_since = utcnow()
    admin.second_step_last = step
    admin.recovery_codes = json.dumps([second_step.recovery_digest(code) for code in codes])
    db.flush()
    record_audit(
        db,
        action=AuditAction.PLATFORM_ADMIN_SECOND_STEP_SET,
        actor_platform_admin_id=admin.id,
        entity_type="platform_admin",
        entity_id=admin.id,
        summary=f"{admin.email} set up the second step",
    )
    return {**_console_session(admin), "recovery_codes": codes}


@router.get("/tenants")
def list_tenants(
    admin: PlatformAdminUser,
    db: DbSession,
    q: str | None = None,
    status_filter: str | None = Query(None, alias="status"),
    limit: int = Query(50, ge=1, le=200),
    offset: int = Query(0, ge=0),
) -> dict:
    stmt = select(Tenant)
    if q:
        stmt = stmt.where(func.lower(Tenant.name).like(f"%{q.strip().lower()}%"))
    if status_filter:
        stmt = stmt.where(Tenant.status == status_filter)

    total = db.execute(select(func.count()).select_from(stmt.subquery())).scalar_one()
    tenants = db.execute(
        stmt.order_by(Tenant.created_at.desc()).limit(limit).offset(offset)
    ).scalars().all()

    items = []
    for tenant in tenants:
        subscription = db.execute(
            select(Subscription).where(Subscription.tenant_id == tenant.id)
        ).scalar_one_or_none()
        items.append(
            {
                "id": str(tenant.id),
                "name": tenant.name,
                "slug": tenant.slug,
                "status": str(tenant.status),
                "created_at": tenant.created_at.isoformat(),
                # The owner deleted their account: the shop is erased that day.
                "deletion_due_on": (
                    tenant.deletion_due_on.isoformat() if tenant.deletion_due_on else None
                ),
                "trial_ends_on": (
                    subscription.trial_ends_on.isoformat()
                    if subscription and subscription.trial_ends_on
                    else None
                ),
                "subscription_status": (
                    str(subscription.status) if subscription else None
                ),
                "user_count": db.execute(
                    select(func.count())
                    .select_from(TenantMembership)
                    .where(TenantMembership.tenant_id == tenant.id)
                ).scalar_one(),
                "product_count": db.execute(
                    select(func.count())
                    .select_from(Product)
                    .where(Product.tenant_id == tenant.id)
                ).scalar_one(),
                "sale_count": db.execute(
                    select(func.count()).select_from(Sale).where(Sale.tenant_id == tenant.id)
                ).scalar_one(),
            }
        )
    return {"total": total, "limit": limit, "offset": offset, "items": items}


class TenantStatusIn(BaseModel):
    status: TenantStatus
    reason: str | None = None


@router.patch("/tenants/{tenant_id}/status")
def set_status(
    tenant_id: uuid.UUID, payload: TenantStatusIn, admin: PlatformAdminUser, db: DbSession
) -> dict:
    """Change tenant access.  Never deletes or alters business data (PRD 17)."""
    tenant = subscription_service.set_tenant_status(
        db, tenant_id, payload.status, admin_id=admin.id, reason=payload.reason
    )
    return {"id": str(tenant.id), "status": str(tenant.status)}


class TrialIn(BaseModel):
    trial_days: int = Field(ge=0, le=365)
    reason: str | None = None


@router.patch("/tenants/{tenant_id}/trial")
def set_trial(
    tenant_id: uuid.UUID, payload: TrialIn, admin: PlatformAdminUser, db: DbSession
) -> dict:
    subscription = db.execute(
        select(Subscription).where(Subscription.tenant_id == tenant_id)
    ).scalar_one_or_none()
    if subscription is None:
        raise NotFoundError("This business has no subscription record")
    tenant = db.get(Tenant, tenant_id)
    today = local_today(tenant.timezone if tenant else None)
    start = subscription.trial_started_on or today
    voided = billing.move_free_days(
        db,
        subscription,
        start + timedelta(days=payload.trial_days),
        admin_id=admin.id,
        actor_label=admin.email,
    )
    if tenant and tenant.status == TenantStatus.RESTRICTED and subscription.trial_ends_on >= today:
        tenant.status = TenantStatus.TRIAL
        subscription.status = subscription.status.__class__.TRIALING

    record_audit(
        db,
        action=AuditAction.SUBSCRIPTION_CHANGED,
        tenant_id=tenant_id,
        actor_platform_admin_id=admin.id,
        actor_label=admin.email,
        entity_type="subscription",
        entity_id=subscription.id,
        summary=f"Trial set to {payload.trial_days} days (ends {subscription.trial_ends_on})",
        payload={"reason": payload.reason},
    )
    db.flush()
    return {
        "tenant_id": str(tenant_id),
        "trial_ends_on": subscription.trial_ends_on.isoformat(),
        "status": str(subscription.status),
        # Bills already sent for days that are now free.
        "voided_invoices": [invoice.number for invoice in voided],
    }


class PlanIn(BaseModel):
    code: str = Field(min_length=2, max_length=64)
    name: str = Field(min_length=2, max_length=120)
    description: str | None = None
    monthly_price: float = Field(0, ge=0)
    currency: str = "ETB"
    max_branches: int | None = Field(None, ge=0)
    max_users: int | None = Field(None, ge=0)
    max_products: int | None = Field(None, ge=0)
    #: One point per line, shown on the plan's card.
    features: str | None = None
    sort_order: int = 0
    is_featured: bool = False
    #: What paying for longer at once costs; empty, not offered for that long.
    price_3_months: float | None = Field(None, ge=0)
    price_6_months: float | None = Field(None, ge=0)
    price_12_months: float | None = Field(None, ge=0)


class PlanPatch(BaseModel):
    """What may change about a plan.  A field left out stays as it is.

    The code does not change: it is what invoices and the audit trail name
    the plan by.  Retire a plan with ``is_active`` false rather than deleting
    it, so the shops on it and their invoices keep making sense.
    """

    name: str | None = Field(None, min_length=2, max_length=120)
    description: str | None = None
    monthly_price: float | None = Field(None, ge=0)
    currency: str | None = Field(None, min_length=3, max_length=3)
    max_branches: int | None = Field(None, ge=0)
    max_users: int | None = Field(None, ge=0)
    max_products: int | None = Field(None, ge=0)
    features: str | None = None
    sort_order: int | None = None
    is_featured: bool | None = None
    is_active: bool | None = None
    #: Sent empty to stop offering the plan for that long.
    price_3_months: float | None = Field(None, ge=0)
    price_6_months: float | None = Field(None, ge=0)
    price_12_months: float | None = Field(None, ge=0)
    reason: str | None = None


#: The prices a plan may be given, rounded to the cent when they are.
_PLAN_PRICES = {"monthly_price", "price_3_months", "price_6_months", "price_12_months"}


def _money(value: float | None) -> Decimal | None:
    return None if value is None else quantize_money(Decimal(str(value)))


def _plan_out(plan: SubscriptionPlan) -> dict:
    return {
        "id": str(plan.id),
        "code": plan.code,
        "name": plan.name,
        "description": plan.description,
        "monthly_price": str(plan.monthly_price),
        "currency": plan.currency,
        "max_branches": plan.max_branches,
        "max_users": plan.max_users,
        "max_products": plan.max_products,
        "is_active": plan.is_active,
        "features": plan.features,
        "sort_order": plan.sort_order,
        "is_featured": plan.is_featured,
        "price_3_months": str(plan.price_3_months) if plan.price_3_months is not None else None,
        "price_6_months": str(plan.price_6_months) if plan.price_6_months is not None else None,
        "price_12_months": (
            str(plan.price_12_months) if plan.price_12_months is not None else None
        ),
    }


@router.get("/plans")
def list_plans(admin: PlatformAdminUser, db: DbSession) -> list[dict]:
    rows = db.execute(
        select(SubscriptionPlan).order_by(
            SubscriptionPlan.sort_order, SubscriptionPlan.monthly_price, SubscriptionPlan.name
        )
    ).scalars()
    return [_plan_out(plan) for plan in rows]


@router.post("/plans", status_code=status.HTTP_201_CREATED)
def create_plan(payload: PlanIn, admin: PlatformAdminUser, db: DbSession) -> dict:
    data = payload.model_dump()
    for field in _PLAN_PRICES:
        data[field] = _money(data[field])
    plan = SubscriptionPlan(**data)
    db.add(plan)
    db.flush()
    return {"id": str(plan.id), "code": plan.code}


#: The fields a plan's edit may leave empty: no limit, no points, no words.
_PLAN_NULLABLE = {
    "description",
    "max_branches",
    "max_users",
    "max_products",
    "features",
    "price_3_months",
    "price_6_months",
    "price_12_months",
}


@router.patch("/plans/{plan_id}")
def edit_plan(
    plan_id: uuid.UUID, payload: PlanPatch, admin: PlatformAdminUser, db: DbSession
) -> dict:
    """Change what a plan costs, allows or says, or stop offering it.

    A new price is what the next slip and the next invoice ask for; invoices
    already raised keep the price they were raised at.  A smaller limit takes
    nothing away from a shop already over it.
    """
    plan = db.get(SubscriptionPlan, plan_id)
    if plan is None:
        raise NotFoundError("Plan not found")
    before = _plan_out(plan)
    for field in payload.model_fields_set - {"reason"}:
        value = getattr(payload, field)
        if value is None and field not in _PLAN_NULLABLE:
            continue
        if isinstance(value, str):
            value = value.strip() or None
            if value is None and field not in _PLAN_NULLABLE:
                continue
        if field in _PLAN_PRICES:
            value = _money(value)
        setattr(plan, field, value)
    db.flush()
    after = _plan_out(plan)
    changed = sorted(key for key in after if before[key] != after[key])
    record_audit(
        db,
        action=AuditAction.SUBSCRIPTION_PLAN_EDITED,
        tenant_id=None,
        actor_platform_admin_id=admin.id,
        actor_label=admin.email,
        entity_type="subscription_plan",
        entity_id=plan.id,
        summary=f"Plan {plan.code}: " + (", ".join(changed) if changed else "saved unchanged"),
        payload={
            "reason": payload.reason,
            "before": {key: before[key] for key in changed},
            "after": {key: after[key] for key in changed},
        },
    )
    db.flush()
    return after


# --------------------------------------------------------------------------- #
# How shops pay, and the slips they send
# --------------------------------------------------------------------------- #


class PayAccountIn(BaseModel):
    bank: str = Field("", max_length=120)
    account_name: str = Field("", max_length=120)
    account_number: str = Field("", max_length=64)


class BillingSettingsIn(BaseModel):
    accounts: list[PayAccountIn] = Field(default_factory=list, max_length=10)
    note: str | None = Field(None, max_length=500)
    reason: str | None = None


def _billing_settings_out(row: BillingSettings | None) -> dict:
    return {
        "accounts": slips.payment_accounts(row),
        "note": (row.payment_note or None) if row else None,
        "updated_at": row.updated_at.isoformat() if row and row.updated_at else None,
    }


@router.get("/billing-settings")
def get_billing_settings(admin: PlatformAdminUser, db: DbSession) -> dict:
    """Where shops send the money: shown to every shop choosing a plan."""
    return _billing_settings_out(slips.billing_settings(db))


@router.put("/billing-settings")
def set_billing_settings(
    payload: BillingSettingsIn, admin: PlatformAdminUser, db: DbSession
) -> dict:
    row = slips.billing_settings(db)
    before = _billing_settings_out(row)
    if row is None:
        row = BillingSettings()
        db.add(row)
    accounts = slips.clean_accounts([account.model_dump() for account in payload.accounts])
    row.payment_accounts = json.dumps(accounts, ensure_ascii=False) if accounts else None
    row.payment_note = (payload.note or "").strip() or None
    row.updated_by_admin_id = admin.id
    db.flush()
    after = _billing_settings_out(row)
    record_audit(
        db,
        action=AuditAction.PLATFORM_SETTING_CHANGED,
        tenant_id=None,
        actor_platform_admin_id=admin.id,
        actor_label=admin.email,
        entity_type="billing_settings",
        entity_id=row.id,
        summary=f"How shops pay: {len(accounts)} account(s)",
        payload={"reason": payload.reason, "before": before, "after": after},
    )
    db.flush()
    return after


@router.get("/subscription-slips")
def subscription_slips(
    admin: PlatformAdminUser,
    db: DbSession,
    status_is: SubscriptionSlipStatus | None = Query(None, alias="status"),
    limit: int = Query(50, ge=1, le=200),
    offset: int = Query(0, ge=0),
) -> dict:
    """Slips shops sent for their plans; ``status=submitted`` is the queue."""
    rows, total = billing.list_slips(db, status=status_is, limit=limit, offset=offset)
    waiting = db.execute(
        select(func.count())
        .select_from(SubscriptionSlip)
        .where(SubscriptionSlip.status == SubscriptionSlipStatus.SUBMITTED)
    ).scalar_one()
    return {
        "items": [billing.slip_as_admin_dict(slip, tenant) for slip, tenant in rows],
        "total": total,
        "waiting": int(waiting),
        "limit": limit,
        "offset": offset,
    }


@router.get("/subscription-slips/{slip_id}/file")
def subscription_slip_file(slip_id: uuid.UUID, admin: PlatformAdminUser, db: DbSession) -> Response:
    """The slip itself, for the platform owner checking the account."""
    slip = db.get(SubscriptionSlip, slip_id)
    if slip is None:
        raise NotFoundError("Slip not found")
    asset = db.get(FileAsset, slip.file_asset_id)
    if asset is None or asset.tenant_id != slip.tenant_id:
        raise NotFoundError("File not found")
    return Response(
        content=get_storage().load(asset.storage_key),
        media_type=asset.content_type,
        headers={
            "Content-Disposition": f'inline; filename="{asset.filename}"',
            "X-Content-Type-Options": "nosniff",
            "Cache-Control": "private, no-store",
        },
    )


class ApproveSlipIn(BaseModel):
    method: PaymentMethod = PaymentMethod.BANK_TRANSFER
    note: str | None = Field(None, max_length=500)


@router.post("/subscription-slips/{slip_id}/approve")
def approve_subscription_slip(
    slip_id: uuid.UUID, payload: ApproveSlipIn, admin: PlatformAdminUser, db: DbSession
) -> dict:
    """The money is in: the shop goes on the plan it chose and is renewed."""
    result = billing.approve_slip(
        db,
        slip_id,
        method=payload.method,
        note=payload.note,
        admin_id=admin.id,
        actor_label=admin.email,
    )
    slip = db.get(SubscriptionSlip, slip_id)
    tenant = db.get(Tenant, slip.tenant_id)
    return {
        "slip": billing.slip_as_admin_dict(slip, tenant),
        "invoice_number": result.invoice.number,
        "renewed": result.renewed,
        "tenant_status": str(tenant.status),
        "warnings": result.warnings,
    }


class RejectSlipIn(BaseModel):
    reason: str = Field(min_length=3, max_length=500)


@router.post("/subscription-slips/{slip_id}/reject")
def reject_subscription_slip(
    slip_id: uuid.UUID, payload: RejectSlipIn, admin: PlatformAdminUser, db: DbSession
) -> dict:
    """The money was not found: the shop is told why and can send again."""
    slip = billing.reject_slip(
        db, slip_id, reason=payload.reason, admin_id=admin.id, actor_label=admin.email
    )
    return billing.slip_as_admin_dict(slip, db.get(Tenant, slip.tenant_id))


class TenantPlanIn(BaseModel):
    plan_id: uuid.UUID
    reason: str | None = None


@router.patch("/tenants/{tenant_id}/plan")
def set_tenant_plan(
    tenant_id: uuid.UUID, payload: TenantPlanIn, admin: PlatformAdminUser, db: DbSession
) -> dict:
    """Move a business onto a plan.

    This is what gives it a price to be billed and ceilings to be held to.
    Changing plan never takes data away: a business pushed over a ceiling by a
    smaller plan keeps everything it has and is only refused the next addition
    (``services/subscription.check_limit``).
    """
    tenant = db.get(Tenant, tenant_id)
    if tenant is None:
        raise NotFoundError("Business not found")
    plan = db.get(SubscriptionPlan, payload.plan_id)
    if plan is None:
        raise NotFoundError("Plan not found")

    subscription = db.execute(
        select(Subscription).where(Subscription.tenant_id == tenant_id)
    ).scalar_one_or_none()
    if subscription is None:
        subscription = Subscription(tenant_id=tenant_id)
        db.add(subscription)
    previous = subscription.plan_id
    subscription.plan_id = plan.id

    record_audit(
        db,
        action=AuditAction.SUBSCRIPTION_CHANGED,
        tenant_id=tenant_id,
        actor_platform_admin_id=admin.id,
        actor_label=admin.email,
        entity_type="subscription",
        entity_id=subscription.id,
        summary=f"Plan set to {plan.code} ({plan.monthly_price} {plan.currency})",
        payload={"reason": payload.reason, "previous_plan_id": str(previous) if previous else None},
    )
    db.flush()
    return {
        "tenant_id": str(tenant_id),
        "plan": {
            "id": str(plan.id),
            "code": plan.code,
            "name": plan.name,
            "monthly_price": str(plan.monthly_price),
            "currency": plan.currency,
        },
        "limits": [
            limit.as_dict() for limit in subscription_service.limits(db, tenant_id)
        ],
    }


class FeatureFlagIn(BaseModel):
    """A switch to turn, named from the ones the system actually reads."""

    key: str = Field(min_length=2, max_length=64)
    enabled: bool
    #: Set for one business only; left out, it is the platform-wide setting.
    tenant_id: uuid.UUID | None = None
    reason: str | None = None


@router.get("/settings")
def platform_switches(admin: PlatformAdminUser, db: DbSession) -> dict:
    """The switches the platform owner controls, and where each one stands.

    Only switches something enforces are listed.  A flag nothing reads is
    worse than no flag, because it looks like control and is not.
    """
    return {"settings": platform_settings.describe(db)}


@router.get("/tenants/{tenant_id}/settings")
def tenant_switches(
    tenant_id: uuid.UUID, admin: PlatformAdminUser, db: DbSession
) -> dict:
    """The switches that can be set for one shop, and where each stands for it.

    A platform-wide switch is not this shop's business and is not offered
    against it, so the console cannot accidentally turn the whole platform off
    from a single shop's screen.
    """
    if db.get(Tenant, tenant_id) is None:
        raise NotFoundError("Business not found")
    return {"settings": platform_settings.describe_for_tenant(db, tenant_id)}


@router.put("/settings")
def set_platform_switch(
    payload: FeatureFlagIn, admin: PlatformAdminUser, db: DbSession
) -> dict:
    """Turn a switch, platform-wide or for one business.

    An unknown key is refused with the list of real ones rather than quietly
    stored, which is how the old endpoint let a typo look like a setting.
    """
    flag = platform_settings.known(payload.key)
    if payload.tenant_id is not None and not flag.per_tenant:
        raise ValidationError(
            f"'{flag.key}' is a platform-wide switch; it cannot be set for one business."
        )
    if payload.tenant_id is not None and db.get(Tenant, payload.tenant_id) is None:
        raise NotFoundError("Business not found")

    # The effective value before this change, not the column's: a switch that
    # has never been set is at its default, and an audit line reading
    # "None → False" would say it was unset rather than on.
    was = platform_settings.is_enabled(db, payload.key, tenant_id=payload.tenant_id)

    row = db.execute(
        select(FeatureFlag).where(
            FeatureFlag.key == payload.key, FeatureFlag.tenant_id == payload.tenant_id
        )
    ).scalar_one_or_none()
    if row is None:
        row = FeatureFlag(key=payload.key, tenant_id=payload.tenant_id)
        db.add(row)
    row.enabled = payload.enabled
    row.description = flag.description

    record_audit(
        db,
        action=AuditAction.PLATFORM_SETTING_CHANGED,
        tenant_id=payload.tenant_id,
        actor_platform_admin_id=admin.id,
        actor_label=admin.email,
        entity_type="feature_flag",
        entity_id=row.id,
        summary=(
            f"{flag.key}: {'on' if was else 'off'} → "
            f"{'on' if payload.enabled else 'off'}"
        ),
        payload={"reason": payload.reason, "scope": "tenant" if payload.tenant_id else "platform"},
    )
    db.flush()
    return {
        "key": row.key,
        "enabled": row.enabled,
        "tenant_id": str(row.tenant_id) if row.tenant_id else None,
        "description": flag.description,
    }


class AppVersionsIn(BaseModel):
    """Empty text clears a field: no minimum, nothing blocked, no link."""

    minimum_version: str | None = Field(None, max_length=32)
    latest_version: str | None = Field(None, max_length=32)
    blocked_versions: str | None = Field(None, max_length=500)
    download_url: str | None = Field(None, max_length=255)
    #: The owner's app, which reads the bank's messages.  Left out, it stays.
    owner_download_url: str | None = Field(None, max_length=255)
    reason: str | None = Field(None, max_length=500)


def _app_versions_out(row: AppVersionPolicy | None) -> dict:
    policy = app_version.policy_of(row)
    return {
        "minimum_version": policy.minimum,
        "latest_version": policy.latest,
        "blocked_versions": list(policy.blocked),
        "download_url": policy.download_url,
        "owner_download_url": policy.owner_download_url,
        "updated_at": row.updated_at.isoformat() if row is not None else None,
    }


def _app_version_row(db) -> AppVersionPolicy | None:
    return db.execute(
        select(AppVersionPolicy).order_by(AppVersionPolicy.created_at).limit(1)
    ).scalar_one_or_none()


# --------------------------------------------------------------------------- #
# Who runs Suqe, and how people reach them
# --------------------------------------------------------------------------- #


class PlatformProfileIn(BaseModel):
    operator_name: str | None = Field(None, max_length=120)
    support_phone: str | None = Field(None, max_length=32)
    support_telegram: str | None = Field(None, max_length=120)
    support_email: str | None = Field(None, max_length=255)
    show_tax_notice: bool = True
    reason: str | None = None


_EMAIL = re.compile(r"^[^@\s]+@[^@\s]+\.[^@\s]+$")


def _profile_out(row: PlatformProfile | None) -> dict:
    return {
        "operator_name": row.operator_name if row else None,
        "support_phone": row.support_phone if row else None,
        "support_telegram": row.support_telegram if row else None,
        "support_email": row.support_email if row else None,
        "show_tax_notice": bool(row.show_tax_notice) if row else True,
        "updated_at": row.updated_at.isoformat() if row and row.updated_at else None,
    }


@router.get("/profile")
def get_platform_profile(admin: PlatformAdminUser, db: DbSession) -> dict:
    """Who runs Suqe and how people reach support: shown to everybody."""
    return _profile_out(profile_service.profile(db))


@router.put("/profile")
def set_platform_profile(
    payload: PlatformProfileIn, admin: PlatformAdminUser, db: DbSession
) -> dict:
    """Set the operator's name, the support contact and the receipt notice.

    Everything here is public, and the support number is what a person
    locked out of their account is told to call, so each part is checked
    before it is shown to anyone.
    """
    phone = normalise_et_phone((payload.support_phone or "").strip())
    if phone is not None and not re.fullmatch(r"\+?\d{7,15}", phone):
        raise ValidationError("The support phone is not a phone number")
    try:
        telegram = telegram_username(payload.support_telegram)
    except ValueError as error:
        raise ValidationError(str(error)) from error
    email = (payload.support_email or "").strip() or None
    if email is not None and not _EMAIL.match(email):
        raise ValidationError("The support email is not an email address")

    row = profile_service.profile(db)
    before = _profile_out(row)
    if row is None:
        row = PlatformProfile()
        db.add(row)
    row.operator_name = (payload.operator_name or "").strip() or None
    row.support_phone = phone
    row.support_telegram = telegram
    row.support_email = email
    row.show_tax_notice = payload.show_tax_notice
    row.updated_by_admin_id = admin.id
    db.flush()
    after = _profile_out(row)
    record_audit(
        db,
        action=AuditAction.PLATFORM_SETTING_CHANGED,
        tenant_id=None,
        actor_platform_admin_id=admin.id,
        actor_label=admin.email,
        entity_type="platform_profile",
        entity_id=row.id,
        summary="Support contact and receipt notice",
        payload={"reason": payload.reason, "before": before, "after": after},
    )
    db.flush()
    return after


@router.get("/evening-message")
def evening_message_state(admin: PlatformAdminUser, db: DbSession) -> dict:
    """Whether the Telegram bot works, and how many shops hear from it."""
    return evening_message.for_console(db)


@router.get("/app-versions")
def app_versions(admin: PlatformAdminUser, db: DbSession) -> dict:
    """Which versions of the phone app may still be used."""
    return _app_versions_out(_app_version_row(db))


@router.put("/app-versions")
def set_app_versions(payload: AppVersionsIn, admin: PlatformAdminUser, db: DbSession) -> dict:
    """Set the minimum, the newest release, versions to stop, and the link.

    A minimum stops every phone below it at once, including builds from
    before the app said its version, so the console says so before saving and
    the new version should be ready to download first.
    """

    def version(label: str, text: str | None) -> str | None:
        text = (text or "").strip()
        if not text:
            return None
        if app_version.parse_version(text) is None:
            raise ValidationError(f"The {label} '{text}' is not a version like 1.2.0")
        return text

    minimum = version("minimum", payload.minimum_version)
    latest = version("latest version", payload.latest_version)
    if minimum and latest:
        low = app_version.parse_version(minimum)
        high = app_version.parse_version(latest)
        if (*low[:3], low[3] or 0) > (*high[:3], high[3] or 0):
            raise ValidationError("The minimum cannot be newer than the latest version")
    blocked = [
        version("blocked version", text)
        for text in app_version.split_versions(payload.blocked_versions)
    ]

    def address(text: str | None) -> str | None:
        link = (text or "").strip() or None
        if link and not link.startswith(("https://", "http://")):
            raise ValidationError("The download link must start with https://")
        return link

    link = address(payload.download_url)
    owner_link = address(payload.owner_download_url)

    row = _app_version_row(db)
    before = _app_versions_out(row)
    if row is None:
        row = AppVersionPolicy()
        db.add(row)
    row.minimum_version = minimum
    row.latest_version = latest
    row.blocked_versions = ", ".join(blocked) or None
    row.download_url = link
    if "owner_download_url" in payload.model_fields_set:
        row.owner_download_url = owner_link
    row.updated_by_admin_id = admin.id
    db.flush()
    after = _app_versions_out(row)

    def said(value) -> str:
        if isinstance(value, list):
            value = ", ".join(value)
        return value or "none"

    changes = [
        f"{label} {said(before[key])} → {said(after[key])}"
        for key, label in (
            ("minimum_version", "minimum"),
            ("latest_version", "latest"),
            ("blocked_versions", "blocked"),
            ("download_url", "link"),
            ("owner_download_url", "owner's link"),
        )
        if before[key] != after[key]
    ]
    record_audit(
        db,
        action=AuditAction.PLATFORM_SETTING_CHANGED,
        tenant_id=None,
        actor_platform_admin_id=admin.id,
        actor_label=admin.email,
        entity_type="app_version_policy",
        entity_id=row.id,
        summary="Phone app: " + ("; ".join(changes) if changes else "saved unchanged"),
        payload={"reason": payload.reason, "before": before, "after": after},
    )
    db.flush()
    app_version.forget_policy()
    return after


class SupportAccessIn(BaseModel):
    tenant_id: uuid.UUID
    reason: str = Field(min_length=10, max_length=500)
    minutes: int = Field(SUPPORT_TOKEN_MINUTES, ge=5, le=480)


@router.post("/support-access")
def grant_support_access(
    payload: SupportAccessIn, admin: PlatformAdminUser, db: DbSession
) -> dict:
    """Issue a short-lived, audited, read-only token for one business.

    The token carries a ``support`` claim: the API strips every permission
    that changes anything, refuses posting routes outright, and pins the
    session to this one business.  The grant is recorded before the token is
    returned, so support access is always explained and always traceable
    (PRD 5.2).
    """
    tenant = db.get(Tenant, payload.tenant_id)
    if tenant is None:
        raise NotFoundError("Business not found")

    # Look through the owner's eyes where possible: the widest *view* of the
    # business, still with nothing writable.
    memberships = db.execute(
        select(TenantMembership).where(
            TenantMembership.tenant_id == tenant.id,
            TenantMembership.status == MembershipStatus.ACTIVE,
        )
    ).scalars().all()
    membership = next((m for m in memberships if m.role.is_owner_role), None) or (
        memberships[0] if memberships else None
    )
    if membership is None:
        raise NotFoundError("This business has no active users to act on behalf of")

    record_audit(
        db,
        action=AuditAction.PLATFORM_SUPPORT_ACCESS,
        tenant_id=tenant.id,
        actor_platform_admin_id=admin.id,
        actor_label=admin.email,
        entity_type="tenant",
        entity_id=tenant.id,
        summary=f"Support access granted for {payload.minutes} minutes",
        payload={"reason": payload.reason},
    )
    db.flush()

    token = create_access_token(
        subject=membership.user_id,
        tenant_id=tenant.id,
        expires_minutes=payload.minutes,
        extra_claims={"support": True, "granted_by": str(admin.id)},
    )
    return {
        "access_token": token,
        "tenant_id": str(tenant.id),
        "expires_in_minutes": payload.minutes,
        "notice": (
            "This access is read-only, time-bound and recorded in the business's audit log."
        ),
    }


class OwnerResetCodeIn(BaseModel):
    phone: str = Field(min_length=9, max_length=32)
    reason: str = Field(min_length=10, max_length=500)


@router.post("/tenants/{tenant_id}/owner-reset-code")
def owner_reset_code(
    tenant_id: uuid.UUID, payload: OwnerResetCodeIn, admin: PlatformAdminUser, db: DbSession
) -> dict:
    """A one-day code for an owner who forgot their password and has no email.

    Support reads it to the owner on the phone after checking who is
    calling; the owner types it into the app with their phone number and
    chooses a new password.  Recorded, with the reason, in the business's
    audit log.
    """
    tenant = db.get(Tenant, tenant_id)
    if tenant is None:
        raise NotFoundError("Business not found")
    membership = support_reset_code(
        db,
        tenant_id=tenant.id,
        phone=payload.phone,
        reason=payload.reason,
        admin_id=admin.id,
        admin_label=admin.email,
    )
    return {
        "full_name": membership.user.full_name,
        "phone": membership.user.phone,
        "access_code": membership.access_code,
        "expires_at": membership.access_code_expires_at.isoformat(),
        "notice": (
            "Read this code only to the owner, once you are sure it is them. It works "
            "for one day, and giving it is recorded in the business's audit log."
        ),
    }


@router.get("/audit-events", response_model=Page[dict])
def audit_events(
    admin: PlatformAdminUser,
    db: DbSession,
    tenant_id: uuid.UUID | None = None,
    limit: int = Query(50, ge=1, le=200),
    offset: int = Query(0, ge=0),
) -> Page[dict]:
    """The trail of privileged actions, newest first, a page at a time.

    A log only grows, so returning its first two hundred rows and nothing
    else means the older half of it cannot be reached at all — which is the
    half somebody looking into what happened last month needs.
    """
    scope = select(AuditEvent)
    if tenant_id is not None:
        scope = scope.where(AuditEvent.tenant_id == tenant_id)
    total = db.execute(select(func.count()).select_from(scope.subquery())).scalar_one()
    rows = db.execute(
        scope.order_by(AuditEvent.created_at.desc(), AuditEvent.id.desc())
        .limit(limit)
        .offset(offset)
    ).scalars()
    return Page(
        items=[
            {
                "id": str(event.id),
                "created_at": event.created_at.isoformat(),
                "tenant_id": str(event.tenant_id) if event.tenant_id else None,
                "action": event.action,
                "summary": event.summary,
                "actor_label": event.actor_label,
            }
            for event in rows
        ],
        total=total,
        limit=limit,
        offset=offset,
    )


@router.post("/jobs/run-daily")
def run_daily_jobs(admin: PlatformAdminUser, db: DbSession) -> dict:
    """Trigger the scheduled maintenance the worker normally runs."""
    from app.services.notifications import run_due_reminders, run_low_stock_alerts

    reminders = run_due_reminders(db)
    low_stock = run_low_stock_alerts(db)
    expired = subscription_service.expire_lapsed_trials(db)
    warned = subscription_service.warn_expiring_trials(db)
    # Bill before lapsing, so a shop is asked for the next period while it
    # still has service rather than after it is cut off.
    raised = billing.run_billing_cycle(db)
    lapsed = billing.expire_lapsed_subscriptions(db)
    db.commit()
    erased = erase_due_shops(db)
    return {
        "reminders": {
            "considered": reminders.considered,
            "delivered": reminders.delivered,
            "skipped_settled": reminders.skipped_settled,
            "failed": reminders.failed,
        },
        "low_stock_alerts": low_stock.alerts_created,
        "trials_expired": len(expired),
        "trials_warned": warned,
        "invoices_raised": len(raised.raised),
        "subscriptions_lapsed": len(lapsed),
        "shops_erased": erased,
    }


# --------------------------------------------------------------------------- #
# Billing: invoices and payments
# --------------------------------------------------------------------------- #


class InvoiceIn(BaseModel):
    """Charge one shop for one period.

    Everything but the business is optional: left alone, the period follows on
    from whatever the shop has already paid for and the amount comes from its
    plan.  All of it can be set, because a platform owner negotiates.
    """

    tenant_id: uuid.UUID
    period_start: date | None = None
    period_end: date | None = None
    amount: Decimal | None = Field(default=None, ge=0)
    due_on: date | None = None
    terms_days: int = Field(billing.DEFAULT_TERMS_DAYS, ge=0, le=365)
    note: str | None = None
    #: False raises it as a draft: recorded, editable, not yet owed.
    issue: bool = True


@router.get("/invoices")
def list_invoices(
    admin: PlatformAdminUser,
    db: DbSession,
    tenant_id: uuid.UUID | None = None,
    status_filter: SubscriptionInvoiceStatus | None = Query(None, alias="status"),
    limit: int = Query(50, ge=1, le=200),
    offset: int = Query(0, ge=0),
) -> dict:
    """Every shop's invoices, or one shop's, filterable by derived status."""
    rows, total = billing.list_invoices(
        db, tenant_id=tenant_id, status=status_filter, limit=limit, offset=offset
    )
    names = _tenant_names(db, [row.invoice.tenant_id for row in rows])
    return {
        "total": total,
        "limit": limit,
        "offset": offset,
        "items": [
            {**row.as_dict(), "tenant_name": names.get(row.invoice.tenant_id)}
            for row in rows
        ],
    }


@router.post("/invoices", status_code=status.HTTP_201_CREATED)
def raise_invoice(payload: InvoiceIn, admin: PlatformAdminUser, db: DbSession) -> dict:
    invoice = billing.raise_invoice(
        db,
        payload.tenant_id,
        period_start=payload.period_start,
        period_end=payload.period_end,
        amount=payload.amount,
        due_on=payload.due_on,
        terms_days=payload.terms_days,
        note=payload.note,
        issue=payload.issue,
        admin_id=admin.id,
        actor_label=admin.email,
    )
    return billing.invoice_as_dict(invoice)


@router.get("/invoices/{invoice_id}")
def get_invoice(invoice_id: uuid.UUID, admin: PlatformAdminUser, db: DbSession) -> dict:
    invoice = db.get(SubscriptionInvoice, invoice_id)
    if invoice is None:
        raise NotFoundError("Invoice not found")
    return billing.invoice_as_dict(invoice)


@router.post("/invoices/{invoice_id}/issue")
def issue_invoice(invoice_id: uuid.UUID, admin: PlatformAdminUser, db: DbSession) -> dict:
    """Turn a draft into something the shop owes."""
    invoice = billing.issue_invoice(
        db, invoice_id, admin_id=admin.id, actor_label=admin.email
    )
    return billing.invoice_as_dict(invoice)


class VoidInvoiceIn(BaseModel):
    reason: str = Field(min_length=3, max_length=500)


@router.post("/invoices/{invoice_id}/void")
def void_invoice(
    invoice_id: uuid.UUID, payload: VoidInvoiceIn, admin: PlatformAdminUser, db: DbSession
) -> dict:
    """Cancel an invoice raised in error.  It is kept, never deleted."""
    invoice = billing.void_invoice(
        db, invoice_id, reason=payload.reason, admin_id=admin.id, actor_label=admin.email
    )
    return billing.invoice_as_dict(invoice)


class SubscriptionPaymentIn(BaseModel):
    amount: Decimal = Field(gt=0)
    method: PaymentMethod
    paid_on: date | None = None
    #: The telebirr transaction number, the bank slip, the deposit reference.
    reference: str | None = Field(default=None, max_length=120)
    note: str | None = None
    idempotency_key: str | None = Field(default=None, max_length=160)


@router.post("/invoices/{invoice_id}/payments", status_code=status.HTTP_201_CREATED)
def record_subscription_payment(
    invoice_id: uuid.UUID,
    payload: SubscriptionPaymentIn,
    admin: PlatformAdminUser,
    db: DbSession,
) -> dict:
    """Record money received, and renew the service if it settles the invoice."""
    result = billing.record_payment(
        db,
        invoice_id,
        amount=payload.amount,
        method=payload.method,
        paid_on=payload.paid_on,
        reference=payload.reference,
        note=payload.note,
        idempotency_key=payload.idempotency_key,
        admin_id=admin.id,
        actor_label=admin.email,
    )
    return {
        "payment": billing.payment_as_dict(result.payment),
        "invoice": billing.invoice_as_dict(result.invoice),
        "renewed": result.renewed,
        "tenant_status": str(result.tenant_status) if result.tenant_status else None,
        "warnings": result.warnings,
    }


class ReversePaymentIn(BaseModel):
    reason: str = Field(min_length=3, max_length=500)


@router.post("/payments/{payment_id}/reverse")
def reverse_subscription_payment(
    payment_id: uuid.UUID,
    payload: ReversePaymentIn,
    admin: PlatformAdminUser,
    db: DbSession,
) -> dict:
    """Undo a payment recorded in error, keeping the original row."""
    payment = billing.reverse_payment(
        db, payment_id, reason=payload.reason, admin_id=admin.id, actor_label=admin.email
    )
    return {
        "payment": billing.payment_as_dict(payment),
        "invoice": billing.invoice_as_dict(payment.invoice) if payment.invoice else None,
    }


@router.get("/billing/summary")
def billing_summary(admin: PlatformAdminUser, db: DbSession) -> dict:
    """What the platform has billed, taken and is owed, across every shop."""
    return billing.billing_summary(db).as_dict()


@router.get("/tenants/{tenant_id}/billing")
def tenant_billing(
    tenant_id: uuid.UUID,
    admin: PlatformAdminUser,
    db: DbSession,
    limit: int = Query(50, ge=1, le=200),
    offset: int = Query(0, ge=0),
) -> dict:
    """One shop's billing history, and what it currently owes."""
    tenant = db.get(Tenant, tenant_id)
    if tenant is None:
        raise NotFoundError("Business not found")
    return _tenant_billing_payload(db, tenant, limit=limit, offset=offset)


@router.post("/billing/run")
def run_billing(admin: PlatformAdminUser, db: DbSession) -> dict:
    """Raise the next invoice for every shop whose period is nearly up.

    Safe to run twice: a shop already billed for its next period is skipped.
    """
    return billing.run_billing_cycle(db).as_dict()


def _tenant_names(db: DbSession, tenant_ids: list[uuid.UUID]) -> dict[uuid.UUID, str]:
    """Named once for the whole page rather than once per row."""
    if not tenant_ids:
        return {}
    rows = db.execute(select(Tenant).where(Tenant.id.in_(set(tenant_ids)))).scalars()
    return {tenant.id: tenant.name for tenant in rows}


def _tenant_billing_payload(db, tenant: Tenant, *, limit: int, offset: int) -> dict:
    # One shop's own screen: show what it actually paid, and when.
    rows, total = billing.invoices_for_tenant(
        db, tenant.id, limit=limit, offset=offset, with_payments=True
    )
    subscription = db.execute(
        select(Subscription).where(Subscription.tenant_id == tenant.id)
    ).scalar_one_or_none()
    owing = [
        billing.balance_due(row.invoice, paid=row.paid)
        for row in rows
        if row.invoice.issued_at
        and not row.invoice.voided_at
        and billing.balance_due(row.invoice, paid=row.paid) > 0
    ]
    plan = (
        db.get(SubscriptionPlan, subscription.plan_id)
        if subscription and subscription.plan_id
        else None
    )
    return {
        "tenant_id": str(tenant.id),
        "tenant_name": tenant.name,
        "tenant_status": str(tenant.status),
        "currency": tenant.currency,
        # What it is on now, so the screen can say so rather than offering a
        # change against an unknown starting point.
        "plan": (
            {
                "id": str(plan.id),
                "code": plan.code,
                "name": plan.name,
                "monthly_price": str(plan.monthly_price),
                "currency": plan.currency,
                "max_branches": plan.max_branches,
                "max_users": plan.max_users,
                "max_products": plan.max_products,
                "is_active": plan.is_active,
            }
            if plan
            else None
        ),
        "subscription_status": str(subscription.status) if subscription else None,
        "trial_ends_on": (
            subscription.trial_ends_on.isoformat()
            if subscription and subscription.trial_ends_on
            else None
        ),
        # So one shop's screen does not have to page through every shop to
        # show three numbers about this one.
        "usage": {
            "users": db.execute(
                select(func.count())
                .select_from(TenantMembership)
                .where(TenantMembership.tenant_id == tenant.id)
            ).scalar_one(),
            "products": db.execute(
                select(func.count())
                .select_from(Product)
                .where(Product.tenant_id == tenant.id)
            ).scalar_one(),
            "sales": db.execute(
                select(func.count()).select_from(Sale).where(Sale.tenant_id == tenant.id)
            ).scalar_one(),
        },
        "paid_until": (
            subscription.current_period_ends_on.isoformat()
            if subscription and subscription.current_period_ends_on
            else None
        ),
        "balance_due": str(sum(owing, Decimal("0.00"))),
        "unpaid_count": len(owing),
        "total": total,
        "limit": limit,
        "offset": offset,
        "invoices": [row.as_dict(include_payments=True) for row in rows],
    }
