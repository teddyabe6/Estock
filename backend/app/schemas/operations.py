"""Schemas for stock, sales, purchasing, credit and commerce operations."""

from __future__ import annotations

import uuid
from datetime import date, datetime
from decimal import Decimal
from typing import Literal

from pydantic import BaseModel, EmailStr, Field, field_validator, model_validator

from app.core.phone import telegram_username
from app.models.credit import CreditKind, FollowUpKind
from app.models.expenses import ExpenseCategory
from app.models.inventory import MovementReason
from app.models.sales import PaymentMethod
from app.schemas.common import Schema

# --------------------------------------------------------------------------- #
# Stock
# --------------------------------------------------------------------------- #


class StockAdjustIn(BaseModel):
    variant_id: uuid.UUID
    location_id: uuid.UUID
    quantity: Decimal = Field(description="Signed: negative removes stock")
    reason: MovementReason
    note: str = Field(min_length=3, max_length=255, description="Required for the audit trail")

    @model_validator(mode="after")
    def _non_zero(self):
        if self.quantity == 0:
            raise ValueError("Quantity cannot be zero")
        return self


class MovementOut(Schema):
    id: uuid.UUID
    product_id: uuid.UUID
    variant_id: uuid.UUID
    branch_id: uuid.UUID
    location_id: uuid.UUID
    quantity: Decimal
    balance_after: Decimal
    reason: MovementReason
    note: str | None = None
    occurred_at: datetime
    source_type: str | None = None
    source_id: uuid.UUID | None = None
    #: Resolved for the ledger, so a reader is not left holding identifiers.
    #: A client cannot resolve them itself without fetching the whole
    #: catalogue, and silently mislabels everything past the page it fetched.
    product_name: str | None = None
    branch_name: str | None = None
    by_name: str | None = None


class StockLevelOut(BaseModel):
    product_id: uuid.UUID
    variant_id: uuid.UUID
    name: str
    branch_id: uuid.UUID
    branch_name: str | None = None
    #: What the row can be grouped and filtered by besides its branch.
    category_id: uuid.UUID | None = None
    category_name: str | None = None
    quantity: Decimal
    min_stock: Decimal | None = None
    reorder_level: Decimal | None = None
    status: str


class BranchStockSetupOut(BaseModel):
    """A branch with nothing recorded against it yet."""

    branch_id: uuid.UUID
    branch_name: str
    location_id: uuid.UUID | None = None
    product_count: int


class OpeningSheetRowOut(BaseModel):
    product_id: uuid.UUID
    variant_id: uuid.UUID
    name: str
    sku: str | None = None
    unit: str
    #: What this location holds now; the guide posts the difference.
    quantity: Decimal


class OpeningSheetOut(BaseModel):
    branch_id: uuid.UUID
    branch_name: str
    location_id: uuid.UUID
    location_name: str
    rows: list[OpeningSheetRowOut]
    total: int
    limit: int
    offset: int
    #: Products already carrying a quantity here, out of the catalogue total.
    recorded: int
    product_count: int


class OpeningStockLineIn(BaseModel):
    variant_id: uuid.UUID
    #: Counted on the shelf, not a change.  Zero is a legitimate answer.
    quantity: Decimal = Field(ge=0)


class OpeningStockIn(BaseModel):
    branch_id: uuid.UUID
    lines: list[OpeningStockLineIn] = Field(min_length=1)
    note: str | None = Field(None, max_length=255)
    #: Lets a retried submit of a long sheet land once.
    idempotency_key: str | None = Field(None, max_length=64)


class OpeningStockOut(BaseModel):
    branch_id: uuid.UUID
    #: Lines that moved the ledger.  A quantity that was already right is not
    #: one of them, which is why this can be fewer than was submitted.
    recorded: int
    unchanged: int
    movements: list[MovementOut] = []


class StockOverviewBranch(BaseModel):
    branch_id: uuid.UUID
    name: str
    is_default: bool
    #: Everything this branch holds of the products in the overview.
    total: Decimal


class StockOverviewRow(BaseModel):
    product_id: uuid.UUID
    variant_id: uuid.UUID
    name: str
    sku: str | None = None
    unit: str
    #: What the row groups under, when the list is asked for by category.
    category_name: str | None = None
    min_stock: Decimal | None = None
    reorder_level: Decimal | None = None
    #: One entry per branch in ``StockOverviewOut.branches``, zeroes included.
    quantities: dict[uuid.UUID, Decimal]
    #: The branches that have ever carried this variant.  A branch outside
    #: this list holds none of it because it does not stock it, not because
    #: it has run out — a distinction the zero in ``quantities`` loses.
    stocked_at: list[uuid.UUID] = Field(default_factory=list)
    total: Decimal
    #: Judged on the combined total: an item is only short when no branch has
    #: enough to send.
    status: str


