"""Dashboards and reports (PRD 15).

Every figure states its date range, currency and calculation basis, and every
query is filtered to the branches the caller may see.  Profit uses the cost
snapshot taken at sale time, never today's cost.
"""

from __future__ import annotations

import uuid
from dataclasses import dataclass, field
from datetime import date, datetime, timedelta
from decimal import Decimal

from sqlalchemy import Select, case, func, select
from sqlalchemy.orm import Session

from app.core.clock import day_end, day_start, local_date, local_today
from app.core.errors import PermissionDenied
from app.core.permissions import Permission
from app.core.tenancy import AuthContext, in_branches, tenant_query
from app.models.access import User
from app.models.catalogue import Category, Product, ProductVariant
from app.models.credit import CreditKind, CreditStatus, CreditTransaction
from app.models.inventory import StockBalance
from app.models.organisation import Branch
from app.models.sales import (
    Payment,
    PaymentDirection,
    Sale,
    SaleLine,
    SaleReturn,
    SaleReturnLine,
    SaleStatus,
)
from app.services.pricing import quantize_money, quantize_quantity

ZERO = Decimal("0.00")


@dataclass(slots=True)
class DateRange:
    """A span of calendar days in the business's own timezone.

    Boundaries are the business's midnight, not the server's: a sale at 01:00
    in Addis Ababa belongs to that day, not to the UTC day before (PRD 15).
    """

    start: date
    end: date
    tz_name: str = "UTC"

    @property
    def start_dt(self) -> datetime:
        return day_start(self.start, self.tz_name)

    @property
    def end_dt(self) -> datetime:
        return day_end(self.end, self.tz_name)

    def as_dict(self) -> dict:
        return {
            "start": self.start.isoformat(),
            "end": self.end.isoformat(),
            "timezone": self.tz_name,
        }


def range_for(period: str, *, today: date | None = None, tz_name: str = "UTC") -> DateRange:
    today = today or local_today(tz_name)
    if period == "today":
        return DateRange(today, today, tz_name)
    if period == "yesterday":
        return DateRange(today - timedelta(days=1), today - timedelta(days=1), tz_name)
    if period == "7d":
        return DateRange(today - timedelta(days=6), today, tz_name)
    if period == "30d":
        return DateRange(today - timedelta(days=29), today, tz_name)
    if period == "month":
        return DateRange(today.replace(day=1), today, tz_name)
    if period == "year":
        return DateRange(today.replace(month=1, day=1), today, tz_name)
    return DateRange(today - timedelta(days=29), today, tz_name)


def _sales_scope(
    ctx: AuthContext, db: Session, period: DateRange, branch_ids: list[uuid.UUID] | None
) -> Select:
    allowed = ctx.visible_branch_ids(db)
    if branch_ids:
        for branch_id in branch_ids:
            ctx.require_branch(branch_id)
        allowed = [b for b in allowed if b in set(branch_ids)]
    return (
        tenant_query(Sale, ctx.tenant_id)
        .where(
            Sale.status == SaleStatus.COMPLETED,
            Sale.sold_at >= period.start_dt,
            Sale.sold_at <= period.end_dt,
            Sale.branch_id.in_(allowed),
        )
    )


def _returns_scope(
    ctx: AuthContext, db: Session, period: DateRange, branch_ids: list[uuid.UUID] | None
) -> Select:
    """Returns taken in the period, scoped exactly like the sales they undo.

    Dated by when the goods came back, not when they were sold: a return in
    October against a September sale belongs in October's figures, which is
    when the money moved.
    """
    allowed = ctx.visible_branch_ids(db)
    if branch_ids:
        for branch_id in branch_ids:
            ctx.require_branch(branch_id)
        allowed = [b for b in allowed if b in set(branch_ids)]
    return tenant_query(SaleReturn, ctx.tenant_id).where(
        SaleReturn.returned_at >= period.start_dt,
        SaleReturn.returned_at <= period.end_dt,
        SaleReturn.branch_id.in_(allowed),
    )


