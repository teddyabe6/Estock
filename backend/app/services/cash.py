"""End of the day: the money by each way it came and went, and the drawer.

For one day and one branch — or every branch the person sees — each way of
paying gets what was taken at the till, what was paid back on debts, and
what went out: refunds, suppliers, expenses.  The money of a voided sale is
a refund on the day it was voided.  Cash is what is in a drawer,
so what should be in it is the cash in, less the cash out, on top of what
was in it that morning.  Somebody counts what is there; the count and the
difference are kept (``models/cash.CashCount``).
"""

from __future__ import annotations

import uuid
from dataclasses import dataclass, field
from datetime import date
from decimal import Decimal

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.audit import AuditAction, record_audit
from app.core.clock import day_end, day_start, local_today
from app.core.db import utcnow
from app.core.errors import ValidationError
from app.core.permissions import Permission
from app.core.tenancy import AuthContext, get_tenant_object
from app.models.access import User
from app.models.cash import CashCount
from app.models.expenses import Expense, ExpenseStatus
from app.models.organisation import Branch
from app.models.sales import Payment, PaymentDirection, PaymentMethod, Sale, SaleStatus
from app.services.pricing import quantize_money

ZERO = Decimal("0.00")
#: What each way of paying is split into, in the order a person reads them.
PARTS = ("sales", "debts", "refunds", "suppliers", "expenses")
INCOMING = ("sales", "debts")


@dataclass(slots=True)
class _Way:
    amounts: dict[str, Decimal] = field(default_factory=lambda: dict.fromkeys(PARTS, ZERO))

    def add(self, part: str, amount: Decimal) -> None:
        self.amounts[part] = quantize_money(self.amounts[part] + Decimal(amount))

    @property
    def money_in(self) -> Decimal:
        return quantize_money(sum((self.amounts[part] for part in INCOMING), ZERO))

    @property
    def money_out(self) -> Decimal:
        return quantize_money(
            sum((amount for part, amount in self.amounts.items() if part not in INCOMING), ZERO)
        )

    def as_dict(self, method: str) -> dict:
        return {
            "method": method,
            **{part: str(amount) for part, amount in self.amounts.items()},
            "money_in": str(self.money_in),
            "money_out": str(self.money_out),
            "net": str(quantize_money(self.money_in - self.money_out)),
        }


def _part(payment, sold_at) -> str:
    """Which of the day's parts a payment is."""
    if payment.direction == PaymentDirection.IN:
        # Taken at the till with its sale, on the sale's own moment; a debt
        # paid back later carries the sale too, but not its moment.
        if payment.credit_transaction_id is not None and (
            payment.sale_id is None or sold_at is None or payment.paid_at != sold_at
        ):
            return "debts"
        return "sales"
    if payment.sale_id is not None and payment.purchase_id is None:
        return "refunds"
    return "suppliers"


def _branches(db: Session, ctx: AuthContext, branch_id: uuid.UUID | None) -> list[Branch]:
    if branch_id is not None:
        branch = get_tenant_object(db, Branch, branch_id, ctx.tenant_id, label="Branch")
        ctx.require_branch(branch.id)
        return [branch]
    ids = ctx.visible_branch_ids(db)
    if not ids:
        return []
    return list(
        db.execute(
            select(Branch)
            .where(Branch.tenant_id == ctx.tenant_id, Branch.id.in_(ids))
            .order_by(Branch.is_default.desc(), Branch.name)
        ).scalars()
    )