class StockOverviewOut(BaseModel):
    branches: list[StockOverviewBranch]
    rows: list[StockOverviewRow]
    grand_total: Decimal
    #: Products matching the filter.  The totals cover all of them; ``rows``
    #: is the requested page.
    total: int
    limit: int
    offset: int


class TransferLineIn(BaseModel):
    variant_id: uuid.UUID
    quantity: Decimal = Field(gt=0)


class TransferIn(BaseModel):
    from_location_id: uuid.UUID
    to_location_id: uuid.UUID
    lines: list[TransferLineIn] = Field(min_length=1)
    note: str | None = Field(None, max_length=2000)
    #: Send it in the same breath as writing it down.  Somebody loading a
    #: lorry is doing one thing, not two, and a client that made it two
    #: calls would leave a draft behind every time the second one failed —
    #: a transfer nobody sent, sitting in the list looking like stock on
    #: its way.  Here both happen or neither does.
    dispatch_now: bool = False


class TransferBranchOut(BaseModel):
    """A branch a transfer could involve.  Names only — never a quantity."""

    branch_id: uuid.UUID
    branch_name: str
    location_id: uuid.UUID | None = None
    #: The caller may operate here, so it can be the receiving end.
    is_mine: bool


class TransferRequestIn(BaseModel):
    """One branch asking another for stock it has run out of."""

    from_location_id: uuid.UUID
    to_location_id: uuid.UUID
    lines: list[TransferLineIn] = Field(min_length=1)
    note: str | None = Field(None, max_length=2000, description="Why it is needed")


class TransferDecisionIn(BaseModel):
    """The owner's answer.  A refusal has to say why; an approval may."""

    note: str | None = Field(None, max_length=2000)


class TransferReceiveIn(BaseModel):
    """Received quantities per line; omitted lines default to the amount sent."""

    received: dict[uuid.UUID, Decimal] = {}


class TransferLineOut(Schema):
    id: uuid.UUID
    product_id: uuid.UUID
    variant_id: uuid.UUID
    #: Resolved here rather than looked up by the caller, which cannot name a
    #: product it holds none of.
    name: str | None = None
    quantity_sent: Decimal
    quantity_received: Decimal | None = None
    note: str | None = None


class TransferOut(Schema):
    """A transfer or a request — the same record at different stages.

    Branch and location names travel with it because the branch at one end may
    be one the reader has no access to, and "…" is no way to tell somebody who
    their stock is going to.
    """

    id: uuid.UUID
    reference: str
    from_location_id: uuid.UUID
    from_location_name: str | None = None
    from_branch_id: uuid.UUID | None = None
    from_branch_name: str | None = None
    to_location_id: uuid.UUID
    to_location_name: str | None = None
    to_branch_id: uuid.UUID | None = None
    to_branch_name: str | None = None
    status: str
    requested_at: datetime | None = None
    requested_by_name: str | None = None
    decided_at: datetime | None = None
    decided_by_name: str | None = None
    decision_note: str | None = None
    accepted_at: datetime | None = None
    dispatched_at: datetime | None = None
    received_at: datetime | None = None
    note: str | None = None
    lines: list[TransferLineOut] = []


class CountStartIn(BaseModel):
    location_id: uuid.UUID
    note: str | None = Field(None, max_length=2000)


class CountLineIn(BaseModel):
    variant_id: uuid.UUID
    counted_quantity: Decimal = Field(ge=0)
    reason: str | None = Field(None, max_length=120)
    note: str | None = Field(None, max_length=255)


class CountLineOut(Schema):
    id: uuid.UUID
    product_id: uuid.UUID
    variant_id: uuid.UUID
    expected_quantity: Decimal
    counted_quantity: Decimal | None = None
    variance: Decimal | None = None
    reason: str | None = None


class CountOut(Schema):
    id: uuid.UUID
    reference: str
    location_id: uuid.UUID
    branch_id: uuid.UUID
    status: str
    note: str | None = None
    posted_at: datetime | None = None
    lines: list[CountLineOut] = []


# --------------------------------------------------------------------------- #
# Sales
# --------------------------------------------------------------------------- #


