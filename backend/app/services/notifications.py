"""In-app and email notifications, and reminder delivery (PRD 9, 11.4, 17).

Reminders here are internal to the business.  Nothing in this module messages a
customer or supplier, and a delivered reminder is never proof that one was
contacted.
"""

from __future__ import annotations

import logging
import smtplib
import ssl
import uuid
from dataclasses import dataclass
from datetime import date, datetime, timedelta
from email.message import EmailMessage

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.clock import day_start, local_today
from app.core.config import settings
from app.core.db import utcnow
from app.core.permissions import Permission
from app.core.wording import count_of, need
from app.models.access import MembershipStatus, TenantMembership
from app.models.credit import (
    CreditKind,
    CreditTransaction,
    Reminder,
    ReminderChannel,
    ReminderKind,
    ReminderStatus,
)
from app.models.platform import Tenant
from app.models.system import Notification, NotificationKind

logger = logging.getLogger(__name__)


class EmailSender:
    """Email transport seam.

    This one logs instead of sending, so development and CI never depend on
    a provider.  A deployment sets SMTP_HOST and :class:`SmtpEmailSender`
    sends for real (PRD open decision 25).
    """

    def send(self, *, to: str, subject: str, body: str) -> bool:
        if settings.is_development:
            # A developer needs the link in a reset email; a live server's log
            # must never hold one.
            logger.info("email.not_sent to=%s subject=%s body=%s", to, subject, body)
        else:
            logger.warning("email.not_sent (SMTP_HOST is not set) to=%s subject=%s", to, subject)
        return False


class SmtpEmailSender(EmailSender):
    """Sends through the SMTP server in the settings."""

    def send(self, *, to: str, subject: str, body: str) -> bool:
        message = EmailMessage()
        message["From"] = settings.smtp_from or settings.smtp_username or "no-reply@localhost"
        message["To"] = to
        message["Subject"] = subject
        message.set_content(body)
        host, port = settings.smtp_host or "", settings.smtp_port
        try:
            if settings.smtp_ssl:
                server = smtplib.SMTP_SSL(host, port, timeout=20, context=ssl.create_default_context())
            else:
                server = smtplib.SMTP(host, port, timeout=20)
            with server:
                if settings.smtp_starttls and not settings.smtp_ssl:
                    server.starttls(context=ssl.create_default_context())
                if settings.smtp_username:
                    server.login(settings.smtp_username, settings.smtp_password or "")
                server.send_message(message)
        except (OSError, smtplib.SMTPException) as exc:
            logger.error("email to %s failed: %s", to, exc)
            return False
        return True


def email_configured() -> bool:
    """Whether email actually leaves the server."""
    return bool(settings.smtp_host)


def emails_reach_people() -> bool:
    """Whether an email reaches anybody: sent for real, or a developer's log."""
    return email_configured() or settings.is_development


_override: EmailSender | None = None


def set_email_sender(sender: EmailSender | None) -> None:
    """Use ``sender`` from now on, or the configured one again with None (tests)."""
    global _override
    _override = sender


def get_email_sender() -> EmailSender:
    if _override is not None:
        return _override
    return SmtpEmailSender() if email_configured() else EmailSender()


def send_email(*, to: str, subject: str, body: str) -> bool:
    """Send through whichever transport is configured."""
    return get_email_sender().send(to=to, subject=subject, body=body)


def recipients_for(
    db: Session, tenant_id: uuid.UUID, permission: Permission
) -> list[TenantMembership]:
    """Active members holding a permission — who may be told about this."""
    memberships = db.execute(
        select(TenantMembership).where(
            TenantMembership.tenant_id == tenant_id,
            TenantMembership.status == MembershipStatus.ACTIVE,
        )
    ).scalars()
    return [m for m in memberships if permission in m.effective_permissions()]


def already_notified_today(
    db: Session,
    *,
    tenant: Tenant,
    user_id: uuid.UUID,
    kind: NotificationKind,
    title: str | None = None,
) -> bool:
    """Whether this person already got this notice today, in their business's day.

    The worker runs hourly; the daily digests (low stock, trial warnings) must
    not repeat every hour.
    """
    since = day_start(local_today(tenant.timezone), tenant.timezone)
    stmt = select(Notification.id).where(
        Notification.tenant_id == tenant.id,
        Notification.user_id == user_id,
        Notification.kind == kind,
        Notification.created_at >= since,
    )
    if title is not None:
        stmt = stmt.where(Notification.title == title)
    return db.execute(stmt.limit(1)).first() is not None


