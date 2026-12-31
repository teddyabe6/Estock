"""Business profile, branches, team and subscription (PRD 4, 5, 17)."""

from __future__ import annotations

import uuid
from datetime import date
from decimal import Decimal

from fastapi import APIRouter, File, Form, UploadFile, status
from pydantic import BaseModel, Field
from sqlalchemy import select

from app.core.audit import AuditAction, record_audit
from app.core.clock import local_today
from app.core.db import ZERO_MONEY
from app.core.deps import Ctx, DbSession, Language, WritableCtx
from app.core.errors import ValidationError
from app.core.permissions import Permission
from app.core.tenancy import get_tenant_object, tenant_query
from app.models.access import BranchAssignment, MembershipStatus, Role, TenantMembership
from app.models.organisation import Branch, LocationKind, StockLocation
from app.models.platform import AuditEvent, Subscription
from app.schemas.auth import BranchOut, InviteRequest, MembershipOut, UserOut, normalise_et_phone
from app.schemas.operations import PayToIn
from app.services import billing, evening_message
from app.services import subscription as subscription_service
from app.services import subscription_slips as slips
from app.services.bank_messages import bank_name, banks
from app.services.branding import MAX_LOGO_BYTES, logo_url, remove_logo, set_logo
from app.services.debt_page import accounts_of, set_accounts
from app.services.onboarding import (
    invitation_link,
    invite_user,
    issue_access_code,
    live_access_code,
    setup_progress,
)
from app.services.storage import read_upload

router = APIRouter(tags=["business"])


class BusinessOut(BaseModel):
    id: uuid.UUID
    name: str
    phone: str | None = None
    email: str | None = None
    address: str | None = None
    tin: str | None = None
    business_type: str | None = None
    currency: str
    locale: str
    timezone: str
    allow_negative_stock: bool
    require_customer_for_credit: bool
    hide_out_of_stock_online: bool
    reminder_lead_days: int
    #: Fractional: 0.15 means 15%.  Applied to products with no rate of their own.
    default_tax_rate: Decimal | None = None
    #: Fractional: the most staff may take off a price without a manager.
    max_discount_percent: Decimal | None = None
    #: The shop's logo, shown on its proformas; None until one is uploaded.
    logo_url: str | None = None
    #: The till shows what goes with a product once it is added.
    show_related_at_till: bool = False
    status: str


class BusinessUpdate(BaseModel):
    name: str | None = Field(None, min_length=2, max_length=120)
    phone: str | None = Field(None, max_length=32)
    email: str | None = Field(None, max_length=255)
    address: str | None = Field(None, max_length=255)
    tin: str | None = Field(None, max_length=64)
    business_type: str | None = Field(None, max_length=120)
    locale: str | None = Field(None, pattern="^(en|am)$")
    timezone: str | None = Field(None, max_length=64)
    allow_negative_stock: bool | None = None
    require_customer_for_credit: bool | None = None
    hide_out_of_stock_online: bool | None = None
    reminder_lead_days: int | None = Field(None, ge=0, le=60)
    default_tax_rate: Decimal | None = Field(None, ge=0, le=1)
    max_discount_percent: Decimal | None = Field(None, ge=0, le=1)
    show_related_at_till: bool | None = None


class BranchIn(BaseModel):
    name: str = Field(min_length=1, max_length=120)
    code: str | None = Field(None, max_length=64)
    phone: str | None = Field(None, max_length=32)
    address: str | None = Field(None, max_length=255)
    notes: str | None = Field(None, max_length=2000)
    is_active: bool | None = None


@router.get("/business", response_model=BusinessOut)
def get_business(ctx: Ctx) -> BusinessOut:
    ctx.require(Permission.BUSINESS_VIEW)
    tenant = ctx.tenant
    return BusinessOut(
        id=tenant.id,
        name=tenant.name,
        phone=tenant.phone,
        email=tenant.email,
        address=tenant.address,
        tin=tenant.tin,
        business_type=tenant.business_type,
        currency=tenant.currency,
        locale=tenant.locale,
        timezone=tenant.timezone,
        allow_negative_stock=tenant.allow_negative_stock,
        require_customer_for_credit=tenant.require_customer_for_credit,
        hide_out_of_stock_online=tenant.hide_out_of_stock_online,
        reminder_lead_days=tenant.reminder_lead_days,
        default_tax_rate=tenant.default_tax_rate,
        max_discount_percent=tenant.max_discount_percent,
        logo_url=logo_url(tenant),
        show_related_at_till=tenant.show_related_at_till,
        status=str(tenant.status),
    )


