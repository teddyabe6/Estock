"""Midnight to three at night: a new day where the shops are, not yet in UTC.

The server's computer keeps UTC, and Addis Ababa is three hours ahead of it.
Whatever goes by the day goes by the shop's day (app/core/clock.py): by the
computer's, each of these would be a day behind until three at night.
"""

from __future__ import annotations

import re
from contextlib import nullcontext
from datetime import UTC, date, datetime, time, timedelta
from decimal import Decimal
from pathlib import Path

import pytest
from sqlalchemy import select

from app.api.v1.routers import platform_admin
from app.core import clock
from app.core.db import utcnow
from app.core.errors import ConflictError
from app.models.commerce import Quotation
from app.models.credit import CreditKind
from app.models.platform import (
    PlatformAdmin,
    Subscription,
    SubscriptionInvoiceStatus,
    SubscriptionStatus,
    TenantStatus,
)
from app.models.sales import Sale
from app.models.system import Notification, NotificationKind
from app.services import billing
from app.services.commerce import (
    QuotationInput,
    QuotationLineInput,
    create_quotation,
    respond_to_quotation,
    send_quotation,
)
from app.services.credit import create_credit_transaction
from app.services.numbering import next_number
from app.workers import scheduler

QUOTATIONS = "/api/v1/shop/quotations"


@pytest.fixture
def new_day(monkeypatch) -> date:
    """Half past midnight where the shops are.  The computer has the day before."""
    day = (utcnow() + timedelta(days=1)).date()
    monkeypatch.setattr(
        clock,
        "local_now",
        lambda tz_name: datetime.combine(day, time(0, 30), tzinfo=clock.tzinfo_for(tz_name)),
    )
    return day


@pytest.fixture
def nightly(db, monkeypatch):
    """One pass of the worker, as the server makes it every hour."""
    monkeypatch.setattr(scheduler, "SessionLocal", lambda: nullcontext(db))
    return scheduler.run_daily_jobs


def _subscription(business) -> Subscription:
    return business.db.execute(
        select(Subscription).where(Subscription.tenant_id == business.tenant.id)
    ).scalar_one()


def _told(business, kind: NotificationKind) -> list[str]:
    return list(
        business.db.execute(
            select(Notification.title).where(Notification.kind == kind)
        ).scalars()
    )


# --------------------------------------------------------------------------- #
# The worker
# --------------------------------------------------------------------------- #


def test_an_owner_reads_how_many_days_are_really_left(business, new_day, nightly):
    """The first pass after midnight is the one that says it for the day."""
    subscription = _subscription(business)
    subscription.trial_ends_on = new_day + timedelta(days=2)
    business.db.flush()
    nightly()
    assert _told(business, NotificationKind.TRIAL_EXPIRY) == [], "three were left yesterday"

    subscription.trial_ends_on = new_day + timedelta(days=1)
    business.db.flush()
    nightly()
    assert _told(business, NotificationKind.TRIAL_EXPIRY) == ["Your trial ends in 1 day"]


def test_a_trial_and_a_paid_period_end_at_the_shops_midnight(
    business, other_business, new_day, nightly
):
    trial = _subscription(business)
    trial.trial_ends_on = new_day - timedelta(days=1)
    paid = _subscription(other_business)
    paid.status = SubscriptionStatus.ACTIVE
    paid.current_period_ends_on = new_day - timedelta(days=1)
    other_business.tenant.status = TenantStatus.ACTIVE
    business.db.flush()

    done = nightly()

    assert (done.trials_expired, done.subscriptions_lapsed) == (1, 1)
    assert business.tenant.status == TenantStatus.RESTRICTED
    assert other_business.tenant.status == TenantStatus.RESTRICTED


def test_a_reminder_comes_on_the_shops_day(business, new_day, nightly):
    customer = business.add_customer("Due today")
    create_credit_transaction(
        business.db,
        business.ctx,
        kind=CreditKind.RECEIVABLE,
        amount=Decimal("500.00"),
        branch_id=business.branch.id,
        customer_id=customer.id,
        due_date=new_day,
    )
    assert nightly().reminders_delivered > 0


def test_a_day_that_is_asked_for_is_the_day_it_goes_by(business, new_day, nightly):
    """To make up for a day, or to try one out."""
    _subscription(business).trial_ends_on = new_day + timedelta(days=10)
    business.db.flush()

    done = nightly(on=new_day + timedelta(days=3))

    assert done.run_date == (new_day + timedelta(days=3)).isoformat()
    assert _told(business, NotificationKind.TRIAL_EXPIRY) == ["Your trial ends in 7 days"]


# --------------------------------------------------------------------------- #
# A proforma's last day
# --------------------------------------------------------------------------- #


@pytest.fixture
def proforma(business) -> Quotation:
    product = business.add_product("Cement", selling_price="1500", opening_stock="10")
    line = QuotationLineInput(variant_id=product.default_variant.id, quantity=Decimal("2"))
    quotation = create_quotation(
        business.db, business.ctx, QuotationInput(customer_name="Abebe", lines=[line])
    )
    return send_quotation(business.db, business.ctx, quotation.id)