def notify(
    db: Session,
    *,
    tenant_id: uuid.UUID,
    user_id: uuid.UUID | None,
    kind: NotificationKind,
    title: str,
    body: str | None = None,
    link: str | None = None,
    entity_type: str | None = None,
    entity_id: uuid.UUID | None = None,
) -> Notification:
    notification = Notification(
        tenant_id=tenant_id,
        user_id=user_id,
        kind=kind,
        title=title,
        body=body,
        link=link,
        entity_type=entity_type,
        entity_id=entity_id,
    )
    db.add(notification)
    return notification


@dataclass(slots=True)
class ReminderRunResult:
    considered: int = 0
    delivered: int = 0
    skipped_settled: int = 0
    failed: int = 0


def _reminder_text(transaction: CreditTransaction, kind: ReminderKind) -> tuple[str, str]:
    who = "customer" if transaction.kind == CreditKind.RECEIVABLE else "supplier"
    direction = "owes you" if transaction.kind == CreditKind.RECEIVABLE else "you owe"
    amount = f"{transaction.balance} {transaction.currency}"
    if kind == ReminderKind.DUE_TODAY:
        headline = f"{transaction.reference} is due today"
    elif kind == ReminderKind.OVERDUE:
        headline = f"{transaction.reference} is overdue"
    else:
        headline = f"{transaction.reference} is due on {transaction.due_date}"
    body = (
        f"{amount} {direction} on this {who} balance. "
        "This is an internal note — no message has been sent to them."
    )
    return headline, body


def _may_open(membership: TenantMembership, transaction: CreditTransaction) -> bool:
    """Whether this person could open the debt a reminder is about.

    The same rule as the debt's own screen: it is in a branch they work in,
    and what the shop owes a supplier is for people who may see purchases.
    A reminder names the debt and says how much, so it goes no further.
    """
    if (
        transaction.kind == CreditKind.PAYABLE
        and Permission.PURCHASE_VIEW not in membership.effective_permissions()
    ):
        return False
    if transaction.branch_id is None or membership.has_all_branches:
        return True
    return transaction.branch_id in membership.branch_ids()


def run_due_reminders(db: Session, *, on: date | None = None) -> ReminderRunResult:
    """Deliver scheduled reminders to authorised staff (PRD 11.4).

    A reminder falls due on a calendar date in the business's own timezone,
    so "today" is worked out per business rather than from the server clock.
    """
    result = ReminderRunResult()
    # Fetch one day ahead, so a business where it is tomorrow already is not
    # kept waiting; the per-business check below decides what is really due.
    horizon = (on or local_today(None)) + timedelta(days=1)
    reminders = db.execute(
        select(Reminder).where(
            Reminder.status == ReminderStatus.SCHEDULED, Reminder.scheduled_for <= horizon
        )
    ).scalars().all()
    zones: dict[uuid.UUID, str] = {}

    for reminder in reminders:
        if reminder.tenant_id not in zones:
            tenant = db.get(Tenant, reminder.tenant_id)
            zones[reminder.tenant_id] = tenant.timezone if tenant else "UTC"
        due_today = on if on is not None else local_today(zones[reminder.tenant_id])
        if reminder.scheduled_for > due_today:
            continue
        result.considered += 1
        transaction = db.get(CreditTransaction, reminder.credit_transaction_id)
        if transaction is None or transaction.cancelled_at is not None or transaction.balance <= 0:
            reminder.status = ReminderStatus.CANCELLED
            result.skipped_settled += 1
            continue

        title, body = _reminder_text(transaction, reminder.kind)
        # Deep links into the web app (web/src/app/credit, web/src/app/stock).
        link = f"/credit?kind={transaction.kind.value}&open={transaction.id}"
        staff = [
            membership
            for membership in recipients_for(db, transaction.tenant_id, Permission.CREDIT_VIEW)
            if _may_open(membership, transaction)
        ]
        if not staff:
            reminder.status = ReminderStatus.FAILED
            reminder.failure_reason = "No staff member may open this balance"
            result.failed += 1
            continue

        for membership in staff:
            if reminder.channel == ReminderChannel.IN_APP:
                notify(
                    db,
                    tenant_id=transaction.tenant_id,
                    user_id=membership.user_id,
                    kind=NotificationKind.CREDIT_REMINDER,
                    title=title,
                    body=body,
                    link=link,
                    entity_type="credit_transaction",
                    entity_id=transaction.id,
                )
            elif reminder.channel == ReminderChannel.EMAIL and membership.user.email:
                send_email(to=membership.user.email, subject=title, body=body)

        reminder.status = ReminderStatus.SENT
        reminder.sent_at = utcnow()
        result.delivered += 1

    db.flush()
    return result


