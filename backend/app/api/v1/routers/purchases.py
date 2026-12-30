"""Stock receiving and supplier credit (PRD 11.2, A3)."""

from __future__ import annotations

import uuid
from datetime import date

from fastapi import APIRouter, Query, status
from sqlalchemy import func, or_, select

from app.core.clock import day_end, day_start
from app.core.deps import Ctx, DbSession, WritableCtx
from app.core.permissions import Permission
from app.core.tenancy import AuthContext, get_tenant_object, tenant_query
from app.models.contacts import Supplier
from app.models.purchasing import Purchase
from app.schemas.common import Page
from app.schemas.operations import PurchaseIn, PurchaseOut, PurchaseResponse
from app.services import price_warning
from app.services.purchasing import (
    PurchaseInput,
    PurchaseLineInput,
    receive_purchase,
)

router = APIRouter(prefix="/purchases", tags=["purchasing"])


def _named(db: DbSession, ctx: AuthContext, purchases: list[Purchase]) -> list[PurchaseOut]:
    """These purchases with their supplier, branch and receiver named.

    Three small queries for the whole page rather than one per row, and
    resolved here rather than through relationships on the model, so that
    loading a purchase to write to it fetches nothing nobody asked for.
    """
    from app.services.expenses import branch_names, people_names

    supplier_ids = {p.supplier_id for p in purchases if p.supplier_id is not None}
    suppliers = (
        {
            row.id: row.name
            for row in db.execute(
                select(Supplier.id, Supplier.name).where(
                    Supplier.tenant_id == ctx.tenant_id, Supplier.id.in_(supplier_ids)
                )
            )
        }
        if supplier_ids
        else {}
    )
    branches = branch_names(db, ctx, {p.branch_id for p in purchases})
    people = people_names(db, ctx, {p.created_by_id for p in purchases})
    return [
        PurchaseOut.model_validate(p).model_copy(
            update={
                "supplier_name": suppliers.get(p.supplier_id),
                "branch_name": branches.get(p.branch_id),
                "received_by_name": people.get(p.created_by_id),
            }
        )
        for p in purchases
    ]


@router.post("", response_model=PurchaseResponse, status_code=status.HTTP_201_CREATED)
def receive(payload: PurchaseIn, ctx: WritableCtx, db: DbSession) -> PurchaseResponse:
    """Receive stock, allocate shared costs and open a payable if unpaid.

    This one does not need ``cost:view``, unlike reading a purchase back: the
    caller supplies the unit and shared costs in the request, so the response
    tells them nothing they did not already send.
    """
    result = receive_purchase(
        db,
        ctx,
        PurchaseInput(
            lines=[
                PurchaseLineInput(
                    variant_id=line.variant_id,
                    quantity=line.quantity,
                    unit_cost=line.unit_cost,
                    pack_id=line.pack_id,
                )
                for line in payload.lines
            ],
            supplier_id=payload.supplier_id,
            branch_id=payload.branch_id,
            location_id=payload.location_id,
            transport_cost=payload.transport_cost,
            other_costs=payload.other_costs,
            cost_allocation_method=payload.cost_allocation_method,
            amount_paid=payload.amount_paid,
            payment_method=payload.payment_method,
            supplier_invoice_ref=payload.supplier_invoice_ref,
            note=payload.note,
            due_date=payload.due_date,
            due_date_preset=payload.due_date_preset,
            credit_note=payload.credit_note,
            reprice_from_cost=payload.reprice_from_cost,
            idempotency_key=payload.idempotency_key,
        ),
    )
    return PurchaseResponse(
        purchase=_named(db, ctx, [result.purchase])[0],
        credit_transaction_id=(
            result.credit_transaction.id if result.credit_transaction else None
        ),
        repriced_variant_ids=result.repriced,
        too_low=price_warning.after_purchase(db, ctx, result.purchase),
    )


@router.get("", response_model=Page[PurchaseOut])
def list_purchases(
    ctx: Ctx,
    db: DbSession,
    supplier_id: uuid.UUID | None = None,
    branch_id: uuid.UUID | None = None,
    q: str | None = Query(
        None,
        max_length=80,
        description="A purchase number, part of the supplier's name, or their invoice number.",
    ),
    date_from: date | None = None,
    date_to: date | None = None,
    limit: int = Query(50, ge=1, le=200),
    offset: int = Query(0, ge=0),
) -> Page[PurchaseOut]:
    # A purchase is a cost document: unit cost, landed cost and allocated
    # transport for everything received.  Reading one therefore needs cost
    # visibility as well as purchasing access — every default role that holds
    # purchase:view also holds cost:view, but a per-user grant can separate
    # them, and the costs must not follow (PRD 8.2).
    ctx.require(Permission.PURCHASE_VIEW, Permission.COST_VIEW)
    allowed = ctx.visible_branch_ids(db)
    if branch_id is not None:
        ctx.require_branch(branch_id)
        allowed = [branch_id]

    stmt = tenant_query(Purchase, ctx.tenant_id).where(Purchase.branch_id.in_(allowed))
    if supplier_id is not None:
        stmt = stmt.where(Purchase.supplier_id == supplier_id)
    if q and q.strip():
        # What is written on the delivery: our number, who it came from, and
        # the number on their invoice.
        needle = f"%{q.strip().lower()}%"
        stmt = stmt.outerjoin(Supplier, Supplier.id == Purchase.supplier_id).where(
            or_(
                func.lower(Purchase.number).like(needle),
                func.lower(Supplier.name).like(needle),
                func.lower(Purchase.supplier_invoice_ref).like(needle),
            )
        )
    # Day boundaries follow the business's clock, not the server's.
    if date_from is not None:
        stmt = stmt.where(Purchase.received_at >= day_start(date_from, ctx.tenant.timezone))
    if date_to is not None:
        stmt = stmt.where(Purchase.received_at <= day_end(date_to, ctx.tenant.timezone))

    total = db.execute(select(func.count()).select_from(stmt.subquery())).scalar_one()
    rows = list(
        db.execute(
            stmt.order_by(Purchase.received_at.desc(), Purchase.id.desc())
            .limit(limit)
            .offset(offset)
        ).scalars()
    )
    return Page(
        items=_named(db, ctx, rows),
        total=total,
        limit=limit,
        offset=offset,
    )


@router.get("/{purchase_id}", response_model=PurchaseOut)
def get_purchase(purchase_id: uuid.UUID, ctx: Ctx, db: DbSession) -> PurchaseOut:
    ctx.require(Permission.PURCHASE_VIEW, Permission.COST_VIEW)
    purchase = get_tenant_object(db, Purchase, purchase_id, ctx.tenant_id, label="Purchase")
    ctx.require_branch(purchase.branch_id)
    return _named(db, ctx, [purchase])[0]
