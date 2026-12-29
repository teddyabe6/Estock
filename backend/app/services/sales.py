"""Sale completion: lines, payments, stock and credit in one transaction (PRD 10).

The whole sale is one consistent operation — if any part fails, nothing is
posted.  Prices, discounts, tax and cost are snapshotted onto the sale lines so
later catalogue edits never rewrite history.
"""

from __future__ import annotations

import uuid
from dataclasses import dataclass, field
from datetime import UTC, date, datetime, timedelta
from decimal import ROUND_DOWN, Decimal

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.audit import AuditAction, record_audit
from app.core.clock import local_date
from app.core.db import as_base_quantity, utcnow
from app.core.errors import ConflictError, NotFoundError, ValidationError
from app.core.permissions import Permission
from app.core.tenancy import (
    AuthContext,
    build_auth_context,
    get_tenant_object,
    resolve_branch,
    resolve_location,
    tenant_query,
)
from app.core.wording import count_of, plain_quantity
from app.models.access import MembershipStatus, TenantMembership
from app.models.catalogue import Product, ProductPack, ProductVariant
from app.models.contacts import Customer
from app.models.credit import CreditKind, CreditTransaction
from app.models.inventory import MovementReason, StockMovement
from app.models.organisation import Branch
from app.models.sales import (
    Payment,
    PaymentDirection,
    PaymentMethod,
    RefundMethod,
    Sale,
    SaleLine,
    SaleReturn,
    SaleReturnLine,
    SaleStatus,
)
from app.services import credit as credit_service
from app.services import payment_check
from app.services.catalogue import pack_of
from app.services.inventory import MovementRefs, StockPosting, post_movement
from app.services.numbering import queue_for_number
from app.services.price_history import shop_price_at, shop_prices_between
from app.services.pricing import (
    below_list,
    check_price_allowance,
    normal_tax_rate,
    quantize_money,
    quantize_quantity,
)

ZERO = Decimal("0.00")
ONE = Decimal("1")


@dataclass(slots=True)
class SaleLineInput:
    variant_id: uuid.UUID
    #: In the pack named by ``pack_id`` when there is one — cartons — else in
    #: the product's own unit: pieces, kg, litres, metres.
    quantity: Decimal
    #: Sold by the pack: the quantity counts packs, and the price is a pack's.
    pack_id: uuid.UUID | None = None
    #: Override the catalogue price.  A price below the shop's own counts as
    #: a discount and is held to the product's discount limit.
    unit_price: Decimal | None = None
    discount_amount: Decimal | None = None
    discount_percent: Decimal | None = None
    #: Below the product's own rate only with permission to approve discounts.
    tax_rate: Decimal | None = None
    note: str | None = None
    #: Set only by turning a proforma into a sale: its price, discount and tax
    #: were held to the same limits when the proforma was saved, and are what
    #: the customer was promised, so they are honoured rather than checked
    #: again against today's price.  Never taken from a request.
    price_agreed: bool = False


@dataclass(slots=True)
class PaymentInput:
    method: PaymentMethod
    amount: Decimal
    reference: str | None = None
    note: str | None = None
    #: The money the till saw come in for this (``services/payment_check``).
    arrival_id: uuid.UUID | None = None


@dataclass(slots=True)
class SaleInput:
    lines: list[SaleLineInput]
    payments: list[PaymentInput] = field(default_factory=list)
    branch_id: uuid.UUID | None = None
    location_id: uuid.UUID | None = None
    customer_id: uuid.UUID | None = None
    note: str | None = None
    sold_at: datetime | None = None
    #: When the prices the till charged were the shop's: a phone's price
    #: list is as old as its last connection.  Given, each line is judged by
    #: the shop's prices from then until [sold_at], not by today's.
    prices_from: datetime | None = None
    #: Who made the sale, when a shared phone carries a colleague's sale made
    #: before the person now signed in.  Checked against the shop's staff.
    salesperson_id: uuid.UUID | None = None
    idempotency_key: str | None = None
    # Credit terms, used only when the sale is not fully paid.
    due_date: date | None = None
    due_date_preset: str | None = None
    credit_note: str | None = None
    #: Set by an authorised user to proceed past a credit-limit warning.
    override_credit_limit: bool = False


@dataclass(slots=True)
class SaleResult:
    sale: Sale
    credit_transaction: CreditTransaction | None
    warnings: list[str] = field(default_factory=list)


def _line_amounts(
    variant: ProductVariant,
    line: SaleLineInput,
    default_tax_rate: Decimal | None,
    list_price: Decimal | None = None,
) -> tuple[Decimal, Decimal, Decimal, Decimal, Decimal]:
    """Return (unit_price, discount, taxable base, tax_rate, tax_amount).

    ``list_price`` is the price of one of what is sold — a pack's price for a
    line sold by the pack — and defaults to the product's own.
    """
    quantity = quantize_quantity(Decimal(line.quantity))
    if quantity <= 0:
        raise ValidationError("Sale quantities must be positive")

    if list_price is None:
        list_price = Decimal(variant.selling_price or 0)
    unit_price = Decimal(line.unit_price) if line.unit_price is not None else list_price
    if unit_price < 0:
        raise ValidationError("Unit price cannot be negative")

    gross = quantize_money(unit_price * quantity)

    if line.discount_amount is not None and line.discount_percent is not None:
        raise ValidationError("Give a discount amount or a percentage, not both")
    if line.discount_percent is not None:
        percent = Decimal(line.discount_percent)
        if percent < 0 or percent > 1:
            raise ValidationError("Discount percentage must be between 0 and 100%")
        discount = quantize_money(gross * percent)
    else:
        discount = quantize_money(Decimal(line.discount_amount or 0))
    if discount < 0:
        raise ValidationError("Discount cannot be negative")
    if discount > gross:
        raise ValidationError("Discount cannot exceed the line total")

    net = quantize_money(gross - discount)
    tax_rate = (
        Decimal(line.tax_rate)
        if line.tax_rate is not None
        else normal_tax_rate(variant, default_tax_rate)
    )
    if tax_rate < 0:
        raise ValidationError("Tax rate cannot be negative")
    tax_amount = quantize_money(net * tax_rate)
    return unit_price, discount, net, tax_rate, tax_amount


