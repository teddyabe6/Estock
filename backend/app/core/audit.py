"""Audit trail helper.

Privileged actions, financial corrections, stock adjustments, due-date changes
and support access are all recorded here (PRD 20).
"""

from __future__ import annotations

import json
import uuid
from typing import Any

from sqlalchemy.orm import Session

from app.core.db import utcnow
from app.models.platform import AuditEvent


class AuditAction:
    TENANT_REGISTERED = "tenant.registered"
    TENANT_STATUS_CHANGED = "tenant.status_changed"
    #: The shop's only owner deleted their account: the shop goes after a wait.
    TENANT_DELETION_REQUESTED = "tenant.deletion_requested"
    TENANT_DELETION_CANCELLED = "tenant.deletion_cancelled"
    #: Kept by the platform after the shop and its own trail are gone.
    TENANT_ERASED = "tenant.erased"
    USER_INVITED = "user.invited"
    USER_ROLE_CHANGED = "user.role_changed"
    USER_DISABLED = "user.disabled"
    #: Somebody deleted their own account and left the shop.
    USER_ACCOUNT_DELETED = "user.account_deleted"
    #: A code handed over in person, to join or to choose a new password.
    ACCESS_CODE_ISSUED = "user.access_code_issued"
    BRANCH_CREATED = "branch.created"
    PRODUCT_IMPORTED = "product.imported"
    #: A selling price changed.  Prices are now changed from phones on the
    #: shop floor as well as at a desk, and "who made it cheaper, and when"
    #: is a question an owner asks.
    PRICE_CHANGED = "product.price_changed"
    #: Many prices raised at once, those put back, and one left as it is
    #: although it sells too cheaply (services/price_warning).
    PRICES_RAISED = "product.prices_raised"
    PRICES_PUT_BACK = "product.prices_put_back"
    PRICE_LEFT = "product.price_left"
    #: What goods cost, typed again after a slip on their purchase.
    COST_CORRECTED = "product.cost_corrected"
    PRICING_RULE_CHANGED = "pricing.rule_changed"
    #: The products an owner chose to show with another.
    RELATED_PRODUCTS_CHANGED = "product.related_changed"
    STOCK_ADJUSTED = "stock.adjusted"
    STOCK_COUNT_POSTED = "stock.count_posted"
    STOCK_TRANSFER_REQUESTED = "stock.transfer_requested"
    STOCK_TRANSFER_APPROVED = "stock.transfer_approved"
    STOCK_TRANSFER_REJECTED = "stock.transfer_rejected"
    STOCK_TRANSFER_CANCELLED = "stock.transfer_cancelled"
    STOCK_TRANSFER_DISPATCHED = "stock.transfer_dispatched"
    STOCK_TRANSFER_RECEIVED = "stock.transfer_received"
    NEGATIVE_STOCK_ALLOWED = "stock.negative_allowed"
    SALE_COMPLETED = "sale.completed"
    #: The drawer counted at the end of a day, against what should be in it.
    CASH_COUNTED = "cash.counted"
    #: The few goods a day that the app picks to be counted (services/spot_check).
    SPOT_CHECK_STARTED = "spot_check.started"
    SPOT_CHECK_COUNTED = "spot_check.counted"
    SPOT_CHECK_PUT_RIGHT = "spot_check.put_right"
    SALE_VOIDED = "sale.voided"
    SALE_RETURNED = "sale.returned"
    #: A sale charged below the shop's own price or tax, whoever allowed it.
    SOLD_BELOW_PRICE = "sale.below_price"
    PURCHASE_RECEIVED = "purchase.received"
    EXPENSE_RECORDED = "expense.recorded"
    EXPENSE_VOIDED = "expense.voided"
    PAYMENT_RECORDED = "payment.recorded"
    PAYMENT_REVERSED = "payment.reversed"
    #: Money that came in by the banks' messages (services/payment_check).
    PAYMENT_CHECK_CHANGED = "payment_check.changed"
    PAYMENT_PHONE_STARTED = "payment_check.phone_started"
    PAYMENT_PHONE_CHANGED = "payment_check.phone_changed"
    PAYMENT_PHONE_STOPPED = "payment_check.phone_stopped"
    MONEY_TIED = "money.tied"
    MONEY_UNTIED = "money.untied"
    MONEY_SET_ASIDE = "money.set_aside"
    MONEY_TAKEN_BACK = "money.taken_back"
    MONEY_SEEN = "money.seen"
    #: A debt from before Suqe was written down: no sale here made it.
    CREDIT_WRITTEN_DOWN = "credit.written_down"
    #: The link to a customer's own page was replaced: the old one is dead.
    CREDIT_PAGE_LINK_CHANGED = "credit.page_link_changed"
    #: What the shop answered to a customer who said they had paid.
    PAYMENT_CLAIM_ANSWERED = "credit.payment_claim_answered"
    #: Who is told on Telegram every evening how the day went.
    EVENING_MESSAGE_ON = "evening_message.on"
    EVENING_MESSAGE_OFF = "evening_message.off"
    #: Where customers pay the shop.
    PAY_TO_CHANGED = "tenant.pay_to_changed"
    CREDIT_DUE_DATE_CHANGED = "credit.due_date_changed"
    CREDIT_CANCELLED = "credit.cancelled"
    CREDIT_LIMIT_OVERRIDDEN = "credit.limit_overridden"
    DISCOUNT_APPROVED = "discount.approved"
    DISCOUNT_LIMIT_CHANGED = "discount.limit_changed"
    QUOTATION_SENT = "quotation.sent"
    QUOTATION_UPDATED = "quotation.updated"
    QUOTATION_CANCELLED = "quotation.cancelled"
    QUOTATION_CONVERTED = "quotation.converted"
    #: A proforma priced below the shop's own price or tax.
    QUOTED_BELOW_PRICE = "quotation.below_price"
    PAYMENT_SLIP_SUBMITTED = "payment_slip.submitted"
    PAYMENT_SLIP_REVIEWED = "payment_slip.reviewed"
    SUBSCRIPTION_CHANGED = "subscription.changed"
    SUBSCRIPTION_INVOICE_ISSUED = "subscription.invoice_issued"
    SUBSCRIPTION_INVOICE_VOIDED = "subscription.invoice_voided"
    SUBSCRIPTION_PAYMENT_RECORDED = "subscription.payment_recorded"
    SUBSCRIPTION_PAYMENT_REVERSED = "subscription.payment_reversed"
    SUBSCRIPTION_RENEWED = "subscription.renewed"
    SUBSCRIPTION_LAPSED = "subscription.lapsed"
    SUBSCRIPTION_SLIP_SUBMITTED = "subscription.slip_submitted"
    SUBSCRIPTION_SLIP_APPROVED = "subscription.slip_approved"
    SUBSCRIPTION_SLIP_REJECTED = "subscription.slip_rejected"
    SUBSCRIPTION_PLAN_EDITED = "subscription.plan_edited"
    PLATFORM_SUPPORT_ACCESS = "platform.support_access"
    PLATFORM_SETTING_CHANGED = "platform.setting_changed"
    #: A code that did not go out, with the provider's reason, for the operator.
    PLATFORM_SMS_NOT_SENT = "platform.sms_not_sent"
    #: Done on the server's command line (``python -m app.manage``).
    PLATFORM_ADMIN_CREATED = "platform.admin_created"
    PLATFORM_ADMIN_PASSWORD_SET = "platform.admin_password_set"
    PLATFORM_ADMIN_DISABLED = "platform.admin_disabled"
    #: The authenticator app set up, a recovery code used up, or it all cleared.
    PLATFORM_ADMIN_SECOND_STEP_SET = "platform.admin_second_step_set"
    PLATFORM_ADMIN_RECOVERY_CODE_USED = "platform.admin_recovery_code_used"
    PLATFORM_ADMIN_SECOND_STEP_RESET = "platform.admin_second_step_reset"


def record_audit(
    db: Session,
    *,
    action: str,
    tenant_id: uuid.UUID | None = None,
    actor_user_id: uuid.UUID | None = None,
    actor_platform_admin_id: uuid.UUID | None = None,
    actor_label: str | None = None,
    entity_type: str | None = None,
    entity_id: uuid.UUID | None = None,
    summary: str | None = None,
    payload: dict[str, Any] | None = None,
    ip_address: str | None = None,
) -> AuditEvent:
    event = AuditEvent(
        created_at=utcnow(),
        tenant_id=tenant_id,
        actor_user_id=actor_user_id,
        actor_platform_admin_id=actor_platform_admin_id,
        actor_label=actor_label,
        action=action,
        entity_type=entity_type,
        entity_id=entity_id,
        summary=summary,
        payload_json=json.dumps(payload, default=str) if payload else None,
        ip_address=ip_address,
    )
    db.add(event)
    # Flush so the trail is queryable immediately; sessions run with autoflush off.
    db.flush()
    return event
