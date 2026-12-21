"""A shop choosing a plan and sending the slip for it (PRD 17).

There is no payment gateway, by design, exactly as with a buyer paying a
shop: an Ethiopian shop pays by bank transfer, telebirr or CBE Birr and sends
the slip or the screenshot.  This module is the shop's side of that: which
plans are offered, where to send the money, and the slip itself.

Checking a slip is the platform owner's job, in ``services/billing.py``,
because approving one is what records the money: it pays an invoice through
the ordinary billing record, so there stays one way money enters it.  Sending
a slip changes nothing about what the shop may do.
"""

from __future__ import annotations

import json
import uuid
from dataclasses import dataclass
from datetime import date
from decimal import Decimal

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.audit import AuditAction, record_audit
from app.core.clock import local_today
from app.core.errors import ConflictError, NotFoundError, PermissionDenied, ValidationError
from app.core.permissions import Permission
from app.core.tenancy import AuthContext
from app.models.platform import (
    BillingSettings,
    SubscriptionPlan,
    SubscriptionSlip,
    SubscriptionSlipStatus,
    Tenant,
    TenantStatus,
)
from app.models.system import FileAsset, Notification, NotificationKind
from app.services.pricing import quantize_money
from app.services.storage import (
    get_storage,
    picture_or_pdf_type,
    safe_filename,
    validate_upload,
)

#: What a slip may be: a photo of the paper slip, a screenshot of the bank or
#: telebirr app, or the PDF a bank app saves.
ALLOWED_SLIP_TYPES = {"image/jpeg", "image/png", "image/webp", "application/pdf"}

#: The three things said about each account a shop can pay into.
ACCOUNT_FIELDS = ("bank", "account_name", "account_number")


# --------------------------------------------------------------------------- #
# What is offered, and where to pay
# --------------------------------------------------------------------------- #


def offered_plans(db: Session) -> list[SubscriptionPlan]:
    """The plans a shop may choose, in the order the platform owner set."""
    return list(
        db.execute(
            select(SubscriptionPlan)
            .where(SubscriptionPlan.is_active.is_(True))
            .order_by(
                SubscriptionPlan.sort_order,
                SubscriptionPlan.monthly_price,
                SubscriptionPlan.name,
            )
        ).scalars()
    )


def feature_lines(text: str | None) -> list[str]:
    """A plan's points, one per line, without the bullets somebody typed."""
    lines = (line.strip().lstrip("-•*·").strip() for line in (text or "").splitlines())
    return [line for line in lines if line]


def plan_as_dict(plan: SubscriptionPlan, *, current_plan_id: uuid.UUID | None = None) -> dict:
    return {
        "id": str(plan.id),
        "code": plan.code,
        "name": plan.name,
        "description": plan.description,
        "features": feature_lines(plan.features),
        # What one month costs: what a slip for this plan is checked against.
        "price": str(quantize_money(Decimal(plan.monthly_price))),
        "currency": plan.currency,
        "max_branches": plan.max_branches,
        "max_users": plan.max_users,
        "max_products": plan.max_products,
        "is_featured": plan.is_featured,
        "is_current": current_plan_id is not None and plan.id == current_plan_id,
        # Each length it can be paid for at once, what that costs, and what
        # it saves against paying month by month.
        "lengths": [length_as_dict(plan, months) for months in plan.lengths()],
    }


def length_as_dict(plan: SubscriptionPlan, months: int) -> dict:
    price = quantize_money(plan.price_for(months))
    monthly = quantize_money(Decimal(plan.monthly_price) * months)
    saving = monthly - price
    return {
        "months": months,
        "price": str(price),
        "saving": str(saving) if saving > 0 else None,
    }


def billing_settings(db: Session) -> BillingSettings | None:
    return db.execute(
        select(BillingSettings).order_by(BillingSettings.created_at).limit(1)
    ).scalar_one_or_none()