#: How far back a phone's word is taken for when it made a sale.
OFFLINE_DAYS = 7


def _utc(moment: datetime) -> datetime:
    return moment if moment.tzinfo is not None else moment.replace(tzinfo=UTC)


def device_times(
    sold_at: datetime | None,
    prices_from: datetime | None,
    sent_at: datetime | None,
    *,
    now: datetime | None = None,
) -> tuple[datetime | None, datetime | None]:
    """When a phone's sale was made, and from which prices, on the server's clock.

    The phone says what its own clock read when the sale was made, when its
    price list was fetched, and as it sent the sale; a clock that is wrong,
    by minutes or by years, is corrected by the difference.  Nothing is
    later than now.  A sale said to be older than a week is not believed:
    it is dated now and judged by today's prices, as without these.
    """
    if sold_at is None:
        return None, None
    now = now or utcnow()
    skew = now - _utc(sent_at) if sent_at is not None else timedelta(0)
    made = min(_utc(sold_at) + skew, now)
    oldest = now - timedelta(days=OFFLINE_DAYS)
    if made < oldest:
        return None, None
    fetched = min(_utc(prices_from) + skew, made) if prices_from is not None else made
    return made, max(fetched, oldest)


def _maker(
    db: Session, ctx: AuthContext, salesperson_id: uuid.UUID | None, branch: Branch
) -> AuthContext:
    """Who made the sale: the caller, or a colleague whose sale this phone carries.

    A phone shared at the counter keeps the sales made on it with no
    connection, and sends them once it has one, under whoever is signed in
    by then.  The colleague must be, or have been, on this shop's staff, and
    allowed to sell from this branch; everything else is checked as usual
    against the person sending it too.
    """
    if salesperson_id is None or salesperson_id == ctx.user_id:
        return ctx
    membership = db.execute(
        select(TenantMembership).where(
            TenantMembership.tenant_id == ctx.tenant_id,
            TenantMembership.user_id == salesperson_id,
            TenantMembership.status != MembershipStatus.INVITED,
        )
    ).scalar_one_or_none()
    if membership is None:
        raise ValidationError(
            "The person who made this sale is not on this shop's staff.",
            code="unknown_salesperson",
        )
    maker = build_auth_context(membership.user, ctx.tenant, membership)
    name = membership.user.full_name
    if not maker.has(Permission.SALE_CREATE):
        raise ValidationError(f"{name} may not sell in this shop.", code="salesperson_cannot_sell")
    if not maker.can_access_branch(branch.id):
        branch_name = branch.name
        raise ValidationError(
            f"{name} may not sell from {branch_name}.", code="salesperson_not_in_branch"
        )
    return maker


def _price_then(
    db: Session,
    variant: ProductVariant,
    pack: ProductPack | None,
    charged: Decimal | None,
    start: datetime,
    end: datetime,
) -> Decimal:
    """The shop's own price for a line of a sale made between [start] and [end].

    The price the till charged, when it was one of the shop's prices then —
    so a phone that sold at last week's price is not taken to have given a
    discount — else the shop's price at [end].
    """
    if charged is not None:
        charged = quantize_money(Decimal(charged))
        if charged in shop_prices_between(db, variant, pack, start, end):
            return charged
    return shop_price_at(db, variant, pack, end) or ZERO


