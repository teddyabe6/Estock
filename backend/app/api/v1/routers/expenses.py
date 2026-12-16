"""Expenses: money spent that bought no stock — rent, wages, transport, tea."""

from __future__ import annotations

import uuid
from datetime import date

from fastapi import APIRouter, Query, status
from sqlalchemy import case, func, select

from app.core.deps import Ctx, DbSession, WritableCtx
from app.core.tenancy import AuthContext
from app.models.expenses import Expense, ExpenseCategory, ExpenseStatus
from app.schemas.operations import ExpenseIn, ExpenseOut, ExpensePage, VoidExpenseIn
from app.services import expenses as service
from app.services.pricing import quantize_money

router = APIRouter(prefix="/expenses", tags=["expenses"])


def _out(db: DbSession, ctx: AuthContext, expenses: list[Expense]) -> list[ExpenseOut]:
    """These expenses with their branch and people named, in two queries."""
    people = service.people_names(
        db,
        ctx,
        {e.created_by_id for e in expenses} | {e.voided_by_id for e in expenses},
    )
    branches = service.branch_names(db, ctx, {e.branch_id for e in expenses})
    return [
        ExpenseOut(
            id=e.id,
            number=e.number,
            branch_id=e.branch_id,
            branch_name=branches.get(e.branch_id),
            category=str(e.category),
            amount=e.amount,
            currency=e.currency,
            spent_on=e.spent_on,
            payment_method=str(e.payment_method),
            paid_to=e.paid_to,
            note=e.note,
            status=str(e.status),
            recorded_by_id=e.created_by_id,
            recorded_by_name=people.get(e.created_by_id),
            recorded_at=e.created_at,
            voided_at=e.voided_at,
            voided_by_name=people.get(e.voided_by_id),
            void_reason=e.void_reason,
        )
        for e in expenses
    ]


@router.post("", response_model=ExpenseOut, status_code=status.HTTP_201_CREATED)
def record_expense(payload: ExpenseIn, ctx: WritableCtx, db: DbSession) -> ExpenseOut:
    """Write down money spent.  Anyone with ``expense:create`` may."""
    expense = service.record_expense(
        db,
        ctx,
        service.ExpenseInput(
            category=payload.category,
            amount=payload.amount,
            spent_on=payload.spent_on,
            branch_id=payload.branch_id,
            payment_method=payload.payment_method,
            paid_to=payload.paid_to,
            note=payload.note,
            idempotency_key=payload.idempotency_key,
        ),
    )
    return _out(db, ctx, [expense])[0]


@router.get("", response_model=ExpensePage)
def list_expenses(
    ctx: Ctx,
    db: DbSession,
    q: str | None = Query(None, max_length=80, description="Number, who was paid, or the note."),
    category: ExpenseCategory | None = None,
    branch_id: uuid.UUID | None = None,
    date_from: date | None = None,
    date_to: date | None = None,
    status_is: str = Query("all", alias="status", pattern="^(recorded|voided|all)$"),
    mine: bool = Query(False, description="Only what I wrote down."),
    limit: int = Query(50, ge=1, le=200),
    offset: int = Query(0, ge=0),
) -> ExpensePage:
    """Newest spending first.  With ``expense:view``, everything in your
    branches; otherwise what you wrote down yourself."""
    stmt = service.visible_expenses(db, ctx)
    if branch_id is not None:
        ctx.require_branch(branch_id)
        stmt = stmt.where(Expense.branch_id == branch_id)
    if category is not None:
        stmt = stmt.where(Expense.category == category)
    if date_from is not None:
        stmt = stmt.where(Expense.spent_on >= date_from)
    if date_to is not None:
        stmt = stmt.where(Expense.spent_on <= date_to)
    if status_is == "recorded":
        stmt = stmt.where(Expense.status == ExpenseStatus.RECORDED)
    elif status_is == "voided":
        stmt = stmt.where(Expense.status == ExpenseStatus.VOIDED)
    if mine:
        stmt = stmt.where(Expense.created_by_id == ctx.user_id)
    stmt = service.search(stmt, q)

    scope = stmt.subquery()
    count, amount = db.execute(
        select(
            func.count(),
            func.coalesce(
                func.sum(
                    case((scope.c.status == ExpenseStatus.RECORDED, scope.c.amount), else_=0)
                ),
                0,
            ),
        ).select_from(scope)
    ).one()
    rows = list(
        db.execute(
            stmt.order_by(
                Expense.spent_on.desc(), Expense.created_at.desc(), Expense.id.desc()
            )
            .limit(limit)
            .offset(offset)
        ).scalars()
    )
    return ExpensePage(
        items=_out(db, ctx, rows),
        total=int(count or 0),
        limit=limit,
        offset=offset,
        total_amount=quantize_money(amount or 0),
    )


@router.get("/{expense_id}", response_model=ExpenseOut)
def get_expense(expense_id: uuid.UUID, ctx: Ctx, db: DbSession) -> ExpenseOut:
    return _out(db, ctx, [service.get_expense(db, ctx, expense_id)])[0]


@router.post("/{expense_id}/void", response_model=ExpenseOut)
def void_expense(
    expense_id: uuid.UUID, payload: VoidExpenseIn, ctx: WritableCtx, db: DbSession
) -> ExpenseOut:
    """Cancel an expense written down by mistake.  It stays, marked, with the reason."""
    expense = service.void_expense(db, ctx, expense_id, payload.reason)
    return _out(db, ctx, [expense])[0]