@dataclass(slots=True)
class ReturnsTotals:
    count: int = 0
    items: Decimal = ZERO
    value: Decimal = ZERO
    tax: Decimal = ZERO
    cost: Decimal = ZERO


def _returns_totals(
    db: Session, ctx: AuthContext, period: DateRange, branch_ids: list[uuid.UUID] | None
) -> ReturnsTotals:
    scope = _returns_scope(ctx, db, period, branch_ids).subquery()
    row = db.execute(
        select(
            func.count().label("count"),
            func.coalesce(func.sum(scope.c.total_amount), 0).label("value"),
            func.coalesce(func.sum(scope.c.tax_total), 0).label("tax"),
            func.coalesce(func.sum(scope.c.cost_total), 0).label("cost"),
        ).select_from(scope)
    ).one()
    items = db.execute(
        # Counted in the product's own unit: a carton of 24 is 24.
        select(
            func.coalesce(
                func.sum(SaleReturnLine.quantity * SaleReturnLine.units_per_pack), 0
            )
        )
        .select_from(SaleReturnLine)
        .join(scope, scope.c.id == SaleReturnLine.sale_return_id)
    ).scalar_one()
    return ReturnsTotals(
        count=int(row.count or 0),
        items=quantize_quantity(Decimal(items or 0)),
        value=Decimal(row.value or 0),
        tax=Decimal(row.tax or 0),
        cost=Decimal(row.cost or 0),
    )


@dataclass(slots=True)
class SalesSummary:
    period: DateRange
    currency: str
    sale_count: int
    items_sold: Decimal
    gross_sales: Decimal
    discounts: Decimal
    tax: Decimal
    #: What was sold, before returns.
    net_sales: Decimal
    cost_of_goods: Decimal | None
    gross_profit: Decimal | None
    #: Returns taken in the period, shown rather than quietly netted off, so
    #: the difference between what was sold and what was kept is readable.
    return_count: int = 0
    items_returned: Decimal = ZERO
    returns_value: Decimal = ZERO
    returns_tax: Decimal = ZERO
    returns_cost: Decimal | None = None
    #: What "profit" means here, stated on every report (PRD 15).
    profit_basis: str = (
        "net sales after returns, excluding tax, minus sale-time cost snapshots"
    )

    @property
    def net_after_returns(self) -> Decimal:
        return self.net_sales - self.returns_value

    def as_dict(self, *, include_cost: bool) -> dict:
        payload = {
            "period": self.period.as_dict(),
            "currency": self.currency,
            "sale_count": self.sale_count,
            "items_sold": str(self.items_sold),
            "gross_sales": str(self.gross_sales),
            "discounts": str(self.discounts),
            "tax": str(self.tax),
            "net_sales": str(self.net_sales),
            "return_count": self.return_count,
            "items_returned": str(self.items_returned),
            "returns_value": str(self.returns_value),
            "net_after_returns": str(self.net_after_returns),
        }
        if include_cost:
            payload["cost_of_goods"] = str(self.cost_of_goods or ZERO)
            payload["returns_cost"] = str(self.returns_cost or ZERO)
            payload["gross_profit"] = str(self.gross_profit or ZERO)
            payload["profit_basis"] = self.profit_basis
        return payload