def create_sale(db: Session, ctx: AuthContext, data: SaleInput) -> SaleResult:
    """Post a sale: lines, stock, payments and any receivable, atomically."""
    ctx.require(Permission.SALE_CREATE)
    if ctx.tenant.is_read_only:
        from app.core.errors import SubscriptionInactive

        raise SubscriptionInactive(
            "This account is read-only. Renew the subscription to record new sales."
        )
    if not data.lines:
        raise ValidationError("A sale needs at least one product")

    sold_at = data.sold_at or utcnow()
    # Sales of one business are posted one at a time, and this is where they
    # queue.  Only then is it safe to ask whether this very sale is already
    # recorded: a phone that sends one sale twice at the same moment would
    # find nothing both times if it asked before queueing, and the second
    # would then fail on the unique key — an error for a sale that was saved.
    numbers = queue_for_number(db, Sale, ctx.tenant_id, "sale", now=sold_at)
    if data.idempotency_key:
        existing = db.execute(
            tenant_query(Sale, ctx.tenant_id).where(
                Sale.idempotency_key == data.idempotency_key
            )
        ).scalar_one_or_none()
        if existing is not None:
            credit = db.execute(
                tenant_query(CreditTransaction, ctx.tenant_id).where(
                    CreditTransaction.sale_id == existing.id
                )
            ).scalar_one_or_none()
            return SaleResult(sale=existing, credit_transaction=credit)

    branch = resolve_branch(db, ctx, data.branch_id)
    location = resolve_location(db, ctx, branch, data.location_id)
    customer = get_tenant_object(
        db, Customer, data.customer_id, ctx.tenant_id, label="Customer", required=False
    )
    maker = _maker(db, ctx, data.salesperson_id, branch)

    warnings: list[str] = []

    sale = Sale(
        tenant_id=ctx.tenant_id,
        number=numbers.take(),
        branch_id=branch.id,
        location_id=location.id,
        customer_id=customer.id if customer else None,
        salesperson_id=maker.user_id,
        status=SaleStatus.COMPLETED,
        sold_at=sold_at,
        subtotal=ZERO,
        discount_total=ZERO,
        tax_total=ZERO,
        total_amount=ZERO,
        cost_total=ZERO,
        currency=ctx.tenant.currency,
        note=data.note,
        idempotency_key=data.idempotency_key,
        created_by_id=ctx.user_id,
    )
    db.add(sale)
    db.flush()

    subtotal = discount_total = tax_total = cost_total = ZERO
    #: Lines charged below the shop's own price or tax, for the activity log.
    lowered: list[dict] = []
    default_tax_rate = (
        Decimal(ctx.tenant.default_tax_rate) if ctx.tenant.default_tax_rate is not None else None
    )

    # Every line's variant and the one location, resolved in two queries for
    # the whole sale rather than per line — and shared with post_movement,
    # which needs the same objects.
    refs = MovementRefs(
        db,
        ctx.tenant_id,
        variant_ids=[line.variant_id for line in data.lines],
        location_ids=[location.id],
    )

    for index, line_input in enumerate(data.lines):
        variant = refs.get_variant(line_input.variant_id)
        if variant is None:
            raise NotFoundError("Product not found")
        if not variant.is_active or not variant.product.is_active:
            raise ValidationError(f"{variant.display_name} is no longer available")

        # A pack is so many of the product's own unit: the line keeps what
        # was sold and agreed — 2 cartons at 1,150 — and stock moves by the
        # pieces in them.
        pack = pack_of(variant, line_input.pack_id)
        units = Decimal(pack.units) if pack is not None else ONE
        quantity = quantize_quantity(Decimal(line_input.quantity))
        # The shop's own price for one of what is sold: the pack's, or the
        # product's.  A price typed below it is a discount by another name.
        list_price = (
            (pack.price() or ZERO) if pack is not None else Decimal(variant.selling_price or 0)
        )
        if data.prices_from is not None:
            list_price = _price_then(
                db, variant, pack, line_input.unit_price, data.prices_from, sold_at
            )
        unit_price, discount, net, tax_rate, tax_amount = _line_amounts(
            variant, line_input, default_tax_rate, list_price=list_price
        )
        normal_tax = normal_tax_rate(variant, default_tax_rate)
        if not line_input.price_agreed:
            # Held to the limits of whoever made it, and of whoever sends it.
            for person in {id(ctx): ctx, id(maker): maker}.values():
                check_price_allowance(
                    person,
                    variant,
                    list_price=list_price,
                    unit_price=unit_price,
                    quantity=quantity,
                    discount=discount,
                    tax_rate=tax_rate,
                    normal_tax=normal_tax,
                    tax_given=line_input.tax_rate is not None,
                )
        cut = below_list(list_price, unit_price, quantity)
        if cut > 0 or tax_rate < normal_tax:
            lowered.append(
                {
                    "product": variant.display_name,
                    "quantity": str(quantity),
                    "pack": pack.name if pack is not None else None,
                    "shop_price": str(quantize_money(list_price)),
                    "sold_at_price": str(unit_price),
                    "tax_rate": str(tax_rate),
                    "usual_tax_rate": str(normal_tax),
                    "from_proforma": line_input.price_agreed,
                }
            )

        # Cost per what was sold, so quantity × unit cost is the line's cost
        # whichever it was sold in; the stock ledger keeps cost per piece.
        base_cost = variant.cost_for_valuation
        unit_cost = (
            quantize_money(Decimal(base_cost) * units)
            if base_cost is not None and pack is not None
            else base_cost
        )
        line_total = quantize_money(net + tax_amount)

        db.add(
            SaleLine(
                sale_id=sale.id,
                product_id=variant.product_id,
                variant_id=variant.id,
                description=variant.display_name,
                quantity=quantity,
                pack_name=pack.name if pack is not None else None,
                units_per_pack=units,
                unit_price=unit_price,
                discount_amount=discount,
                tax_rate=tax_rate,
                tax_amount=tax_amount,
                line_total=line_total,
                unit_cost=unit_cost,
                discount_approved_by_id=(
                    maker.user_id
                    if (discount > 0 or cut > 0) and maker.has(Permission.DISCOUNT_APPROVE)
                    else None
                ),
            )
        )

        subtotal = quantize_money(subtotal + quantize_money(unit_price * quantity))
        discount_total = quantize_money(discount_total + discount)
        tax_total = quantize_money(tax_total + tax_amount)
        if unit_cost is not None:
            cost_total = quantize_money(cost_total + (Decimal(unit_cost) * quantity))

        if variant.product.track_stock:
            post_movement(
                db,
                ctx,
                StockPosting(
                    variant_id=variant.id,
                    location_id=location.id,
                    quantity=-as_base_quantity(quantity, units),
                    reason=MovementReason.SALE,
                    unit_cost=base_cost,
                    source_type="sale",
                    source_id=sale.id,
                    idempotency_key=f"sale:{sale.id}:{index}",
                    note=f"Sale {sale.number}",
                ),
                refs=refs,
                occurred_at=sold_at,
            )

    total_amount = quantize_money(subtotal - discount_total + tax_total)
    sale.subtotal = subtotal
    sale.discount_total = discount_total
    sale.tax_total = tax_total
    sale.total_amount = total_amount
    sale.cost_total = cost_total
    db.flush()

    paid = ZERO
    for index, payment_input in enumerate(data.payments):
        amount = quantize_money(Decimal(payment_input.amount))
        if amount <= 0:
            raise ValidationError("Payment amounts must be positive")
        paid = quantize_money(paid + amount)
        payment = Payment(
            tenant_id=ctx.tenant_id,
            direction=PaymentDirection.IN,
            method=payment_input.method,
            amount=amount,
            currency=sale.currency,
            paid_at=sold_at,
            branch_id=branch.id,
            sale_id=sale.id,
            customer_id=sale.customer_id,
            reference=payment_input.reference,
            note=payment_input.note,
            idempotency_key=(
                f"{data.idempotency_key}:pay:{index}" if data.idempotency_key else None
            ),
            # Whoever took the money, which is whoever made the sale.
            created_by_id=maker.user_id,
        )
        db.add(payment)
        if payment_input.arrival_id is not None or payment_input.reference:
            db.flush()
            payment_check.take_money(
                db,
                ctx,
                payment,
                arrival_id=payment_input.arrival_id,
                was_kept=utcnow() - sold_at > payment_check.KEPT_AFTER,
            )

    if paid > total_amount:
        raise ValidationError(
            f"Payments of {paid} exceed the sale total of {total_amount}",
            code="overpayment",
        )

    credit_transaction: CreditTransaction | None = None
    balance = quantize_money(total_amount - paid)

    if balance > ZERO:
        ctx.require(Permission.CREDIT_CREATE)
        maker.require(Permission.CREDIT_CREATE)
        if ctx.tenant.require_customer_for_credit and customer is None:
            raise ValidationError(
                "Select a customer before recording a credit sale",
                code="customer_required_for_credit",
            )
        # Nobody could be asked to pay a debt left under "walk-in customer".
        if customer is not None and customer.is_walk_in:
            raise ValidationError(
                "A walk-in customer cannot buy on credit. "
                "Add the buyer with their name and phone first.",
                code="walk_in_no_credit",
            )

        limit_check = credit_service.check_credit_limit(db, ctx, sale.customer_id, balance)
        if limit_check.message:
            # "block" means block: only the approval behaviour can be overridden,
            # and only by a user holding the override permission (PRD 11.7).
            approved = (
                limit_check.requires_approval
                and data.override_credit_limit
                and ctx.has(Permission.CREDIT_LIMIT_OVERRIDE)
                and maker.has(Permission.CREDIT_LIMIT_OVERRIDE)
            )
            if not limit_check.allowed and not approved:
                raise ConflictError(limit_check.message, code="credit_limit_exceeded")
            warnings.append(limit_check.message)
            if approved:
                record_audit(
                    db,
                    action=AuditAction.CREDIT_LIMIT_OVERRIDDEN,
                    tenant_id=ctx.tenant_id,
                    actor_user_id=ctx.user_id,
                    entity_type="customer",
                    entity_id=sale.customer_id,
                    summary=limit_check.message,
                )

        sold_on = local_date(sold_at, ctx.tenant.timezone)
        due_date = credit_service.resolve_due_date(
            data.due_date_preset, data.due_date, today=sold_on
        )
        credit_transaction = credit_service.create_credit_transaction(
            db,
            ctx,
            kind=CreditKind.RECEIVABLE,
            amount=total_amount,
            branch_id=branch.id,
            customer_id=sale.customer_id,
            sale_id=sale.id,
            due_date=due_date,
            issued_on=sold_on,
            agreement_note=data.credit_note,
        )
        # Money taken at the till settles part of the receivable straight away;
        # the payment rows are the only place the amount is recorded.
        db.flush()
        for payment in sale.payments:
            payment.credit_transaction_id = credit_transaction.id
        db.flush()
        credit_service.recalculate(db, credit_transaction, today=sold_on)

    record_audit(
        db,
        action=AuditAction.SALE_COMPLETED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="sale",
        entity_id=sale.id,
        summary=f"Sale {sale.number} for {total_amount} {sale.currency}",
        payload={
            "branch_id": str(branch.id),
            "line_count": len(data.lines),
            "paid": str(paid),
            "balance": str(balance),
            # A sale a phone kept with no connection: who made it, when, and
            # from which prices, as against who sent it (the actor).
            **(
                {"made_by": str(maker.user_id), "made_by_name": maker.user.full_name}
                if maker is not ctx
                else {}
            ),
            **(
                {"sold_at": sold_at.isoformat(), "prices_from": data.prices_from.isoformat()}
                if data.prices_from is not None
                else {}
            ),
        },
    )
    if lowered:
        names = ", ".join(line["product"] for line in lowered)
        record_audit(
            db,
            action=AuditAction.SOLD_BELOW_PRICE,
            tenant_id=ctx.tenant_id,
            actor_user_id=ctx.user_id,
            entity_type="sale",
            entity_id=sale.id,
            summary=f"Sale {sale.number} below the shop's price: {names}",
            payload={"lines": lowered},
        )
    db.flush()
    db.refresh(sale)
    return SaleResult(sale=sale, credit_transaction=credit_transaction, warnings=warnings)


