"""Deleting an account, and erasing a shop whose only owner asked for that.

Google Play asks every app with accounts to let people delete theirs, in the
app and on the web, and Ethiopia's data protection law (Proclamation
1321/2024) gives people the right to have their data erased.

Somebody who works in a shop: their account goes at once.  They can no
longer sign in; their phone number, email and password are removed; they
leave every shop.  Their name stays on the sales and other records they
made, because those are the shop's own records.

A shop's only owner: deleting the account deletes the shop too.  The shop
is erased after :data:`GRACE_DAYS`, so a mistake can still be undone and the
owner can take a copy of the records first; its online shop closes at once.
On the day, everything the shop kept is erased: products, sales, customers,
files, the accounts of staff who work nowhere else, and the owner's own.
The platform keeps a short record that it happened, with the subscription
invoices the shop paid, which the operator must keep for its own accounts.
"""

from __future__ import annotations

import logging
import uuid
from dataclasses import dataclass, field
from datetime import date, timedelta

from sqlalchemy import Table, delete, func, select
from sqlalchemy.orm import Session

from app.core.audit import AuditAction, record_audit
from app.core.clock import local_today
from app.core.db import Base, utcnow
from app.core.errors import PermissionDenied, ValidationError
from app.core.security import verify_password
from app.models.access import MembershipStatus, PhoneVerification, TenantMembership, User
from app.models.commerce import MarketplaceRequest, OnlineStore, Quotation
from app.models.platform import SubscriptionInvoice, Tenant
from app.models.system import FileAsset, Notification
from app.services import evening_message
from app.services.storage import get_storage

logger = logging.getLogger(__name__)

#: How long a shop waits between its owner asking and being erased.
GRACE_DAYS = 30


@dataclass(slots=True)
class ShopToErase:
    id: uuid.UUID
    name: str
    erase_on: date | None = None

    def as_dict(self) -> dict:
        return {
            "id": str(self.id),
            "name": self.name,
            "erase_on": self.erase_on.isoformat() if self.erase_on else None,
        }


@dataclass(slots=True)
class DeletionRequested:
    #: The account is gone already: nothing was left to wait for.
    erased_now: bool
    shops: list[ShopToErase] = field(default_factory=list)

    def as_dict(self) -> dict:
        return {"erased_now": self.erased_now, "shops": [s.as_dict() for s in self.shops]}


# --------------------------------------------------------------------------- #
# Asking
# --------------------------------------------------------------------------- #


def _is_only_owner(db: Session, membership: TenantMembership) -> bool:
    if membership.status != MembershipStatus.ACTIVE or not membership.role.is_owner_role:
        return False
    others = db.execute(
        select(TenantMembership).where(
            TenantMembership.tenant_id == membership.tenant_id,
            TenantMembership.status == MembershipStatus.ACTIVE,
            TenantMembership.id != membership.id,
        )
    ).scalars()
    return not any(m.role.is_owner_role for m in others)


def shops_erased_with(db: Session, user: User) -> list[ShopToErase]:
    """The shops that go if this person deletes their account: those they alone own."""
    return [
        ShopToErase(m.tenant_id, db.get(Tenant, m.tenant_id).name)
        for m in user.memberships
        if _is_only_owner(db, m)
    ]


def request_account_deletion(
    db: Session, user: User, *, password: str, ip: str | None = None
) -> DeletionRequested:
    """Delete this person's account: at once, or with their shops after the wait."""
    if not user.password_hash or not verify_password(password, user.password_hash):
        # 422, not 401: a mistyped password must not sign the person out.
        raise ValidationError("That password is not right", code="wrong_password")
    now = utcnow()
    scheduled: list[ShopToErase] = []
    for membership in list(user.memberships):
        if _is_only_owner(db, membership):
            tenant = db.get(Tenant, membership.tenant_id)
            if tenant.deletion_due_on is None:
                tenant.deletion_requested_at = now
                tenant.deletion_due_on = local_today(tenant.timezone) + timedelta(days=GRACE_DAYS)
                tenant.deletion_requested_by_id = user.id
            store = db.execute(
                select(OnlineStore).where(OnlineStore.tenant_id == tenant.id)
            ).scalar_one_or_none()
            if store is not None:
                store.is_published = False
            record_audit(
                db,
                action=AuditAction.TENANT_DELETION_REQUESTED,
                tenant_id=tenant.id,
                actor_user_id=user.id,
                entity_type="tenant",
                entity_id=tenant.id,
                summary=f"The owner asked for this shop to be deleted on {tenant.deletion_due_on}",
                ip_address=ip,
            )
            scheduled.append(ShopToErase(tenant.id, tenant.name, tenant.deletion_due_on))
        elif membership.status != MembershipStatus.DISABLED:
            _leave(db, membership, user, ip=ip)
    db.flush()
    if scheduled:
        # The account stays until the shops go, so its owner can sign in and
        # change their mind; it is erased with the last of them.
        logger.info("account_deletion_scheduled user_id=%s shops=%s", user.id, len(scheduled))
        return DeletionRequested(erased_now=False, shops=scheduled)
    erase_identity(db, user)
    logger.info("account_deleted user_id=%s", user.id)
    return DeletionRequested(erased_now=True)