@router.patch("/business", response_model=BusinessOut)
def update_business(payload: BusinessUpdate, ctx: Ctx, db: DbSession) -> BusinessOut:
    ctx.require(Permission.BUSINESS_MANAGE)
    changes = payload.model_dump(exclude_unset=True)
    if "phone" in changes:
        changes["phone"] = normalise_et_phone(changes["phone"])
    if "timezone" in changes:
        from app.core.clock import tzinfo_for

        if str(tzinfo_for(changes["timezone"])) != changes["timezone"]:
            raise ValidationError(f"Unknown timezone '{changes['timezone']}'")
    # Enabling negative stock is a deliberate policy change, so it is audited.
    if "allow_negative_stock" in changes:
        ctx.require(Permission.SETTINGS_MANAGE)
        record_audit(
            db,
            action=AuditAction.TENANT_STATUS_CHANGED,
            tenant_id=ctx.tenant_id,
            actor_user_id=ctx.user_id,
            entity_type="tenant",
            entity_id=ctx.tenant_id,
            summary=f"allow_negative_stock set to {changes['allow_negative_stock']}",
        )
    # How far staff may cut a price is a control over money, so changing it
    # takes the owner's say and is written down.  Sent unchanged, as a form
    # that saves every field does, it is neither.
    if "max_discount_percent" in changes:
        was = ctx.tenant.max_discount_percent
        now = changes["max_discount_percent"]
        if (None if was is None else Decimal(was)) != (None if now is None else Decimal(now)):
            ctx.require(Permission.SETTINGS_MANAGE)

            def said(value) -> str:
                return "no limit" if value is None else f"{Decimal(value):.0%}"

            record_audit(
                db,
                action=AuditAction.DISCOUNT_LIMIT_CHANGED,
                tenant_id=ctx.tenant_id,
                actor_user_id=ctx.user_id,
                entity_type="tenant",
                entity_id=ctx.tenant_id,
                summary=f"Most discount staff can give: {said(was)} → {said(now)}",
            )
    for key, value in changes.items():
        setattr(ctx.tenant, key, value)
    db.flush()
    return get_business(ctx)


@router.post("/business/logo", response_model=BusinessOut)
async def upload_logo(
    ctx: WritableCtx, db: DbSession, file: UploadFile = File(...)
) -> BusinessOut:
    """The shop's logo, shown on the proformas it sends: PNG, JPEG or WebP, under 2MB."""
    # Read one byte past the limit, so an oversized file is refused without
    # holding all of it.
    content = await file.read(MAX_LOGO_BYTES + 1)
    set_logo(db, ctx, filename=file.filename or "logo", content=content)
    return get_business(ctx)


@router.delete("/business/logo", response_model=BusinessOut)
def delete_logo(ctx: WritableCtx, db: DbSession) -> BusinessOut:
    remove_logo(db, ctx)
    return get_business(ctx)


def _pay_to(ctx: Ctx, language: str) -> dict:
    return {
        "accounts": accounts_of(ctx.tenant, language),
        "banks": [
            {"key": one["key"], "name": bank_name(one["key"], language)} for one in banks()
        ],
        "may_change": ctx.has(Permission.SETTINGS_MANAGE),
    }


@router.get("/business/pay-to")
def where_customers_pay(ctx: Ctx, language: Language) -> dict:
    """The accounts a customer sees on their own page (services/debt_page).

    For everybody who works here: a customer at the counter asks them.
    """
    return _pay_to(ctx, language)


@router.put("/business/pay-to")
def change_where_customers_pay(
    payload: PayToIn, ctx: WritableCtx, db: DbSession, language: Language
) -> dict:
    set_accounts(db, ctx, [row.model_dump() for row in payload.accounts])
    return _pay_to(ctx, language)


@router.get("/branches", response_model=list[BranchOut])
def list_branches(ctx: Ctx, db: DbSession) -> list[BranchOut]:
    ctx.require(Permission.BRANCH_VIEW)
    branches = db.execute(
        tenant_query(Branch, ctx.tenant_id).order_by(Branch.is_default.desc(), Branch.name)
    ).scalars().all()
    if not ctx.all_branches:
        branches = [b for b in branches if b.id in ctx.assigned_branch_ids]
    return [BranchOut.model_validate(b) for b in branches]