def _per_piece(cost: Decimal | None, units_per_pack: Decimal | None) -> Decimal | None:
    """A cost per pack as a cost per one of the product's own unit."""
    if cost is None:
        return None
    units = Decimal(units_per_pack or 1)
    return Decimal(cost) if units == ONE else quantize_money(Decimal(cost) / units)


def void_sale(db: Session, ctx: AuthContext, sale_id: uuid.UUID, *, reason: str) -> Sale:
    """Reverse a sale with compensating movements; nothing is deleted (PRD 1)."""
    ctx.require(Permission.SALE_VOID)
    # First of all, in the order that money coming in takes things: the
    # shop's money, then the debt.  Otherwise each could wait for the other.
    payment_check.one_at_a_time(db, ctx.tenant_id)
    # The sale is held until this is saved, and a return holds it the same
    # way.  Otherwise a return and a void of one sale at the same moment each
    # read it before the other was saved, and both put the goods back.
    sale = get_tenant_object(
        db, Sale, sale_id, ctx.tenant_id, label="Sale", for_update=True
    )
    ctx.require_branch(sale.branch_id)
    if sale.status == SaleStatus.VOIDED:
        raise ConflictError("This sale is already voided")
    if sale.returns:
        # Voiding reverses the whole sale's stock and money.  Doing that on top
        # of a return would put the returned units back twice and refund them
        # twice, so the returns have to be dealt with first.
        raise ConflictError(
            f"Sale {sale.number} has {count_of(len(sale.returns), 'return')} against it. "
            "Voiding it now would reverse the returned goods a second time.",
            code="sale_has_returns",
            details={"returns": [r.number for r in sale.returns]},
        )
    if not reason:
        raise ValidationError("A reason is required to void a sale")

    refs = MovementRefs(
        db,
        ctx.tenant_id,
        variant_ids=[line.variant_id for line in sale.lines],
        location_ids=[sale.location_id],
    )
    # Put back what this sale took off the shelf, and only that.  A line for
    # something the shop was not counting when it was sold — a delivery fee, a
    # repair — moved no stock, so there is none of it to put back, whatever
    # the product is set to today.
    took_stock = set(
        db.execute(
            select(StockMovement.variant_id).where(
                StockMovement.tenant_id == ctx.tenant_id,
                StockMovement.source_type == "sale",
                StockMovement.source_id == sale.id,
            )
        ).scalars()
    )
    for index, line in enumerate(sale.lines):
        if line.variant_id not in took_stock:
            continue
        post_movement(
            db,
            ctx,
            StockPosting(
                variant_id=line.variant_id,
                location_id=sale.location_id,
                quantity=line.base_quantity,
                reason=MovementReason.SALE_VOID,
                unit_cost=_per_piece(line.unit_cost, line.units_per_pack),
                source_type="sale_void",
                source_id=sale.id,
                idempotency_key=f"sale-void:{sale.id}:{index}",
                note=f"Void of sale {sale.number}: {reason}",
            ),
            refs=refs,
        )

    credit_transaction = db.execute(
        tenant_query(CreditTransaction, ctx.tenant_id).where(
            CreditTransaction.sale_id == sale.id
        )
    ).scalar_one_or_none()
    if credit_transaction is not None and credit_transaction.cancelled_at is None:
        credit_service.cancel_transaction(
            db, ctx, credit_transaction.id, reason=f"Sale {sale.number} voided: {reason}"
        )

    # The money is still in the owner's account: it goes back among what came
    # in with no sale, where somebody sees that it has to be given back.
    payment_check.let_go(db, sale.payments)

    sale.status = SaleStatus.VOIDED
    sale.voided_at = utcnow()
    sale.voided_by_id = ctx.user_id
    sale.void_reason = reason

    record_audit(
        db,
        action=AuditAction.SALE_VOIDED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="sale",
        entity_id=sale.id,
        summary=f"Voided sale {sale.number}",
        payload={"reason": reason, "total": str(sale.total_amount)},
    )
    db.flush()
    return sale