class SaleLineIn(BaseModel):
    variant_id: uuid.UUID
    #: Sold in this pack of the product: ``quantity`` counts packs and
    #: ``unit_price`` is one pack's price.  Empty: the product's own unit.
    pack_id: uuid.UUID | None = None
    quantity: Decimal = Field(gt=0)
    unit_price: Decimal | None = Field(None, ge=0)
    discount_amount: Decimal | None = Field(None, ge=0)
    discount_percent: Decimal | None = Field(None, ge=0, le=1)
    tax_rate: Decimal | None = Field(None, ge=0, le=1)

    @model_validator(mode="after")
    def _one_discount(self):
        if self.discount_amount is not None and self.discount_percent is not None:
            raise ValueError("Give a discount amount or a percentage, not both")
        return self


class PaymentIn(BaseModel):
    method: PaymentMethod
    amount: Decimal = Field(gt=0)
    reference: str | None = Field(None, max_length=120)
    note: str | None = Field(None, max_length=2000)
    #: The money the till saw come in for this, from ``/payment-check/find``.
    arrival_id: uuid.UUID | None = None


class SaleIn(BaseModel):
    lines: list[SaleLineIn] = Field(min_length=1)
    payments: list[PaymentIn] = []
    branch_id: uuid.UUID | None = None
    location_id: uuid.UUID | None = None
    customer_id: uuid.UUID | None = None
    note: str | None = Field(None, max_length=2000)
    #: Credit terms, used only when the payments do not cover the total.
    due_date: date | None = None
    due_date_preset: str | None = Field(
        None, description="today | tomorrow | 7_days | 15_days | 30_days"
    )
    credit_note: str | None = Field(None, max_length=2000)
    override_credit_limit: bool = False
    idempotency_key: str | None = Field(None, max_length=80)
    #: From a phone that kept the sale with no connection, all on its own
    #: clock: when the sale was made, when its price list was fetched, and
    #: when it sent the sale.  The server corrects a wrong clock by the
    #: difference, and trusts it no further back than a week.
    sold_at: datetime | None = None
    prices_from: datetime | None = None
    sent_at: datetime | None = None
    #: Who made it, when the person signed in now is not the one who did.
    salesperson_id: uuid.UUID | None = None


class SaleLineOut(Schema):
    id: uuid.UUID
    product_id: uuid.UUID
    variant_id: uuid.UUID
    description: str
    #: In what it was sold in: packs when ``pack_name`` says so, else the
    #: product's own unit.  ``unit_price`` and ``unit_cost`` are per the same.
    quantity: Decimal
    pack_name: str | None = None
    units_per_pack: Decimal = Decimal("1")
    #: How many of the product's own unit left the shelf.
    base_quantity: Decimal | None = None
    unit_price: Decimal
    discount_amount: Decimal
    tax_rate: Decimal
    tax_amount: Decimal
    line_total: Decimal
    unit_cost: Decimal | None = None


class PaymentOut(Schema):
    id: uuid.UUID
    method: PaymentMethod
    amount: Decimal
    paid_at: datetime
    reference: str | None = None
    note: str | None = None
    is_reversed: bool = False
    reversal_reason: str | None = None
    #: When its money was seen to come in; null for cash, and until it is.
    money_seen_at: datetime | None = None
    #: All that was handed over with it, when that was split over several debts.
    handover_amount: Decimal | None = None
    #: Money that came in wrote it down by itself (``services/debt_closing``).
    by_itself: bool = False


class MarketplaceBasketItemIn(BaseModel):
    variant_id: uuid.UUID
    quantity: Decimal = Field(gt=0)


class MarketplaceRequestIn(BaseModel):
    """A basket that may span several shops."""

    items: list[MarketplaceBasketItemIn] = Field(min_length=1)
    contact_name: str = Field(min_length=2, max_length=120)
    contact_phone: str = Field(min_length=6, max_length=32)
    contact_email: str | None = None
    company: str | None = Field(default=None, max_length=120)
    delivery_location: str | None = Field(default=None, max_length=255)
    message: str | None = Field(default=None, max_length=2000)


class SaleReturnLineOut(Schema):
    id: uuid.UUID
    sale_line_id: uuid.UUID
    product_id: uuid.UUID
    variant_id: uuid.UUID
    description: str
    quantity: Decimal
    pack_name: str | None = None
    units_per_pack: Decimal = Decimal("1")
    base_quantity: Decimal | None = None
    unit_price: Decimal
    discount_amount: Decimal
    tax_rate: Decimal
    tax_amount: Decimal
    line_total: Decimal
    restock: bool
    unit_cost: Decimal | None = None


