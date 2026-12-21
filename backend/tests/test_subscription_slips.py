"""Choosing a plan and sending the slip for it (PRD 17).

When a trial or a paid period ends the shop goes read-only.  From there the
owner chooses one of the plans the platform offers, pays into one of the
platform's accounts, and sends the slip.  The slip changes nothing until the
platform owner finds the money: approving it puts the shop on the plan,
raises and pays the invoice and lets it sell again; rejecting it tells the
shop why, and it can send another.

The rules these tests pin:

* A read-only shop can pay — that is when it needs to — but only its owner.
* One slip is checked at a time, and only a picture or a PDF is a slip.
* The plan's price is copied onto the slip when it is sent.
* Approving goes through the ordinary invoice and payment, and pays an
  invoice already raised for the same amount rather than billing twice.
* Every decision is told to the shop, the reason with a rejection.
"""

from __future__ import annotations

from datetime import timedelta
from decimal import Decimal

import pytest
from sqlalchemy import select

from app.core.clock import local_today
from app.core.permissions import RoleName
from app.models.platform import (
    Subscription,
    SubscriptionInvoice,
    SubscriptionPlan,
    SubscriptionSlip,
    SubscriptionSlipStatus,
    SubscriptionStatus,
    TenantStatus,
)
from app.models.sales import PaymentMethod
from app.models.system import Notification, NotificationKind
from app.services import billing
from tests.test_platform_settings import admin_headers  # noqa: F401  (fixture)

AMHARIC = {"Accept-Language": "am"}
PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 64
PDF = b"%PDF-1.4\n%slip\n"


@pytest.fixture
def plans(db):
    """Three plans on offer, the middle one marked most chosen, and one retired."""
    made = {
        code: SubscriptionPlan(
            code=code,
            name=name,
            monthly_price=Decimal(price),
            sort_order=order,
            is_featured=featured,
            is_active=active,
            features=features,
            max_branches=branches,
        )
        for code, name, price, order, featured, active, features, branches in (
            ("basic", "Basic", "500", 1, False, True, "One branch\nSales and stock", 1),
            ("growth", "Growth", "1500", 2, True, True, "- Up to 5 branches\n- Online shop", 5),
            ("pro", "Pro", "3000", 3, False, True, None, None),
            ("old", "Old plan", "100", 0, False, False, None, None),
        )
    }
    db.add_all(made.values())
    db.flush()
    return made


def _subscription(business) -> Subscription:
    return business.db.execute(
        select(Subscription).where(Subscription.tenant_id == business.tenant.id)
    ).scalar_one()


def _trial_over(business):
    """The trial ran out yesterday: what the daily run does to a shop that did not pay."""
    yesterday = local_today(business.tenant.timezone) - timedelta(days=1)
    subscription = _subscription(business)
    subscription.trial_ends_on = yesterday
    # Sign-up gives a new shop a period to the end of its trial.
    if subscription.current_period_ends_on and subscription.current_period_ends_on > yesterday:
        subscription.current_period_ends_on = yesterday
    subscription.status = SubscriptionStatus.EXPIRED
    business.tenant.status = TenantStatus.RESTRICTED
    business.db.flush()


def _send(client, business, plan, *, user=None, content=PNG, filename="slip.png",
          kind="image/png", **fields):
    data = {"plan_id": str(plan.id), **fields}
    return client.post(
        "/api/v1/subscription/slips",
        data=data,
        files={"file": (filename, content, kind)},
        headers=business.headers(user),
    )


def _status(client, business, user=None, headers=None):
    response = client.get(
        "/api/v1/subscription", headers={**business.headers(user), **(headers or {})}
    )
    assert response.status_code == 200, response.text
    return response.json()


def _can_write(client, business) -> int:
    """Whether the shop may record things: adding a customer is one."""
    return client.post(
        "/api/v1/customers", json={"name": "Abebe"}, headers=business.headers()
    ).status_code


def _slips(business):
    return business.db.execute(
        select(SubscriptionSlip).where(SubscriptionSlip.tenant_id == business.tenant.id)
    ).scalars().all()


def _told(business, title):
    return business.db.execute(
        select(Notification).where(
            Notification.tenant_id == business.tenant.id,
            Notification.kind == NotificationKind.SUBSCRIPTION_PAYMENT,
            Notification.title == title,
        )
    ).scalars().all()


