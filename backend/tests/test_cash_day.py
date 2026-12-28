"""End of the day: the money by each way of paying, and the drawer (PRD 15).

What should be in a branch's drawer is the day's cash taken — at the till
and on debts paid back — less the cash that went out, on top of what was in
it that morning.  Somebody counts what is really there; the count and the
difference are kept.
"""

from __future__ import annotations

from datetime import timedelta
from decimal import Decimal

from sqlalchemy import select

from app.core.clock import local_today
from app.core.db import utcnow
from app.core.permissions import RoleName
from app.models.cash import CashCount
from app.models.expenses import ExpenseCategory
from app.models.sales import Payment, PaymentMethod
from app.services import credit as credit_service
from app.services.expenses import ExpenseInput, record_expense, void_expense
from app.services.sales import PaymentInput, SaleInput, SaleLineInput, create_sale, void_sale


def _sale(business, product, quantity, *payments, customer=None):
    return create_sale(
        business.db,
        business.ctx,
        SaleInput(
            lines=[
                SaleLineInput(variant_id=product.default_variant.id, quantity=Decimal(quantity))
            ],
            payments=[
                PaymentInput(method=PaymentMethod(method), amount=Decimal(amount))
                for method, amount in payments
            ],
            customer_id=customer.id if customer else None,
        ),
    )


def _spend(business, amount, method="cash", **kwargs):
    return record_expense(
        business.db,
        business.ctx,
        ExpenseInput(
            category=ExpenseCategory.TRANSPORT,
            amount=Decimal(amount),
            payment_method=PaymentMethod(method),
            **kwargs,
        ),
    )


def _day(client, business, user=None, **params):
    response = client.get(
        "/api/v1/reports/cash-day",
        params={key: str(value) for key, value in params.items()},
        headers=business.headers(user),
    )
    assert response.status_code == 200, response.text
    return response.json()


def _way(day, method):
    return next(way for way in day["methods"] if way["method"] == method)


def _a_busy_day(business):
    """Cash, Telebirr, a sale part on credit, a debt paid back, a taxi."""
    product = business.add_product("Sugar 1kg", selling_price="100", opening_stock="20")
    customer = business.add_customer("Almaz", phone="0911000001")
    _sale(business, product, "2", ("cash", "200"))
    _sale(business, product, "1", ("cash", "40"), ("telebirr", "60"))
    credit = _sale(business, product, "1", ("cash", "30"), customer=customer)
    credit_service.record_payment(
        business.db,
        business.ctx,
        credit.credit_transaction.id,
        amount=Decimal("50"),
        method=PaymentMethod.TELEBIRR,
    )
    _spend(business, "25")
    business.db.flush()


def test_the_days_money_by_each_way(client, business):
    _a_busy_day(business)

    day = _day(client, business)

    cash = _way(day, "cash")
    assert (cash["sales"], cash["debts"], cash["expenses"]) == ("270.00", "0.00", "25.00")
    assert (cash["money_in"], cash["money_out"], cash["net"]) == ("270.00", "25.00", "245.00")
    telebirr = _way(day, "telebirr")
    assert (telebirr["sales"], telebirr["debts"], telebirr["net"]) == ("60.00", "50.00", "110.00")
    # Cash first, as the drawer is what is counted.
    assert day["methods"][0]["method"] == "cash"
    assert day["totals"]["money_in"] == "380.00"
    assert (day["cash_in"], day["cash_out"]) == ("270.00", "25.00")
    assert day["branch_id"] == str(business.branch.id)
    assert day["day"] == local_today(business.tenant.timezone).isoformat()
    assert day["count"] is None


def test_a_quiet_day_still_has_its_cash_line(client, business):
    day = _day(client, business)

    assert [way["method"] for way in day["methods"]] == ["cash"]
    assert _way(day, "cash")["net"] == "0.00"


def test_counting_the_drawer_keeps_the_difference(client, business):
    _a_busy_day(business)
    today = local_today(business.tenant.timezone)
    body = {
        "day": today.isoformat(),
        "branch_id": str(business.branch.id),
        "opening_float": "500",
        "counted": "740",
        "note": "A 5 birr coin short",
    }

    response = client.put(
        "/api/v1/reports/cash-day/count", json=body, headers=business.headers()
    )

    assert response.status_code == 200, response.text
    count = response.json()["count"]
    # 500 that morning, 270 in, 25 out: 745 should be there.
    assert (count["expected"], count["counted"], count["difference"]) == (
        "745.00",
        "740.00",
        "-5.00",
    )
    assert count["counted_by_name"] == business.owner.full_name
    assert count["note"] == "A 5 birr coin short"

    # Counted again: the second count replaces the first.
    body["counted"] = "745"
    again = client.put("/api/v1/reports/cash-day/count", json=body, headers=business.headers())
    assert again.json()["count"]["difference"] == "0.00"
    rows = business.db.execute(
        select(CashCount).where(CashCount.tenant_id == business.tenant.id)
    ).scalars().all()
    assert len(rows) == 1

    # Tomorrow starts with the same change in the drawer, unless told otherwise.
    tomorrow = _day(client, business, day=today + timedelta(days=1))
    assert tomorrow["usual_float"] == "500.00"
    assert tomorrow["count"] is None