# --------------------------------------------------------------------------- #
# Returns and refunds (PRD 1, 10)
# --------------------------------------------------------------------------- #
#
# A return is its own document, never an edit of the sale.  The sale keeps the
# prices, discounts, tax and cost snapshots it was agreed at; a SaleReturn
# records what came back, when, who took it and what it was worth.
#
# Three things have to agree, so each is derived rather than supplied:
#
# * **Stock.**  Returned goods come back on the ledger as SALE_RETURN.  Goods
#   not fit to sell again come back and are then written off as LOSS, so the
#   damage is a movement with a reason and an actor rather than a silent
#   absence.  This follows the choice already made for transfer shortfalls.
# * **Value.**  Carried from the sale's own line, pro-rata for a part return,
#   with the last return of a line taking the remainder exactly so the parts
#   always sum back to the whole.  Never recomputed from the catalogue, which
#   may have moved since the sale.
# * **Money.**  A customer who still owes on the sale is not handed cash: the
#   return comes off what they owe first, and only the rest is paid back.  A
#   refund can never exceed what was actually taken for the sale.


@dataclass(slots=True)
class ReturnLineInput:
    sale_line_id: uuid.UUID
    #: In what the line was sold in — cartons, for a line sold by the carton —
    #: unless ``in_product_unit``.
    quantity: Decimal
    #: False when the goods cannot be sold again.
    restock: bool = True
    #: The quantity is the product's own unit: six bars back out of a carton.
    in_product_unit: bool = False


@dataclass(slots=True)
class SaleReturnInput:
    lines: list[ReturnLineInput]
    reason: str
    #: How money goes back when any is owed to the customer.  Defaults to the
    #: method they paid with, falling back to cash.
    refund_method: PaymentMethod | None = None
    returned_at: datetime | None = None
    note: str | None = None
    idempotency_key: str | None = None


@dataclass(slots=True)
class ReturnedSoFar:
    #: In the product's own unit, whatever each return was made in.
    base_quantity: Decimal = ZERO
    #: The line's price before discount, given back so far.
    gross: Decimal = ZERO
    discount: Decimal = ZERO
    tax: Decimal = ZERO


def returned_so_far(
    db: Session, tenant_id: uuid.UUID, sale_id: uuid.UUID
) -> dict[uuid.UUID, ReturnedSoFar]:
    """What each line of this sale has already given back."""
    rows = db.execute(
        select(
            SaleReturnLine.sale_line_id,
            func.coalesce(
                func.sum(SaleReturnLine.quantity * SaleReturnLine.units_per_pack), 0
            ),
            # A return line's total is its gross less its discount plus its tax.
            func.coalesce(
                func.sum(
                    SaleReturnLine.line_total
                    - SaleReturnLine.tax_amount
                    + SaleReturnLine.discount_amount
                ),
                0,
            ),
            func.coalesce(func.sum(SaleReturnLine.discount_amount), 0),
            func.coalesce(func.sum(SaleReturnLine.tax_amount), 0),
        )
        .join(SaleReturn, SaleReturn.id == SaleReturnLine.sale_return_id)
        .where(SaleReturn.tenant_id == tenant_id, SaleReturn.sale_id == sale_id)
        .group_by(SaleReturnLine.sale_line_id)
    )
    return {
        row[0]: ReturnedSoFar(
            base_quantity=quantize_quantity(Decimal(row[1] or 0)),
            gross=Decimal(row[2] or 0),
            discount=Decimal(row[3] or 0),
            tax=Decimal(row[4] or 0),
        )
        for row in rows
    }