class SaleReturnOut(Schema):
    id: uuid.UUID
    number: str
    sale_id: uuid.UUID
    branch_id: uuid.UUID
    customer_id: uuid.UUID | None = None
    returned_at: datetime
    reason: str
    subtotal: Decimal
    discount_total: Decimal
    tax_total: Decimal
    total_amount: Decimal
    currency: str
    refund_method: str
    #: Money handed back.
    refunded_amount: Decimal
    #: Value taken off what the customer still owed.
    credited_amount: Decimal
    note: str | None = None
    lines: list[SaleReturnLineOut] = []
    cost_total: Decimal | None = None


class SaleOut(Schema):
    id: uuid.UUID
    number: str
    branch_id: uuid.UUID
    customer_id: uuid.UUID | None = None
    #: Whose sale it was, so a list can be read without opening every row.
    #: A number and a time are not what anybody remembers a sale by.
    customer_name: str | None = None
    salesperson_id: uuid.UUID | None = None
    #: Who made the sale — the person signed in at the till — so an owner
    #: sees who sold what without asking.
    salesperson_name: str | None = None
    status: str
    sold_at: datetime
    subtotal: Decimal
    discount_total: Decimal
    tax_total: Decimal
    total_amount: Decimal
    currency: str
    amount_paid: Decimal
    balance_due: Decimal
    note: str | None = None
    lines: list[SaleLineOut] = []
    payments: list[PaymentOut] = []
    cost_total: Decimal | None = None
    gross_profit: Decimal | None = None
    #: Value taken back, and what the customer is liable for after it.
    returned_total: Decimal = Decimal("0.00")
    effective_total: Decimal | None = None
    returns: list[SaleReturnOut] = []
    #: Of a sale that was cancelled: when, by whom, and what they gave as why.
    voided_at: datetime | None = None
    voided_by_name: str | None = None
    void_reason: str | None = None


class SaleResponse(BaseModel):
    sale: SaleOut
    credit_transaction_id: uuid.UUID | None = None
    warnings: list[str] = []


class VoidSaleIn(BaseModel):
    reason: str = Field(min_length=3, max_length=255)


class SaleReturnLineIn(BaseModel):
    sale_line_id: uuid.UUID
    #: In what the line was sold in — cartons, for a line sold by the carton —
    #: unless ``in_product_unit`` says it is single pieces (or kg) of it.
    quantity: Decimal = Field(gt=0)
    #: True to bring back part of a pack: six bars out of a carton of 24.
    in_product_unit: bool = False
    #: False when the goods cannot be sold again; they still come back on the
    #: ledger and are then written off, so the loss has a reason.
    restock: bool = True


class SaleReturnIn(BaseModel):
    lines: list[SaleReturnLineIn] = Field(min_length=1)
    reason: str = Field(min_length=3, max_length=255)
    #: How money goes back when any is owed.  Defaults to the method the
    #: customer paid with.
    refund_method: str | None = None
    note: str | None = None
    idempotency_key: str | None = Field(default=None, max_length=160)


# --------------------------------------------------------------------------- #
# Purchasing
# --------------------------------------------------------------------------- #


class PurchaseLineIn(BaseModel):
    variant_id: uuid.UUID
    #: Bought in this pack of the product: ``quantity`` counts packs and
    #: ``unit_cost`` is one pack's cost.  Empty: the product's own unit.
    pack_id: uuid.UUID | None = None
    quantity: Decimal = Field(gt=0)
    unit_cost: Decimal = Field(ge=0)


class PurchaseIn(BaseModel):
    lines: list[PurchaseLineIn] = Field(min_length=1)
    supplier_id: uuid.UUID | None = None
    branch_id: uuid.UUID | None = None
    location_id: uuid.UUID | None = None
    transport_cost: Decimal = Field(Decimal("0"), ge=0)
    other_costs: Decimal = Field(Decimal("0"), ge=0)
    cost_allocation_method: str = Field("by_value", pattern="^(by_value|by_quantity)$")
    amount_paid: Decimal = Field(Decimal("0"), ge=0)
    payment_method: PaymentMethod = PaymentMethod.CASH
    supplier_invoice_ref: str | None = Field(None, max_length=255)
    note: str | None = Field(None, max_length=2000)
    due_date: date | None = None
    due_date_preset: str | None = Field(None, max_length=24)
    credit_note: str | None = Field(None, max_length=2000)
    reprice_from_cost: bool = False
    idempotency_key: str | None = Field(None, max_length=80)


