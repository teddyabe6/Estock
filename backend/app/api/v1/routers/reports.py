"""Dashboards and reports (PRD 15)."""

from __future__ import annotations

import csv
import io
import uuid
from datetime import date
from decimal import Decimal

from fastapi import APIRouter, Query
from fastapi.responses import StreamingResponse
from pydantic import BaseModel, Field

from app.core.clock import local_today
from app.core.deps import Ctx, DbSession, WritableCtx
from app.core.errors import ValidationError
from app.core.permissions import Permission
from app.core.tenancy import AuthContext
from app.models.credit import CreditKind
from app.services import cash as cash_service
from app.services import expenses as expense_service
from app.services import reports as service
from app.services.storage import escape_for_spreadsheet

router = APIRouter(tags=["reports"])

PERIODS = "today|yesterday|7d|30d|month|year|custom"


def _range(
    ctx: AuthContext, period: str, date_from: date | None, date_to: date | None
) -> service.DateRange:
    """The requested period, with day boundaries in the business's timezone."""
    tz_name = ctx.tenant.timezone
    if period == "custom":
        if date_from is None or date_to is None:
            raise ValidationError("A custom period needs both a start and an end date")
        if date_to < date_from:
            raise ValidationError("The end date is before the start date")
        if (date_to - date_from).days > 366:
            raise ValidationError("A custom period can cover at most one year")
        return service.DateRange(date_from, date_to, tz_name)
    return service.range_for(period, today=local_today(tz_name), tz_name=tz_name)


def csv_response(rows: list[list], filename: str) -> StreamingResponse:
    """A spreadsheet download.  Every text cell is guarded against formula injection."""
    buffer = io.StringIO()
    writer = csv.writer(buffer)
    for row in rows:
        writer.writerow(
            [escape_for_spreadsheet(cell) if isinstance(cell, str) else cell for cell in row]
        )
    # A byte-order mark so Excel reads Amharic as UTF-8.
    content = ("\ufeff" + buffer.getvalue()).encode("utf-8")
    return StreamingResponse(
        io.BytesIO(content),
        media_type="text/csv; charset=utf-8",
        headers={"Content-Disposition": f'attachment; filename="{filename}"'},
    )


@router.get("/dashboard")
def dashboard(ctx: Ctx, db: DbSession) -> dict:
    """Home screen: today's figures, alerts and balances the user may see."""
    return service.home_dashboard(db, ctx)


@router.get("/reports/sales")
def sales_report(
    ctx: Ctx,
    db: DbSession,
    period: str = Query("30d", pattern=f"^({PERIODS})$"),
    date_from: date | None = None,
    date_to: date | None = None,
    branch_id: uuid.UUID | None = None,
) -> dict:
    period_range = _range(ctx, period, date_from, date_to)
    branches = [branch_id] if branch_id else None
    summary = service.sales_summary(db, ctx, period_range, branches)
    totals = summary.as_dict(include_cost=ctx.has(Permission.COST_VIEW))
    if ctx.has(Permission.EXPENSE_VIEW):
        # What was spent on running the shop over the same days, and what the
        # sales left after it: the owner's "did we make money?".
        spent = expense_service.expense_total(
            db, ctx, period_range.start, period_range.end, branches
        )
        totals["expenses"] = str(spent)
        if summary.gross_profit is not None:
            totals["profit_after_expenses"] = str(summary.gross_profit - spent)
    return {
        "summary": totals,
        "by_day": service.sales_by_day(db, ctx, period_range, branches),
        "by_payment_method": service.sales_by_payment_method(db, ctx, period_range, branches),
        "basis": (
            "Completed sales only; voided sales are excluded. Days follow the "
            f"business timezone ({period_range.tz_name})."
        ),
    }


@router.get("/reports/expenses")
def expenses_report(
    ctx: Ctx,
    db: DbSession,
    period: str = Query("month", pattern=f"^({PERIODS})$"),
    date_from: date | None = None,
    date_to: date | None = None,
    branch_id: uuid.UUID | None = None,
) -> dict:
    """Where the money went: spending by what it was for, by branch, by who
    spent it and by how it was paid.  Cancelled expenses are left out."""
    ctx.require(Permission.EXPENSE_VIEW)
    period_range = _range(ctx, period, date_from, date_to)
    branches = [branch_id] if branch_id else None
    summary = expense_service.expense_summary(
        db, ctx, period_range.start, period_range.end, branches
    )
    return {
        "period": period_range.as_dict(),
        **summary,
        "basis": (
            "Expenses recorded for days in the period; cancelled ones are excluded. "
            "Goods bought to sell are purchases, not expenses."
        ),
    }


@router.get("/reports/cash-day")
def cash_day(
    ctx: Ctx,
    db: DbSession,
    day: date | None = None,
    branch_id: uuid.UUID | None = None,
) -> dict:
    """End of the day: the money by each way of paying, taken and paid out,
    and for one branch what should be in its drawer, with any count of it."""
    return cash_service.day_money(
        db, ctx, day or local_today(ctx.tenant.timezone), branch_id
    )


