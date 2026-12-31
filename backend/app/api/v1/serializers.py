"""Model → response conversions that respect what the caller may see."""

from __future__ import annotations

import uuid
from datetime import date
from decimal import Decimal

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.permissions import Permission
from app.core.tenancy import AuthContext
from app.models.catalogue import Product, ProductPack, ProductVariant
from app.models.commerce import Quotation
from app.models.credit import CreditTransaction
from app.models.inventory import StockBalance
from app.models.sales import Payment, Sale, SaleReturn
from app.schemas.catalogue import PackOut, ProductOut, VariantOut
from app.schemas.operations import (
    CreditTransactionOut,
    PaymentOut,
    QuotationOut,
    SaleLineOut,
    SaleOut,
    SaleReturnLineOut,
    SaleReturnOut,
)
from app.services.inventory import classify_stock_level
from app.services.storage import public_file_url


def variant_out(
    ctx: AuthContext,
    variant: ProductVariant,
    quantity: Decimal | None = None,
    pack: ProductPack | None = None,
) -> VariantOut:
    """A variant and its packs; ``pack`` is the one a barcode scan found."""
    show_cost = ctx.has(Permission.COST_VIEW)
    return VariantOut(
        id=variant.id,
        product_id=variant.product_id,
        product_name=variant.product.name if variant.product else None,
        display_name=variant.display_name,
        unit_of_measure=variant.product.unit_of_measure if variant.product else None,
        name=variant.name,
        sku=variant.sku,
        barcode=variant.barcode,
        is_default=variant.is_default,
        selling_price=variant.selling_price,
        tax_rate=variant.tax_rate,
        min_stock=variant.min_stock,
        reorder_level=variant.reorder_level,
        quantity_on_hand=quantity,
        purchase_price=variant.purchase_price if show_cost else None,
        transport_cost=variant.transport_cost if show_cost else None,
        other_costs=variant.other_costs if show_cost else None,
        landed_cost=variant.landed_cost if show_cost else None,
        average_cost=variant.average_cost if show_cost else None,
        packs=[pack_out(pack, show_cost) for pack in variant.packs],
        pack=pack_out(pack, show_cost) if pack is not None else None,
    )


def pack_out(pack: ProductPack, show_cost: bool) -> PackOut:
    return PackOut(
        id=pack.id,
        name=pack.name,
        units=pack.units,
        barcode=pack.barcode,
        selling_price=pack.selling_price,
        price=pack.price(),
        purchase_price=pack.purchase_price if show_cost else None,
    )


def stock_totals(
    db: Session,
    ctx: AuthContext,
    product_ids: list[uuid.UUID],
    branch_id: uuid.UUID | None = None,
) -> dict[uuid.UUID, Decimal]:
    """On-hand per variant, limited to the branches this user may see.

    With ``branch_id``, that one branch's shelf only: what a till selling
    from it can hand over.  It has to be one of the user's own.
    """
    if not product_ids:
        return {}
    if branch_id is not None:
        ctx.require_branch(branch_id)
        branch_ids = [branch_id]
    else:
        branch_ids = ctx.visible_branch_ids(db)
    if not branch_ids:
        return {}
    rows = db.execute(
        select(StockBalance.variant_id, func.sum(StockBalance.quantity))
        .where(
            StockBalance.tenant_id == ctx.tenant_id,
            StockBalance.product_id.in_(product_ids),
            StockBalance.branch_id.in_(branch_ids),
        )
        .group_by(StockBalance.variant_id)
    )
    totals = {row[0]: Decimal(row[1] or 0) for row in rows}
    if branch_id is not None:
        # One shelf, counted: what is counted and not on it has none there,
        # rather than an amount nobody knows.
        counted = db.execute(
            select(ProductVariant.id)
            .join(Product, Product.id == ProductVariant.product_id)
            .where(
                Product.tenant_id == ctx.tenant_id,
                Product.id.in_(product_ids),
                Product.track_stock.is_(True),
            )
        ).scalars()
        for variant_id in counted:
            totals.setdefault(variant_id, Decimal("0"))
    return totals