def test_a_day_not_yet_come_cannot_be_counted(client, business):
    tomorrow = local_today(business.tenant.timezone) + timedelta(days=1)
    response = client.put(
        "/api/v1/reports/cash-day/count",
        json={"day": tomorrow.isoformat(), "branch_id": str(business.branch.id), "counted": "0"},
        headers=business.headers(),
    )
    assert response.status_code == 422


def test_other_days_and_cancelled_money_are_left_out(client, business):
    _a_busy_day(business)
    yesterday = local_today(business.tenant.timezone) - timedelta(days=1)
    _spend(business, "999", spent_on=yesterday)
    taxi = _spend(business, "15")
    void_expense(business.db, business.ctx, taxi.id, reason="Typed twice")
    payment = business.db.execute(
        select(Payment).where(
            Payment.tenant_id == business.tenant.id, Payment.method == PaymentMethod.TELEBIRR
        )
    ).scalars().first()
    payment.is_reversed = True
    business.db.flush()

    day = _day(client, business)

    assert _way(day, "cash")["expenses"] == "25.00"
    assert Decimal(_way(day, "telebirr")["money_in"]) < Decimal("110.00")
    assert _day(client, business, day=yesterday)["cash_out"] == "999.00"


def test_a_voided_sale_takes_its_money_out_again(client, business):
    """Typed twice, or brought back: the drawer is not short by it."""
    soap = business.add_product("Soap", selling_price="100", opening_stock="50")
    _sale(business, soap, "3", ("cash", "300"))
    twice = _sale(business, soap, "2", ("cash", "150"), ("telebirr", "50")).sale
    void_sale(business.db, business.ctx, twice.id, reason="Typed twice")

    day = _day(client, business)

    cash = _way(day, "cash")
    assert (cash["sales"], cash["refunds"], cash["net"]) == ("450.00", "150.00", "300.00")
    assert _way(day, "telebirr")["net"] == "0.00"
    assert (day["cash_in"], day["cash_out"]) == ("450.00", "150.00")


def test_a_sale_voided_another_day_was_in_the_drawer_until_then(client, business):
    soap = business.add_product("Soap", selling_price="100", opening_stock="50")
    sale = _sale(business, soap, "2", ("cash", "200")).sale
    yesterday = utcnow() - timedelta(days=1)
    sale.sold_at = yesterday
    sale.payments[0].paid_at = yesterday
    business.db.flush()
    void_sale(business.db, business.ctx, sale.id, reason="Brought back")

    today = local_today(business.tenant.timezone)
    before = _day(client, business, day=today - timedelta(days=1))
    assert (before["cash_in"], before["cash_out"]) == ("200.00", "0.00")
    day = _day(client, business)
    assert (day["cash_in"], day["cash_out"]) == ("0.00", "200.00")


def test_one_branch_at_a_time_or_all_together(client, business):
    product = business.add_product("Sugar 1kg", selling_price="100", opening_stock="20")
    bole, bole_shelf = business.add_branch("Bole")
    from app.models.inventory import MovementReason
    from app.services.inventory import adjust_stock

    adjust_stock(
        business.db,
        business.ctx,
        variant_id=product.default_variant.id,
        location_id=bole_shelf.id,
        quantity=Decimal("5"),
        reason=MovementReason.ADJUSTMENT,
        note="Opening",
    )
    _sale(business, product, "1", ("cash", "100"))
    create_sale(
        business.db,
        business.ctx,
        SaleInput(
            lines=[SaleLineInput(variant_id=product.default_variant.id, quantity=Decimal("2"))],
            payments=[PaymentInput(method=PaymentMethod.CASH, amount=Decimal("200"))],
            branch_id=bole.id,
        ),
    )
    business.db.flush()

    both = _day(client, business)
    assert both["branch_id"] is None
    assert both["cash_in"] == "300.00"
    assert {branch["name"] for branch in both["branches"]} >= {"Bole"}

    only_bole = _day(client, business, branch_id=bole.id)
    assert (only_bole["branch_name"], only_bole["cash_in"]) == ("Bole", "200.00")


def test_a_branch_the_person_does_not_work_in_is_not_theirs(client, business):
    bole, _ = business.add_branch("Bole")
    manager, _ = business.add_user(RoleName.MANAGER)  # the main branch only

    response = client.get(
        "/api/v1/reports/cash-day",
        params={"branch_id": str(bole.id)},
        headers=business.headers(manager),
    )
    assert response.status_code == 403


def test_a_salesperson_does_not_see_the_shops_money(client, business):
    seller, _ = business.add_user(RoleName.SALESPERSON)

    response = client.get("/api/v1/reports/cash-day", headers=business.headers(seller))

    assert response.status_code == 403