# --------------------------------------------------------------------------- #
# What a shop is offered
# --------------------------------------------------------------------------- #


def test_a_shop_whose_trial_ended_sees_the_plans_in_order_and_where_to_pay(
    client, business, plans, admin_headers  # noqa: F811
):
    _trial_over(business)
    saved = client.put(
        "/api/v1/platform/billing-settings",
        json={
            "accounts": [
                {"bank": "Commercial Bank of Ethiopia", "account_name": "Suqe PLC",
                 "account_number": "1000123456789"},
                {"bank": "", "account_name": "", "account_number": ""},
                {"bank": "telebirr", "account_name": "Suqe", "account_number": "0911000000"},
            ],
            "note": "Write your shop's name as the reason.",
        },
        headers=admin_headers,
    )
    assert saved.status_code == 200, saved.text

    state = _status(client, business)

    assert state["read_only"] is True
    assert state["message"].startswith("Your trial has ended.")
    assert [plan["name"] for plan in state["plans"]] == ["Basic", "Growth", "Pro"]
    growth = state["plans"][1]
    assert growth["is_featured"] is True
    assert growth["price"] == "1500.00"
    assert growth["features"] == ["Up to 5 branches", "Online shop"]
    assert [account["bank"] for account in state["pay_to"]["accounts"]] == [
        "Commercial Bank of Ethiopia",
        "telebirr",
    ]
    assert state["pay_to"]["note"] == "Write your shop's name as the reason."
    assert state["payment"] is None
    assert state["can_pay"] is True


def test_staff_see_the_plans_but_only_the_owner_may_pay(client, business, plans):
    _trial_over(business)
    manager, _ = business.add_user(RoleName.MANAGER, all_branches=True)

    assert _status(client, business, manager)["can_pay"] is False
    refused = _send(client, business, plans["basic"], user=manager)

    assert refused.status_code == 403
    assert _slips(business) == []


# --------------------------------------------------------------------------- #
# Sending a slip
# --------------------------------------------------------------------------- #


def test_the_owner_sends_a_slip_while_read_only_and_is_told_it_is_being_checked(
    client, business, plans
):
    _trial_over(business)

    sent = _send(client, business, plans["growth"], reference="FT2412345678")

    assert sent.status_code == 201, sent.text
    assert sent.json()["status"] == "submitted"
    assert sent.json()["amount"] == "1500.00"
    state = _status(client, business)
    assert state["payment_under_review"] is True
    assert state["payment"]["plan_name"] == "Growth"
    assert state["payment"]["reference"] == "FT2412345678"
    assert state["message"] == (
        "We are checking your payment slip. You can record sales again as soon "
        "as it is confirmed."
    )
    # Sending a slip changes nothing until somebody finds the money.
    assert state["read_only"] is True
    assert _can_write(client, business) == 402
    session = client.get("/api/v1/auth/session", headers=business.headers()).json()
    assert session["subscription"]["payment_under_review"] is True


def test_the_shop_is_told_in_amharic_too(client, business, plans):
    _trial_over(business)
    _send(client, business, plans["basic"])

    state = _status(client, business, headers=AMHARIC)

    assert state["message"] == "የክፍያ ደረሰኝዎን እያየን ነው። እንዳረጋገጥን እንደገና መሸጥ ይችላሉ።"


def test_a_shop_on_trial_may_pay_early(client, business, plans):
    sent = _send(client, business, plans["basic"])

    assert sent.status_code == 201, sent.text
    state = _status(client, business)
    assert state["read_only"] is False
    assert state["message"] == (
        "We are checking your payment slip. We will tell you when it is confirmed."
    )


def test_one_slip_is_checked_at_a_time(client, business, plans):
    _trial_over(business)
    assert _send(client, business, plans["basic"]).status_code == 201

    again = _send(client, business, plans["growth"])

    assert again.status_code == 409
    assert "still being checked" in again.json()["message"]
    assert len(_slips(business)) == 1


def test_a_slip_from_the_phone_app_is_taken_for_what_it_is(client, business, plans):
    """The phone app labels every upload application/octet-stream."""
    _trial_over(business)

    sent = _send(client, business, plans["basic"], filename="scaled_slip.jpg",
                 kind="application/octet-stream")

    assert sent.status_code == 201, sent.text


