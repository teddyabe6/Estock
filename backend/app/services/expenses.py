"""Money spent that bought no stock: on what, by whom, from which branch.

Anybody who pays for something writes it down; the owner, and a manager for
their branches, sees every one and the totals by what the money went on.
Someone without that view sees only what they wrote down themselves.

A mistake is cancelled with a reason rather than edited or deleted, so the
record of what was said, and who took it back, stays.
"""

from __future__ import annotations

import uuid
from dataclasses import dataclass
from datetime import date, timedelta
from decimal import Decimal

from sqlalchemy import Select, func, or_, select
from sqlalchemy.orm import Session

from app.core.audit import AuditAction, record_audit
from app.core.clock import local_today
from app.core.db import supports_row_locks, utcnow
from app.core.errors import ConflictError, NotFoundError, ValidationError
from app.core.permissions import Permission
from app.core.tenancy import AuthContext, resolve_branch, tenant_query
from app.models.access import TenantMembership, User
from app.models.expenses import Expense, ExpenseCategory, ExpenseStatus
from app.models.organisation import Branch
from app.models.sales import PaymentMethod
from app.services.numbering import next_number
from app.services.pricing import quantize_money

ZERO = Decimal("0.00")

#: How far back an expense may be dated.  Far enough to catch up on last
#: year's rent; near enough that a slip of the year is caught.
OLDEST = timedelta(days=366)


@dataclass(slots=True)
class ExpenseInput:
    category: ExpenseCategory
    amount: Decimal
    #: The shop's calendar day it was spent; today when not given.
    spent_on: date | None = None
    branch_id: uuid.UUID | None = None
    payment_method: PaymentMethod = PaymentMethod.CASH
    paid_to: str | None = None
    note: str | None = None
    idempotency_key: str | None = None


def _clean(text: str | None) -> str | None:
    text = (text or "").strip()
    return text or None


def record_expense(db: Session, ctx: AuthContext, data: ExpenseInput) -> Expense:
    """Write down money spent.  Saved twice with one key, it is recorded once."""
    ctx.require(Permission.EXPENSE_CREATE)

    if data.idempotency_key:
        existing = db.execute(
            visible_expenses(db, ctx).where(Expense.idempotency_key == data.idempotency_key)
        ).scalar_one_or_none()
        if existing is not None:
            return existing

    amount = quantize_money(Decimal(data.amount))
    if amount <= ZERO:
        raise ValidationError("An expense must be more than zero")
    if data.payment_method == PaymentMethod.CREDIT_NOTE:
        # A credit note is the shop's own promise to a customer, not money.
        raise ValidationError("An expense is paid in money: cash, bank or mobile money")

    today = local_today(ctx.tenant.timezone)
    spent_on = data.spent_on or today
    if spent_on > today:
        raise ValidationError("An expense cannot be dated after today")
    if spent_on < today - OLDEST:
        raise ValidationError("An expense can be dated at most one year back")

    paid_to = _clean(data.paid_to)
    note = _clean(data.note)
    if data.category == ExpenseCategory.OTHER and not (paid_to or note):
        # "Other" with nothing written tells the owner nothing.
        raise ValidationError("Write what this expense was for")

    branch = resolve_branch(db, ctx, data.branch_id)
    expense = Expense(
        tenant_id=ctx.tenant_id,
        number=next_number(db, Expense, ctx.tenant_id, "expense"),
        branch_id=branch.id,
        category=data.category,
        amount=amount,
        currency=ctx.tenant.currency,
        spent_on=spent_on,
        payment_method=data.payment_method,
        paid_to=paid_to,
        note=note,
        status=ExpenseStatus.RECORDED,
        idempotency_key=data.idempotency_key,
        created_by_id=ctx.user_id,
    )
    db.add(expense)
    db.flush()

    record_audit(
        db,
        action=AuditAction.EXPENSE_RECORDED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="expense",
        entity_id=expense.id,
        summary=f"Recorded {expense.number}: {amount} {expense.currency} for {data.category}",
        payload={
            "branch_id": str(branch.id),
            "category": str(data.category),
            "amount": str(amount),
            "spent_on": spent_on.isoformat(),
            "method": str(data.payment_method),
        },
    )
    return expense


def visible_expenses(db: Session, ctx: AuthContext) -> Select[tuple[Expense]]:
    """The expenses this person may read.

    Every one in their branches with ``expense:view``; otherwise only those
    they wrote down themselves, so they can check what they entered.
    """
    stmt = tenant_query(Expense, ctx.tenant_id)
    if ctx.has(Permission.EXPENSE_VIEW):
        return stmt.where(Expense.branch_id.in_(ctx.visible_branch_ids(db)))
    # Without the view, what they wrote down themselves; without the right to
    # write any down either, this refuses.
    ctx.require(Permission.EXPENSE_CREATE)
    return stmt.where(Expense.created_by_id == ctx.user_id)


def get_expense(
    db: Session, ctx: AuthContext, expense_id: uuid.UUID, *, for_update: bool = False
) -> Expense:
    """One expense this person may read.  One they may not is *not found*."""
    stmt = visible_expenses(db, ctx).where(Expense.id == expense_id)
    if for_update and supports_row_locks(db):
        stmt = stmt.with_for_update(of=Expense).execution_options(populate_existing=True)
    expense = db.execute(stmt).scalar_one_or_none()
    if expense is None:
        raise NotFoundError("Expense not found")
    return expense