def sales_summary(
    db: Session,
    ctx: AuthContext,
    period: DateRange,
    branch_ids: list[uuid.UUID] | None = None,
) -> SalesSummary:
    ctx.require(Permission.SALE_VIEW)
    scope = _sales_scope(ctx, db, period, branch_ids).subquery()
    row = db.execute(
        select(
            func.count().label("sale_count"),
            func.coalesce(func.sum(scope.c.subtotal), 0).label("gross"),
            func.coalesce(func.sum(scope.c.discount_total), 0).label("discounts"),
            func.coalesce(func.sum(scope.c.tax_total), 0).label("tax"),
            func.coalesce(func.sum(scope.c.total_amount), 0).label("net"),
            func.coalesce(func.sum(scope.c.cost_total), 0).label("cost"),
        ).select_from(scope)
    ).one()

    items = db.execute(
        # Counted in the product's own unit: a carton of 24 is 24.
        select(func.coalesce(func.sum(SaleLine.quantity * SaleLine.units_per_pack), 0))
        .select_from(SaleLine)
        .join(scope, scope.c.id == SaleLine.sale_id)
    ).scalar_one()

    net = Decimal(row.net or 0)
    tax = Decimal(row.tax or 0)
    cost = Decimal(row.cost or 0)
    has_cost = ctx.has(Permission.COST_VIEW)

    # Goods that came back are not revenue, and their cost was never incurred.
    # Both sides have to come out or profit is overstated twice over.
    returns = _returns_totals(db, ctx, period, branch_ids)

    return SalesSummary(
        period=period,
        currency=ctx.tenant.currency,
        sale_count=int(row.sale_count or 0),
        items_sold=quantize_quantity(Decimal(items or 0)),
        gross_sales=Decimal(row.gross or 0),
        discounts=Decimal(row.discounts or 0),
        tax=tax,
        net_sales=net,
        return_count=returns.count,
        items_returned=returns.items,
        returns_value=returns.value,
        returns_tax=returns.tax,
        returns_cost=returns.cost if has_cost else None,
        cost_of_goods=cost if has_cost else None,
        gross_profit=(
            (net - returns.value) - (tax - returns.tax) - (cost - returns.cost)
            if has_cost
            else None
        ),
    )


def sales_by_day(
    db: Session, ctx: AuthContext, period: DateRange, branch_ids: list[uuid.UUID] | None = None
) -> list[dict]:
    """Sales per calendar day, where the day is the business's, not the server's."""
    ctx.require(Permission.REPORT_SALES)
    scope = _sales_scope(ctx, db, period, branch_ids).subquery()
    rows = db.execute(select(scope.c.sold_at, scope.c.total_amount)).all()

    days: dict[date, list] = {}
    for sold_at, total in rows:
        day = local_date(sold_at, period.tz_name)
        bucket = days.setdefault(day, [0, ZERO])
        bucket[0] += 1
        bucket[1] += Decimal(total or 0)
    return [
        {"date": day.isoformat(), "sale_count": count, "total": str(total)}
        for day, (count, total) in sorted(days.items())
    ]


def sales_per_branch(
    db: Session, ctx: AuthContext, period: DateRange
) -> dict[uuid.UUID, tuple[int, Decimal]]:
    """How many sales each branch in sight made and for how much, before returns."""
    ctx.require(Permission.REPORT_SALES)
    scope = _sales_scope(ctx, db, period, None).subquery()
    rows = db.execute(
        select(scope.c.branch_id, func.count(), func.sum(scope.c.total_amount)).group_by(
            scope.c.branch_id
        )
    )
    return {branch_id: (count, quantize_money(Decimal(total))) for branch_id, count, total in rows}


def returned_in(db: Session, ctx: AuthContext, period: DateRange) -> tuple[int, Decimal]:
    """How often goods were brought back, and what they had been sold for."""
    ctx.require(Permission.REPORT_SALES)
    returns = _returns_totals(db, ctx, period, None)
    return returns.count, quantize_money(returns.value)