@router.post("/branches", response_model=BranchOut, status_code=status.HTTP_201_CREATED)
def create_branch(payload: BranchIn, ctx: Ctx, db: DbSession) -> BranchOut:
    ctx.require(Permission.BRANCH_MANAGE)
    subscription_service.check_limit(db, ctx.tenant_id, "branches")
    branch = Branch(
        tenant_id=ctx.tenant_id,
        name=payload.name.strip(),
        code=payload.code or None,
        phone=normalise_et_phone(payload.phone),
        address=payload.address,
        notes=payload.notes,
        is_default=False,
    )
    db.add(branch)
    db.flush()
    db.add(
        StockLocation(
            tenant_id=ctx.tenant_id,
            branch_id=branch.id,
            name=branch.name,
            kind=LocationKind.SHOP,
            is_default=True,
        )
    )
    record_audit(
        db,
        action=AuditAction.BRANCH_CREATED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="branch",
        entity_id=branch.id,
        summary=f"Created branch {branch.name}",
    )
    db.flush()
    return BranchOut.model_validate(branch)


@router.patch("/branches/{branch_id}", response_model=BranchOut)
def update_branch(
    branch_id: uuid.UUID, payload: BranchIn, ctx: Ctx, db: DbSession
) -> BranchOut:
    ctx.require(Permission.BRANCH_MANAGE)
    branch = get_tenant_object(db, Branch, branch_id, ctx.tenant_id, label="Branch")
    changes = payload.model_dump(exclude_unset=True)
    if "phone" in changes:
        changes["phone"] = normalise_et_phone(changes["phone"])
    if "code" in changes:
        changes["code"] = changes["code"] or None
    if changes.get("is_active") is False and branch.is_default:
        raise ValidationError("The main branch cannot be deactivated")
    for key, value in changes.items():
        setattr(branch, key, value)
    db.flush()
    return BranchOut.model_validate(branch)


@router.get("/locations")
def list_locations(ctx: Ctx, db: DbSession) -> list[dict]:
    ctx.require(Permission.STOCK_VIEW)
    visible = set(ctx.visible_branch_ids(db))
    rows = db.execute(
        tenant_query(StockLocation, ctx.tenant_id).order_by(StockLocation.name)
    ).scalars()
    return [
        {
            "id": str(location.id),
            "name": location.name,
            "branch_id": str(location.branch_id),
            "kind": str(location.kind),
            "is_default": location.is_default,
        }
        for location in rows
        if location.branch_id in visible
    ]


@router.get("/team", response_model=list[MembershipOut])
def list_team(ctx: Ctx, db: DbSession) -> list[MembershipOut]:
    ctx.require(Permission.USER_VIEW)
    memberships = db.execute(
        tenant_query(TenantMembership, ctx.tenant_id)
    ).scalars().all()
    # The link and the code let their holder join as that person, so they
    # are for the people who manage the team, not for everybody who may
    # see who is on it.
    managing = ctx.has(Permission.USER_MANAGE)
    return [_membership_out(m, show_code=managing) for m in memberships]


def _person(m: TenantMembership) -> UserOut:
    """Who a team row is about.

    Until an invitation is accepted the row shows what the inviter typed.
    An invitation is matched to an account by email or phone number, and
    that account may be somebody else's: its name, email and number are not
    the inviter's to look up.
    """
    if m.invited_at is None or m.accepted_at is not None:
        return UserOut.model_validate(m.user)
    if m.invited_name is None and m.user.password_hash is None:
        # An invitation from before the typed details were kept, to an
        # account nobody has claimed: it holds only what inviters typed.
        return UserOut.model_validate(m.user)
    return UserOut(
        id=m.user_id,
        full_name=m.invited_name or "",
        email=m.invited_email,
        phone=m.invited_phone,
        locale=m.user.locale,
    )


def _membership_out(m: TenantMembership, *, show_code: bool = True) -> MembershipOut:
    code = live_access_code(m) if show_code else None
    return MembershipOut(
        id=m.id,
        user=_person(m),
        role_name=m.role.name,
        status=str(m.status),
        has_all_branches=m.has_all_branches,
        branch_ids=sorted(m.branch_ids()),
        invitation_url=invitation_link(m) if show_code else None,
        access_code=code,
        access_code_purpose=m.access_code_purpose if code else None,
        access_code_expires_at=m.access_code_expires_at if code else None,
    )


@router.post("/team/invite", response_model=MembershipOut, status_code=status.HTTP_201_CREATED)
def invite(payload: InviteRequest, ctx: Ctx, db: DbSession) -> MembershipOut:
    membership = invite_user(
        db,
        ctx,
        email=payload.email,
        phone=payload.phone,
        full_name=payload.full_name,
        role_name=payload.role_name,
        branch_ids=payload.branch_ids,
        all_branches=payload.all_branches,
    )
    return _membership_out(membership)


