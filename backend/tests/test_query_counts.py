"""Query counts for operations that post one movement per line.

A sale, purchase, transfer or count posts one stock movement per line, and
every posting needs the line's variant and the operation's location.  Looking
those up inside the loop made the query count grow several times faster than
the number of lines — invisible in a test that only checks the result, and
paid for on every multi-line sale at the till.

The same question applies to reading: a page of sales must not query once per
sale for its lines, payments or returns.

These tests pin the shape rather than an absolute number: adding lines may
add the writes a line genuinely needs, but it must not add another lookup of
the catalogue or the location.  An absolute budget would break on any
unrelated query change and teach people to raise the number.
"""

from __future__ import annotations

from decimal import Decimal

from app.models.sales import PaymentMethod
from app.services.inventory import create_transfer, dispatch_transfer, post_count
from app.services.purchasing import PurchaseInput, PurchaseLineInput, receive_purchase
from app.services.sales import (
    PaymentInput,
    ReturnLineInput,
    SaleInput,
    SaleLineInput,
    SaleReturnInput,
    create_sale,
    create_sale_return,
)


def _products(business, count: int):
    return [
        business.add_product(
            f"Item {i}", selling_price="100", purchase_price="60", opening_stock="500"
        )
        for i in range(count)
    ]


def _sell(business, products):
    return create_sale(
        business.db,
        business.ctx,
        SaleInput(
            lines=[
                SaleLineInput(variant_id=p.default_variant.id, quantity=Decimal("1"))
                for p in products
            ],
            payments=[
                PaymentInput(method=PaymentMethod.CASH, amount=Decimal(100 * len(products)))
            ],
        ),
    )


def test_a_sale_looks_up_its_catalogue_once_however_many_lines(business, counted):
    """Ten lines must not mean ten trips to product_variants."""
    one = _products(business, 1)
    many = _products(business, 10)

    counter = counted()
    _sell(business, one)
    business.db.flush()
    single_line_lookups = counter.matching("FROM product_variants")

    counter = counted()
    _sell(business, many)
    business.db.flush()
    ten_line_lookups = counter.matching("FROM product_variants")

    assert single_line_lookups <= 1
    assert ten_line_lookups <= single_line_lookups, (
        f"a ten-line sale read product_variants {ten_line_lookups} times, "
        f"a one-line sale {single_line_lookups}"
    )


def test_a_sale_does_not_reread_its_location_per_line(business, counted):
    products = _products(business, 10)
    counter = counted()
    _sell(business, products)
    business.db.flush()
    assert counter.matching("FROM stock_locations") <= 2, counter.matching("FROM stock_locations")


def test_a_sale_does_not_lazy_load_each_products_row(business, counted):
    """``track_stock`` and ``is_active`` live on the product, so every line
    touches it; the batched variant query joins it rather than lazy-loading
    one row per line.

    The session is expired first on purpose.  A real request starts with a
    cold session, and leaving the catalogue warm from the fixture would make
    this pass whether or not the join is there.  The variant ids are read
    *before* expiring, because reading them afterwards would refresh each
    object one at a time and the test would be measuring its own setup.
    """
    products = _products(business, 10)
    variant_ids = [product.default_variant.id for product in products]
    business.db.flush()
    business.db.expire_all()

    counter = counted()
    create_sale(
        business.db,
        business.ctx,
        SaleInput(
            lines=[
                SaleLineInput(variant_id=variant_id, quantity=Decimal("1"))
                for variant_id in variant_ids
            ],
            payments=[
                PaymentInput(method=PaymentMethod.CASH, amount=Decimal(100 * len(variant_ids)))
            ],
        ),
    )
    business.db.flush()
    assert counter.matching("FROM products") == 0, (
        f"the sale lazy-loaded products {counter.matching('FROM products')} times"
    )


def test_receiving_a_purchase_looks_up_its_catalogue_once(business, counted):
    products = _products(business, 10)
    supplier = business.add_supplier()

    counter = counted()
    receive_purchase(
        business.db,
        business.ctx,
        PurchaseInput(
            lines=[
                PurchaseLineInput(
                    variant_id=p.default_variant.id,
                    quantity=Decimal("1"),
                    unit_cost=Decimal("60"),
                )
                for p in products
            ],
            supplier_id=supplier.id,
            transport_cost=Decimal("100"),
        ),
    )
    business.db.flush()
    assert counter.matching("FROM product_variants") <= 1
    # The movement reports the balance it saw, so there is no second read of it
    # just to work out the weighted average cost.
    assert counter.matching("SELECT stock_balances.quantity") == 0