def test_a_slip_is_a_picture_or_a_pdf(client, business, plans):
    _trial_over(business)

    text = _send(client, business, plans["basic"], content=b"I paid, honest",
                 filename="slip.txt", kind="text/plain")
    disguised = _send(client, business, plans["basic"], content=b"not a picture at all",
                      filename="slip.png", kind="image/png")
    pdf = _send(client, business, plans["basic"], content=PDF,
                filename="slip.pdf", kind="application/pdf")

    assert text.status_code == 422
    assert disguised.status_code == 422
    assert pdf.status_code == 201, pdf.text


def test_a_plan_no_longer_offered_cannot_be_paid_for(client, business, plans):
    _trial_over(business)

    sent = _send(client, business, plans["old"])

    assert sent.status_code == 404
    assert "no longer offered" in sent.json()["message"]


def test_the_day_paid_cannot_be_in_the_future(client, business, plans):
    tomorrow = local_today(business.tenant.timezone) + timedelta(days=1)

    sent = _send(client, business, plans["basic"], paid_on=tomorrow.isoformat())

    assert sent.status_code == 422


def test_a_stopped_business_is_sent_to_support_rather_than_paying(client, business, plans):
    business.tenant.status = TenantStatus.SUSPENDED
    business.db.flush()

    sent = _send(client, business, plans["basic"])

    assert sent.status_code == 409
    assert "Contact Suqe" in sent.json()["message"]


# --------------------------------------------------------------------------- #
# The platform owner's side
# --------------------------------------------------------------------------- #


def test_the_queue_shows_the_oldest_slip_first_and_the_slip_itself(
    client, business, plans, admin_headers, db  # noqa: F811
):
    from tests.conftest import Business

    other = Business(db, "Second Shop", "second@shop.et", phone="0911998877")
    _trial_over(business)
    _send(client, business, plans["basic"], reference="FIRST")
    _send(client, other, plans["growth"], reference="SECOND")

    queue = client.get(
        "/api/v1/platform/subscription-slips", params={"status": "submitted"},
        headers=admin_headers,
    )

    assert queue.status_code == 200, queue.text
    body = queue.json()
    assert body["waiting"] == 2
    assert [item["reference"] for item in body["items"]] == ["FIRST", "SECOND"]
    assert body["items"][0]["tenant_name"] == business.tenant.name
    picture = client.get(
        f"/api/v1/platform/subscription-slips/{body['items'][0]['id']}/file",
        headers=admin_headers,
    )
    assert picture.status_code == 200
    assert picture.headers["content-type"] == "image/png"
    assert picture.content == PNG


def test_a_shop_cannot_reach_the_platform_queue(client, business, plans):
    _send(client, business, plans["basic"])

    response = client.get("/api/v1/platform/subscription-slips", headers=business.headers())

    assert response.status_code in (401, 403)


def test_approving_puts_the_shop_on_its_plan_and_lets_it_sell_again(
    client, business, plans, admin_headers  # noqa: F811
):
    _trial_over(business)
    slip_id = _send(client, business, plans["growth"], reference="FT99").json()["id"]

    approved = client.post(
        f"/api/v1/platform/subscription-slips/{slip_id}/approve",
        json={"method": "bank_transfer"},
        headers=admin_headers,
    )

    assert approved.status_code == 200, approved.text
    assert approved.json()["renewed"] is True
    assert approved.json()["tenant_status"] == "active"
    subscription = _subscription(business)
    assert subscription.plan_id == plans["growth"].id
    assert subscription.status == SubscriptionStatus.ACTIVE
    today = local_today(business.tenant.timezone)
    assert subscription.current_period_ends_on == today + timedelta(days=29)
    slip = _slips(business)[0]
    assert slip.status == SubscriptionSlipStatus.APPROVED
    invoice = business.db.get(SubscriptionInvoice, slip.invoice_id)
    assert invoice.amount == Decimal("1500.00")
    assert invoice.plan_code == "growth"
    assert billing.derive_status(invoice, today=today) == "paid"
    assert invoice.payments[0].reference == "FT99"
    assert invoice.payments[0].method == PaymentMethod.BANK_TRANSFER
    assert _can_write(client, business) == 201
    assert _told(business, "Your payment is confirmed")
    state = _status(client, business)
    assert state["read_only"] is False
    assert state["payment"]["status"] == "approved"
    assert state["billing"]["paid_until"] == subscription.current_period_ends_on.isoformat()
    assert [plan["is_current"] for plan in state["plans"]] == [False, True, False]