class PurchaseLineOut(Schema):
    id: uuid.UUID
    product_id: uuid.UUID
    variant_id: uuid.UUID
    description: str
    #: In what it came in: packs when ``pack_name`` says so.
    quantity: Decimal
    pack_name: str | None = None
    units_per_pack: Decimal = Decimal("1")
    base_quantity: Decimal | None = None
    unit_cost: Decimal
    allocated_cost: Decimal
    line_total: Decimal


class PurchaseOut(Schema):
    id: uuid.UUID
    number: str
    supplier_id: uuid.UUID | None = None
    #: Who it came from and where it went, so a list reads without lookups.
    supplier_name: str | None = None
    branch_id: uuid.UUID
    branch_name: str | None = None
    #: Who wrote the delivery down.
    received_by_name: str | None = None
    status: str
    received_at: datetime
    goods_total: Decimal
    transport_cost: Decimal
    other_costs: Decimal
    total_amount: Decimal
    amount_paid: Decimal = Decimal("0")
    balance_due: Decimal = Decimal("0")
    currency: str
    cost_allocation_method: str
    supplier_invoice_ref: str | None = None
    note: str | None = None
    lines: list[PurchaseLineOut] = []


class PurchaseResponse(BaseModel):
    purchase: PurchaseOut
    credit_transaction_id: uuid.UUID | None = None
    repriced_variant_ids: list[uuid.UUID] = []
    #: Of what was bought, what now sells too cheaply (services/price_warning).
    #: Empty for whoever may not see costs or change prices.
    too_low: list[dict] = []


# --------------------------------------------------------------------------- #
# Expenses
# --------------------------------------------------------------------------- #


class ExpenseIn(BaseModel):
    category: ExpenseCategory
    amount: Decimal = Field(gt=0, le=Decimal("999999999.99"))
    #: The shop's calendar day it was spent; today when left out.
    spent_on: date | None = None
    branch_id: uuid.UUID | None = None
    payment_method: PaymentMethod = PaymentMethod.CASH
    paid_to: str | None = Field(None, max_length=120)
    note: str | None = Field(None, max_length=2000)
    idempotency_key: str | None = Field(None, max_length=80)


class ExpenseOut(BaseModel):
    id: uuid.UUID
    number: str
    branch_id: uuid.UUID
    branch_name: str | None = None
    category: str
    amount: Decimal
    currency: str
    spent_on: date
    payment_method: str
    paid_to: str | None = None
    note: str | None = None
    #: ``recorded``, or ``voided`` when cancelled: kept, and left out of totals.
    status: str
    recorded_by_id: uuid.UUID | None = None
    recorded_by_name: str | None = None
    recorded_at: datetime
    voided_at: datetime | None = None
    voided_by_name: str | None = None
    void_reason: str | None = None


class ExpensePage(BaseModel):
    items: list[ExpenseOut]
    total: int
    limit: int
    offset: int
    #: What the expenses the filter matches add up to, cancelled ones left
    #: out — across every page, not only this one.
    total_amount: Decimal


class VoidExpenseIn(BaseModel):
    reason: str = Field(min_length=3, max_length=255)


# --------------------------------------------------------------------------- #
# Contacts
# --------------------------------------------------------------------------- #


class CustomerIn(BaseModel):
    name: str = Field(min_length=1, max_length=120)
    phone: str | None = Field(None, max_length=32)
    telegram_username: str | None = Field(None, max_length=120)
    email: EmailStr | None = None
    address: str | None = Field(None, max_length=255)
    company: str | None = Field(None, max_length=120)
    notes: str | None = Field(None, max_length=2000)
    credit_limit: Decimal | None = Field(None, ge=0)
    credit_limit_behaviour: str | None = Field(
        None, pattern="^(warn|require_approval|block)$"
    )


class CustomerUpdate(BaseModel):
    """A change to a customer: only what is sent changes.

    The phone sends what was edited, not the whole record, so that two
    people changing different things about one customer do not put each
    other's back.
    """

    name: str | None = Field(None, min_length=1, max_length=120)
    phone: str | None = Field(None, max_length=32)
    telegram_username: str | None = Field(None, max_length=120)
    email: EmailStr | None = None
    address: str | None = Field(None, max_length=255)
    company: str | None = Field(None, max_length=120)
    notes: str | None = Field(None, max_length=2000)
    credit_limit: Decimal | None = Field(None, ge=0)
    credit_limit_behaviour: str | None = Field(
        None, pattern="^(warn|require_approval|block)$"
    )