def day_money(db: Session, ctx: AuthContext, day: date, branch_id: uuid.UUID | None) -> dict:
    """The day's money, by way of paying, for one branch or every one in sight."""
    ctx.require(Permission.REPORT_SALES)
    branches = _branches(db, ctx, branch_id)
    ids = [branch.id for branch in branches]
    tz_name = ctx.tenant.timezone
    start, end = day_start(day, tz_name), day_end(day, tz_name)

    ways: dict[str, _Way] = {PaymentMethod.CASH.value: _Way()}
    if ids:
        payments = db.execute(
            select(Payment, Sale.sold_at)
            .outerjoin(Sale, Sale.id == Payment.sale_id)
            .where(
                Payment.tenant_id == ctx.tenant_id,
                Payment.is_reversed.is_(False),
                Payment.paid_at >= start,
                Payment.paid_at <= end,
                Payment.branch_id.in_(ids),
            )
        ).all()
        for payment, sold_at in payments:
            method = str(payment.method)
            ways.setdefault(method, _Way()).add(_part(payment, sold_at), payment.amount)

        # A sale that was voided gave its money back, on the day it was voided.
        given_back = db.execute(
            select(Payment.method, func.sum(Payment.amount))
            .join(Sale, Sale.id == Payment.sale_id)
            .where(
                Payment.tenant_id == ctx.tenant_id,
                Payment.direction == PaymentDirection.IN,
                Payment.is_reversed.is_(False),
                Payment.branch_id.in_(ids),
                Sale.status == SaleStatus.VOIDED,
                Sale.voided_at >= start,
                Sale.voided_at <= end,
            )
            .group_by(Payment.method)
        ).all()
        for method, amount in given_back:
            ways.setdefault(str(method), _Way()).add("refunds", amount or ZERO)

        spent = db.execute(
            select(Expense.payment_method, func.sum(Expense.amount))
            .where(
                Expense.tenant_id == ctx.tenant_id,
                Expense.status != ExpenseStatus.VOIDED,
                Expense.spent_on == day,
                Expense.branch_id.in_(ids),
            )
            .group_by(Expense.payment_method)
        ).all()
        for method, amount in spent:
            ways.setdefault(str(method), _Way()).add("expenses", amount or ZERO)

    cash = ways[PaymentMethod.CASH.value]
    total = _Way()
    for way in ways.values():
        for part, amount in way.amounts.items():
            total.add(part, amount)

    one = branches[0] if len(branches) == 1 else None
    count = None
    usual_float = ZERO
    if one is not None:
        found = db.execute(
            select(CashCount).where(
                CashCount.tenant_id == ctx.tenant_id,
                CashCount.branch_id == one.id,
                CashCount.day == day,
            )
        ).scalar_one_or_none()
        if found is not None:
            count = _count_out(db, found)
        # The change a drawer starts the day with is the same most days.
        last = db.execute(
            select(CashCount.opening_float)
            .where(
                CashCount.tenant_id == ctx.tenant_id,
                CashCount.branch_id == one.id,
                CashCount.day <= day,
            )
            .order_by(CashCount.day.desc())
            .limit(1)
        ).scalar_one_or_none()
        usual_float = Decimal(last) if last is not None else ZERO

    order = [method.value for method in PaymentMethod]
    return {
        "day": day.isoformat(),
        "today": local_today(tz_name).isoformat(),
        "currency": ctx.tenant.currency,
        "branch_id": str(one.id) if one is not None else None,
        "branch_name": one.name if one is not None else None,
        "branches": [{"id": str(branch.id), "name": branch.name} for branch in branches]
        if branch_id is None
        else None,
        "methods": [
            ways[method].as_dict(method)
            for method in sorted(
                ways,
                key=lambda name: (
                    name != PaymentMethod.CASH.value,
                    order.index(name) if name in order else len(order),
                ),
            )
        ],
        "totals": total.as_dict("all"),
        "cash_in": str(cash.money_in),
        "cash_out": str(cash.money_out),
        "usual_float": str(quantize_money(usual_float)),
        "count": count,
    }


def _count_out(db: Session, count: CashCount) -> dict:
    who = db.get(User, count.created_by_id) if count.created_by_id else None
    return {
        "opening_float": str(count.opening_float),
        "cash_in": str(count.cash_in),
        "cash_out": str(count.cash_out),
        "expected": str(count.expected),
        "counted": str(count.counted),
        "difference": str(count.difference),
        "note": count.note,
        "counted_by_name": who.full_name if who is not None else None,
        "counted_at": count.counted_at.isoformat(),
    }


def count_drawer(
    db: Session,
    ctx: AuthContext,
    *,
    day: date,
    branch_id: uuid.UUID,
    opening_float: Decimal,
    counted: Decimal,
    note: str | None = None,
) -> dict:
    """Keep what was counted in one branch's drawer, against what should be there."""
    ctx.require(Permission.REPORT_SALES)
    if day > local_today(ctx.tenant.timezone):
        raise ValidationError("A day that has not come yet cannot be counted.")
    opening_float = quantize_money(Decimal(opening_float))
    counted = quantize_money(Decimal(counted))
    if opening_float < 0 or counted < 0:
        raise ValidationError("Money in a drawer cannot be less than nothing.")

    money = day_money(db, ctx, day, branch_id)
    cash_in, cash_out = Decimal(money["cash_in"]), Decimal(money["cash_out"])
    expected = quantize_money(opening_float + cash_in - cash_out)
    difference = quantize_money(counted - expected)

    count = db.execute(
        select(CashCount).where(
            CashCount.tenant_id == ctx.tenant_id,
            CashCount.branch_id == branch_id,
            CashCount.day == day,
        )
    ).scalar_one_or_none()
    if count is None:
        count = CashCount(tenant_id=ctx.tenant_id, branch_id=branch_id, day=day)
        db.add(count)
    count.opening_float = opening_float
    count.cash_in = cash_in
    count.cash_out = cash_out
    count.expected = expected
    count.counted = counted
    count.difference = difference
    count.note = (note or "").strip() or None
    count.counted_at = utcnow()
    count.created_by_id = ctx.user_id
    db.flush()

    record_audit(
        db,
        action=AuditAction.CASH_COUNTED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="cash_count",
        entity_id=count.id,
        summary=(
            f"Drawer of {money['branch_name']} counted for {day.isoformat()}: "
            f"{counted} against {expected} {ctx.tenant.currency}"
        ),
        payload={
            "branch_id": str(branch_id),
            "day": day.isoformat(),
            "opening_float": str(opening_float),
            "expected": str(expected),
            "counted": str(counted),
            "difference": str(difference),
        },
    )
    return day_money(db, ctx, day, branch_id)