def test_rejecting_tells_the_shop_why_and_it_can_send_again(
    client, business, plans, admin_headers  # noqa: F811
):
    _trial_over(business)
    slip_id = _send(client, business, plans["basic"]).json()["id"]

    rejected = client.post(
        f"/api/v1/platform/subscription-slips/{slip_id}/reject",
        json={"reason": "We found 300 birr, not 500."},
        headers=admin_headers,
    )

    assert rejected.status_code == 200, rejected.text
    assert rejected.json()["status"] == "rejected"
    state = _status(client, business)
    assert state["payment"]["status"] == "rejected"
    assert state["payment"]["review_note"] == "We found 300 birr, not 500."
    assert state["message"].startswith("We could not confirm your payment.")
    assert state["read_only"] is True
    told = _told(business, "We could not confirm your payment")
    assert told and told[0].body.startswith("We found 300 birr, not 500.")
    amharic = client.get(
        "/api/v1/notifications", headers={**business.headers(), **AMHARIC}
    ).json()
    bodies = [row["body"] for row in amharic["items"]] if isinstance(amharic, dict) else [
        row["body"] for row in amharic
    ]
    assert any("ደረሰኙን ከጥቅል ገጽዎ እንደገና ይላኩ።" in (body or "") for body in bodies)
    assert _send(client, business, plans["basic"]).status_code == 201


def test_a_rejection_says_why(client, business, plans, admin_headers):  # noqa: F811
    slip_id = _send(client, business, plans["basic"]).json()["id"]

    response = client.post(
        f"/api/v1/platform/subscription-slips/{slip_id}/reject",
        json={"reason": "  "},
        headers=admin_headers,
    )

    assert response.status_code == 422
    assert _slips(business)[0].status == SubscriptionSlipStatus.SUBMITTED


def test_a_slip_is_decided_once(client, business, plans, admin_headers):  # noqa: F811
    slip_id = _send(client, business, plans["basic"]).json()["id"]
    first = client.post(
        f"/api/v1/platform/subscription-slips/{slip_id}/approve", json={}, headers=admin_headers
    )
    assert first.status_code == 200, first.text

    again = client.post(
        f"/api/v1/platform/subscription-slips/{slip_id}/approve", json={}, headers=admin_headers
    )
    turned = client.post(
        f"/api/v1/platform/subscription-slips/{slip_id}/reject",
        json={"reason": "Changed my mind"},
        headers=admin_headers,
    )

    assert again.status_code == 409
    assert turned.status_code == 409
    invoices = business.db.execute(
        select(SubscriptionInvoice).where(SubscriptionInvoice.tenant_id == business.tenant.id)
    ).scalars().all()
    assert len(invoices) == 1


def test_an_invoice_already_raised_for_the_same_amount_is_the_one_paid(
    client, business, plans, admin_headers  # noqa: F811
):
    _subscription(business).plan_id = plans["basic"].id
    business.db.flush()
    raised = billing.raise_invoice(business.db, business.tenant.id)
    slip_id = _send(client, business, plans["basic"]).json()["id"]

    approved = client.post(
        f"/api/v1/platform/subscription-slips/{slip_id}/approve", json={}, headers=admin_headers
    )

    assert approved.status_code == 200, approved.text
    assert approved.json()["invoice_number"] == raised.number
    invoices = business.db.execute(
        select(SubscriptionInvoice).where(SubscriptionInvoice.tenant_id == business.tenant.id)
    ).scalars().all()
    assert len(invoices) == 1


def test_an_unpaid_invoice_for_another_plan_is_replaced_by_the_slip(
    client, business, plans, admin_headers  # noqa: F811
):
    business.put_on_plan(monthly_price="800", name="Standard")
    raised = billing.raise_invoice(business.db, business.tenant.id)
    slip_id = _send(client, business, plans["growth"]).json()["id"]

    approved = _approve(client, slip_id, admin_headers)

    assert raised.voided_at is not None
    assert raised.void_reason == "Replaced by the slip for Growth, a month"
    assert approved["invoice_number"] != raised.number
    assert raised.number in approved["warnings"][0]
    paid = business.db.get(SubscriptionInvoice, _slips(business)[0].invoice_id)
    assert paid.amount == Decimal("1500.00")
    assert paid.period_start == raised.period_start
    assert _subscription(business).current_period_ends_on == paid.period_end