def _in_line_unit(base: Decimal, units: Decimal) -> Decimal:
    """So many of the product's own unit as so many of the line's packs.

    Rounded down, so sending it straight back never asks for more than is
    left; where it is not exact, part of a pack is left and the line's own
    unit cannot say it — ask in the product's unit instead.
    """
    if units == ONE:
        return base
    return (base / units).quantize(Decimal("0.001"), rounding=ROUND_DOWN)


def returnable(db: Session, ctx: AuthContext, sale_id: uuid.UUID) -> list[dict]:
    """Each line of a sale with how much of it can still come back.

    Quantities are in what the line was sold in — cartons for a line sold by
    the carton — and again in the product's own unit, which is the one to
    use once part of a pack has come back.
    """
    ctx.require(Permission.SALE_VIEW)
    sale = get_tenant_object(db, Sale, sale_id, ctx.tenant_id, label="Sale")
    ctx.require_branch(sale.branch_id)
    already = returned_so_far(db, ctx.tenant_id, sale.id)
    # What each product is counted in, so "18 pcs" or "2.5 kg" can be said.
    units = dict(
        db.execute(
            select(Product.id, Product.unit_of_measure).where(
                Product.tenant_id == ctx.tenant_id,
                Product.id.in_({line.product_id for line in sale.lines}),
            )
        ).all()
    )
    out = []
    for line in sale.lines:
        per = Decimal(line.units_per_pack or 1)
        back = already.get(line.id, ReturnedSoFar()).base_quantity
        left = line.base_quantity - back
        out.append(
            {
                "sale_line_id": str(line.id),
                "variant_id": str(line.variant_id),
                "description": line.description,
                "pack_name": line.pack_name,
                "units_per_pack": str(per),
                "unit": units.get(line.product_id),
                "quantity_sold": str(Decimal(line.quantity)),
                "quantity_returned": str(_in_line_unit(back, per)),
                "quantity_returnable": str(_in_line_unit(left, per)),
                "base_quantity_sold": str(line.base_quantity),
                "base_quantity_returned": str(back),
                "base_quantity_returnable": str(left),
                "unit_price": str(Decimal(line.unit_price)),
            }
        )
    return out


def _line_value(
    line: SaleLine, base: Decimal, already: ReturnedSoFar
) -> tuple[Decimal, Decimal, Decimal, Decimal]:
    """The returned share of this line's price, discount, tax and total.

    ``base`` is in the product's own unit, so a part of a pack takes its part
    of the pack's price.  Pro-rata, except for the return that takes the rest
    of a line: that one gets exactly what is left, so returning a line in two
    goes gives back the same total as returning it in one and no cent is lost
    to rounding.
    """
    sold = line.base_quantity
    remaining = sold - already.base_quantity
    line_gross = quantize_money(Decimal(line.unit_price) * Decimal(line.quantity))
    if base == remaining:
        gross = quantize_money(line_gross - already.gross)
        discount = quantize_money(Decimal(line.discount_amount) - already.discount)
        tax = quantize_money(Decimal(line.tax_amount) - already.tax)
    else:
        share = base / sold
        gross = quantize_money(line_gross * share)
        discount = quantize_money(Decimal(line.discount_amount) * share)
        tax = quantize_money(Decimal(line.tax_amount) * share)
    return gross, discount, tax, quantize_money(gross - discount + tax)


def _said(base: Decimal, line: SaleLine, in_packs: bool) -> str:
    """A returned quantity the way it was asked: "2 Carton", or "6"."""
    units = Decimal(line.units_per_pack or 1)
    if in_packs and line.pack_name and units != ONE:
        packs = base / units
        if packs == packs.quantize(Decimal("0.001")):
            return f"{plain_quantity(packs)} {line.pack_name}"
    return plain_quantity(base)


