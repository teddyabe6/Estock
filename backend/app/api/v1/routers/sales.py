"""The sales workflow (PRD 10)."""

from __future__ import annotations

import uuid
from datetime import date

from fastapi import APIRouter, Query, status
from sqlalchemy import func, or_, select

from app.api.v1.serializers import sale_out, sale_return_out
from app.core.clock import day_end, day_start
from app.core.deps import Ctx, DbSession, Language, WritableCtx
from app.core.errors import ValidationError
from app.core.language import say
from app.core.permissions import Permission
from app.core.tenancy import get_tenant_object, tenant_query
from app.models.access import TenantMembership, User
from app.models.catalogue import Product
from app.models.contacts import Customer
from app.models.organisation import Branch
from app.models.sales import PaymentMethod, Sale, SaleStatus
from app.schemas.common import Page
from app.schemas.operations import (
    SaleIn,
    SaleOut,
    SaleResponse,
    SaleReturnIn,
    SaleReturnOut,
    VoidSaleIn,
)
from app.services.branding import logo_url
from app.services.platform_profile import tax_notice
from app.services.sales import (
    PaymentInput,
    ReturnLineInput,
    SaleInput,
    SaleLineInput,
    SaleReturnInput,
    create_sale,
    create_sale_return,
    device_times,
    returnable,
    void_sale,
)

router = APIRouter(prefix="/sales", tags=["sales"])


@router.post("", response_model=SaleResponse, status_code=status.HTTP_201_CREATED)
def record_sale(
    payload: SaleIn, ctx: WritableCtx, db: DbSession, language: Language
) -> SaleResponse:
    """Post a sale.  Lines, stock, payments and any receivable happen together."""
    sold_at, prices_from = device_times(payload.sold_at, payload.prices_from, payload.sent_at)
    result = create_sale(
        db,
        ctx,
        SaleInput(
            lines=[
                SaleLineInput(
                    variant_id=line.variant_id,
                    quantity=line.quantity,
                    pack_id=line.pack_id,
                    unit_price=line.unit_price,
                    discount_amount=line.discount_amount,
                    discount_percent=line.discount_percent,
                    tax_rate=line.tax_rate,
                )
                for line in payload.lines
            ],
            payments=[
                PaymentInput(
                    method=p.method,
                    amount=p.amount,
                    reference=p.reference,
                    note=p.note,
                    arrival_id=p.arrival_id,
                )
                for p in payload.payments
            ],
            branch_id=payload.branch_id,
            location_id=payload.location_id,
            customer_id=payload.customer_id,
            note=payload.note,
            due_date=payload.due_date,
            due_date_preset=payload.due_date_preset,
            credit_note=payload.credit_note,
            override_credit_limit=payload.override_credit_limit,
            idempotency_key=payload.idempotency_key,
            sold_at=sold_at,
            prices_from=prices_from,
            salesperson_id=payload.salesperson_id,
        ),
    )
    return SaleResponse(
        sale=_named(db, ctx, result.sale),
        credit_transaction_id=(
            result.credit_transaction.id if result.credit_transaction else None
        ),
        warnings=[say(warning, language) for warning in result.warnings],
    )


def _customer_names(
    db: DbSession, ctx: Ctx, sales: list[Sale]
) -> dict[uuid.UUID, str]:
    """Whose each of these sales was, in one query rather than per row.

    Resolved here rather than through a relationship on the model, so that
    loading a sale to write to it does not quietly fetch a customer nobody
    asked for.
    """
    wanted = {sale.customer_id for sale in sales if sale.customer_id is not None}
    if not wanted:
        return {}
    return {
        row.id: row.name
        for row in db.execute(
            select(Customer.id, Customer.name).where(
                Customer.tenant_id == ctx.tenant_id, Customer.id.in_(wanted)
            )
        )
    }


def _staff_names(
    db: DbSession, ctx: Ctx, sales: list[Sale]
) -> dict[uuid.UUID, str]:
    """Who made each of these sales, and who cancelled it, in one query
    rather than per row.

    Only people who belong to this business: a sale's salesperson always
    does, and the join makes sure no other account's name is ever read.
    """
    wanted = {
        person
        for sale in sales
        for person in (sale.salesperson_id, sale.voided_by_id)
        if person is not None
    }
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


def _named(db: DbSession, ctx: Ctx, sale: Sale) -> SaleOut:
    """One sale, with whose it was and who sold it."""
    names = _customer_names(db, ctx, [sale])
    staff = _staff_names(db, ctx, [sale])
    return sale_out(
        ctx,
        sale,
        customer_name=names.get(sale.customer_id),
        salesperson_name=staff.get(sale.salesperson_id),
        voided_by_name=staff.get(sale.voided_by_id),
    )