def test_a_part_paid_invoice_for_the_same_days_is_left_to_the_platform_owner(
    client, business, plans, admin_headers  # noqa: F811
):
    business.put_on_plan(monthly_price="800", name="Standard")
    raised = billing.raise_invoice(business.db, business.tenant.id)
    billing.record_payment(
        business.db, raised.id, amount=Decimal("300"), method=PaymentMethod.CASH
    )
    slip_id = _send(client, business, plans["growth"]).json()["id"]

    approved = client.post(
        f"/api/v1/platform/subscription-slips/{slip_id}/approve", json={}, headers=admin_headers
    )

    assert approved.status_code == 409
    assert raised.number in approved.json()["message"]
    assert raised.voided_at is None
    assert _slips(business)[0].status == SubscriptionSlipStatus.SUBMITTED


def test_the_platform_owners_note_is_kept_with_the_payment(
    client, business, plans, admin_headers  # noqa: F811
):
    _trial_over(business)
    slip_id = _send(client, business, plans["growth"], reference="FT7").json()["id"]

    approved = client.post(
        f"/api/v1/platform/subscription-slips/{slip_id}/approve",
        json={"note": "Seen in the CBE statement"},
        headers=admin_headers,
    )

    assert approved.status_code == 200, approved.text
    slip = _slips(business)[0]
    assert slip.review_note == "Seen in the CBE statement"
    invoice = business.db.get(SubscriptionInvoice, slip.invoice_id)
    assert invoice.note == "Paid by slip FT7"
    assert invoice.payments[0].note == "Seen in the CBE statement"


def test_a_shop_that_paid_before_is_told_its_subscription_ended(
    client, business, plans, admin_headers  # noqa: F811
):
    slip_id = _send(client, business, plans["basic"]).json()["id"]
    client.post(
        f"/api/v1/platform/subscription-slips/{slip_id}/approve", json={}, headers=admin_headers
    )
    _trial_over(business)

    assert _status(client, business)["message"].startswith("Your subscription has ended.")


# --------------------------------------------------------------------------- #
# The plans, as the platform owner keeps them
# --------------------------------------------------------------------------- #


def test_the_platform_owner_edits_a_plan_and_a_waiting_slip_keeps_its_price(
    client, business, plans, admin_headers  # noqa: F811
):
    _send(client, business, plans["basic"])

    edited = client.patch(
        f"/api/v1/platform/plans/{plans['basic'].id}",
        json={"monthly_price": 650, "features": "One branch\nThree staff", "is_featured": True,
              "max_branches": None, "name": "Basic+"},
        headers=admin_headers,
    )

    assert edited.status_code == 200, edited.text
    assert edited.json()["monthly_price"] == "650.00"
    assert edited.json()["max_branches"] is None
    assert edited.json()["code"] == "basic"
    offered = {plan["code"]: plan for plan in _status(client, business)["plans"]}
    assert offered["basic"]["price"] == "650.00"
    assert offered["basic"]["name"] == "Basic+"
    assert offered["basic"]["features"] == ["One branch", "Three staff"]
    assert _status(client, business)["payment"]["amount"] == "500.00"


def test_a_retired_plan_is_no_longer_offered(client, business, plans, admin_headers):  # noqa: F811
    response = client.patch(
        f"/api/v1/platform/plans/{plans['pro'].id}", json={"is_active": False},
        headers=admin_headers,
    )

    assert response.status_code == 200, response.text
    assert [plan["code"] for plan in _status(client, business)["plans"]] == ["basic", "growth"]
    listed = client.get("/api/v1/platform/plans", headers=admin_headers).json()
    assert "pro" in [plan["code"] for plan in listed]


def test_only_the_platform_owner_changes_plans_and_accounts(client, business, plans):
    plan = client.patch(
        f"/api/v1/platform/plans/{plans['basic'].id}", json={"monthly_price": 1},
        headers=business.headers(),
    )
    accounts = client.put(
        "/api/v1/platform/billing-settings", json={"accounts": []}, headers=business.headers()
    )

    assert plan.status_code in (401, 403)
    assert accounts.status_code in (401, 403)