@router.post("/team/{membership_id}/access-code", response_model=MembershipOut)
def give_access_code(membership_id: uuid.UUID, ctx: Ctx, db: DbSession) -> MembershipOut:
    """A new code for the owner to hand over: to join, or to choose a new password."""
    membership = get_tenant_object(
        db, TenantMembership, membership_id, ctx.tenant_id, label="Team member"
    )
    return _membership_out(issue_access_code(db, ctx, membership))


class MembershipUpdate(BaseModel):
    role_name: str | None = None
    branch_ids: list[uuid.UUID] | None = None
    all_branches: bool | None = None
    status: str | None = Field(None, pattern="^(active|disabled)$")


@router.patch("/team/{membership_id}", response_model=MembershipOut)
def update_membership(
    membership_id: uuid.UUID, payload: MembershipUpdate, ctx: Ctx, db: DbSession
) -> MembershipOut:
    ctx.require(Permission.USER_MANAGE)
    membership = get_tenant_object(
        db, TenantMembership, membership_id, ctx.tenant_id, label="Team member"
    )
    if membership.user_id == ctx.user_id and payload.status == "disabled":
        raise ValidationError("You cannot disable your own access")

    if payload.role_name:
        role = db.execute(
            tenant_query(Role, ctx.tenant_id).where(Role.name == payload.role_name)
        ).scalar_one_or_none()
        if role is None:
            raise ValidationError(f"Unknown role '{payload.role_name}'")
        if membership.role.is_owner_role and not role.is_owner_role:
            _assert_not_last_owner(db, ctx, membership)
        membership.role = role
        record_audit(
            db,
            action=AuditAction.USER_ROLE_CHANGED,
            tenant_id=ctx.tenant_id,
            actor_user_id=ctx.user_id,
            entity_type="tenant_membership",
            entity_id=membership.id,
            summary=f"Role set to {payload.role_name}",
        )

    if payload.all_branches is not None:
        membership.has_all_branches = payload.all_branches
    if payload.branch_ids is not None:
        for assignment in list(membership.branch_assignments):
            db.delete(assignment)
        db.flush()
        for branch_id in payload.branch_ids:
            get_tenant_object(db, Branch, branch_id, ctx.tenant_id, label="Branch")
            db.add(BranchAssignment(membership_id=membership.id, branch_id=branch_id))
        db.flush()
        # So that the answer names the new ones.
        db.expire(membership, ["branch_assignments"])
    if payload.status == "disabled":
        if membership.role.is_owner_role:
            _assert_not_last_owner(db, ctx, membership)
        membership.status = MembershipStatus.DISABLED
        record_audit(
            db,
            action=AuditAction.USER_DISABLED,
            tenant_id=ctx.tenant_id,
            actor_user_id=ctx.user_id,
            entity_type="tenant_membership",
            entity_id=membership.id,
            summary=f"Disabled {membership.user.email or membership.user.phone or membership.user.full_name}",
        )
    elif payload.status == "active":
        # Turning access on is not joining.  An invitation nobody has
        # accepted goes back to waiting for that person, who still has to
        # use the link or the code: otherwise whoever holds the account it
        # points at would walk in without ever being handed either.
        never_joined = membership.invited_at is not None and membership.accepted_at is None
        membership.status = (
            MembershipStatus.INVITED if never_joined else MembershipStatus.ACTIVE
        )

    db.flush()
    evening_message.forget_unless_allowed(db, membership.user_id, ctx.tenant_id)
    return _membership_out(membership)


def _assert_not_last_owner(db, ctx, membership) -> None:
    """A business must always keep at least one active owner."""
    owners = db.execute(
        tenant_query(TenantMembership, ctx.tenant_id).where(
            TenantMembership.status == MembershipStatus.ACTIVE
        )
    ).scalars().all()
    remaining = [
        m for m in owners if m.role.is_owner_role and m.id != membership.id
    ]
    if not remaining:
        raise ValidationError(
            "This is the only owner. Make someone else an owner first."
        )


@router.get("/roles")
def list_roles(ctx: Ctx, db: DbSession) -> list[dict]:
    ctx.require(Permission.USER_VIEW)
    roles = db.execute(tenant_query(Role, ctx.tenant_id).order_by(Role.name)).scalars()
    return [
        {
            "id": str(role.id),
            "name": role.name,
            "label": role.label,
            "description": role.description,
            "permissions": sorted(str(p) for p in role.permission_set),
        }
        for role in roles
    ]


