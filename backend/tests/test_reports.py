"""Report periods follow the business's clock, not the server's (PRD 15, 16, 21)."""

from __future__ import annotations

from datetime import UTC, date, datetime
from decimal import Decimal

from app.core.clock import day_end, day_start, local_date, local_today, tzinfo_for
from app.services.reports import (
    DateRange,
    branch_comparison,
    home_dashboard,
    product_performance,
    range_for,
    sales_by_day,
    sales_summary,
)

ADDIS = "Africa/Addis_Ababa"


def test_addis_ababa_is_three_hours_ahead_of_utc():
    moment = datetime(2026, 3, 15, 22, 0, tzinfo=UTC)
    assert local_date(moment, ADDIS) == date(2026, 3, 16)
    assert local_date(moment, "UTC") == date(2026, 3, 15)


def test_an_unknown_timezone_falls_back_rather_than_failing():
    assert str(tzinfo_for("Mars/Olympus_Mons")) == ADDIS
    assert isinstance(local_today("nonsense"), date)


def test_day_boundaries_are_the_business_midnight():
    start = day_start(date(2026, 3, 16), ADDIS)
    end = day_end(date(2026, 3, 16), ADDIS)
    assert start.astimezone(UTC) == datetime(2026, 3, 15, 21, 0, tzinfo=UTC)
    assert end.astimezone(UTC).date() == date(2026, 3, 16)


def test_a_sale_after_midnight_in_addis_belongs_to_the_new_day(business):
    """22:00 UTC on the 15th is 01:00 on the 16th where the shop is."""
    product = business.add_product("Late sale", selling_price="100", opening_stock="10")
    business.sell(product, sold_at=datetime(2026, 3, 15, 22, 0, tzinfo=UTC))

    the_16th = DateRange(date(2026, 3, 16), date(2026, 3, 16), ADDIS)
    the_15th = DateRange(date(2026, 3, 15), date(2026, 3, 15), ADDIS)
    assert sales_summary(business.db, business.ctx, the_16th).sale_count == 1
    assert sales_summary(business.db, business.ctx, the_15th).sale_count == 0

    by_day = sales_by_day(business.db, business.ctx, DateRange(date(2026, 3, 1), date(2026, 3, 31), ADDIS))
    assert by_day == [{"date": "2026-03-16", "sale_count": 1, "total": "100.00"}]


def test_range_for_uses_the_business_today():
    today = date(2026, 3, 16)
    period = range_for("7d", today=today, tz_name=ADDIS)
    assert period.start == date(2026, 3, 10)
    assert period.end == today
    assert period.tz_name == ADDIS
    assert period.as_dict()["timezone"] == ADDIS


def test_the_dashboard_reports_its_timezone(business):
    payload = home_dashboard(business.db, business.ctx)
    assert payload["timezone"] == ADDIS
    assert payload["date"] == local_today(ADDIS).isoformat()


def test_sales_by_day_totals_agree_with_the_summary(business):
    product = business.add_product("Daily", selling_price="40", opening_stock="50")
    for hour in (6, 12, 18):
        business.sell(product, sold_at=datetime(2026, 4, 2, hour, tzinfo=UTC))
    business.sell(product, sold_at=datetime(2026, 4, 3, 9, tzinfo=UTC))

    period = DateRange(date(2026, 4, 1), date(2026, 4, 30), ADDIS)
    rows = sales_by_day(business.db, business.ctx, period)
    assert [(r["date"], r["sale_count"]) for r in rows] == [("2026-04-02", 3), ("2026-04-03", 1)]
    assert sum(Decimal(r["total"]) for r in rows) == sales_summary(
        business.db, business.ctx, period
    ).net_sales


# -- profit is what the shop keeps, whichever report shows it ---------------- #


def _taxed_sale_with_a_return(business):
    """Two sold at 100 + 15% tax (cost 60 each), one brought back."""
    from app.models.sales import PaymentMethod
    from app.services.sales import (
        PaymentInput,
        ReturnLineInput,
        SaleInput,
        SaleLineInput,
        SaleReturnInput,
        create_sale,
        create_sale_return,
    )

    business.tenant.default_tax_rate = Decimal("0.15")
    business.db.flush()
    product = business.add_product(
        "Cement", selling_price="100.00", purchase_price="60.00", opening_stock="10"
    )
    sale = create_sale(
        business.db,
        business.ctx,
        SaleInput(
            lines=[SaleLineInput(variant_id=product.default_variant.id, quantity=Decimal("2"))],
            payments=[PaymentInput(method=PaymentMethod.CASH, amount=Decimal("230.00"))],
        ),
    ).sale
    create_sale_return(
        business.db,
        business.ctx,
        sale.id,
        SaleReturnInput(
            lines=[ReturnLineInput(sale_line_id=sale.lines[0].id, quantity=Decimal("1"))],
            reason="Bag was torn",
        ),
    )
    business.db.flush()
    today = local_today(business.tenant.timezone)
    return DateRange(today, today, business.tenant.timezone)


def test_a_products_profit_leaves_out_the_tax(business):
    """Tax is collected for the government.  It is not the shop's profit."""
    period = _taxed_sale_with_a_return(business)

    row = product_performance(business.db, business.ctx, period)[0]
    assert row["revenue"] == "230.00"
    assert row["returns_value"] == "115.00"
    assert row["net_revenue"] == "115.00"
    # One kept: 100 before tax, less its cost of 60.
    assert row["gross_profit"] == "40.00"
    # The one product sold is the whole period, so the two reports must agree.
    summary = sales_summary(business.db, business.ctx, period)
    assert Decimal(row["gross_profit"]) == summary.gross_profit


def test_a_branchs_figures_take_off_what_came_back(business):
    """A branch that sold two and took one back kept one sale, not two."""
    period = _taxed_sale_with_a_return(business)
    business.add_branch("Piassa")

    rows = {row["branch_name"]: row for row in branch_comparison(business.db, business.ctx, period)}
    main = rows[business.branch.name]
    assert main["total_sales"] == "230.00"
    assert main["returns_value"] == "115.00"
    assert main["net_after_returns"] == "115.00"
    # The same sum as the summary: kept 115, less 15 tax, less 60 cost.
    assert main["gross_profit"] == "40.00"
    assert Decimal(main["gross_profit"]) == sales_summary(
        business.db, business.ctx, period
    ).gross_profit

    quiet = rows["Piassa"]
    assert quiet["sale_count"] == 0
    assert Decimal(quiet["total_sales"]) == 0
    assert Decimal(quiet["returns_value"]) == 0
    assert Decimal(quiet["gross_profit"]) == 0


def test_a_return_is_filed_under_its_own_branch_as_the_summary_does(business):
    """A return carries its own branch.  The comparison must read that one."""
    from app.models.sales import SaleReturn

    period = _taxed_sale_with_a_return(business)
    second, _ = business.add_branch("Piassa")
    for sale_return in business.db.query(SaleReturn).all():
        sale_return.branch_id = second.id
    business.db.flush()

    rows = {row["branch_name"]: row for row in branch_comparison(business.db, business.ctx, period)}
    assert rows[business.branch.name]["net_after_returns"] == "230.00"
    assert rows["Piassa"]["returns_value"] == "115.00"
    assert rows["Piassa"]["net_after_returns"] == "-115.00"
    assert sum(Decimal(row["gross_profit"]) for row in rows.values()) == sales_summary(
        business.db, business.ctx, period
    ).gross_profit
