"""Trial and subscription state (PRD 17).

A lapsed trial makes the account read-only.  Nothing is deleted, altered or
silently changed because a trial expired.
"""

from __future__ import annotations

import uuid
from dataclasses import dataclass
from datetime import date

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.audit import AuditAction, record_audit
from app.core.clock import local_today
from app.core.errors import NotFoundError, PlanLimitReached
from app.core.wording import count_of
from app.models.access import MembershipStatus, TenantMembership
from app.models.catalogue import Product
from app.models.organisation import Branch
from app.models.platform import (
    Subscription,
    SubscriptionPayment,
    SubscriptionPlan,
    SubscriptionSlipStatus,
    SubscriptionStatus,
    Tenant,
    TenantStatus,
)
from app.models.system import Notification, NotificationKind

#: Days before expiry at which the business is warned.
EXPIRY_WARNING_DAYS = (7, 3, 1)


@dataclass(slots=True)
class SubscriptionState:
    status: TenantStatus
    subscription_status: SubscriptionStatus | None
    trial_ends_on: date | None
    days_remaining: int | None
    is_read_only: bool
    message: str | None = None
    #: A slip the shop sent and the platform has not checked yet.
    payment_under_review: bool = False

    def as_dict(self, language: str = "en") -> dict:
        from app.core.language import say

        return {
            "tenant_status": str(self.status),
            "subscription_status": (
                str(self.subscription_status) if self.subscription_status else None
            ),
            "trial_ends_on": self.trial_ends_on.isoformat() if self.trial_ends_on else None,
            "days_remaining": self.days_remaining,
            "read_only": self.is_read_only,
            "payment_under_review": self.payment_under_review,
            "message": say(self.message, language),
        }


def describe(db: Session, tenant: Tenant, *, today: date | None = None) -> SubscriptionState:
    from app.services.subscription_slips import latest_slip

    today = today or local_today(tenant.timezone)
    subscription = db.execute(
        select(Subscription).where(Subscription.tenant_id == tenant.id)
    ).scalar_one_or_none()

    ends_on = subscription.trial_ends_on if subscription else None
    days = (ends_on - today).days if ends_on else None
    # What the shop last sent decides what it is told first: a slip being
    # checked, or one that was not accepted and has to be sent again.
    slip = latest_slip(db, tenant.id)
    waiting = slip is not None and slip.status == SubscriptionSlipStatus.SUBMITTED
    turned_down = slip is not None and slip.status == SubscriptionSlipStatus.REJECTED

    message = None
    if waiting:
        message = (
            "We are checking your payment slip. You can record sales again "
            "as soon as it is confirmed."
            if tenant.is_read_only
            else "We are checking your payment slip. We will tell you when it is confirmed."
        )
    elif tenant.status == TenantStatus.RESTRICTED and turned_down:
        message = (
            "We could not confirm your payment. Open your plan to see why, "
            "and send the slip again."
        )
    elif tenant.status == TenantStatus.RESTRICTED:
        # A shop that has paid before has had its paid time end, not its
        # trial.  Its dates cannot say which: a new shop's paid-until date is
        # set to the end of its trial at sign-up.
        message = (
            "Your subscription has ended. Your data is safe and still visible; "
            "pay to record new sales and stock again."
            if _has_paid(db, tenant.id)
            else "Your trial has ended. Your data is safe and still visible; "
            "subscribe to record new sales and stock again."
        )
    elif tenant.status == TenantStatus.TRIAL and days is not None and 0 <= days <= 7:
        # Only while on trial: a shop that has paid keeps its old trial date,
        # and must not be told its trial is ending.
        message = f"Your trial ends in {count_of(days, 'day')}."

    return SubscriptionState(
        status=tenant.status,
        subscription_status=subscription.status if subscription else None,
        trial_ends_on=ends_on,
        days_remaining=days,
        is_read_only=tenant.is_read_only,
        message=message,
        payment_under_review=waiting,
    )


def _has_paid(db: Session, tenant_id: uuid.UUID) -> bool:
    """Whether the platform has ever recorded money from this shop."""
    return (
        db.execute(
            select(SubscriptionPayment.id)
            .where(
                SubscriptionPayment.tenant_id == tenant_id,
                SubscriptionPayment.is_reversed.is_(False),
            )
            .limit(1)
        ).first()
        is not None
    )