def create_sale_return(
    db: Session, ctx: AuthContext, sale_id: uuid.UUID, data: SaleReturnInput
) -> SaleReturn:
    """Take goods back from a sale and give the value back (PRD 1, 10)."""
    ctx.require(Permission.SALE_REFUND)
    if ctx.tenant.is_read_only:
        from app.core.errors import SubscriptionInactive

        raise SubscriptionInactive(
            "This account is read-only. Renew the subscription to record returns."
        )
    if not data.lines:
        raise ValidationError("A return needs at least one line")
    if not (data.reason or "").strip():
        raise ValidationError("A reason is required to take goods back")
    if data.refund_method == PaymentMethod.CREDIT_NOTE:
        # credit_note is how the service records value taken off a balance.
        # Letting a caller pick it for the cash leg would label real money
        # leaving the till as if nothing had moved.
        raise ValidationError(
            "'credit_note' is not a way to hand money back. Value owed against an "
            "outstanding balance is credited automatically.",
            details={
                "allowed": [m.value for m in PaymentMethod if m != PaymentMethod.CREDIT_NOTE]
            },
        )

    returned_at = data.returned_at or utcnow()
    # Returns of one business queue here, before anything is read.  What can
    # still be returned is then counted with no other return half-written,
    # so two tills cannot both hand back the same goods; and a return sent
    # twice at the same moment finds itself already recorded.
    numbers = queue_for_number(
        db, SaleReturn, ctx.tenant_id, "sale_return", now=returned_at
    )
    if data.idempotency_key:
        existing = db.execute(
            tenant_query(SaleReturn, ctx.tenant_id).where(
                SaleReturn.idempotency_key == data.idempotency_key
            )
        ).scalar_one_or_none()
        if existing is not None:
            return existing

    # Held until the return is saved, as a void holds it: see ``void_sale``.
    sale = get_tenant_object(
        db, Sale, sale_id, ctx.tenant_id, label="Sale", for_update=True
    )
    ctx.require_branch(sale.branch_id)
    if sale.status == SaleStatus.VOIDED:
        raise ConflictError(
            "This sale was voided, so there is nothing to return against. "
            "A void already reversed its stock and its money."
        )

    by_id = {line.id: line for line in sale.lines}
    already = returned_so_far(db, ctx.tenant_id, sale.id)

    # Counted in the product's own unit, whichever way each was asked, so a
    # carton and six loose bars of it add up.
    wanted: dict[uuid.UUID, Decimal] = {}
    in_packs: dict[uuid.UUID, bool] = {}
    restock_of: dict[uuid.UUID, bool] = {}
    for line_input in data.lines:
        line = by_id.get(line_input.sale_line_id)
        if line is None:
            raise NotFoundError("That line is not part of this sale")
        quantity = quantize_quantity(Decimal(line_input.quantity))
        if quantity <= 0:
            raise ValidationError("Return quantities must be positive")
        units = Decimal(line.units_per_pack or 1)
        base = quantity if line_input.in_product_unit else as_base_quantity(quantity, units)
        wanted[line.id] = wanted.get(line.id, ZERO) + base
        in_packs[line.id] = in_packs.get(line.id, True) and not (
            line_input.in_product_unit and units != ONE
        )
        # Two entries for one line with different handling would be ambiguous;
        # the stricter answer wins, so damage is never quietly restocked.
        restock_of[line.id] = restock_of.get(line.id, True) and line_input.restock

    for line_id, base in wanted.items():
        line = by_id[line_id]
        remaining = line.base_quantity - already.get(line_id, ReturnedSoFar()).base_quantity
        if base > remaining:
            raise ValidationError(
                f"Only {_said(remaining, line, in_packs[line_id])} of {line.description} "
                f"can still be returned; {_said(base, line, in_packs[line_id])} was asked for.",
                code="return_exceeds_sold",
                details={
                    "sale_line_id": str(line_id),
                    "returnable": str(remaining),
                    "requested": str(base),
                },
            )

    sale_return = SaleReturn(
        tenant_id=ctx.tenant_id,
        number=numbers.take(),
        sale_id=sale.id,
        branch_id=sale.branch_id,
        location_id=sale.location_id,
        customer_id=sale.customer_id,
        returned_at=returned_at,
        reason=data.reason.strip(),
        subtotal=ZERO,
        discount_total=ZERO,
        tax_total=ZERO,
        total_amount=ZERO,
        cost_total=ZERO,
        currency=sale.currency,
        note=data.note,
        idempotency_key=data.idempotency_key,
        created_by_id=ctx.user_id,
    )
    # Appended through the relationship, not db.add: the sale's ``returns`` are
    # eagerly loaded, so a row attached by foreign key alone would leave the
    # collection stale and ``returned_total`` reading zero.
    sale.returns.append(sale_return)
    db.flush()

    refs = MovementRefs(
        db,
        ctx.tenant_id,
        variant_ids=[by_id[line_id].variant_id for line_id in wanted],
        location_ids=[sale.location_id],
    )

    subtotal = discount_total = tax_total = total = cost_total = ZERO
    for index, (line_id, base) in enumerate(wanted.items()):
        line = by_id[line_id]
        units = Decimal(line.units_per_pack or 1)
        gross, discount, tax, line_total = _line_value(
            line, base, already.get(line_id, ReturnedSoFar())
        )
        restock = restock_of[line_id]
        piece_cost = _per_piece(line.unit_cost, units)

        # Recorded in what it was asked in: whole cartons as cartons, loose
        # bars from a carton as bars at a bar's share of the carton's price.
        if in_packs[line_id]:
            quantity, pack_name, per = base / units, line.pack_name, units
            unit_price, unit_cost = Decimal(line.unit_price), line.unit_cost
        else:
            quantity, pack_name, per = base, None, ONE
            unit_price = _per_piece(line.unit_price, units) or ZERO
            unit_cost = piece_cost

        sale_return.lines.append(
            SaleReturnLine(
                sale_return_id=sale_return.id,
                sale_line_id=line.id,
                product_id=line.product_id,
                variant_id=line.variant_id,
                description=line.description,
                quantity=quantity,
                pack_name=pack_name,
                units_per_pack=per,
                unit_price=unit_price,
                discount_amount=discount,
                tax_rate=line.tax_rate,
                tax_amount=tax,
                line_total=line_total,
                unit_cost=unit_cost,
                restock=restock,
            )
        )

        subtotal = quantize_money(subtotal + gross)
        discount_total = quantize_money(discount_total + discount)
        tax_total = quantize_money(tax_total + tax)
        total = quantize_money(total + line_total)
        if line.unit_cost is not None:
            cost_total = quantize_money(cost_total + Decimal(line.unit_cost) * base / units)

        if refs.variant(line.variant_id).product.track_stock:
            post_movement(
                db,
                ctx,
                StockPosting(
                    variant_id=line.variant_id,
                    location_id=sale.location_id,
                    quantity=base,
                    reason=MovementReason.SALE_RETURN,
                    unit_cost=piece_cost,
                    source_type="sale_return",
                    source_id=sale_return.id,
                    idempotency_key=f"return:{sale_return.id}:{index}",
                    note=f"Return {sale_return.number} of sale {sale.number}",
                ),
                occurred_at=returned_at,
                refs=refs,
            )
            if not restock:
                # The goods came back and are not sellable.  Writing them off
                # here keeps the loss on the ledger with a reason and an actor,
                # the same way a transfer shortfall is handled.
                post_movement(
                    db,
                    ctx,
                    StockPosting(
                        variant_id=line.variant_id,
                        location_id=sale.location_id,
                        quantity=-base,
                        reason=MovementReason.LOSS,
                        unit_cost=piece_cost,
                        source_type="sale_return",
                        source_id=sale_return.id,
                        idempotency_key=f"return-loss:{sale_return.id}:{index}",
                        note=(
                            f"Return {sale_return.number}: not fit to sell again "
                            f"({sale_return.reason})"
                        ),
                    ),
                    occurred_at=returned_at,
                    # Writing off what just arrived cannot be refused for stock.
                    allow_negative=True,
                    refs=refs,
                )

    sale_return.subtotal = subtotal
    sale_return.discount_total = discount_total
    sale_return.tax_total = tax_total
    sale_return.total_amount = total
    sale_return.cost_total = cost_total
    db.flush()

    _settle(db, ctx, sale, sale_return, data)

    record_audit(
        db,
        action=AuditAction.SALE_RETURNED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="sale_return",
        entity_id=sale_return.id,
        summary=(
            f"Return {sale_return.number} of sale {sale.number} for "
            f"{sale_return.total_amount} {sale_return.currency}: {sale_return.reason}"
        ),
        payload={
            "sale_id": str(sale.id),
            "line_count": len(sale_return.lines),
            "refunded": str(sale_return.refunded_amount),
            "credited": str(sale_return.credited_amount),
            "restocked": [str(line.quantity) for line in sale_return.lines if line.restock],
        },
    )
    db.flush()
    return sale_return