def _leave(db: Session, membership: TenantMembership, user: User, *, ip: str | None) -> None:
    membership.status = MembershipStatus.DISABLED
    membership.access_code = None
    membership.access_code_purpose = None
    membership.access_code_expires_at = None
    membership.invitation_token = None
    evening_message.forget_person(db, user.id, membership.tenant_id)
    record_audit(
        db,
        action=AuditAction.USER_ACCOUNT_DELETED,
        tenant_id=membership.tenant_id,
        actor_user_id=user.id,
        actor_label=user.full_name,
        entity_type="tenant_membership",
        entity_id=membership.id,
        summary=f"{user.full_name} deleted their account",
        ip_address=ip,
    )


def cancel_shop_deletion(db: Session, *, tenant: Tenant, user: User, is_owner: bool) -> None:
    """Keep a shop its owner had asked to delete.  Its online shop stays closed."""
    if not is_owner:
        raise PermissionDenied("Only the owner can keep the shop")
    if tenant.deletion_due_on is None:
        return
    tenant.deletion_requested_at = None
    tenant.deletion_due_on = None
    tenant.deletion_requested_by_id = None
    record_audit(
        db,
        action=AuditAction.TENANT_DELETION_CANCELLED,
        tenant_id=tenant.id,
        actor_user_id=user.id,
        entity_type="tenant",
        entity_id=tenant.id,
        summary="The owner kept the shop",
    )
    db.flush()


# --------------------------------------------------------------------------- #
# Erasing
# --------------------------------------------------------------------------- #


def erase_identity(db: Session, user: User) -> None:
    """Remove what lets a person sign in and what says who they are.

    The row itself goes when nothing points at it any more; where a shop's
    records still name them, only the name stays, as the shop's own record.
    """
    for membership in user.memberships:
        membership.invited_email = None
        membership.invited_phone = None
        membership.invitation_token = None
        membership.access_code = None
    db.execute(delete(Notification).where(Notification.user_id == user.id))
    evening_message.forget_person(db, user.id)
    if user.phone:
        db.execute(delete(PhoneVerification).where(PhoneVerification.phone == user.phone))
    if not user.memberships:
        db.delete(user)
        db.flush()
        return
    user.email = None
    user.phone = None
    user.password_hash = None
    user.is_active = False
    user.password_reset_token = None
    user.password_reset_expires_at = None
    user.email_verified_at = None
    user.phone_verified_at = None
    user.last_login_at = None
    db.flush()


def _tables_in_erase_order() -> list[tuple[Table, object]]:
    """Every table a shop's rows live in, children before parents.

    A table without ``tenant_id`` belongs to a shop through a parent that has
    one (a sale's lines through the sale).  Deleting children first means
    the links that refuse to leave a row orphaned never have to.
    """
    order: list[tuple[Table, object]] = []
    for table in reversed(Base.metadata.sorted_tables):
        if table.name == "tenants":
            continue
        if "tenant_id" in table.c:
            order.append((table, table.c.tenant_id))
            continue
        parents = sorted(
            (fk for fk in table.foreign_keys if "tenant_id" in fk.column.table.c),
            key=lambda fk: fk.parent.nullable,
        )
        if parents:
            fk = parents[0]
            parent = fk.column.table
            order.append((table, (fk.parent, parent)))
    return order