def sales_by_payment_method(
    db: Session, ctx: AuthContext, period: DateRange, branch_ids: list[uuid.UUID] | None = None
) -> list[dict]:
    ctx.require(Permission.REPORT_SALES)
    scope = _sales_scope(ctx, db, period, branch_ids).subquery()
    # Money in and money out are reported apart.  Adding a refund to the
    # method's takings would make a till that took 500 and gave 200 back read
    # as having taken 700, or 300, depending which way the signs fell.
    received = func.sum(
        case((Payment.direction == PaymentDirection.IN, Payment.amount), else_=0)
    )
    refunded = func.sum(
        case((Payment.direction == PaymentDirection.OUT, Payment.amount), else_=0)
    )
    rows = db.execute(
        select(
            Payment.method,
            func.count().label("count"),
            func.coalesce(received, 0).label("received"),
            func.coalesce(refunded, 0).label("refunded"),
        )
        .select_from(Payment)
        .join(scope, scope.c.id == Payment.sale_id)
        .where(Payment.is_reversed.is_(False))
        .group_by(Payment.method)
        .order_by(func.coalesce(received, 0).desc())
    )
    results = []
    for row in rows:
        taken = Decimal(row.received or 0)
        given = Decimal(row.refunded or 0)
        results.append(
            {
                "method": str(row.method),
                "count": int(row.count),
                "received": str(taken),
                "refunded": str(given),
                "total": str(taken - given),
            }
        )
    return results


def product_performance(
    db: Session,
    ctx: AuthContext,
    period: DateRange,
    *,
    branch_ids: list[uuid.UUID] | None = None,
    limit: int = 20,
) -> list[dict]:
    """Units and revenue per product.  A data view, not a "best product" claim."""
    ctx.require(Permission.REPORT_SALES)
    scope = _sales_scope(ctx, db, period, branch_ids).subquery()
    include_cost = ctx.has(Permission.COST_VIEW)

    rows = db.execute(
        select(
            Product.id,
            Product.name,
            func.coalesce(
                func.sum(SaleLine.quantity * SaleLine.units_per_pack), 0
            ).label("quantity"),
            func.coalesce(func.sum(SaleLine.line_total), 0).label("revenue"),
            func.coalesce(func.sum(SaleLine.tax_amount), 0).label("tax"),
            func.coalesce(
                func.sum(SaleLine.quantity * func.coalesce(SaleLine.unit_cost, 0)), 0
            ).label("cost"),
        )
        .select_from(SaleLine)
        .join(scope, scope.c.id == SaleLine.sale_id)
        .join(Product, Product.id == SaleLine.product_id)
        .group_by(Product.id, Product.name)
        .order_by(func.sum(SaleLine.line_total).desc())
        .limit(limit)
    )

    returned = _returns_by_product(db, ctx, period, branch_ids)
    nothing_back = ProductReturns()

    results = []
    for row in rows:
        back = returned.get(row.id, nothing_back)
        revenue = quantize_money(Decimal(row.revenue or 0))
        entry = {
            "product_id": str(row.id),
            "name": row.name,
            "quantity_sold": str(quantize_quantity(Decimal(row.quantity or 0))),
            "revenue": str(revenue),
            "quantity_returned": str(back.units),
            "returns_value": str(back.value),
            "net_revenue": str(revenue - back.value),
        }
        if include_cost:
            # quantity is Numeric(14,3) and unit_cost Numeric(14,2), so their
            # product carries five decimals on PostgreSQL.  Money is money:
            # quantize before it reaches a reader.
            cost = quantize_money(Decimal(row.cost or 0))
            tax = quantize_money(Decimal(row.tax or 0))
            entry["cost"] = str(cost)
            entry["returns_cost"] = str(back.cost)
            # The same sum as the sales summary, so the two always agree:
            # a line's total includes its tax, and tax is not the shop's money.
            entry["gross_profit"] = str(
                (revenue - back.value) - (tax - back.tax) - (cost - back.cost)
            )
        results.append(entry)
    return results


@dataclass(slots=True)
class ProductReturns:
    """What came back of one product in the period."""

    #: Counted in the product's own unit: a carton of 24 is 24.
    units: Decimal = ZERO
    #: What the customer got back, tax included.
    value: Decimal = ZERO
    tax: Decimal = ZERO
    cost: Decimal = ZERO