@router.get("/setup-progress")
def get_setup_progress(ctx: Ctx, db: DbSession) -> list[dict]:
    ctx.require(Permission.BUSINESS_VIEW)
    return [step.as_dict() for step in setup_progress(db, ctx)]


@router.get("/subscription")
def get_subscription(ctx: Ctx, db: DbSession, language: Language) -> dict:
    ctx.require(Permission.BUSINESS_VIEW)
    payload = subscription_service.describe(db, ctx.tenant).as_dict(language)
    # What the plan allows and what is used, so a business can see a ceiling
    # coming instead of meeting it when a branch or product is refused.
    payload["limits"] = [
        limit.as_dict() for limit in subscription_service.limits(db, ctx.tenant_id)
    ]
    # What the business has been charged and what it still owes.  Read-only
    # here by design: the invoice is the platform's document, and a business
    # editing what it was billed would be nonsense.
    subscription = db.execute(
        select(Subscription).where(Subscription.tenant_id == ctx.tenant_id)
    ).scalar_one_or_none()
    rows, _ = billing.invoices_for_tenant(
        db, ctx.tenant_id, limit=12, with_payments=True
    )
    owing = [
        billing.balance_due(row.invoice, paid=row.paid)
        for row in rows
        if row.invoice.issued_at
        and not row.invoice.voided_at
        and billing.balance_due(row.invoice, paid=row.paid) > 0
    ]
    payload["billing"] = {
        "paid_until": (
            subscription.current_period_ends_on.isoformat()
            if subscription and subscription.current_period_ends_on
            else None
        ),
        # How long it last paid for at once, which the plan page offers first.
        "period_months": subscription.period_months if subscription else 1,
        "balance_due": str(sum(owing, ZERO_MONEY)),
        "unpaid_count": len(owing),
        "currency": ctx.tenant.currency,
        "invoices": [
            row.as_dict(today=local_today(ctx.tenant.timezone), include_payments=True)
            for row in rows
        ],
    }
    # Choosing a plan and paying for it: what is offered, where to send the
    # money, and what became of the last slip the shop sent.
    current_plan = subscription.plan_id if subscription else None
    payload["plans"] = [
        slips.plan_as_dict(plan, current_plan_id=current_plan)
        for plan in slips.offered_plans(db)
    ]
    payload["pay_to"] = slips.pay_to(db)
    last = slips.latest_slip(db, ctx.tenant_id)
    payload["payment"] = slips.slip_as_dict(last) if last else None
    payload["can_pay"] = slips.may_pay(ctx)
    return payload


@router.post("/subscription/slips", status_code=status.HTTP_201_CREATED)
async def send_subscription_slip(
    ctx: Ctx,
    db: DbSession,
    plan_id: uuid.UUID = Form(...),
    months: int = Form(1),
    reference: str | None = Form(None),
    paid_on: date | None = Form(None),
    note: str | None = Form(None),
    file: UploadFile = File(...),
) -> dict:
    """Send the slip for the plan chosen, for Suqe to check.

    Open to a read-only account on purpose — that is when a shop pays — so it
    takes ``Ctx``, not ``WritableCtx``.  Only the owner may send one.
    """
    content = await read_upload(file)
    slip = slips.submit_slip(
        db,
        ctx,
        slips.SlipInput(
            plan_id=plan_id,
            months=months,
            filename=file.filename or "slip",
            content_type=file.content_type or "application/octet-stream",
            content=content,
            reference=reference,
            paid_on=paid_on,
            note=note,
        ),
    )
    return slips.slip_as_dict(slip)


@router.get("/audit-events")
def list_audit_events(
    ctx: Ctx, db: DbSession, limit: int = 50, offset: int = 0
) -> list[dict]:
    ctx.require(Permission.AUDIT_VIEW)
    rows = db.execute(
        select(AuditEvent)
        .where(AuditEvent.tenant_id == ctx.tenant_id)
        .order_by(AuditEvent.created_at.desc())
        .limit(min(limit, 200))
        .offset(offset)
    ).scalars()
    return [
        {
            "id": str(event.id),
            "created_at": event.created_at.isoformat(),
            "action": event.action,
            "summary": event.summary,
            "entity_type": event.entity_type,
            "entity_id": str(event.entity_id) if event.entity_id else None,
            "actor_user_id": str(event.actor_user_id) if event.actor_user_id else None,
        }
        for event in rows
    ]