class CustomerOut(Schema):
    id: uuid.UUID
    name: str
    phone: str | None = None
    telegram_username: str | None = None
    email: str | None = None
    address: str | None = None
    company: str | None = None
    notes: str | None = None
    credit_limit: Decimal | None = None
    credit_limit_behaviour: str | None = None
    is_active: bool = True
    #: The customer the shop started with, for people who buy and go.
    is_walk_in: bool = False
    outstanding_balance: Decimal | None = None


class SupplierIn(BaseModel):
    name: str = Field(min_length=1, max_length=120)
    phone: str | None = Field(None, max_length=32)
    email: EmailStr | None = None
    telegram_username: str | None = Field(None, max_length=120)
    address: str | None = Field(None, max_length=255)
    contact_person: str | None = Field(None, max_length=120)
    tin: str | None = Field(None, max_length=64)
    notes: str | None = Field(None, max_length=2000)


class SupplierUpdate(BaseModel):
    """A change to a supplier: only what is sent changes."""

    name: str | None = Field(None, min_length=1, max_length=120)
    phone: str | None = Field(None, max_length=32)
    email: EmailStr | None = None
    telegram_username: str | None = Field(None, max_length=120)
    address: str | None = Field(None, max_length=255)
    contact_person: str | None = Field(None, max_length=120)
    tin: str | None = Field(None, max_length=64)
    notes: str | None = Field(None, max_length=2000)


class SupplierOut(Schema):
    id: uuid.UUID
    name: str
    phone: str | None = None
    email: str | None = None
    telegram_username: str | None = None
    contact_person: str | None = None
    address: str | None = None
    tin: str | None = None
    notes: str | None = None
    is_active: bool = True
    outstanding_balance: Decimal | None = None


# --------------------------------------------------------------------------- #
# Credit
# --------------------------------------------------------------------------- #


class CreditTransactionOut(Schema):
    id: uuid.UUID
    reference: str
    kind: CreditKind
    status: str
    cancel_reason: str | None = None
    branch_id: uuid.UUID | None = None
    customer_id: uuid.UUID | None = None
    supplier_id: uuid.UUID | None = None
    sale_id: uuid.UUID | None = None
    purchase_id: uuid.UUID | None = None
    original_amount: Decimal
    amount_paid: Decimal
    balance: Decimal
    currency: str
    issued_on: date
    due_date: date | None = None
    agreement_note: str | None = None
    #: What an old debt from the paper notebook was for.
    what_for: str | None = None
    counterparty_name: str | None = None
    is_overdue: bool = False
    days_overdue: int | None = None
    #: Whoever is asking wrote it down just now, and may still take it back.
    may_take_back: bool = False


class CreditPaymentIn(BaseModel):
    amount: Decimal = Field(gt=0)
    method: PaymentMethod
    paid_on: date | None = None
    reference: str | None = Field(None, max_length=120)
    note: str | None = Field(None, max_length=2000)
    allow_overpayment: bool = False
    idempotency_key: str | None = Field(None, max_length=80)
    #: The money that was seen to come in for this, from ``/payment-check/find``.
    arrival_id: uuid.UUID | None = None
    #: Said when asked: it is not the money that was already taken off by itself.
    is_another: bool = False


class CustomerPaymentIn(BaseModel):
    """What a customer hands over for all they owe, whichever debts it pays."""

    amount: Decimal = Field(gt=0)
    method: PaymentMethod
    paid_on: date | None = None
    reference: str | None = Field(None, max_length=120)
    note: str | None = Field(None, max_length=2000)
    idempotency_key: str | None = Field(None, max_length=80)
    arrival_id: uuid.UUID | None = None
    is_another: bool = False


class OldDebtIn(BaseModel):
    """A debt from before Suqe, copied out of the paper notebook."""

    amount: Decimal = Field(gt=0, le=Decimal("999999999.99"))
    issued_on: date | None = None
    due_date: date | None = None
    what_for: str | None = Field(None, max_length=255)
    branch_id: uuid.UUID | None = None
    idempotency_key: str | None = Field(None, max_length=80)


class DebtMessageIn(BaseModel):
    kind: Literal["reminder", "taken", "thanks"] = "reminder"
    #: The debt a ``taken`` message is about.
    credit_id: uuid.UUID | None = None
    #: The payment a ``thanks`` message is about.
    payment_id: uuid.UUID | None = None


class DebtMessageSentIn(BaseModel):
    language: Literal["am", "en"]
    payment_id: uuid.UUID | None = None


class ReminderWordsIn(BaseModel):
    language: Literal["am", "en"]
    #: Empty for ours again.
    words: str | None = Field(None, max_length=250)