def _returns_by_product(
    db: Session,
    ctx: AuthContext,
    period: DateRange,
    branch_ids: list[uuid.UUID] | None,
) -> dict[uuid.UUID, ProductReturns]:
    scope = _returns_scope(ctx, db, period, branch_ids).subquery()
    rows = db.execute(
        select(
            SaleReturnLine.product_id,
            func.coalesce(
                func.sum(SaleReturnLine.quantity * SaleReturnLine.units_per_pack), 0
            ).label("units"),
            func.coalesce(func.sum(SaleReturnLine.line_total), 0).label("value"),
            func.coalesce(func.sum(SaleReturnLine.tax_amount), 0).label("tax"),
            func.coalesce(
                func.sum(
                    SaleReturnLine.quantity * func.coalesce(SaleReturnLine.unit_cost, 0)
                ),
                0,
            ).label("cost"),
        )
        .select_from(SaleReturnLine)
        .join(scope, scope.c.id == SaleReturnLine.sale_return_id)
        .group_by(SaleReturnLine.product_id)
    )
    return {
        row.product_id: ProductReturns(
            units=quantize_quantity(Decimal(row.units or 0)),
            value=quantize_money(Decimal(row.value or 0)),
            tax=quantize_money(Decimal(row.tax or 0)),
            cost=quantize_money(Decimal(row.cost or 0)),
        )
        for row in rows
    }


def category_performance(
    db: Session, ctx: AuthContext, period: DateRange, branch_ids: list[uuid.UUID] | None = None
) -> list[dict]:
    ctx.require(Permission.REPORT_SALES)
    scope = _sales_scope(ctx, db, period, branch_ids).subquery()
    rows = db.execute(
        select(
            func.coalesce(Category.name, "Uncategorised").label("category"),
            func.coalesce(
                func.sum(SaleLine.quantity * SaleLine.units_per_pack), 0
            ).label("quantity"),
            func.coalesce(func.sum(SaleLine.line_total), 0).label("revenue"),
        )
        .select_from(SaleLine)
        .join(scope, scope.c.id == SaleLine.sale_id)
        .join(Product, Product.id == SaleLine.product_id)
        .join(Category, Category.id == Product.category_id, isouter=True)
        .group_by(Category.name)
        .order_by(func.sum(SaleLine.line_total).desc())
    )
    return [
        {
            "category": row.category,
            "quantity_sold": str(quantize_quantity(Decimal(row.quantity or 0))),
            "revenue": str(Decimal(row.revenue or 0)),
        }
        for row in rows
    ]


def salesperson_performance(
    db: Session, ctx: AuthContext, period: DateRange, branch_ids: list[uuid.UUID] | None = None
) -> list[dict]:
    ctx.require(Permission.REPORT_SALES)
    scope = _sales_scope(ctx, db, period, branch_ids).subquery()
    rows = db.execute(
        select(
            User.id,
            User.full_name,
            func.count().label("sale_count"),
            func.coalesce(func.sum(scope.c.total_amount), 0).label("total"),
        )
        .select_from(scope)
        .join(User, User.id == scope.c.salesperson_id)
        .group_by(User.id, User.full_name)
        .order_by(func.sum(scope.c.total_amount).desc())
    )
    return [
        {
            "user_id": str(row.id),
            "name": row.full_name,
            "sale_count": int(row.sale_count),
            "total_sales": str(Decimal(row.total or 0)),
            "period": period.as_dict(),
        }
        for row in rows
    ]