class CashCountIn(BaseModel):
    day: date
    branch_id: uuid.UUID
    #: What was in the drawer that morning: the change it starts with.
    opening_float: Decimal = Field(Decimal("0"), ge=0, max_digits=14, decimal_places=2)
    counted: Decimal = Field(ge=0, max_digits=14, decimal_places=2)
    note: str | None = Field(None, max_length=2000)


@router.put("/reports/cash-day/count")
def count_cash(payload: CashCountIn, ctx: WritableCtx, db: DbSession) -> dict:
    """Keep what was counted in a branch's drawer, against what should be there."""
    return cash_service.count_drawer(
        db,
        ctx,
        day=payload.day,
        branch_id=payload.branch_id,
        opening_float=payload.opening_float,
        counted=payload.counted,
        note=payload.note,
    )


@router.get("/reports/sales/export")
def sales_report_export(
    ctx: Ctx,
    db: DbSession,
    period: str = Query("30d", pattern=f"^({PERIODS})$"),
    date_from: date | None = None,
    date_to: date | None = None,
    branch_id: uuid.UUID | None = None,
) -> StreamingResponse:
    """Sales by day as a spreadsheet (PRD 15)."""
    ctx.require(Permission.REPORT_SALES)
    period_range = _range(ctx, period, date_from, date_to)
    branches = [branch_id] if branch_id else None
    rows: list[list] = [["Date", "Sales", "Total", "Currency"]]
    for row in service.sales_by_day(db, ctx, period_range, branches):
        rows.append([row["date"], row["sale_count"], row["total"], ctx.tenant.currency])
    return csv_response(
        rows, f"suqe-sales-{period_range.start.isoformat()}-{period_range.end.isoformat()}.csv"
    )


@router.get("/reports/products")
def product_report(
    ctx: Ctx,
    db: DbSession,
    period: str = Query("30d", pattern=f"^({PERIODS})$"),
    date_from: date | None = None,
    date_to: date | None = None,
    branch_id: uuid.UUID | None = None,
    limit: int = Query(20, ge=1, le=100),
) -> dict:
    period_range = _range(ctx, period, date_from, date_to)
    branches = [branch_id] if branch_id else None
    return {
        "period": period_range.as_dict(),
        "currency": ctx.tenant.currency,
        "products": service.product_performance(
            db, ctx, period_range, branch_ids=branches, limit=limit
        ),
        "categories": service.category_performance(db, ctx, period_range, branches),
        "note": "Ranked by revenue for the stated period. This is a data view, not a rating.",
    }


@router.get("/reports/salespeople")
def salesperson_report(
    ctx: Ctx,
    db: DbSession,
    period: str = Query("30d", pattern=f"^({PERIODS})$"),
    date_from: date | None = None,
    date_to: date | None = None,
    branch_id: uuid.UUID | None = None,
) -> dict:
    period_range = _range(ctx, period, date_from, date_to)
    branches = [branch_id] if branch_id else None
    return {
        "period": period_range.as_dict(),
        "currency": ctx.tenant.currency,
        "salespeople": service.salesperson_performance(db, ctx, period_range, branches),
        "note": (
            "Total sales recorded by each user in the stated period. "
            "It does not rank people."
        ),
    }


@router.get("/reports/branches")
def branch_report(
    ctx: Ctx,
    db: DbSession,
    period: str = Query("30d", pattern=f"^({PERIODS})$"),
    date_from: date | None = None,
    date_to: date | None = None,
) -> dict:
    period_range = _range(ctx, period, date_from, date_to)
    return {
        "period": period_range.as_dict(),
        "currency": ctx.tenant.currency,
        "branches": service.branch_comparison(db, ctx, period_range),
        "note": "Only branches you have access to are shown.",
    }


@router.get("/reports/inventory")
def inventory_report(
    ctx: Ctx, db: DbSession, branch_id: uuid.UUID | None = None
) -> dict:
    branches = [branch_id] if branch_id else None
    valuation = service.inventory_valuation(db, ctx, branches)
    from app.services.inventory import low_stock_items

    items = low_stock_items(db, ctx.tenant_id, ctx.visible_branch_ids(db))
    return {
        "as_of": local_today(ctx.tenant.timezone).isoformat(),
        "currency": ctx.tenant.currency,
        "total_quantity": str(valuation.total_quantity),
        "product_count": valuation.product_count,
        "value_at_cost": (
            str(valuation.value_at_cost) if valuation.value_at_cost is not None else None
        ),
        "potential_sales_value": (
            str(valuation.potential_sales_value)
            if valuation.potential_sales_value is not None
            else None
        ),
        "valuation_basis": valuation.basis,
        "low_stock_count": len(items),
    }


@router.get("/reports/credit")
def credit_report(
    ctx: Ctx, db: DbSession, kind: CreditKind = CreditKind.RECEIVABLE
) -> dict:
    if kind == CreditKind.PAYABLE:
        ctx.require(Permission.PURCHASE_VIEW)
    return {
        "as_of": local_today(ctx.tenant.timezone).isoformat(),
        "summary": service.credit_summary(db, ctx, kind).as_dict(),
        "aging": service.credit_aging(db, ctx, kind),
        "basis": (
            "Balance is the transaction amount minus payments received. "
            "A balance with no due date is outstanding but never overdue."
        ),
    }