class ClaimAnswerIn(BaseModel):
    came: bool


class SaidPaidIn(BaseModel):
    """What a customer says on their own page: the bank's number, and how much."""

    #: The number, or the bank's whole message with it inside.
    number: str = Field(min_length=1, max_length=2000)
    amount: Decimal = Field(gt=0, le=Decimal("999999999.99"))


class PayToAccountIn(BaseModel):
    bank: str = Field("", max_length=60)
    account_name: str | None = Field(None, max_length=80)
    account_number: str = Field("", max_length=40)


class PayToIn(BaseModel):
    accounts: list[PayToAccountIn] = Field(max_length=12)


class DueDateChangeIn(BaseModel):
    due_date: date | None = None
    due_date_preset: str | None = Field(None, max_length=24)
    note: str | None = Field(None, max_length=2000)


class CancelCreditIn(BaseModel):
    reason: str = Field(min_length=3, max_length=255)


class FollowUpIn(BaseModel):
    kind: FollowUpKind
    note: str | None = Field(None, max_length=2000)
    promised_amount: Decimal | None = Field(None, ge=0)
    promised_date: date | None = None
    outcome: str | None = Field(None, max_length=120)


class FollowUpOut(Schema):
    id: uuid.UUID
    kind: FollowUpKind
    occurred_at: datetime
    note: str | None = None
    promised_amount: Decimal | None = None
    promised_date: date | None = None
    outcome: str | None = None


class ReversePaymentIn(BaseModel):
    reason: str = Field(min_length=3, max_length=255)


# --------------------------------------------------------------------------- #
# Commerce
# --------------------------------------------------------------------------- #


class StoreSettingsIn(BaseModel):
    display_name: str | None = Field(None, max_length=120)
    tagline: str | None = None
    about: str | None = None
    contact_phone: str | None = Field(None, max_length=32)
    contact_email: EmailStr | None = None
    #: So buyers can contact the shop on Telegram from its page and from
    #: their basket.  ``@name`` and a t.me link are both taken.
    telegram_username: str | None = Field(None, max_length=120)
    address: str | None = Field(None, max_length=255)
    is_published: bool | None = None
    #: Joining the marketplace is a separate decision from publishing your own
    #: page: a shop may do either, both or neither.
    list_on_marketplace: bool | None = None
    show_prices: bool | None = None
    default_terms: str | None = Field(None, max_length=4000)
    checkout_note: str | None = Field(None, max_length=2000)

    @field_validator("telegram_username")
    @classmethod
    def _telegram(cls, value: str | None) -> str | None:
        return telegram_username(value)


class StoreOut(Schema):
    id: uuid.UUID
    slug: str
    display_name: str
    tagline: str | None = None
    about: str | None = None
    contact_phone: str | None = None
    contact_email: str | None = None
    telegram_username: str | None = None
    address: str | None = None
    is_published: bool
    #: Whether this shop's listed products appear on the central marketplace.
    list_on_marketplace: bool = False
    show_prices: bool
    default_terms: str | None = None
    checkout_note: str | None = None
    public_url: str | None = None
    #: Where this shop's own page lives, when it publishes one.
    marketplace_url: str | None = None


class EnquiryItemIn(BaseModel):
    product_id: uuid.UUID | None = None
    name: str | None = None
    quantity: Decimal = Field(Decimal("1"), gt=0)


class EnquiryIn(BaseModel):
    contact_name: str = Field(min_length=2, max_length=120)
    contact_phone: str = Field(min_length=5, max_length=32)
    contact_email: EmailStr | None = None
    company: str | None = Field(None, max_length=120)
    delivery_location: str | None = Field(None, max_length=255)
    message: str | None = Field(None, max_length=2000)
    items: list[EnquiryItemIn] = []
    wants_proforma: bool = False


class EnquiryOut(Schema):
    id: uuid.UUID
    reference: str
    status: str
    contact_name: str
    contact_phone: str
    contact_email: str | None = None
    company: str | None = None
    delivery_location: str | None = None
    message: str | None = None
    wants_proforma: bool
    created_at: datetime
    #: Requested items as the customer submitted them.
    items: list[dict] = []


class QuotationLineIn(BaseModel):
    variant_id: uuid.UUID | None = None
    description: str | None = None
    quantity: Decimal = Field(gt=0)
    unit_price: Decimal | None = Field(None, ge=0)
    discount_amount: Decimal | None = Field(None, ge=0)
    tax_rate: Decimal | None = Field(None, ge=0, le=1)

    @model_validator(mode="after")
    def _identified(self):
        if self.variant_id is None and not self.description:
            raise ValueError("Each line needs a product or a description")
        return self