def branch_comparison(
    db: Session, ctx: AuthContext, period: DateRange
) -> list[dict]:
    """Per-branch figures for branches this user may see (PRD 15)."""
    ctx.require(Permission.REPORT_BRANCH_COMPARE)
    allowed = ctx.visible_branch_ids(db)
    if not allowed:
        raise PermissionDenied("You do not have access to any branch")

    scope = _sales_scope(ctx, db, period, None).subquery()
    include_cost = ctx.has(Permission.COST_VIEW)
    rows = db.execute(
        select(
            Branch.id,
            Branch.name,
            func.count(scope.c.id).label("sale_count"),
            func.coalesce(func.sum(scope.c.total_amount), 0).label("total"),
            func.coalesce(func.sum(scope.c.tax_total), 0).label("tax"),
            func.coalesce(func.sum(scope.c.cost_total), 0).label("cost"),
        )
        .select_from(Branch)
        .join(scope, scope.c.branch_id == Branch.id, isouter=True)
        .where(Branch.tenant_id == ctx.tenant_id, Branch.id.in_(allowed))
        .group_by(Branch.id, Branch.name)
        .order_by(Branch.name)
    )
    returned = _returns_by_branch(db, ctx, period)
    nothing_back = ReturnsTotals()

    results = []
    for row in rows:
        back = returned.get(row.id, nothing_back)
        total = Decimal(row.total or 0)
        entry = {
            "branch_id": str(row.id),
            "branch_name": row.name,
            "sale_count": int(row.sale_count or 0),
            # What was sold, before returns - as the summary's net sales.
            "total_sales": str(total),
            "returns_value": str(back.value),
            "net_after_returns": str(total - back.value),
            "period": period.as_dict(),
            "currency": ctx.tenant.currency,
        }
        if include_cost:
            # The same sum as the sales summary, so the branches add up to it.
            entry["gross_profit"] = str(
                (total - back.value)
                - (Decimal(row.tax or 0) - back.tax)
                - (Decimal(row.cost or 0) - back.cost)
            )
        results.append(entry)
    return results


def _returns_by_branch(
    db: Session, ctx: AuthContext, period: DateRange
) -> dict[uuid.UUID, ReturnsTotals]:
    """What came back in the period, filed under the branch that took it back."""
    scope = _returns_scope(ctx, db, period, None).subquery()
    rows = db.execute(
        select(
            scope.c.branch_id,
            func.count().label("count"),
            func.coalesce(func.sum(scope.c.total_amount), 0).label("value"),
            func.coalesce(func.sum(scope.c.tax_total), 0).label("tax"),
            func.coalesce(func.sum(scope.c.cost_total), 0).label("cost"),
        ).group_by(scope.c.branch_id)
    )
    return {
        row.branch_id: ReturnsTotals(
            count=int(row.count or 0),
            value=Decimal(row.value or 0),
            tax=Decimal(row.tax or 0),
            cost=Decimal(row.cost or 0),
        )
        for row in rows
    }


@dataclass(slots=True)
class InventoryValuation:
    total_quantity: Decimal
    value_at_cost: Decimal | None
    potential_sales_value: Decimal | None
    product_count: int
    basis: str = "average landed cost where known, otherwise entered purchase cost"


def inventory_valuation(
    db: Session, ctx: AuthContext, branch_ids: list[uuid.UUID] | None = None
) -> InventoryValuation:
    ctx.require(Permission.REPORT_INVENTORY)
    allowed = ctx.visible_branch_ids(db)
    if branch_ids:
        for branch_id in branch_ids:
            ctx.require_branch(branch_id)
        allowed = [b for b in allowed if b in set(branch_ids)]

    rows = db.execute(
        select(
            StockBalance.quantity,
            ProductVariant.average_cost,
            ProductVariant.purchase_price,
            ProductVariant.transport_cost,
            ProductVariant.other_costs,
            ProductVariant.selling_price,
            StockBalance.product_id,
        )
        .join(ProductVariant, ProductVariant.id == StockBalance.variant_id)
        .where(StockBalance.tenant_id == ctx.tenant_id, StockBalance.branch_id.in_(allowed))
    ).all()

    total_quantity = ZERO
    value_at_cost = ZERO
    potential = ZERO
    products: set[uuid.UUID] = set()
    for row in rows:
        quantity = Decimal(row.quantity or 0)
        total_quantity += quantity
        products.add(row.product_id)
        cost = row.average_cost
        if cost is None and row.purchase_price is not None:
            cost = (
                Decimal(row.purchase_price)
                + Decimal(row.transport_cost or 0)
                + Decimal(row.other_costs or 0)
            )
        if cost is not None:
            value_at_cost += Decimal(cost) * quantity
        if row.selling_price is not None:
            potential += Decimal(row.selling_price) * quantity

    include_cost = ctx.has(Permission.COST_VIEW)
    return InventoryValuation(
        total_quantity=total_quantity,
        value_at_cost=value_at_cost if include_cost else None,
        potential_sales_value=potential,
        product_count=len(products),
    )