@router.get("", response_model=Page[SaleOut])
def list_sales(
    ctx: Ctx,
    db: DbSession,
    branch_id: uuid.UUID | None = None,
    customer_id: uuid.UUID | None = None,
    q: str | None = Query(None, description="A sale number, or part of a customer's name."),
    date_from: date | None = None,
    date_to: date | None = None,
    cancelled_on: date | None = Query(
        None,
        description="Only sales cancelled on this day, whenever they were made. "
        "It takes the place of status.",
    ),
    status_is: str | None = Query(
        None, alias="status", pattern="^(completed|voided|all)$"
    ),
    include_voided: bool = Query(
        False,
        description="The older spelling of status=all; status wins where both are sent.",
    ),
    sort: str = Query("when", pattern="^(when|total|branch)$"),
    direction: str | None = Query(
        None,
        pattern="^(asc|desc)$",
        description="Defaults to whichever way round the column is usually read.",
    ),
    limit: int = Query(50, ge=1, le=200),
    offset: int = Query(0, ge=0),
) -> Page[SaleOut]:
    """The sales ledger, narrowed and ordered as the reader asked (PRD 10).

    The order is the grouping: ask for it by branch and a branch's sales
    arrive together, so a heading can be drawn as the list is read and a
    branch that runs past the end of a page carries on at the top of the
    next.
    """
    ctx.require(Permission.SALE_VIEW)
    allowed = ctx.visible_branch_ids(db)
    if branch_id is not None:
        ctx.require_branch(branch_id)
        allowed = [branch_id]

    stmt = tenant_query(Sale, ctx.tenant_id).where(Sale.branch_id.in_(allowed))

    # A voided sale is kept, not deleted, so it has to be findable — but it
    # is not what somebody opening the list is usually looking for.
    wanted = status_is or ("all" if include_voided else "completed")
    if cancelled_on is not None:
        # A sale of last week that was cancelled today is today's news.
        stmt = stmt.where(
            Sale.status == SaleStatus.VOIDED,
            Sale.voided_at >= day_start(cancelled_on, ctx.tenant.timezone),
            Sale.voided_at <= day_end(cancelled_on, ctx.tenant.timezone),
        )
    elif wanted == "completed":
        stmt = stmt.where(Sale.status == SaleStatus.COMPLETED)
    elif wanted == "voided":
        stmt = stmt.where(Sale.status == SaleStatus.VOIDED)

    if customer_id is not None:
        stmt = stmt.where(Sale.customer_id == customer_id)
    if q and q.strip():
        # Both halves of what is written on the receipt: its number, and
        # whose it was.
        needle = f"%{q.strip().lower()}%"
        stmt = stmt.outerjoin(Customer, Customer.id == Sale.customer_id).where(
            or_(
                func.lower(Sale.number).like(needle),
                func.lower(Customer.name).like(needle),
            )
        )
    # Day boundaries follow the business's clock, not the server's.
    if date_from is not None:
        stmt = stmt.where(Sale.sold_at >= day_start(date_from, ctx.tenant.timezone))
    if date_to is not None:
        stmt = stmt.where(Sale.sold_at <= day_end(date_to, ctx.tenant.timezone))

    total = db.execute(select(func.count()).select_from(stmt.subquery())).scalar_one()

    if sort == "branch":
        stmt = stmt.join(Branch, Branch.id == Sale.branch_id)
    leading = {
        "when": Sale.sold_at,
        "total": Sale.total_amount,
        "branch": Branch.name if sort == "branch" else Sale.sold_at,
    }[sort]
    # Money and time read newest and biggest first; a heading reads A to Z.
    facing = direction or ("asc" if sort == "branch" else "desc")
    order = leading.desc() if facing == "desc" else leading.asc()
    rows = db.execute(
        # Newest first within whatever the heading is, and a stable tie-break
        # so a row never appears on two pages.
        stmt.order_by(order, Sale.sold_at.desc(), Sale.id.desc())
        .limit(limit)
        .offset(offset)
    ).scalars()
    sales = list(rows)
    names = _customer_names(db, ctx, sales)
    staff = _staff_names(db, ctx, sales)
    return Page(
        items=[
            sale_out(
                ctx,
                sale,
                customer_name=names.get(sale.customer_id),
                salesperson_name=staff.get(sale.salesperson_id),
                voided_by_name=staff.get(sale.voided_by_id),
            )
            for sale in sales
        ],
        total=total,
        limit=limit,
        offset=offset,
    )


@router.get("/{sale_id}", response_model=SaleOut)
def get_sale(sale_id: uuid.UUID, ctx: Ctx, db: DbSession) -> SaleOut:
    ctx.require(Permission.SALE_VIEW)
    sale = get_tenant_object(db, Sale, sale_id, ctx.tenant_id, label="Sale")
    ctx.require_branch(sale.branch_id)
    return _named(db, ctx, sale)


@router.get("/{sale_id}/returnable")
def returnable_lines(sale_id: uuid.UUID, ctx: Ctx, db: DbSession) -> dict:
    """What can still come back from this sale, line by line."""
    return {"sale_id": str(sale_id), "lines": returnable(db, ctx, sale_id)}