def _settle(
    db: Session, ctx: AuthContext, sale: Sale, sale_return: SaleReturn, data: SaleReturnInput
) -> None:
    """Put the value back: against what is owed first, then in the customer's hand.

    Handing cash to someone who still owes money on the same sale would be
    paying them twice, so an outstanding balance absorbs the return first.
    What is left can only be paid back up to what was actually taken for this
    sale — the business cannot refund money it never received.
    """
    value = Decimal(sale_return.total_amount)
    if value <= ZERO:
        sale_return.refund_method = RefundMethod.NONE
        return

    # Held until this is saved, as a payment on it holds it.  Otherwise the two
    # at one moment each reckon from the same balance, and the one saved first
    # is lost from the debt.
    credit_transaction = credit_service.debt_of_sale(db, ctx.tenant_id, sale.id)
    if credit_transaction is not None:
        # And what was paid on it a moment ago counts as taken.
        db.refresh(sale, ["payments"])

    outstanding = Decimal(credit_transaction.balance) if credit_transaction else ZERO
    credited = min(value, max(outstanding, ZERO))
    refundable = quantize_money(value - credited)

    # Never more than was taken for this sale.
    taken = ZERO
    for payment in sale.payments:
        if payment.is_reversed:
            continue
        amount = Decimal(payment.amount)
        taken += amount if payment.direction == PaymentDirection.IN else -amount
    refunded = min(refundable, max(taken, ZERO))

    if credited > ZERO and credit_transaction is not None:
        credit_transaction.payments.append(
            Payment(
                tenant_id=ctx.tenant_id,
                direction=PaymentDirection.IN,
                # Not money through the till: value taken off what was owed.
                method=PaymentMethod.CREDIT_NOTE,
                amount=quantize_money(credited),
                currency=sale_return.currency,
                paid_at=sale_return.returned_at,
                branch_id=sale_return.branch_id,
                # Deliberately not linked to the sale: the sale's own balance
                # already falls by the returned value, and counting it twice
                # would make the sale look overpaid.
                credit_transaction_id=credit_transaction.id,
                customer_id=sale_return.customer_id,
                reference=sale_return.number,
                note=f"Return {sale_return.number}: {sale_return.reason}",
                idempotency_key=(
                    f"{credit_service.RETURN_CREDIT_KEY}{sale_return.id}"
                    if sale_return.id
                    else None
                ),
                created_by_id=ctx.user_id,
            )
        )
        db.flush()
        credit_service.recalculate(
            db, credit_transaction, today=local_date(sale_return.returned_at, ctx.tenant.timezone)
        )

    if refunded > ZERO:
        sale.payments.append(
            Payment(
                tenant_id=ctx.tenant_id,
                direction=PaymentDirection.OUT,
                method=data.refund_method or _original_method(sale),
                amount=quantize_money(refunded),
                currency=sale_return.currency,
                paid_at=sale_return.returned_at,
                branch_id=sale_return.branch_id,
                sale_id=sale.id,
                customer_id=sale_return.customer_id,
                reference=sale_return.number,
                note=f"Refund for return {sale_return.number}",
                idempotency_key=f"{credit_service.RETURN_REFUND_KEY}{sale_return.id}",
                created_by_id=ctx.user_id,
            )
        )

    sale_return.credited_amount = quantize_money(credited)
    sale_return.refunded_amount = quantize_money(refunded)
    if credited > ZERO and refunded > ZERO:
        sale_return.refund_method = RefundMethod.MIXED
    elif credited > ZERO:
        sale_return.refund_method = RefundMethod.CREDIT
    elif refunded > ZERO:
        sale_return.refund_method = RefundMethod.CASH
    else:
        sale_return.refund_method = RefundMethod.NONE
    db.flush()


def _original_method(sale: Sale) -> PaymentMethod:
    """Refund the way they paid, falling back to cash."""
    for payment in sale.payments:
        if (
            not payment.is_reversed
            and payment.direction == PaymentDirection.IN
            and payment.method != PaymentMethod.CREDIT_NOTE
        ):
            return payment.method
    return PaymentMethod.CASH