def clean_accounts(accounts: object) -> list[dict]:
    """The accounts as the platform owner gave them, tidied.

    A row with neither a bank nor a number says nothing and is dropped, so a
    half-filled form cannot show a shop an empty line to pay into.
    """
    rows = accounts if isinstance(accounts, list) else []
    cleaned = []
    for row in rows:
        if not isinstance(row, dict):
            continue
        account = {key: str(row.get(key) or "").strip() for key in ACCOUNT_FIELDS}
        if account["bank"] or account["account_number"]:
            cleaned.append(account)
    return cleaned


def payment_accounts(settings_row: BillingSettings | None) -> list[dict]:
    if settings_row is None or not settings_row.payment_accounts:
        return []
    try:
        return clean_accounts(json.loads(settings_row.payment_accounts))
    except ValueError:
        return []


def pay_to(db: Session) -> dict:
    """Where a shop sends the money, and what to write on the transfer."""
    row = billing_settings(db)
    return {
        "accounts": payment_accounts(row),
        "note": (row.payment_note or "").strip() or None if row else None,
    }


# --------------------------------------------------------------------------- #
# The shop's slips
# --------------------------------------------------------------------------- #


def latest_slip(db: Session, tenant_id: uuid.UUID) -> SubscriptionSlip | None:
    return db.execute(
        select(SubscriptionSlip)
        .where(SubscriptionSlip.tenant_id == tenant_id)
        .order_by(SubscriptionSlip.created_at.desc())
        .limit(1)
    ).scalar_one_or_none()


def slip_waiting(db: Session, tenant_id: uuid.UUID) -> SubscriptionSlip | None:
    """The slip the platform has not checked yet, if there is one."""
    return db.execute(
        select(SubscriptionSlip)
        .where(
            SubscriptionSlip.tenant_id == tenant_id,
            SubscriptionSlip.status == SubscriptionSlipStatus.SUBMITTED,
        )
        .order_by(SubscriptionSlip.created_at.desc())
        .limit(1)
    ).scalar_one_or_none()


def slip_as_dict(slip: SubscriptionSlip) -> dict:
    return {
        "id": str(slip.id),
        "status": str(slip.status),
        "plan_id": str(slip.plan_id) if slip.plan_id else None,
        "plan_name": slip.plan_name,
        "months": slip.months,
        "amount": str(slip.amount),
        "currency": slip.currency,
        "reference": slip.reference,
        "paid_on": slip.paid_on.isoformat() if slip.paid_on else None,
        "note": slip.note,
        "submitted_at": slip.created_at.isoformat() if slip.created_at else None,
        "reviewed_at": slip.reviewed_at.isoformat() if slip.reviewed_at else None,
        "review_note": slip.review_note,
    }


@dataclass(slots=True)
class SlipInput:
    plan_id: uuid.UUID
    filename: str
    content_type: str
    content: bytes
    reference: str | None = None
    paid_on: date | None = None
    note: str | None = None
    #: How many months it pays for at once: 1, 3, 6 or 12.
    months: int = 1


def may_pay(ctx: AuthContext) -> bool:
    """Whether this person may send a slip: the owner, not support."""
    return not ctx.is_support and ctx.has(Permission.BUSINESS_MANAGE)