# --------------------------------------------------------------------------- #
# Paying for longer at once: three months, six, or a year
# --------------------------------------------------------------------------- #


def _longer(plans):
    """Growth for 3 and 6 months and a year; Pro by the month only."""
    growth = plans["growth"]
    growth.price_3_months = Decimal("4200.00")
    growth.price_6_months = Decimal("8000.00")
    growth.price_12_months = Decimal("15000.00")
    return growth


def _approve(client, slip_id, admin_headers):  # noqa: F811
    response = client.post(
        f"/api/v1/platform/subscription-slips/{slip_id}/approve", json={}, headers=admin_headers
    )
    assert response.status_code == 200, response.text
    return response.json()


def test_a_plan_says_each_length_it_is_offered_for_and_what_it_saves(client, business, plans):
    _longer(plans)
    business.db.flush()

    offered = {plan["code"]: plan for plan in _status(client, business)["plans"]}

    assert offered["growth"]["lengths"] == [
        {"months": 1, "price": "1500.00", "saving": None},
        {"months": 3, "price": "4200.00", "saving": "300.00"},
        {"months": 6, "price": "8000.00", "saving": "1000.00"},
        {"months": 12, "price": "15000.00", "saving": "3000.00"},
    ]
    assert [length["months"] for length in offered["pro"]["lengths"]] == [1]


def test_a_year_costs_the_years_price_and_runs_to_the_same_date_next_year(
    client, business, plans, admin_headers  # noqa: F811
):
    _longer(plans)
    _trial_over(business)

    sent = _send(client, business, plans["growth"], months="12")

    assert sent.status_code == 201, sent.text
    assert sent.json()["months"] == 12
    assert sent.json()["amount"] == "15000.00"
    _approve(client, sent.json()["id"], admin_headers)
    today = local_today(business.tenant.timezone)
    year_on = billing.add_months(today, 12) - timedelta(days=1)
    subscription = _subscription(business)
    assert subscription.current_period_ends_on == year_on
    assert subscription.period_months == 12
    assert _status(client, business)["billing"]["period_months"] == 12
    invoice = business.db.get(SubscriptionInvoice, _slips(business)[0].invoice_id)
    assert (invoice.period_start, invoice.period_end) == (today, year_on)
    assert invoice.amount == Decimal("15000.00")
    assert invoice.note.startswith("12 months, paid by slip")


def test_three_months_run_three_calendar_months(client, business, plans, admin_headers):  # noqa: F811
    _longer(plans)
    _trial_over(business)
    slip_id = _send(client, business, plans["growth"], months="3").json()["id"]

    _approve(client, slip_id, admin_headers)

    today = local_today(business.tenant.timezone)
    assert _subscription(business).current_period_ends_on == (
        billing.add_months(today, 3) - timedelta(days=1)
    )


def test_a_length_the_plan_is_not_offered_for_is_refused(client, business, plans):
    _longer(plans)

    yearly_pro = _send(client, business, plans["pro"], months="12")
    five = _send(client, business, plans["growth"], months="5")

    assert yearly_pro.status_code == 422
    assert "not offered for that long" in yearly_pro.json()["message"]
    assert five.status_code == 422
    assert _slips(business) == []


def test_a_month_is_still_thirty_days(client, business, plans, admin_headers):  # noqa: F811
    _trial_over(business)
    slip_id = _send(client, business, plans["growth"]).json()["id"]

    _approve(client, slip_id, admin_headers)

    today = local_today(business.tenant.timezone)
    assert _subscription(business).current_period_ends_on == today + timedelta(days=29)
    assert _subscription(business).period_months == 1


def test_a_shop_paying_by_the_year_is_billed_by_the_year(
    client, business, plans, admin_headers  # noqa: F811
):
    _longer(plans)
    _trial_over(business)
    _approve(client, _send(client, business, plans["growth"], months="12").json()["id"], admin_headers)
    paid_until = _subscription(business).current_period_ends_on

    run = billing.run_billing_cycle(business.db, today=paid_until - timedelta(days=3))

    assert len(run.raised) == 1
    nxt = business.db.get(SubscriptionInvoice, run.raised[0])
    assert nxt.amount == Decimal("15000.00")
    assert nxt.period_start == paid_until + timedelta(days=1)
    assert nxt.period_end == billing.add_months(nxt.period_start, 12) - timedelta(days=1)