def test_drafting_a_transfer_is_flat_in_the_number_of_lines(business, counted):
    few = _products(business, 1)
    lots = _products(business, 20)
    destination, _ = business.add_branch("Warehouse")
    to_location = (
        business.db.query(type(business.location))
        .filter_by(branch_id=destination.id)
        .one()
    )

    counter = counted()
    create_transfer(
        business.db,
        business.ctx,
        from_location_id=business.location.id,
        to_location_id=to_location.id,
        lines=[(p.default_variant.id, Decimal("1")) for p in few],
    )
    business.db.flush()
    one_line = counter.total

    counter = counted()
    create_transfer(
        business.db,
        business.ctx,
        from_location_id=business.location.id,
        to_location_id=to_location.id,
        lines=[(p.default_variant.id, Decimal("1")) for p in lots],
    )
    business.db.flush()
    twenty_lines = counter.total

    # Not equality: the first transfer of the year also creates the numbering
    # row, so it costs a little more.  What matters is that twenty lines cost
    # no more than one.
    assert twenty_lines <= one_line, (
        f"drafting a 20-line transfer took {twenty_lines} queries against "
        f"{one_line} for a single line; it should not grow with the lines"
    )


def test_dispatching_a_transfer_looks_up_its_catalogue_once(business, counted):
    products = _products(business, 10)
    destination, _ = business.add_branch("Warehouse")
    to_location = (
        business.db.query(type(business.location))
        .filter_by(branch_id=destination.id)
        .one()
    )
    transfer = create_transfer(
        business.db,
        business.ctx,
        from_location_id=business.location.id,
        to_location_id=to_location.id,
        lines=[(p.default_variant.id, Decimal("1")) for p in products],
    )
    business.db.flush()

    counter = counted()
    dispatch_transfer(business.db, business.ctx, transfer.id)
    business.db.flush()
    assert counter.matching("FROM product_variants") <= 1
    assert counter.matching("FROM stock_locations") <= 1


def test_posting_a_count_looks_up_its_catalogue_once(business, counted):
    from app.services.inventory import record_count_line, start_count

    products = _products(business, 10)
    count = start_count(business.db, business.ctx, location_id=business.location.id)
    business.db.flush()
    for product in products:
        record_count_line(
            business.db,
            business.ctx,
            count.id,
            variant_id=product.default_variant.id,
            counted_quantity=Decimal("499"),
        )
    business.db.flush()

    counter = counted()
    post_count(business.db, business.ctx, count.id)
    business.db.flush()
    assert counter.matching("FROM product_variants") <= 1
    assert counter.matching("FROM stock_locations") <= 1


# --------------------------------------------------------------------------- #
# Reading
# --------------------------------------------------------------------------- #


def _sale_with_a_return(business, product):
    sale = create_sale(
        business.db,
        business.ctx,
        SaleInput(
            lines=[SaleLineInput(variant_id=product.default_variant.id, quantity=Decimal("2"))],
            payments=[PaymentInput(method=PaymentMethod.CASH, amount=Decimal("200.00"))],
        ),
    ).sale
    create_sale_return(
        business.db,
        business.ctx,
        sale.id,
        SaleReturnInput(
            lines=[ReturnLineInput(sale_line_id=sale.lines[0].id, quantity=Decimal("1"))],
            reason="Customer changed their mind",
        ),
    )
    return sale


def test_listing_sales_with_returns_is_flat_in_the_number_of_sales(
    client, business, counted
):
    product = business.add_product("Teff", selling_price="100", opening_stock="200")
    for _ in range(8):
        _sale_with_a_return(business, product)
    business.db.flush()
    business.db.expire_all()

    counter = counted()
    response = client.get("/api/v1/sales?limit=50", headers=business.headers())
    assert response.status_code == 200
    assert len(response.json()["items"]) == 8

    returns_reads = counter.matching("FROM sale_returns")
    assert returns_reads <= 1, (
        f"listing 8 sales read sale_returns {returns_reads} times; selectin "
        "should fetch them for the whole page in one query"
    )
    lines_reads = counter.matching("FROM sale_return_lines")
    assert lines_reads <= 1, (
        f"listing 8 sales read sale_return_lines {lines_reads} times"
    )


# -- lists read what they show for the whole page at once -------------------- #


def _owing(business, *, customer=None, supplier=None, amount="250.00"):
    from app.models.credit import CreditKind
    from app.services.credit import create_credit_transaction

    return create_credit_transaction(
        business.db,
        business.ctx,
        kind=CreditKind.RECEIVABLE if customer is not None else CreditKind.PAYABLE,
        amount=Decimal(amount),
        branch_id=business.branch.id,
        customer_id=customer.id if customer is not None else None,
        supplier_id=supplier.id if supplier is not None else None,
    )