def _seen_by(client, business, proforma) -> set[str]:
    """Its state to the customer, in the shop's list, and on its own page there."""
    headers = business.headers()
    return {
        client.get(f"/api/v1/public/quotations/{proforma.share_token}").json()["status"],
        client.get(QUOTATIONS, headers=headers).json()["items"][0]["status"],
        client.get(f"{QUOTATIONS}/{proforma.id}", headers=headers).json()["status"],
    }


def test_a_proforma_ends_when_its_last_day_does(client, business, new_day, proforma):
    proforma.valid_until = new_day
    business.db.flush()
    assert _seen_by(client, business, proforma) == {"sent"}

    proforma.valid_until = new_day - timedelta(days=1)
    business.db.flush()
    assert _seen_by(client, business, proforma) == {"expired"}
    with pytest.raises(ConflictError, match="expired"):
        respond_to_quotation(business.db, proforma.share_token, accept=True)


def test_a_proforma_goes_by_the_day_of_its_own_shop(client, business, proforma, monkeypatch):
    """At 22:00 in Addis Ababa it is already tomorrow in Tokyo."""
    ten_at_night = datetime.combine(
        clock.local_today(None), time(22), tzinfo=clock.tzinfo_for(None)
    )
    monkeypatch.setattr(
        clock, "local_now", lambda tz_name: ten_at_night.astimezone(clock.tzinfo_for(tz_name))
    )
    proforma.valid_until = ten_at_night.date()
    business.db.flush()
    assert _seen_by(client, business, proforma) == {"sent"}

    business.tenant.timezone = "Asia/Tokyo"
    business.db.flush()
    assert _seen_by(client, business, proforma) == {"expired"}
    with pytest.raises(ConflictError, match="expired"):
        respond_to_quotation(business.db, proforma.share_token, accept=True)


# --------------------------------------------------------------------------- #
# The console
# --------------------------------------------------------------------------- #


def test_a_bill_is_late_once_its_last_day_is_over(business, new_day):
    business.put_on_plan(monthly_price="800.00", name="Standard")
    bill = billing.raise_invoice(
        business.db, business.tenant.id, due_on=new_day - timedelta(days=1)
    )
    assert billing.derive_status(bill) == SubscriptionInvoiceStatus.OVERDUE
    assert billing.billing_summary(business.db).overdue_count == 1


def test_a_trial_whose_last_day_is_over_does_not_open_the_shop(business, new_day):
    """It would be shut again by the worker's next pass."""
    operator = PlatformAdmin(email="trials@suqe.et", full_name="Trials", password_hash="-")
    business.db.add(operator)
    subscription = _subscription(business)
    subscription.trial_started_on = new_day - timedelta(days=91)
    business.tenant.status = TenantStatus.RESTRICTED
    business.db.flush()

    def give(days: int) -> TenantStatus:
        given = platform_admin.TrialIn(trial_days=days)
        platform_admin.set_trial(business.tenant.id, given, operator, business.db)
        return business.tenant.status

    assert give(90) == TenantStatus.RESTRICTED, "it ended yesterday"
    assert give(91) == TenantStatus.TRIAL, "today is its last day"


# --------------------------------------------------------------------------- #
# The turn of the year
# --------------------------------------------------------------------------- #


def test_a_number_has_the_year_of_the_date_beside_it(business):
    """In Addis Ababa it is January three hours before it is in UTC."""

    def number_at(hour: int, minute: int) -> str:
        moment = datetime(2030, 12, 31, hour, minute, tzinfo=UTC)
        return next_number(business.db, Sale, business.tenant.id, "sale", now=moment)

    assert number_at(20, 59) == "S-2030-000001"
    assert number_at(21, 0) == "S-2031-000001"
    assert number_at(20, 59) == "S-2030-000002", "sent later by a phone that was offline"
    assert number_at(23, 59) == "S-2031-000002"


# --------------------------------------------------------------------------- #
# And nowhere else
# --------------------------------------------------------------------------- #

BACKEND = Path(__file__).resolve().parents[1]
#: Asking the computer what day it is, or what time without saying where.
THE_COMPUTERS_DAY = re.compile(
    r"\bdate\.today\(|\bdatetime\.(today|now|utcnow)\(\)"
    r"|\b(utcnow\(\)|now\(UTC\))\.(date\(\)|day\b|month\b|year\b)"
)


def test_nothing_asks_the_computer_what_day_it_is():
    """``local_today`` says it, for a shop or, with None, for Addis Ababa.

    In the tests as well: one that asked the computer passed all day and
    failed from midnight to three.
    """
    asked = [
        f"{path.relative_to(BACKEND)}:{number}"
        for folder in ("app", "tests")
        for path in sorted((BACKEND / folder).rglob("*.py"))
        for number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1)
        if THE_COMPUTERS_DAY.search(line)
    ]
    assert asked == []