def void_expense(
    db: Session, ctx: AuthContext, expense_id: uuid.UUID, reason: str
) -> Expense:
    """Cancel an expense recorded by mistake.  It stays, marked, out of every total.

    Whoever wrote it down may cancel it, and so may anyone who sees every
    expense in its branch: exactly the people :func:`visible_expenses` shows
    it to.
    """
    expense = get_expense(db, ctx, expense_id, for_update=True)
    if expense.status == ExpenseStatus.VOIDED:
        raise ConflictError("This expense is already cancelled")
    reason = (reason or "").strip()
    if len(reason) < 3:
        raise ValidationError("Write why this expense is cancelled")

    expense.status = ExpenseStatus.VOIDED
    expense.voided_at = utcnow()
    expense.voided_by_id = ctx.user_id
    expense.void_reason = reason
    db.flush()

    record_audit(
        db,
        action=AuditAction.EXPENSE_VOIDED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="expense",
        entity_id=expense.id,
        summary=f"Cancelled {expense.number}: {reason}",
        payload={"amount": str(expense.amount), "reason": reason},
    )
    return expense


def search(stmt: Select, q: str | None) -> Select:
    """Narrow to expenses whose number, payee or note contains ``q``."""
    if not q or not q.strip():
        return stmt
    needle = f"%{q.strip().lower()}%"
    return stmt.where(
        or_(
            func.lower(Expense.number).like(needle),
            func.lower(Expense.paid_to).like(needle),
            func.lower(Expense.note).like(needle),
        )
    )


def people_names(db: Session, ctx: AuthContext, ids: set[uuid.UUID | None]) -> dict:
    """Names of the people with these ids, in one query.

    Only people who belong to this business: the join makes sure no other
    account's name is ever read.
    """
    wanted = {i for i in ids if i is not None}
    if not wanted:
        return {}
    return {
        row.id: row.full_name
        for row in db.execute(
            select(User.id, User.full_name)
            .join(TenantMembership, TenantMembership.user_id == User.id)
            .where(TenantMembership.tenant_id == ctx.tenant_id, User.id.in_(wanted))
        )
    }


def branch_names(db: Session, ctx: AuthContext, ids: set[uuid.UUID | None]) -> dict:
    wanted = {i for i in ids if i is not None}
    if not wanted:
        return {}
    return {
        row.id: row.name
        for row in db.execute(
            select(Branch.id, Branch.name).where(
                Branch.tenant_id == ctx.tenant_id, Branch.id.in_(wanted)
            )
        )
    }


def _in_period(
    db: Session,
    ctx: AuthContext,
    start: date,
    end: date,
    branch_ids: list[uuid.UUID] | None,
) -> Select:
    """Recorded (not cancelled) expenses spent in the period, in branches the
    reader may see."""
    ctx.require(Permission.EXPENSE_VIEW)
    allowed = ctx.visible_branch_ids(db)
    if branch_ids:
        for branch_id in branch_ids:
            ctx.require_branch(branch_id)
        allowed = [b for b in allowed if b in set(branch_ids)]
    return tenant_query(Expense, ctx.tenant_id).where(
        Expense.status == ExpenseStatus.RECORDED,
        Expense.spent_on >= start,
        Expense.spent_on <= end,
        Expense.branch_id.in_(allowed),
    )


def expense_total(
    db: Session,
    ctx: AuthContext,
    start: date,
    end: date,
    branch_ids: list[uuid.UUID] | None = None,
) -> Decimal:
    scope = _in_period(db, ctx, start, end, branch_ids).subquery()
    total = db.execute(select(func.coalesce(func.sum(scope.c.amount), 0))).scalar_one()
    return quantize_money(Decimal(total or 0))


def expense_summary(
    db: Session,
    ctx: AuthContext,
    start: date,
    end: date,
    branch_ids: list[uuid.UUID] | None = None,
) -> dict:
    """Where the money went in the period: by what, by branch, by person, by how paid."""
    scope = _in_period(db, ctx, start, end, branch_ids).subquery()

    def grouped(column) -> list:
        total = func.coalesce(func.sum(scope.c.amount), 0)
        return list(
            db.execute(
                select(column, func.count().label("count"), total.label("total"))
                .select_from(scope)
                .group_by(column)
                .order_by(total.desc())
            )
        )

    overall = db.execute(
        select(func.count(), func.coalesce(func.sum(scope.c.amount), 0)).select_from(scope)
    ).one()

    by_branch = grouped(scope.c.branch_id)
    by_person = grouped(scope.c.created_by_id)
    branches = branch_names(db, ctx, {row[0] for row in by_branch})
    people = people_names(db, ctx, {row[0] for row in by_person})

    def money(value) -> str:
        return str(quantize_money(Decimal(value or 0)))

    return {
        "currency": ctx.tenant.currency,
        "count": int(overall[0] or 0),
        "total": money(overall[1]),
        "by_category": [
            {"category": str(row[0]), "count": int(row.count), "total": money(row.total)}
            for row in grouped(scope.c.category)
        ],
        "by_branch": [
            {
                "branch_id": str(row[0]),
                "branch_name": branches.get(row[0]),
                "count": int(row.count),
                "total": money(row.total),
            }
            for row in by_branch
        ],
        "by_person": [
            {
                "user_id": str(row[0]) if row[0] else None,
                "name": people.get(row[0]),
                "count": int(row.count),
                "total": money(row.total),
            }
            for row in by_person
        ],
        "by_payment_method": [
            {"method": str(row[0]), "count": int(row.count), "total": money(row.total)}
            for row in grouped(scope.c.payment_method)
        ],
    }