def test_listing_customers_reads_what_they_owe_once_for_the_page(client, business, counted):
    customers = [business.add_customer(f"Customer {i:02d}") for i in range(8)]
    for customer in customers[:5]:
        _owing(business, customer=customer)
    _owing(business, customer=customers[0], amount="100.00")
    business.db.flush()
    business.db.expire_all()

    counter = counted()
    response = client.get("/api/v1/customers?limit=50", headers=business.headers())
    assert response.status_code == 200
    owed = {row["name"]: Decimal(row["outstanding_balance"]) for row in response.json()["items"]}
    assert owed["Customer 00"] == Decimal("350.00")
    assert owed["Customer 04"] == Decimal("250.00")
    assert owed["Customer 07"] == Decimal("0")

    reads = counter.matching("FROM credit_transactions")
    assert reads <= 1, (
        f"listing 8 customers read credit_transactions {reads} times; what the "
        "page's customers owe should come back in one query"
    )


def test_listing_suppliers_reads_what_is_owed_once_for_the_page(client, business, counted):
    suppliers = [business.add_supplier(f"Supplier {i:02d}") for i in range(8)]
    for supplier in suppliers[:5]:
        _owing(business, supplier=supplier)
    business.db.flush()
    business.db.expire_all()

    counter = counted()
    response = client.get("/api/v1/suppliers?limit=50", headers=business.headers())
    assert response.status_code == 200
    owed = {row["name"]: Decimal(row["outstanding_balance"]) for row in response.json()["items"]}
    assert owed["Supplier 00"] == Decimal("250.00")
    assert owed["Supplier 07"] == Decimal("0")

    reads = counter.matching("FROM credit_transactions")
    assert reads <= 1, f"listing 8 suppliers read credit_transactions {reads} times"


def test_listing_products_reads_their_categories_once_for_the_page(client, business, counted):
    for i in range(8):
        business.add_product(f"Item {i}", category_name=f"Shelf {i}", opening_stock=None)
    business.db.flush()
    business.db.expire_all()

    counter = counted()
    response = client.get("/api/v1/products?limit=50", headers=business.headers())
    assert response.status_code == 200
    names = {row["name"]: row["category_name"] for row in response.json()["items"]}
    assert names["Item 3"] == "Shelf 3"

    reads = sum(1 for s in counter.statements if s.startswith("SELECT categories."))
    assert reads <= 1, (
        f"listing 8 products read categories {reads} times; the page's "
        "categories should come back in one query"
    )


def test_the_online_shop_reads_its_categories_once_for_the_page(client, business, counted):
    from app.models.commerce import OnlineStore

    store = business.db.query(OnlineStore).filter_by(tenant_id=business.tenant.id).one()
    store.is_published = True
    for i in range(8):
        business.add_product(f"Item {i}", category_name=f"Shelf {i}", is_published=True)
    business.db.flush()
    business.db.expire_all()

    counter = counted()
    response = client.get(f"/api/v1/public/shops/{store.slug}/products")
    assert response.status_code == 200
    assert {row["category"] for row in response.json()["items"]} == {
        f"Shelf {i}" for i in range(8)
    }

    reads = sum(1 for s in counter.statements if s.startswith("SELECT categories."))
    assert reads <= 1, f"a shopper's page of 8 products read categories {reads} times"


def test_the_debt_age_report_does_not_read_debts_that_are_paid(client, business, counted):
    """A shop's paid debts only ever grow, and each one drags its payments in."""
    from app.services.credit import record_payment

    customers = [business.add_customer(f"Customer {i:02d}") for i in range(6)]
    for customer in customers:
        settled = _owing(business, customer=customer)
        record_payment(
            business.db,
            business.ctx,
            settled.id,
            amount=Decimal("250.00"),
            method=PaymentMethod.CASH,
        )
    business.db.flush()
    business.db.expire_all()

    counter = counted()
    response = client.get("/api/v1/credit/aging", headers=business.headers())
    assert response.status_code == 200
    assert {row["bucket"]: Decimal(row["amount"]) for row in response.json()} == {
        "not_due": Decimal("0"),
        "no_due_date": Decimal("0"),
        "1_30": Decimal("0"),
        "31_60": Decimal("0"),
        "61_90": Decimal("0"),
        "over_90": Decimal("0"),
    }
    reads = counter.matching("FROM payments")
    assert reads == 0, (
        f"the debt-age report read payments {reads} time(s) for debts that are "
        "all paid; a paid debt has no age to report"
    )

    # One debt still open is counted exactly as before.
    _owing(business, customer=customers[0], amount="100.00")
    business.db.flush()
    business.db.expire_all()
    response = client.get("/api/v1/credit/aging", headers=business.headers())
    amounts = {row["bucket"]: Decimal(row["amount"]) for row in response.json()}
    assert amounts["no_due_date"] == Decimal("100.00")
    assert sum(amounts.values()) == Decimal("100.00")