@router.post(
    "/{sale_id}/returns",
    response_model=SaleReturnOut,
    status_code=status.HTTP_201_CREATED,
)
def record_return(
    sale_id: uuid.UUID, payload: SaleReturnIn, ctx: WritableCtx, db: DbSession
) -> SaleReturnOut:
    """Take goods back from a sale and give the value back (PRD 1, 10).

    Stock, value and money all follow from the sale's own lines: the goods come
    back on the ledger, the amount is what the customer paid for those units,
    and an outstanding balance on the sale absorbs the value before any cash
    leaves the till.
    """
    method = None
    if payload.refund_method:
        try:
            method = PaymentMethod(payload.refund_method)
        except ValueError as exc:
            raise ValidationError(
                f"'{payload.refund_method}' is not a payment method",
                details={"allowed": [m.value for m in PaymentMethod]},
            ) from exc

    sale_return = create_sale_return(
        db,
        ctx,
        sale_id,
        SaleReturnInput(
            lines=[
                ReturnLineInput(
                    sale_line_id=line.sale_line_id,
                    quantity=line.quantity,
                    restock=line.restock,
                    in_product_unit=line.in_product_unit,
                )
                for line in payload.lines
            ],
            reason=payload.reason,
            refund_method=method,
            note=payload.note,
            idempotency_key=payload.idempotency_key,
        ),
    )
    return sale_return_out(ctx, sale_return)


@router.get("/{sale_id}/returns", response_model=list[SaleReturnOut])
def list_returns(sale_id: uuid.UUID, ctx: Ctx, db: DbSession) -> list[SaleReturnOut]:
    ctx.require(Permission.SALE_VIEW)
    sale = get_tenant_object(db, Sale, sale_id, ctx.tenant_id, label="Sale")
    ctx.require_branch(sale.branch_id)
    return [sale_return_out(ctx, r) for r in sale.returns]


@router.get("/{sale_id}/receipt")
def receipt(sale_id: uuid.UUID, ctx: Ctx, db: DbSession) -> dict:
    """Receipt data for printing, download or sharing (PRD 10)."""
    ctx.require(Permission.SALE_VIEW)
    sale = get_tenant_object(db, Sale, sale_id, ctx.tenant_id, label="Sale")
    ctx.require_branch(sale.branch_id)
    from app.models.contacts import Customer
    from app.models.organisation import Branch

    branch = db.get(Branch, sale.branch_id)
    customer = db.get(Customer, sale.customer_id) if sale.customer_id else None
    seller = _staff_names(db, ctx, [sale]).get(sale.salesperson_id)
    # What each line was counted in — kg, litre — so "1.5 kg" prints as such.
    units = dict(
        db.execute(
            select(Product.id, Product.unit_of_measure).where(
                Product.tenant_id == ctx.tenant_id,
                Product.id.in_({line.product_id for line in sale.lines}),
            )
        ).all()
    )
    return {
        "business": {
            "name": ctx.tenant.name,
            "phone": ctx.tenant.phone,
            "address": ctx.tenant.address,
            "tin": ctx.tenant.tin,
            "logo_url": logo_url(ctx.tenant),
        },
        "branch": {"name": branch.name if branch else None},
        # "This is not a tax receipt": printed until the platform owner has
        # confirmed what an Ethiopian receipt must carry (platform console).
        "tax_notice": tax_notice(db),
        "sale": {
            "number": sale.number,
            "sold_at": sale.sold_at.isoformat(),
            "status": str(sale.status),
            "currency": sale.currency,
            "subtotal": str(sale.subtotal),
            "discount_total": str(sale.discount_total),
            "tax_total": str(sale.tax_total),
            "total_amount": str(sale.total_amount),
            "amount_paid": str(sale.amount_paid),
            "balance_due": str(sale.balance_due),
            "salesperson_name": seller,
        },
        "customer": {"name": customer.name, "phone": customer.phone} if customer else None,
        "lines": [
            {
                "description": line.description,
                "quantity": str(line.quantity),
                # Sold by the pack: "2 Carton (24)" at a carton's price.
                "pack_name": line.pack_name,
                "units_per_pack": str(line.units_per_pack),
                "unit": units.get(line.product_id),
                "unit_price": str(line.unit_price),
                "discount_amount": str(line.discount_amount),
                "line_total": str(line.line_total),
            }
            for line in sale.lines
        ],
        # Direction and all: a refund is a payment on this sale too, and a
        # receipt that lists it as money taken reads as if the customer paid
        # twice.  ``Sale.amount_paid`` nets the two; so must anything showing
        # them one by one.
        "payments": [
            {
                "method": str(p.method),
                "amount": str(p.amount),
                "direction": str(p.direction),
            }
            for p in sale.payments
            if not p.is_reversed
        ],
    }


@router.post("/{sale_id}/void", response_model=SaleOut)
def void(sale_id: uuid.UUID, payload: VoidSaleIn, ctx: WritableCtx, db: DbSession) -> SaleOut:
    """Reverse a sale with compensating stock movements.  Nothing is deleted."""
    sale = void_sale(db, ctx, sale_id, reason=payload.reason)
    return _named(db, ctx, sale)