@dataclass(slots=True)
class LowStockRunResult:
    tenants_checked: int = 0
    alerts_created: int = 0


def run_low_stock_alerts(db: Session) -> LowStockRunResult:
    """Notify authorised users about warning, critical and out-of-stock items."""
    from app.services.inventory import low_stock_items

    result = LowStockRunResult()
    tenants = db.execute(select(Tenant)).scalars().all()

    for tenant in tenants:
        result.tenants_checked += 1
        items = low_stock_items(db, tenant.id)
        if not items:
            continue
        urgent = [item for item in items if item.severity in ("out_of_stock", "critical")]
        if not urgent:
            continue
        staff = recipients_for(db, tenant.id, Permission.STOCK_VIEW)
        headline = f"{count_of(len(urgent), 'product')} {need(len(urgent))} restocking"
        body = ", ".join(item.name for item in urgent[:5])
        if len(urgent) > 5:
            body += f" and {len(urgent) - 5} more"
        for membership in staff:
            # One digest per person per day, however often the worker runs.
            if already_notified_today(
                db, tenant=tenant, user_id=membership.user_id, kind=NotificationKind.LOW_STOCK
            ):
                continue
            notify(
                db,
                tenant_id=tenant.id,
                user_id=membership.user_id,
                kind=NotificationKind.LOW_STOCK,
                title=headline,
                body=body,
                link="/stock?view=low",
            )
            result.alerts_created += 1
    db.flush()
    return result


@dataclass(slots=True)
class NudgeRunResult:
    tenants_checked: int = 0
    requests_waiting: int = 0
    nudges_created: int = 0


def run_unanswered_request_nudges(
    db: Session, *, now: datetime | None = None
) -> NudgeRunResult:
    """Remind a shop about proforma requests it has left sitting.

    The request raised its own notice the moment it arrived; this is the
    second prompt, for the shop that was busy that day.  It matters most for a
    marketplace request, where the buyer asked several shops at once and the
    one that answers first is the one that sells — so the digest says how many
    of them are races.

    One digest per person per day, as the low-stock one is: a shop with four
    requests waiting is told once, not four times.  Nothing here reaches the
    buyer; chasing the shop is the shop's own business.
    """
    from app.services.commerce import waiting_requests

    result = NudgeRunResult()
    for tenant in db.execute(select(Tenant)).scalars().all():
        result.tenants_checked += 1
        waiting = waiting_requests(db, tenant.id, now=now)
        if not waiting:
            continue
        result.requests_waiting += len(waiting)

        racing = [q for q in waiting if q.marketplace_request_id is not None]
        headline = f"{count_of(len(waiting), 'proforma request')} waiting for your price"
        body = ", ".join(f"{q.number} for {q.customer_name}" for q in waiting[:5])
        if len(waiting) > 5:
            body += f" and {len(waiting) - 5} more"
        if racing:
            body += (
                f". {len(racing)} came through the marketplace, where other shops "
                "were asked for the same basket."
            )

        for membership in recipients_for(db, tenant.id, Permission.QUOTATION_VIEW):
            if already_notified_today(
                db,
                tenant=tenant,
                user_id=membership.user_id,
                kind=NotificationKind.PROFORMA_WAITING,
            ):
                continue
            notify(
                db,
                tenant_id=tenant.id,
                user_id=membership.user_id,
                kind=NotificationKind.PROFORMA_WAITING,
                title=headline,
                body=body,
                # The proformas tab opens on the new requests, which is
                # exactly what this is about.
                link="/shop?tab=proformas",
            )
            result.nudges_created += 1
    db.flush()
    return result


def mark_read(db: Session, tenant_id: uuid.UUID, user_id: uuid.UUID, notification_id: uuid.UUID) -> None:
    notification = db.execute(
        select(Notification).where(
            Notification.id == notification_id,
            Notification.tenant_id == tenant_id,
            Notification.user_id == user_id,
        )
    ).scalar_one_or_none()
    if notification is not None and notification.read_at is None:
        notification.read_at = utcnow()
        db.flush()