def product_out(
    ctx: AuthContext, product: Product, stock: dict[uuid.UUID, Decimal] | None = None
) -> ProductOut:
    stock = stock or {}
    variants = [
        variant_out(ctx, variant, stock.get(variant.id)) for variant in product.variants
    ]
    total = sum((stock.get(v.id, Decimal("0")) for v in product.variants), Decimal("0"))
    default = product.default_variant
    status = (
        classify_stock_level(total, default.min_stock, default.reorder_level)
        if product.track_stock
        else None
    )
    return ProductOut(
        id=product.id,
        name=product.name,
        local_name=product.local_name,
        sku=product.sku,
        description=product.description,
        brand=product.brand,
        unit_of_measure=product.unit_of_measure,
        category_id=product.category_id,
        category_name=product.category.name if product.category else None,
        is_active=product.is_active,
        is_published=product.is_published,
        on_marketplace=product.on_marketplace,
        track_stock=product.track_stock,
        image_asset_id=product.image_asset_id,
        image_url=public_file_url(product.image_asset_id) if product.image_asset_id else None,
        variants=variants,
        quantity_on_hand=total if product.track_stock else None,
        stock_status=status,
    )


def sale_return_out(ctx: AuthContext, sale_return: SaleReturn) -> SaleReturnOut:
    show_cost = ctx.has(Permission.COST_VIEW)
    return SaleReturnOut(
        id=sale_return.id,
        number=sale_return.number,
        sale_id=sale_return.sale_id,
        branch_id=sale_return.branch_id,
        customer_id=sale_return.customer_id,
        returned_at=sale_return.returned_at,
        reason=sale_return.reason,
        subtotal=sale_return.subtotal,
        discount_total=sale_return.discount_total,
        tax_total=sale_return.tax_total,
        total_amount=sale_return.total_amount,
        currency=sale_return.currency,
        refund_method=str(sale_return.refund_method),
        refunded_amount=sale_return.refunded_amount,
        credited_amount=sale_return.credited_amount,
        note=sale_return.note,
        lines=[
            SaleReturnLineOut(
                id=line.id,
                sale_line_id=line.sale_line_id,
                product_id=line.product_id,
                variant_id=line.variant_id,
                description=line.description,
                quantity=line.quantity,
                pack_name=line.pack_name,
                units_per_pack=line.units_per_pack,
                base_quantity=line.base_quantity,
                unit_price=line.unit_price,
                discount_amount=line.discount_amount,
                tax_rate=line.tax_rate,
                tax_amount=line.tax_amount,
                line_total=line.line_total,
                restock=line.restock,
                unit_cost=line.unit_cost if show_cost else None,
            )
            for line in sale_return.lines
        ],
        cost_total=sale_return.cost_total if show_cost else None,
    )


def sale_out(
    ctx: AuthContext,
    sale: Sale,
    *,
    customer_name: str | None = None,
    salesperson_name: str | None = None,
    voided_by_name: str | None = None,
) -> SaleOut:
    show_cost = ctx.has(Permission.COST_VIEW)
    return SaleOut(
        id=sale.id,
        number=sale.number,
        branch_id=sale.branch_id,
        customer_id=sale.customer_id,
        customer_name=customer_name,
        salesperson_id=sale.salesperson_id,
        salesperson_name=salesperson_name,
        status=str(sale.status),
        sold_at=sale.sold_at,
        subtotal=sale.subtotal,
        discount_total=sale.discount_total,
        tax_total=sale.tax_total,
        total_amount=sale.total_amount,
        currency=sale.currency,
        amount_paid=sale.amount_paid,
        balance_due=sale.balance_due,
        note=sale.note,
        lines=[
            SaleLineOut(
                id=line.id,
                product_id=line.product_id,
                variant_id=line.variant_id,
                description=line.description,
                quantity=line.quantity,
                pack_name=line.pack_name,
                units_per_pack=line.units_per_pack,
                base_quantity=line.base_quantity,
                unit_price=line.unit_price,
                discount_amount=line.discount_amount,
                tax_rate=line.tax_rate,
                tax_amount=line.tax_amount,
                line_total=line.line_total,
                unit_cost=line.unit_cost if show_cost else None,
            )
            for line in sale.lines
        ],
        payments=[PaymentOut.model_validate(p) for p in sale.payments],
        cost_total=sale.cost_total if show_cost else None,
        gross_profit=sale.gross_profit if show_cost else None,
        returned_total=sale.returned_total,
        effective_total=sale.effective_total,
        returns=[sale_return_out(ctx, r) for r in sale.returns],
        voided_at=sale.voided_at,
        voided_by_name=voided_by_name,
        void_reason=sale.void_reason,
    )