def expire_lapsed_trials(db: Session, *, today: date | None = None) -> list[uuid.UUID]:
    """Apply the restricted state to businesses whose trial has ended.

    Data is retained; only new posting is blocked (PRD 17).
    """
    expired: list[uuid.UUID] = []

    rows = db.execute(
        select(Subscription, Tenant)
        .join(Tenant, Tenant.id == Subscription.tenant_id)
        .where(
            Subscription.status == SubscriptionStatus.TRIALING,
            Subscription.trial_ends_on.is_not(None),
        )
    ).all()

    for subscription, tenant in rows:
        # The trial ends at the end of its last day where the business is.
        if subscription.trial_ends_on >= (today or local_today(tenant.timezone)):
            continue
        subscription.status = SubscriptionStatus.EXPIRED
        tenant.status = TenantStatus.RESTRICTED
        expired.append(tenant.id)
        record_audit(
            db,
            action=AuditAction.SUBSCRIPTION_CHANGED,
            tenant_id=tenant.id,
            actor_label="system",
            entity_type="subscription",
            entity_id=subscription.id,
            summary="Trial expired; account set to read-only. No data was deleted.",
        )
        notify_owners(
            db,
            tenant,
            title="Your trial has ended",
            body=(
                "Your business data is safe and still visible. Subscribe to record "
                "new sales, stock and credit again."
            ),
        )
    db.flush()
    return expired


def warn_expiring_trials(db: Session, *, today: date | None = None) -> int:
    """Warn businesses whose trial ends soon (PRD 17).  Once per day, per person."""
    warned = 0
    rows = db.execute(
        select(Subscription, Tenant)
        .join(Tenant, Tenant.id == Subscription.tenant_id)
        .where(
            Subscription.status == SubscriptionStatus.TRIALING,
            Subscription.trial_ends_on.is_not(None),
            Tenant.deletion_due_on.is_(None),
        )
    ).all()

    for subscription, tenant in rows:
        days = (subscription.trial_ends_on - (today or local_today(tenant.timezone))).days
        if days not in EXPIRY_WARNING_DAYS:
            continue
        if notify_owners(
            db,
            tenant,
            title=f"Your trial ends in {count_of(days, 'day')}",
            body="Subscribe to keep recording sales, stock and credit without interruption.",
        ):
            warned += 1
    db.flush()
    return warned


def notify_owners(
    db: Session,
    tenant: Tenant,
    *,
    title: str,
    body: str,
    kind: NotificationKind = NotificationKind.TRIAL_EXPIRY,
) -> int:
    """Notify each owner once per day for a given notice; returns how many were told.

    ``kind`` matters as well as the title: the daily de-duplication keys on
    both, so a trial-expiry notice and a subscription-lapse notice do not
    suppress one another.
    """
    from app.core.permissions import Permission
    from app.services.notifications import already_notified_today, recipients_for

    told = 0
    for membership in recipients_for(db, tenant.id, Permission.BUSINESS_MANAGE):
        if already_notified_today(
            db,
            tenant=tenant,
            user_id=membership.user_id,
            kind=kind,
            title=title,
        ):
            continue
        told += 1
        db.add(
            Notification(
                tenant_id=tenant.id,
                user_id=membership.user_id,
                kind=kind,
                title=title,
                body=body,
                link="/settings#subscription",
            )
        )
    return told


def set_tenant_status(
    db: Session,
    tenant_id: uuid.UUID,
    status: TenantStatus,
    *,
    admin_id: uuid.UUID | None = None,
    reason: str | None = None,
) -> Tenant:
    """Platform-admin control over tenant access (PRD 5.2, 17)."""
    tenant = db.get(Tenant, tenant_id)
    if tenant is None:
        raise NotFoundError("Business not found")
    previous = tenant.status
    tenant.status = status
    record_audit(
        db,
        action=AuditAction.TENANT_STATUS_CHANGED,
        tenant_id=tenant.id,
        actor_platform_admin_id=admin_id,
        actor_label="platform_admin",
        entity_type="tenant",
        entity_id=tenant.id,
        summary=f"Status {previous} → {status}",
        payload={"reason": reason},
    )
    db.flush()
    return tenant


