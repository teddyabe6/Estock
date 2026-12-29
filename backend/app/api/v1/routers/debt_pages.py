"""A customer's own page, the message that sends it, and what they pay.

(services/debt_page, docs/debt-page.md)

What the customer themselves opens is in ``public.py``.
"""

from __future__ import annotations

import uuid
from decimal import Decimal

from fastapi import APIRouter, Response, status

from app.api.v1.serializers import credit_out
from app.core.deps import DbSession, Language, WritableCtx
from app.core.permissions import Permission
from app.core.tenancy import get_tenant_object
from app.models.contacts import Customer
from app.schemas.operations import (
    ClaimAnswerIn,
    CreditTransactionOut,
    CustomerPaymentIn,
    DebtMessageIn,
    DebtMessageSentIn,
    OldDebtIn,
)
from app.services import credit, debt_closing, debt_page, payment_check

router = APIRouter(prefix="/customers/{customer_id}", tags=["debt pages"])

_DONE = status.HTTP_204_NO_CONTENT


@router.post("/payments", status_code=status.HTTP_201_CREATED)
def customer_pays(
    customer_id: uuid.UUID, payload: CustomerPaymentIn, ctx: WritableCtx, db: DbSession
) -> dict:
    """Money from a customer, off whichever of their debts comes first."""
    payments = credit.record_customer_payment(
        db,
        ctx,
        customer_id,
        amount=payload.amount,
        method=payload.method,
        paid_on=payload.paid_on,
        reference=payload.reference,
        note=payload.note,
        idempotency_key=payload.idempotency_key,
        arrival_id=payload.arrival_id,
        is_another=payload.is_another,
    )
    return {
        "payment_id": str(payments[0].id),
        "amount": str(payment_check.total_of(payments)),
        "method": str(payments[0].method),
        "debts_paid": len(payments),
        "left": str(credit.customer_outstanding(db, ctx.tenant_id, customer_id)),
    }


@router.post(
    "/debts", response_model=CreditTransactionOut, status_code=status.HTTP_201_CREATED
)
def write_down_old_debt(
    customer_id: uuid.UUID, payload: OldDebtIn, ctx: WritableCtx, db: DbSession
) -> CreditTransactionOut:
    """A debt from the paper notebook: no sale, and no goods leave the shelf."""
    debt = credit.write_down_debt(
        db,
        ctx,
        customer_id,
        amount=payload.amount,
        issued_on=payload.issued_on,
        due_date=payload.due_date,
        what_for=payload.what_for,
        branch_id=payload.branch_id,
        idempotency_key=payload.idempotency_key,
    )
    customer = get_tenant_object(db, Customer, debt.customer_id, ctx.tenant_id, label="Customer")
    out = credit_out(debt, counterparty_name=customer.name, tz_name=ctx.tenant.timezone)
    out.may_take_back = credit.may_take_back(ctx, debt)
    return out


@router.post("/page")
def open_page(customer_id: uuid.UUID, ctx: WritableCtx, db: DbSession) -> dict:
    """The link to their page, made if they have none yet."""
    return {"link": debt_page.open_link(db, ctx, customer_id)}


@router.delete("/page", status_code=_DONE)
def close_page(customer_id: uuid.UUID, ctx: WritableCtx, db: DbSession) -> Response:
    """The old link stops working; the next message carries a new one."""
    debt_page.close_link(db, ctx, customer_id)
    return Response(status_code=_DONE)


@router.post("/message")
def compose_message(
    customer_id: uuid.UUID,
    payload: DebtMessageIn,
    ctx: WritableCtx,
    db: DbSession,
    language: Language,
) -> dict:
    """What to send them.  The shop's own phone sends it; this server never does."""
    return debt_page.message(
        db,
        ctx,
        customer_id,
        kind=payload.kind,
        debt_id=payload.credit_id,
        payment_id=payload.payment_id,
        language=language,
    )


@router.post("/message/sent", status_code=status.HTTP_201_CREATED)
def message_was_sent(
    customer_id: uuid.UUID, payload: DebtMessageSentIn, ctx: WritableCtx, db: DbSession
) -> dict:
    """The message was handed to the phone's messages, or to Telegram."""
    noted = debt_page.note_sent(
        db, ctx, customer_id, language=payload.language, payment_id=payload.payment_id
    )
    return {"id": str(noted.id) if noted else None}


@router.delete("/message/sent/{activity_id}", status_code=_DONE)
def message_was_not_sent(
    customer_id: uuid.UUID, activity_id: uuid.UUID, ctx: WritableCtx, db: DbSession
) -> Response:
    """They came back without sending it."""
    debt_page.was_not_sent(db, ctx, customer_id, activity_id)
    return Response(status_code=_DONE)


@router.post("/claims/{claim_id}")
def answer_claim(
    customer_id: uuid.UUID,
    claim_id: uuid.UUID,
    payload: ClaimAnswerIn,
    ctx: WritableCtx,
    db: DbSession,
) -> dict:
    """A customer said they paid.  Somebody looked: it came, or it did not."""
    claim = debt_closing.answer(db, ctx, customer_id, claim_id, came=payload.came)
    left: Decimal | None = None
    if ctx.has(Permission.CREDIT_VIEW):
        left = credit.customer_outstanding(db, ctx.tenant_id, customer_id)
    return {**debt_page.claim_out(claim), "left": str(left) if left is not None else None}