def erase_shop(
    db: Session,
    tenant: Tenant,
    *,
    actor_label: str = "Scheduled erase",
    reason: str | None = None,
) -> list[str]:
    """Erase one shop and all it kept; returns the stored files to delete after commit.

    [reason] is said in the platform's record when somebody other than the
    daily run erases it (``python -m app.manage erase-shop``).
    """
    tenant_id, name = tenant.id, tenant.name
    requester_id = tenant.deletion_requested_by_id
    member_ids = set(
        db.execute(
            select(TenantMembership.user_id).where(TenantMembership.tenant_id == tenant_id)
        ).scalars()
    )
    files = list(
        db.execute(select(FileAsset.storage_key).where(FileAsset.tenant_id == tenant_id)).scalars()
    )
    requests = set(
        db.execute(
            select(Quotation.marketplace_request_id).where(
                Quotation.tenant_id == tenant_id, Quotation.marketplace_request_id.is_not(None)
            )
        ).scalars()
    )
    billing = [
        {
            "number": invoice.number,
            "plan": invoice.plan_name or invoice.plan_code,
            "period": f"{invoice.period_start} to {invoice.period_end}",
            "amount": str(invoice.amount),
            "currency": invoice.currency,
            "issued_at": invoice.issued_at,
            "voided": invoice.voided_at is not None,
            "payments": [
                {
                    "paid_on": p.paid_on,
                    "amount": str(p.amount),
                    "method": str(p.method),
                    "reference": p.reference,
                    "reversed": p.is_reversed,
                }
                for p in invoice.payments
            ],
        }
        for invoice in db.execute(
            select(SubscriptionInvoice).where(SubscriptionInvoice.tenant_id == tenant_id)
        ).scalars()
        if invoice.issued_at is not None
    ]
    record = {
        "name": name,
        "slug": tenant.slug,
        "tin": tenant.tin,
        "deletion_requested_at": tenant.deletion_requested_at,
        "deletion_due_on": tenant.deletion_due_on,
        "subscription_invoices": billing,
    }
    db.flush()

    for table, link in _tables_in_erase_order():
        if isinstance(link, tuple):
            column, parent = link
            owned = select(parent.c.id).where(parent.c.tenant_id == tenant_id)
            db.execute(delete(table).where(column.in_(owned)))
        else:
            db.execute(delete(table).where(link == tenant_id))
    db.execute(delete(Tenant).where(Tenant.id == tenant_id))
    # Whatever the session held of the shop is gone from the database; read
    # everything afresh from here on (memberships above all).
    db.expire_all()

    if requests:
        still_quoted = select(Quotation.marketplace_request_id).where(
            Quotation.marketplace_request_id.in_(requests)
        )
        db.execute(
            delete(MarketplaceRequest).where(
                MarketplaceRequest.id.in_(requests), MarketplaceRequest.id.not_in(still_quoted)
            )
        )

    for user_id in member_ids:
        user = db.get(User, user_id)
        if user is None:
            continue
        # Staff who work nowhere else have no use for the account.  The owner
        # who asked goes too, unless they kept another shop of theirs.
        working = any(m.status == MembershipStatus.ACTIVE for m in user.memberships)
        if not user.memberships or (user_id == requester_id and not working):
            erase_identity(db, user)

    record_audit(
        db,
        action=AuditAction.TENANT_ERASED,
        tenant_id=None,
        actor_label=actor_label,
        entity_type="tenant",
        entity_id=tenant_id,
        summary=f"Erased {name}: {reason}" if reason else f"Erased {name}, as its owner asked",
        payload=record,
    )
    db.flush()
    logger.info("tenant_erased tenant_id=%s files=%s", tenant_id, len(files))
    return files


def erase_due_shops(db: Session, *, today: date | None = None) -> int:
    """Erase every shop whose day has come, each in its own transaction."""
    due = db.execute(
        select(Tenant.id, Tenant.timezone, Tenant.deletion_due_on).where(
            Tenant.deletion_due_on.is_not(None)
        )
    ).all()
    erased = 0
    storage = get_storage()
    for tenant_id, timezone, due_on in due:
        if due_on > (today or local_today(timezone)):
            continue
        tenant = db.get(Tenant, tenant_id)
        files = erase_shop(db, tenant)
        db.commit()
        erased += 1
        for key in files:
            try:
                storage.delete(key)
            except Exception:  # noqa: BLE001 - a stray file must not stop the rest
                logger.exception("erase_file_failed key=%s", key)
    return erased


def scheduled_count(db: Session) -> int:
    return db.execute(
        select(func.count()).select_from(Tenant).where(Tenant.deletion_due_on.is_not(None))
    ).scalar_one()