def credit_out(
    transaction: CreditTransaction,
    *,
    counterparty_name: str | None = None,
    today=None,
    tz_name: str | None = None,
) -> CreditTransactionOut:
    from app.core.clock import local_today
    from app.services.credit import is_overdue

    today = today or local_today(tz_name)
    overdue = is_overdue(transaction, today=today)
    return CreditTransactionOut(
        id=transaction.id,
        reference=transaction.reference,
        kind=transaction.kind,
        status=str(transaction.status),
        branch_id=transaction.branch_id,
        customer_id=transaction.customer_id,
        supplier_id=transaction.supplier_id,
        sale_id=transaction.sale_id,
        purchase_id=transaction.purchase_id,
        original_amount=transaction.original_amount,
        amount_paid=transaction.amount_paid,
        balance=transaction.balance,
        currency=transaction.currency,
        issued_on=transaction.issued_on,
        due_date=transaction.due_date,
        agreement_note=transaction.agreement_note,
        what_for=transaction.what_for,
        counterparty_name=counterparty_name,
        is_overdue=overdue,
        days_overdue=(
            (today - transaction.due_date).days
            if overdue and transaction.due_date
            else None
        ),
    )


def debt_payments_out(db: Session, payments: list[Payment]) -> list[PaymentOut]:
    """A debt's payments, each saying what it was handed over with."""
    from app.services import credit, payment_check

    whole = payment_check.handed_over(db, payments) if payments else {}
    listed = []
    for payment in payments:
        payload = PaymentOut.model_validate(payment)
        if payment.handover_id is not None and not payment.is_reversed:
            payload.handover_amount = whole[payment.id]
        payload.by_itself = credit.made_by_money(payment) and payment.created_by_id is None
        listed.append(payload)
    return listed


def quotation_out(
    quotation: Quotation,
    *,
    include_share: bool = True,
    slips_to_check: int | None = None,
    slips_found: int | None = None,
    today: date | None = None,
) -> QuotationOut:
    """One proforma as the API shows it.

    ``today`` is the day where the shop is, which says whether it still holds.
    ``slips_to_check`` and ``slips_found`` are passed by a caller that has
    already counted them for a whole page; left out, they are read off this
    one proforma.
    """
    from app.models.commerce import PaymentSlipStatus
    from app.services.commerce import EDITABLE_STATUSES, quotation_status_for, share_links

    def counted(status: PaymentSlipStatus) -> int:
        return sum(1 for slip in quotation.payment_slips if slip.status == status)

    payload = QuotationOut.model_validate(quotation)
    payload.slips_to_check = (
        slips_to_check
        if slips_to_check is not None
        else counted(PaymentSlipStatus.SUBMITTED)
    )
    payload.slips_found = (
        slips_found if slips_found is not None else counted(PaymentSlipStatus.ACCEPTED)
    )
    payload.status = str(
        quotation_status_for(
            quotation,
            today=today,
            has_payment=payload.slips_to_check + payload.slips_found > 0,
        )
    )
    if quotation.marketplace_request_id is not None:
        # Worth telling the shop: a marketplace request means the buyer is
        # probably asking others too, so a sharp price matters.  It says
        # nothing about who else was asked.
        payload.source = "marketplace"
    else:
        payload.source = "staff" if quotation.created_by_id else "storefront"
    payload.can_edit = quotation.status in EDITABLE_STATUSES
    if include_share:
        payload.share = share_links(quotation)
    return payload