def submit_slip(db: Session, ctx: AuthContext, slip: SlipInput) -> SubscriptionSlip:
    """A shop's proof that it paid for a plan, for the platform to check.

    Allowed while the account is read-only — that is exactly when a shop
    needs it — and refused while one is still being checked, so the platform
    owner is never asked to find the same money twice.
    """
    if ctx.is_support:
        raise PermissionDenied("Support access is read-only")
    ctx.require(Permission.BUSINESS_MANAGE)
    tenant = ctx.tenant
    if tenant.status == TenantStatus.SUSPENDED:
        raise ConflictError("This business is stopped. Contact Suqe before paying.")

    plan = db.get(SubscriptionPlan, slip.plan_id)
    if plan is None or not plan.is_active:
        raise NotFoundError("That plan is no longer offered. Choose another.")
    price = plan.price_for(slip.months)
    if price is None:
        raise ValidationError("That plan is not offered for that long. Choose another length.")
    if slip_waiting(db, tenant.id) is not None:
        raise ConflictError(
            "Your last slip is still being checked. We will tell you when it is done."
        )
    if slip.paid_on is not None and slip.paid_on > local_today(tenant.timezone):
        raise ValidationError("The day you paid cannot be in the future")

    # What it is comes from its bytes, not from the label it arrived with:
    # the phone app labels every upload "application/octet-stream".
    actual_type = picture_or_pdf_type(slip.content)
    if actual_type is None:
        if not slip.content:
            raise ValidationError("The uploaded file is empty")
        raise ValidationError(
            "That file is not a picture or a PDF. Send a photo of the slip, or a PDF."
        )
    checksum = validate_upload(
        filename=slip.filename,
        content_type=actual_type,
        content=slip.content,
        allowed_types=ALLOWED_SLIP_TYPES,
    )
    key = get_storage().save(tenant.id, slip.filename, slip.content)
    asset = FileAsset(
        tenant_id=tenant.id,
        filename=safe_filename(slip.filename),
        content_type=actual_type,
        size_bytes=len(slip.content),
        storage_key=key,
        checksum_sha256=checksum,
        # A bank document: reached only through the platform's own console.
        is_public=False,
    )
    db.add(asset)
    db.flush()

    record = SubscriptionSlip(
        tenant_id=tenant.id,
        plan_id=plan.id,
        plan_code=plan.code,
        plan_name=plan.name,
        months=slip.months,
        amount=quantize_money(price),
        currency=plan.currency or tenant.currency or "ETB",
        file_asset_id=asset.id,
        reference=(slip.reference or "").strip()[:120] or None,
        paid_on=slip.paid_on,
        note=(slip.note or "").strip() or None,
        submitted_by_user_id=ctx.user_id,
    )
    db.add(record)
    db.flush()
    record_audit(
        db,
        action=AuditAction.SUBSCRIPTION_SLIP_SUBMITTED,
        tenant_id=tenant.id,
        actor_user_id=ctx.user_id,
        entity_type="subscription_slip",
        entity_id=record.id,
        summary=(
            f"Slip sent for {plan.name}"
            + (f", {slip.months} months" if slip.months > 1 else "")
            + f": {record.amount} {record.currency}"
        ),
        payload={"reference": record.reference, "plan": plan.code},
    )
    db.flush()
    return record


# --------------------------------------------------------------------------- #
# What the shop is told when its slip is decided
# --------------------------------------------------------------------------- #


def _tell_owners(db: Session, tenant: Tenant, *, title: str, body: str) -> None:
    """Every decision, every time: a shop that sends twice hears twice."""
    from app.services.notifications import recipients_for

    for membership in recipients_for(db, tenant.id, Permission.BUSINESS_MANAGE):
        db.add(
            Notification(
                tenant_id=tenant.id,
                user_id=membership.user_id,
                kind=NotificationKind.SUBSCRIPTION_PAYMENT,
                title=title,
                body=body,
                link="/subscription",
            )
        )


def tell_approved(db: Session, tenant: Tenant, *, paid_until: date | None) -> None:
    _tell_owners(
        db,
        tenant,
        title="Your payment is confirmed",
        body=(
            f"Thank you. Your plan is paid until {paid_until.isoformat()}."
            if paid_until
            else "Thank you. Your plan is paid."
        ),
    )


def tell_rejected(db: Session, tenant: Tenant, *, reason: str) -> None:
    _tell_owners(
        db,
        tenant,
        title="We could not confirm your payment",
        # The reason is the platform owner's own words; the rest is said in
        # the reader's language, so the two are kept as separate pieces.
        body=f"{reason} · Send the slip again from your plan page.",
    )