@dataclass(slots=True)
class CreditSummary:
    kind: CreditKind
    currency: str
    total_outstanding: Decimal
    due_today: Decimal
    due_within_7_days: Decimal
    overdue: Decimal
    no_due_date: Decimal
    transaction_count: int
    #: How many different customers (or suppliers) those balances belong
    #: to.  Three unpaid sales to one customer are one person to chase, and
    #: a card that counts balances cannot say "from 5 customers" honestly.
    party_count: int = 0

    def as_dict(self) -> dict:
        return {
            "kind": str(self.kind),
            "currency": self.currency,
            "total_outstanding": str(self.total_outstanding),
            "due_today": str(self.due_today),
            "due_within_7_days": str(self.due_within_7_days),
            "overdue": str(self.overdue),
            "no_due_date": str(self.no_due_date),
            "transaction_count": self.transaction_count,
            "party_count": self.party_count,
        }


def credit_summary(
    db: Session,
    ctx: AuthContext,
    kind: CreditKind,
    *,
    today: date | None = None,
    branch_ids: list[uuid.UUID] | None = None,
) -> CreditSummary:
    """Summary cards for receivables or payables (PRD 11.5)."""
    ctx.require(Permission.CREDIT_VIEW)
    today = today or local_today(ctx.tenant.timezone)
    allowed = ctx.visible_branch_ids(db)
    if branch_ids:
        for branch_id in branch_ids:
            ctx.require_branch(branch_id)
        allowed = [b for b in allowed if b in set(branch_ids)]

    rows = db.execute(
        tenant_query(CreditTransaction, ctx.tenant_id).where(
            CreditTransaction.kind == kind,
            CreditTransaction.cancelled_at.is_(None),
            CreditTransaction.status != CreditStatus.PAID,
            in_branches(CreditTransaction.branch_id, allowed),
        )
    ).scalars().all()

    total = due_today = due_soon = overdue = no_due = ZERO
    horizon = today + timedelta(days=7)
    count = 0
    parties: set[uuid.UUID] = set()
    for transaction in rows:
        balance = transaction.balance
        if balance <= ZERO:
            continue
        count += 1
        party = (
            transaction.customer_id
            if kind == CreditKind.RECEIVABLE
            else transaction.supplier_id
        )
        if party is not None:
            parties.add(party)
        total += balance
        if transaction.due_date is None:
            no_due += balance
        elif transaction.due_date < today:
            overdue += balance
        elif transaction.due_date == today:
            due_today += balance
            due_soon += balance
        elif transaction.due_date <= horizon:
            due_soon += balance

    return CreditSummary(
        kind=kind,
        currency=ctx.tenant.currency,
        total_outstanding=total,
        due_today=due_today,
        due_within_7_days=due_soon,
        overdue=overdue,
        no_due_date=no_due,
        transaction_count=count,
        party_count=len(parties),
    )