class QuotationIn(BaseModel):
    customer_name: str = Field(min_length=2, max_length=120)
    lines: list[QuotationLineIn] = Field(min_length=1)
    customer_id: uuid.UUID | None = None
    customer_phone: str | None = Field(None, max_length=32)
    customer_email: EmailStr | None = None
    customer_company: str | None = Field(None, max_length=120)
    delivery_location: str | None = Field(None, max_length=255)
    delivery_charge: Decimal = Field(Decimal("0"), ge=0)
    branch_id: uuid.UUID | None = None
    enquiry_id: uuid.UUID | None = None
    valid_until: date | None = None
    validity_days: int | None = Field(None, ge=1, le=365)
    terms: str | None = Field(None, max_length=4000)
    note: str | None = Field(None, max_length=2000)


class QuotationLineOut(Schema):
    id: uuid.UUID
    product_id: uuid.UUID | None = None
    variant_id: uuid.UUID | None = None
    description: str
    quantity: Decimal
    unit_price: Decimal
    discount_amount: Decimal
    tax_rate: Decimal
    tax_amount: Decimal
    line_total: Decimal


class QuotationOut(Schema):
    id: uuid.UUID
    number: str
    status: str
    #: "staff", "storefront" or "marketplace" — where the request came from.
    #: A marketplace request means the buyer is likely asking other shops too;
    #: it never says which.
    source: str = "staff"
    #: Whether the seller may still change lines, prices and terms.
    can_edit: bool = False
    customer_message: str | None = None
    created_at: datetime | None = None
    sent_at: datetime | None = None
    accepted_at: datetime | None = None
    customer_id: uuid.UUID | None = None
    customer_name: str
    customer_phone: str | None = None
    customer_email: str | None = None
    customer_company: str | None = None
    delivery_location: str | None = None
    issued_on: date
    valid_until: date | None = None
    subtotal: Decimal
    discount_total: Decimal
    tax_total: Decimal
    delivery_charge: Decimal
    total_amount: Decimal
    currency: str
    terms: str | None = None
    note: str | None = None
    lines: list[QuotationLineOut] = []
    share: dict | None = None
    converted_sale_id: uuid.UUID | None = None
    #: Proofs of payment the buyer has sent that nobody has looked at yet.
    #: A list has to be able to say "this one is waiting on you" without
    #: opening every row to find out.
    slips_to_check: int = 0
    #: Slips the seller has looked at and found the money for.  The goods are
    #: owed to the customer until the proforma becomes a sale.
    slips_found: int = 0


class QuotationUpdateIn(BaseModel):
    """The seller's review of a proforma.  Only the fields sent are changed."""

    lines: list[QuotationLineIn] | None = Field(None, min_length=1)
    customer_name: str | None = Field(None, min_length=2, max_length=120)
    customer_phone: str | None = Field(None, max_length=32)
    customer_email: EmailStr | None = None
    customer_company: str | None = Field(None, max_length=120)
    delivery_location: str | None = Field(None, max_length=255)
    delivery_charge: Decimal | None = Field(None, ge=0)
    branch_id: uuid.UUID | None = None
    valid_until: date | None = None
    validity_days: int | None = Field(None, ge=1, le=365)
    terms: str | None = Field(None, max_length=4000)
    note: str | None = Field(None, max_length=2000)


class CancelQuotationIn(BaseModel):
    reason: str | None = Field(None, max_length=500)


class BasketItemIn(BaseModel):
    variant_id: uuid.UUID
    quantity: Decimal = Field(gt=0, le=1_000_000)


class ProformaRequestIn(BaseModel):
    """A visitor's basket plus how to reach them (PRD 13)."""

    items: list[BasketItemIn] = Field(min_length=1, max_length=50)
    contact_name: str = Field(min_length=2, max_length=120)
    contact_phone: str = Field(min_length=5, max_length=32)
    contact_email: EmailStr | None = None
    company: str | None = Field(None, max_length=120)
    delivery_location: str | None = Field(None, max_length=255)
    message: str | None = Field(None, max_length=2000)


class ConvertQuotationIn(BaseModel):
    branch_id: uuid.UUID | None = None
    location_id: uuid.UUID | None = None
    payments: list[PaymentIn] = []
    due_date: date | None = None
    #: The till's quick choices ("7_days"), for whatever is left unpaid.
    due_date_preset: str | None = None