def test_a_length_no_longer_offered_is_billed_by_the_month(
    client, business, plans, admin_headers  # noqa: F811
):
    growth = _longer(plans)
    _trial_over(business)
    _approve(client, _send(client, business, growth, months="12").json()["id"], admin_headers)
    paid_until = _subscription(business).current_period_ends_on
    cleared = client.patch(
        f"/api/v1/platform/plans/{growth.id}", json={"price_12_months": None}, headers=admin_headers
    )
    assert cleared.status_code == 200, cleared.text
    assert cleared.json()["price_12_months"] is None

    run = billing.run_billing_cycle(business.db, today=paid_until - timedelta(days=3))

    nxt = business.db.get(SubscriptionInvoice, run.raised[0])
    assert nxt.amount == Decimal("1500.00")
    assert (nxt.period_end - nxt.period_start).days == 29


def test_a_shop_billed_for_a_month_may_pay_for_a_year_instead(
    client, business, plans, admin_headers  # noqa: F811
):
    growth = _longer(plans)
    _trial_over(business)
    _approve(client, _send(client, business, growth).json()["id"], admin_headers)
    paid_until = _subscription(business).current_period_ends_on
    run = billing.run_billing_cycle(business.db, today=paid_until - timedelta(days=3))
    month = business.db.get(SubscriptionInvoice, run.raised[0])

    approved = _approve(
        client, _send(client, business, growth, months="12").json()["id"], admin_headers
    )

    assert month.voided_at is not None
    assert month.void_reason == "Replaced by the slip for Growth, 12 months"
    assert month.number in approved["warnings"][0]
    year = business.db.execute(
        select(SubscriptionInvoice).where(
            SubscriptionInvoice.tenant_id == business.tenant.id,
            SubscriptionInvoice.number == approved["invoice_number"],
        )
    ).scalar_one()
    assert year.amount == Decimal("15000.00")
    assert year.period_start == paid_until + timedelta(days=1)
    year_on = billing.add_months(year.period_start, 12) - timedelta(days=1)
    assert _subscription(business).current_period_ends_on == year_on
    assert _subscription(business).period_months == 12


def test_money_that_matches_another_plans_bill_does_not_pay_it(
    client, business, plans, admin_headers  # noqa: F811
):
    """Basic for 3 months costs what Growth costs for one: still not that bill."""
    plans["basic"].price_3_months = Decimal("1500.00")
    _subscription(business).plan_id = plans["growth"].id
    business.db.flush()
    growth_month = billing.raise_invoice(business.db, business.tenant.id)

    approved = _approve(
        client, _send(client, business, plans["basic"], months="3").json()["id"], admin_headers
    )

    assert approved["invoice_number"] != growth_month.number
    assert growth_month.voided_at is not None
    start = growth_month.period_start
    assert _subscription(business).current_period_ends_on == (
        billing.add_months(start, 3) - timedelta(days=1)
    )


def test_the_platform_owner_sets_the_prices_for_longer(
    client, business, plans, admin_headers  # noqa: F811
):
    response = client.patch(
        f"/api/v1/platform/plans/{plans['pro'].id}",
        json={"price_6_months": 16500, "price_12_months": 30000.5},
        headers=admin_headers,
    )

    assert response.status_code == 200, response.text
    assert response.json()["price_6_months"] == "16500.00"
    assert response.json()["price_12_months"] == "30000.50"
    pro = next(p for p in _status(client, business)["plans"] if p["code"] == "pro")
    assert [length["months"] for length in pro["lengths"]] == [1, 6, 12]
    created = client.post(
        "/api/v1/platform/plans",
        json={"code": "yearly", "name": "Yearly", "monthly_price": 900, "price_12_months": 9000},
        headers=admin_headers,
    )
    assert created.status_code == 201, created.text


def test_months_follow_the_calendar():
    from datetime import date

    assert billing.add_months(date(2026, 12, 14), 12) == date(2027, 12, 14)
    assert billing.add_months(date(2026, 1, 31), 1) == date(2026, 2, 28)
    assert billing.add_months(date(2027, 11, 30), 3) == date(2028, 2, 29)