# --------------------------------------------------------------------------- #
# Plan limits (PRD 17)
# --------------------------------------------------------------------------- #
#
# A plan may cap branches, staff and products.  The rules, and why:
#
# * ``None`` means unlimited, and a business on no plan at all — a trial that
#   has not chosen one — has no caps.  A limit applies because a plan says so,
#   never by default.
# * A business already over a cap, because it was moved to a smaller plan,
#   keeps everything it has.  Only the next addition is refused.  This is the
#   same promise trial expiry makes: nothing is deleted because of billing.
# * An invitation holds a seat.  Counting only active members would let a
#   three-seat business invite thirty people and have them all walk in.
# * Deactivating a branch or product frees its slot, which is how a business
#   makes room without deleting history.


@dataclass(slots=True)
class PlanLimit:
    """One cap, what is used against it, and what the plan allows."""

    name: str
    used: int
    allowed: int | None

    @property
    def unlimited(self) -> bool:
        return self.allowed is None

    @property
    def remaining(self) -> int | None:
        return None if self.allowed is None else max(0, self.allowed - self.used)

    def would_exceed(self, adding: int) -> bool:
        return self.allowed is not None and self.used + adding > self.allowed

    def as_dict(self) -> dict:
        return {
            "name": self.name,
            "used": self.used,
            "allowed": self.allowed,
            "remaining": self.remaining,
        }


def _plan_for(db: Session, tenant_id: uuid.UUID) -> SubscriptionPlan | None:
    return db.execute(
        select(SubscriptionPlan)
        .join(Subscription, Subscription.plan_id == SubscriptionPlan.id)
        .where(Subscription.tenant_id == tenant_id)
    ).scalar_one_or_none()


def _count(db: Session, model: type, tenant_id: uuid.UUID, *criteria) -> int:
    return int(
        db.execute(
            select(func.count())
            .select_from(model)
            .where(model.tenant_id == tenant_id, *criteria)
        ).scalar_one()
        or 0
    )


def branches_used(db: Session, tenant_id: uuid.UUID) -> int:
    return _count(db, Branch, tenant_id, Branch.is_active.is_(True))


def users_used(db: Session, tenant_id: uuid.UUID) -> int:
    """Active members plus outstanding invitations — an invitation holds a seat."""
    return _count(
        db,
        TenantMembership,
        tenant_id,
        TenantMembership.status.in_([MembershipStatus.ACTIVE, MembershipStatus.INVITED]),
    )


def products_used(db: Session, tenant_id: uuid.UUID) -> int:
    return _count(db, Product, tenant_id, Product.is_active.is_(True))


_USAGE = {
    "branches": (branches_used, "max_branches", "branch", "branches"),
    "users": (users_used, "max_users", "staff account", "staff accounts"),
    "products": (products_used, "max_products", "product", "products"),
}


def limits(db: Session, tenant_id: uuid.UUID) -> list[PlanLimit]:
    """Every cap with its current usage, for the subscription screen."""
    plan = _plan_for(db, tenant_id)
    return [
        PlanLimit(
            name=name,
            used=counter(db, tenant_id),
            allowed=getattr(plan, attribute) if plan else None,
        )
        for name, (counter, attribute, _singular, _plural) in _USAGE.items()
    ]


def check_limit(db: Session, tenant_id: uuid.UUID, what: str, *, adding: int = 1) -> None:
    """Refuse an addition the plan does not allow (PRD 17).

    ``what`` is one of ``branches``, ``users`` or ``products``.  ``adding`` is
    how many are about to be created, so a spreadsheet import can be refused
    whole rather than part-way through.
    """
    counter, attribute, singular, plural = _USAGE[what]
    plan = _plan_for(db, tenant_id)
    allowed = getattr(plan, attribute) if plan else None
    if allowed is None:
        return

    limit = PlanLimit(name=what, used=counter(db, tenant_id), allowed=allowed)
    if not limit.would_exceed(adding):
        return

    def noun(count: int) -> str:
        return singular if count == 1 else plural

    raise PlanLimitReached(
        f"Your plan allows {allowed} {noun(allowed)} and {limit.used} "
        f"{'is' if limit.used == 1 else 'are'} in use, so {adding} more "
        f"{noun(adding)} would not fit. Upgrade the plan, or deactivate "
        f"{'one' if adding == 1 else 'some'} you no longer need.",
        details={
            "limit": what,
            "used": limit.used,
            "allowed": allowed,
            "adding": adding,
            "plan": plan.code if plan else None,
        },
    )