def credit_aging(
    db: Session, ctx: AuthContext, kind: CreditKind, *, today: date | None = None
) -> list[dict]:
    """Aging buckets by days past due (PRD 15)."""
    ctx.require(Permission.REPORT_CREDIT)
    today = today or local_today(ctx.tenant.timezone)
    buckets = {
        "not_due": ZERO,
        "no_due_date": ZERO,
        "1_30": ZERO,
        "31_60": ZERO,
        "61_90": ZERO,
        "over_90": ZERO,
    }
    allowed = ctx.visible_branch_ids(db)
    # Paid debts are left where they are, as the summary cards leave them: a
    # shop's paid debts only ever grow, and each one read here brings its
    # payments with it.
    rows = db.execute(
        tenant_query(CreditTransaction, ctx.tenant_id).where(
            CreditTransaction.kind == kind,
            CreditTransaction.cancelled_at.is_(None),
            CreditTransaction.status != CreditStatus.PAID,
            in_branches(CreditTransaction.branch_id, allowed),
        )
    ).scalars()
    for transaction in rows:
        balance = transaction.balance
        if balance <= ZERO:
            continue
        if transaction.due_date is None:
            buckets["no_due_date"] += balance
        elif transaction.due_date >= today:
            buckets["not_due"] += balance
        else:
            days = (today - transaction.due_date).days
            if days <= 30:
                buckets["1_30"] += balance
            elif days <= 60:
                buckets["31_60"] += balance
            elif days <= 90:
                buckets["61_90"] += balance
            else:
                buckets["over_90"] += balance
    return [
        {"bucket": name, "amount": str(amount), "as_of": today.isoformat()}
        for name, amount in buckets.items()
    ]


@dataclass(slots=True)
class Dashboard:
    today: SalesSummary
    low_stock: list[dict] = field(default_factory=list)
    receivables: dict | None = None
    payables: dict | None = None
    setup: list[dict] = field(default_factory=list)
    branch_summary: list[dict] = field(default_factory=list)


def home_dashboard(db: Session, ctx: AuthContext, *, today: date | None = None) -> dict:
    """The home screen: today's sales, alerts and what the user may see (PRD 15)."""
    tz_name = ctx.tenant.timezone
    today = today or local_today(tz_name)
    period = DateRange(today, today, tz_name)
    payload: dict = {
        "date": today.isoformat(),
        "timezone": tz_name,
        "currency": ctx.tenant.currency,
    }

    if ctx.has(Permission.SALE_VIEW):
        summary = sales_summary(db, ctx, period)
        payload["today"] = summary.as_dict(include_cost=ctx.has(Permission.COST_VIEW))

    if ctx.has(Permission.STOCK_VIEW):
        from app.services import spot_check
        from app.services.inventory import branches_awaiting_opening_stock, low_stock_items

        # A branch nobody has counted yet is the reminder that greets whoever
        # first signs in to it (PRD 6).
        payload["stock_setup"] = [
            {
                "branch_id": str(branch.branch_id),
                "branch_name": branch.branch_name,
                "product_count": branch.product_count,
            }
            for branch in branches_awaiting_opening_stock(db, ctx)
        ]
        # The day's few goods that this person still has to count.
        payload["to_count"] = spot_check.waiting(db, ctx, today)

        items = low_stock_items(db, ctx.tenant_id, ctx.visible_branch_ids(db))
        payload["low_stock_count"] = len(items)
        payload["low_stock"] = [
            {
                "product_id": str(item.product_id),
                "variant_id": str(item.variant_id),
                "name": item.name,
                "branch_id": str(item.branch_id),
                "branch_name": item.branch_name,
                "quantity": str(item.quantity),
                "severity": item.severity,
            }
            for item in items[:10]
        ]

    # Goods that were bought dearer and still sell for the old price.
    from app.services import price_warning

    prices = price_warning.waiting(db, ctx)
    if prices is not None:
        payload["prices"] = prices

    if ctx.has(Permission.CREDIT_VIEW):
        payload["receivables"] = credit_summary(
            db, ctx, CreditKind.RECEIVABLE, today=today
        ).as_dict()
        if ctx.has(Permission.PURCHASE_VIEW):
            payload["payables"] = credit_summary(
                db, ctx, CreditKind.PAYABLE, today=today
            ).as_dict()

    if ctx.has(Permission.REPORT_BRANCH_COMPARE):
        payload["branches"] = branch_comparison(db, ctx, period)

    if ctx.has(Permission.BUSINESS_MANAGE):
        from app.services.onboarding import setup_progress

        steps = setup_progress(db, ctx)
        payload["setup"] = [step.as_dict() for step in steps]
        payload["setup_complete"] = all(s.done for s in steps)

    return payload
