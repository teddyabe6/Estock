"""Retries, duplicate submissions and concurrent posting (PRD 20, 21)."""

from __future__ import annotations

import os
import uuid
from decimal import Decimal

import pytest
from sqlalchemy.exc import IntegrityError

from app.core.clock import local_today
from app.core.db import utcnow
from app.models.inventory import StockMovement
from app.models.sales import PaymentMethod, Sale
from app.services.inventory import get_balance
from app.services.sales import PaymentInput, SaleInput, SaleLineInput, create_sale


def test_two_sales_with_the_same_idempotency_key_cannot_both_exist(business):
    """The unique constraint is the last line of defence behind the lookup."""
    product = business.add_product("Guarded", selling_price="10", opening_stock="50")
    sale = business.sell(product).sale

    duplicate = Sale(
        tenant_id=business.tenant.id,
        number="S-9999-000001",
        branch_id=business.branch.id,
        location_id=business.location.id,
        status=sale.status,
        sold_at=sale.sold_at,
        subtotal=Decimal("10"),
        total_amount=Decimal("10"),
        idempotency_key="dup-key",
    )
    sale.idempotency_key = "dup-key"
    business.db.add(duplicate)
    with pytest.raises(IntegrityError):
        business.db.flush()


def test_a_second_sale_number_cannot_collide(business):
    product = business.add_product("Numbered", selling_price="10", opening_stock="50")
    first = business.sell(product).sale

    clash = Sale(
        tenant_id=business.tenant.id,
        number=first.number,
        branch_id=business.branch.id,
        location_id=business.location.id,
        status=first.status,
        sold_at=first.sold_at,
        subtotal=Decimal("10"),
        total_amount=Decimal("10"),
    )
    business.db.add(clash)
    with pytest.raises(IntegrityError):
        business.db.flush()


def test_stock_movements_cannot_be_posted_twice_for_one_source(business):
    product = business.add_product("Once only", opening_stock="20")
    movement = (
        business.db.query(StockMovement)
        .filter(StockMovement.variant_id == product.default_variant.id)
        .one()
    )

    duplicate = StockMovement(
        tenant_id=business.tenant.id,
        product_id=movement.product_id,
        variant_id=movement.variant_id,
        location_id=movement.location_id,
        branch_id=movement.branch_id,
        quantity=Decimal("5"),
        balance_after=Decimal("25"),
        reason=movement.reason,
        occurred_at=movement.occurred_at,
        idempotency_key=movement.idempotency_key,
    )
    business.db.add(duplicate)
    with pytest.raises(IntegrityError):
        business.db.flush()


def test_repeated_submissions_of_one_sale_reduce_stock_once(business):
    product = business.add_product("Retried", selling_price="20", opening_stock="30")
    payload = SaleInput(
        lines=[SaleLineInput(variant_id=product.default_variant.id, quantity=Decimal("3"))],
        payments=[PaymentInput(method=PaymentMethod.CASH, amount=Decimal("60"))],
        idempotency_key="one-checkout",
    )
    sales = [create_sale(business.db, business.ctx, payload) for _ in range(5)]

    assert len({result.sale.id for result in sales}) == 1
    assert get_balance(
        business.db, business.tenant.id, product.default_variant.id, business.location.id
    ) == Decimal("27.000")
    assert business.db.query(Sale).filter_by(tenant_id=business.tenant.id).count() == 1


def test_sequential_sales_draw_stock_down_correctly(business):
    """Each sale sees the balance the previous one left behind."""
    product = business.add_product("Draining", selling_price="10", opening_stock="10")
    for _ in range(4):
        business.sell(product, quantity="2")
    assert get_balance(
        business.db, business.tenant.id, product.default_variant.id, business.location.id
    ) == Decimal("2.000")

    from app.core.errors import InsufficientStock

    with pytest.raises(InsufficientStock):
        business.sell(product, quantity="3")


def test_a_payment_retry_is_recorded_once(business):
    from app.services.credit import record_payment

    customer = business.add_customer("Retry payer")
    product = business.add_product("Credit item", selling_price="1000", opening_stock="10")
    result = business.sell(product, paid="0", customer_id=customer.id)

    key = f"pay-{uuid.uuid4().hex[:8]}"
    payments = [
        record_payment(
            business.db,
            business.ctx,
            result.credit_transaction.id,
            amount=Decimal("250"),
            method=PaymentMethod.CASH,
            idempotency_key=key,
        )
        for _ in range(3)
    ]
    business.db.refresh(result.credit_transaction)

    assert len({p.id for p in payments}) == 1
    assert result.credit_transaction.amount_paid == Decimal("250.00")
    assert result.credit_transaction.balance == Decimal("750.00")


# --------------------------------------------------------------------------- #
# Document numbering (PRD 20, 21)
# --------------------------------------------------------------------------- #


def test_document_numbers_come_from_a_locked_sequence(business):
    """Numbers are handed out by a per-business sequence row, not by counting."""
    from app.models.sequences import DocumentSequence

    product = business.add_product("Numbered", selling_price="10", opening_stock="50")
    business.sell(product)
    business.sell(product)

    sequence = (
        business.db.query(DocumentSequence)
        .filter_by(tenant_id=business.tenant.id, kind="sale")
        .one()
    )
    assert sequence.last_number == 2


def test_numbering_continues_from_documents_that_already_exist(business):
    """An upgraded database keeps counting from its highest existing number."""
    from app.services.numbering import next_number, prefix_for

    prefix = prefix_for("sale", local_today(None).year)
    existing = Sale(
        tenant_id=business.tenant.id,
        number=f"{prefix}000041",
        branch_id=business.branch.id,
        location_id=business.location.id,
        status="completed",
        sold_at=utcnow(),
        subtotal=Decimal("10"),
        total_amount=Decimal("10"),
    )
    business.db.add(existing)
    business.db.flush()

    assert next_number(business.db, Sale, business.tenant.id, "sale") == f"{prefix}000042"


def test_a_voided_sale_keeps_its_number(business):
    """Voiding never frees a number for reuse; history stays traceable."""
    from app.services.sales import void_sale

    product = business.add_product("Numbered", selling_price="10", opening_stock="50")
    first = business.sell(product).sale
    void_sale(business.db, business.ctx, first.id, reason="Mistake")
    second = business.sell(product).sale
    assert first.number != second.number
    assert second.number.endswith("000002")


@pytest.mark.skipif(
    os.environ.get("TEST_DATABASE_URL", "sqlite://").startswith("sqlite"),
    reason="row locking needs PostgreSQL",
)
def test_concurrent_numbering_serialises_on_postgresql(engine):
    """Two transactions asking for a number at once get consecutive numbers.

    Session B blocks on A's row lock and only proceeds once A commits, so it
    reads A's increment instead of computing the same number.
    """
    import threading

    from sqlalchemy import create_engine, text
    from sqlalchemy.orm import Session

    from app.services.numbering import next_number
    from app.services.onboarding import register_business

    url = os.environ["TEST_DATABASE_URL"]
    setup = create_engine(url)
    with Session(setup) as session:
        tenant_id = register_business(
            session,
            business_name="Race Traders",
            full_name="Owner",
            email=f"race-{uuid.uuid4().hex[:6]}@example.com",
            password="test-password-123",
        ).tenant.id
        session.commit()

    results: dict[str, str] = {}
    b_started = threading.Event()
    a_done = threading.Event()

    def worker_a():
        with Session(setup) as session:
            results["a"] = next_number(session, Sale, tenant_id, "sale")
            b_started.wait(timeout=5)
            # Hold the lock long enough for B to be waiting on it.
            threading.Event().wait(0.3)
            session.commit()
            a_done.set()

    def worker_b():
        with Session(setup) as session:
            b_started.set()
            results["b"] = next_number(session, Sale, tenant_id, "sale")
            results["b_after_a"] = str(a_done.is_set())
            session.commit()

    try:
        threads = [threading.Thread(target=worker_a), threading.Thread(target=worker_b)]
        for thread in threads:
            thread.start()
        for thread in threads:
            thread.join(timeout=10)
        year = local_today(None).year
        assert {results["a"], results["b"]} == {f"S-{year}-000001", f"S-{year}-000002"}
        assert results["b_after_a"] == "True", "B must wait for A's lock"
    finally:
        with setup.connect() as connection:
            connection.execute(text("DELETE FROM tenants WHERE id = :id"), {"id": tenant_id})
            connection.commit()
        setup.dispose()


# --------------------------------------------------------------------------- #
# The same thing, twice, at the same moment (PRD 20, 21)
# --------------------------------------------------------------------------- #

needs_row_locks = pytest.mark.skipif(
    os.environ.get("TEST_DATABASE_URL", "sqlite://").startswith("sqlite"),
    reason="row locking needs PostgreSQL",
)


class _Shop:
    """A shop that is really saved, for tests where two connections meet.

    The usual fixtures keep one test inside one transaction, which is the
    one thing these tests cannot use.  ``close`` removes everything again.
    """

    def __init__(self) -> None:
        import random

        from conftest import Business
        from sqlalchemy import create_engine
        from sqlalchemy.orm import Session

        self.engine = create_engine(os.environ["TEST_DATABASE_URL"])
        self.session = Session(self.engine, autoflush=False, expire_on_commit=False)
        tag = uuid.uuid4().hex[:6]
        self.business = Business(
            self.session,
            f"Race Traders {tag}",
            f"race-{tag}@example.com",
            phone=f"09{random.randrange(10**7, 10**8)}",
        )
        # Kept as plain values: they are needed after the session is gone.
        self.tenant_id = self.business.tenant.id
        self.owner_id = self.business.owner.id
        self.membership_id = self.business.membership.id
        self.location_id = self.business.location.id

    def ctx(self, session):
        """The owner's authority, loaded in the caller's own session."""
        from app.core.tenancy import build_auth_context
        from app.models.access import TenantMembership
        from app.models.platform import Tenant

        membership = session.get(TenantMembership, self.membership_id)
        tenant = session.get(Tenant, self.tenant_id)
        return build_auth_context(membership.user, tenant, membership)

    def close(self) -> None:
        from sqlalchemy import text

        from app.core.db import Base

        self.session.close()
        tenant, owner = self.tenant_id, self.owner_id
        with self.engine.begin() as connection:
            # Children first, so no row is deleted while another still points at it.
            for table in reversed(Base.metadata.sorted_tables):
                if "tenant_id" in table.c:
                    connection.execute(table.delete().where(table.c.tenant_id == tenant))
            connection.execute(text("DELETE FROM tenants WHERE id = :id"), {"id": tenant})
            connection.execute(text("DELETE FROM users WHERE id = :id"), {"id": owner})
        self.engine.dispose()


def _one_after_the_other(shop: _Shop, first, second) -> dict:
    """Run ``first``, and ``second`` while ``first`` has not yet committed.

    Each gets its own session.  ``first`` does its work, then waits long
    enough for ``second`` to be well under way before it commits.  Whatever
    each returns or raises is kept under ``"first"`` and ``"second"``.
    """
    import threading

    from sqlalchemy.orm import Session

    outcome: dict = {}
    first_has_worked = threading.Event()

    def run(name, work, *, before=None, after=None):
        with Session(shop.engine, autoflush=False, expire_on_commit=False) as session:
            try:
                if before:
                    before()
                outcome[name] = work(session, shop.ctx(session))
                if after:
                    after()
                session.commit()
            except Exception as error:  # noqa: BLE001 - the test looks at it
                session.rollback()
                outcome[name] = error

    def pause():
        first_has_worked.set()
        threading.Event().wait(0.4)

    threads = [
        threading.Thread(target=run, args=("first", first), kwargs={"after": pause}),
        threading.Thread(
            target=run,
            args=("second", second),
            kwargs={"before": lambda: first_has_worked.wait(timeout=5)},
        ),
    ]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join(timeout=15)
    return outcome


@needs_row_locks
def test_one_sale_sent_twice_at_the_same_moment_is_one_sale(engine):
    """A phone can send one sale on two connections at once.

    The second used to find nothing — the first was not saved yet — and then
    fail on the unique key once it was: an error for a sale that was saved.
    """
    shop = _Shop()
    try:
        product = shop.business.add_product("Sent twice", selling_price="20", opening_stock="30")
        variant_id = product.default_variant.id
        shop.session.commit()

        def post(session, ctx):
            payload = SaleInput(
                lines=[SaleLineInput(variant_id=variant_id, quantity=Decimal("3"))],
                payments=[PaymentInput(method=PaymentMethod.CASH, amount=Decimal("60"))],
                idempotency_key="sent-twice-at-once",
            )
            return create_sale(session, ctx, payload).sale.id

        outcome = _one_after_the_other(shop, post, post)

        assert isinstance(outcome["first"], uuid.UUID), outcome["first"]
        assert outcome["second"] == outcome["first"], outcome["second"]
        with shop.engine.connect() as connection:
            from sqlalchemy import func, select

            sales = connection.execute(
                select(func.count()).select_from(Sale).where(
                    Sale.tenant_id == shop.tenant_id
                )
            ).scalar_one()
        assert sales == 1
    finally:
        shop.close()


@needs_row_locks
def test_two_tills_cannot_both_take_back_the_same_goods(engine):
    """Each return counted what was left before the other was saved."""
    from app.core.errors import ValidationError
    from app.models.sales import SaleReturn
    from app.services.sales import ReturnLineInput, SaleReturnInput, create_sale_return

    shop = _Shop()
    try:
        product = shop.business.add_product("Taken back", selling_price="50", opening_stock="10")
        sale = shop.business.sell(product, quantity="2").sale
        sale_id, line_id = sale.id, sale.lines[0].id
        variant_id = product.default_variant.id
        shop.session.commit()

        def take_back(key):
            def work(session, ctx):
                return create_sale_return(
                    session,
                    ctx,
                    sale_id,
                    SaleReturnInput(
                        lines=[ReturnLineInput(sale_line_id=line_id, quantity=Decimal("2"))],
                        reason="Customer changed their mind",
                        idempotency_key=key,
                    ),
                ).id

            return work

        outcome = _one_after_the_other(shop, take_back("till-one"), take_back("till-two"))

        assert isinstance(outcome["first"], uuid.UUID), outcome["first"]
        assert isinstance(outcome["second"], ValidationError), outcome["second"]
        assert outcome["second"].code == "return_exceeds_sold"
        with shop.engine.connect() as connection:
            from sqlalchemy import func, select

            returns = connection.execute(
                select(func.count()).select_from(SaleReturn).where(
                    SaleReturn.tenant_id == shop.tenant_id
                )
            ).scalar_one()
        assert returns == 1
        shop.session.expire_all()
        assert get_balance(
            shop.session, shop.tenant_id, variant_id, shop.location_id
        ) == Decimal("10.000")
    finally:
        shop.close()


@needs_row_locks
def test_two_payments_at_once_cannot_pay_a_debt_twice(engine):
    """Both were checked against the same balance, and the books kept one."""
    from app.core.errors import ValidationError
    from app.models.credit import CreditTransaction
    from app.models.sales import Payment
    from app.services.credit import record_payment

    shop = _Shop()
    try:
        customer = shop.business.add_customer("Pays twice")
        product = shop.business.add_product("On credit", selling_price="1000", opening_stock="5")
        debt_id = shop.business.sell(
            product, paid="0", customer_id=customer.id
        ).credit_transaction.id
        shop.session.commit()

        def pay(key):
            def work(session, ctx):
                return record_payment(
                    session,
                    ctx,
                    debt_id,
                    amount=Decimal("1000"),
                    method=PaymentMethod.CASH,
                    idempotency_key=key,
                ).id

            return work

        outcome = _one_after_the_other(shop, pay("cashier-one"), pay("cashier-two"))

        assert isinstance(outcome["first"], uuid.UUID), outcome["first"]
        assert isinstance(outcome["second"], ValidationError), outcome["second"]
        assert outcome["second"].code == "overpayment"
        shop.session.expire_all()
        debt = shop.session.get(CreditTransaction, debt_id)
        assert debt.amount_paid == Decimal("1000.00")
        assert shop.session.query(Payment).filter_by(credit_transaction_id=debt_id).count() == 1
    finally:
        shop.close()


@needs_row_locks
def test_one_payment_sent_twice_at_the_same_moment_is_one_payment(engine):
    from app.services.credit import record_payment

    shop = _Shop()
    try:
        customer = shop.business.add_customer("Sent twice")
        product = shop.business.add_product("On credit", selling_price="1000", opening_stock="5")
        debt_id = shop.business.sell(
            product, paid="0", customer_id=customer.id
        ).credit_transaction.id
        shop.session.commit()

        def pay(session, ctx):
            return record_payment(
                session,
                ctx,
                debt_id,
                amount=Decimal("250"),
                method=PaymentMethod.CASH,
                idempotency_key="one-payment-twice",
            ).id

        outcome = _one_after_the_other(shop, pay, pay)

        assert isinstance(outcome["first"], uuid.UUID), outcome["first"]
        assert outcome["second"] == outcome["first"], outcome["second"]
    finally:
        shop.close()


def _void_and_return(shop: _Shop, *, void_first: bool) -> tuple[dict, Decimal, str, int]:
    """Void a sale and take its goods back at the same moment, in either order."""
    from sqlalchemy import func, select

    from app.models.sales import SaleReturn
    from app.services.sales import (
        ReturnLineInput,
        SaleReturnInput,
        create_sale_return,
        void_sale,
    )

    product = shop.business.add_product("Void or return", selling_price="50", opening_stock="10")
    sale = shop.business.sell(product, quantity="2").sale
    sale_id, line_id = sale.id, sale.lines[0].id
    variant_id = product.default_variant.id
    shop.session.commit()

    def void(session, ctx):
        return void_sale(session, ctx, sale_id, reason="Rung up by mistake").status

    def take_back(session, ctx):
        return create_sale_return(
            session,
            ctx,
            sale_id,
            SaleReturnInput(
                lines=[ReturnLineInput(sale_line_id=line_id, quantity=Decimal("2"))],
                reason="Customer changed their mind",
                idempotency_key="void-or-return",
            ),
        ).id

    first, second = (void, take_back) if void_first else (take_back, void)
    outcome = _one_after_the_other(shop, first, second)

    with shop.engine.connect() as connection:
        returns = connection.execute(
            select(func.count()).select_from(SaleReturn).where(
                SaleReturn.tenant_id == shop.tenant_id
            )
        ).scalar_one()
        status = connection.execute(select(Sale.status).where(Sale.id == sale_id)).scalar_one()
    shop.session.expire_all()
    stock = get_balance(shop.session, shop.tenant_id, variant_id, shop.location_id)
    return outcome, stock, str(status), returns


@needs_row_locks
def test_a_return_cannot_slip_in_while_its_sale_is_being_voided(engine):
    """The return read the sale before the void was saved, and both went through.

    Two bags sold, the sale voided and the same two bags "returned": the shelf
    ended two bags up and the cash was handed back for a sale that no longer
    counted.
    """
    from app.core.errors import ConflictError

    shop = _Shop()
    try:
        outcome, stock, status, returns = _void_and_return(shop, void_first=True)

        assert not isinstance(outcome["first"], Exception), outcome["first"]
        assert isinstance(outcome["second"], ConflictError), outcome["second"]
        assert status == "voided"
        assert returns == 0
        assert stock == Decimal("10.000")
    finally:
        shop.close()


@needs_row_locks
def test_a_sale_cannot_be_voided_while_its_goods_are_being_taken_back(engine):
    """The same meeting the other way round: the return is first, the void waits."""
    from app.core.errors import ConflictError

    shop = _Shop()
    try:
        outcome, stock, status, returns = _void_and_return(shop, void_first=False)

        assert isinstance(outcome["first"], uuid.UUID), outcome["first"]
        assert isinstance(outcome["second"], ConflictError), outcome["second"]
        assert outcome["second"].code == "sale_has_returns"
        assert status == "completed"
        assert returns == 1
        assert stock == Decimal("10.000")
    finally:
        shop.close()


def _money_came_in(shop, amount="500", **more):
    """Money a phone passed on, that no sale has taken yet."""
    from app.models.payment_check import MoneyArrival

    arrival = MoneyArrival(
        tenant_id=shop.tenant_id,
        bank="telebirr",
        method=PaymentMethod.TELEBIRR,
        amount=Decimal(amount),
        **{"arrived_at": utcnow(), **more},
    )
    shop.session.add(arrival)
    shop.session.flush()
    return arrival


@needs_row_locks
def test_two_tills_reaching_for_one_payment_get_it_once(engine):
    """Both saw the same 500 birr come in, and both save their sale."""
    shop = _Shop()
    try:
        product = shop.business.add_product("Rice", selling_price="500", opening_stock="10")
        variant_id = product.default_variant.id
        arrival_id = _money_came_in(shop).id
        shop.session.commit()

        def sell(session, ctx):
            payment = PaymentInput(
                method=PaymentMethod.TELEBIRR, amount=Decimal("500"), arrival_id=arrival_id
            )
            line = SaleLineInput(variant_id=variant_id, quantity=Decimal("1"))
            return create_sale(session, ctx, SaleInput(lines=[line], payments=[payment])).sale.id

        outcome = _one_after_the_other(shop, sell, sell)

        assert isinstance(outcome["first"], uuid.UUID), outcome["first"]
        assert getattr(outcome["second"], "code", None) == "money_used", outcome["second"]
    finally:
        shop.close()


@needs_row_locks
@pytest.mark.parametrize("matched_first", [True, False])
def test_a_sale_voided_while_it_is_matched_keeps_no_money(engine, matched_first):
    """The money is tied to a sale in the same moment as that sale is voided."""
    from datetime import timedelta

    from app.models.payment_check import MoneyArrival
    from app.services.payment_check import settle
    from app.services.sales import void_sale

    shop = _Shop()
    try:
        product = shop.business.add_product("Rice", selling_price="500", opening_stock="10")
        half_an_hour_ago = utcnow() - timedelta(minutes=30)
        sale = create_sale(
            shop.session,
            shop.business.ctx,
            SaleInput(
                lines=[SaleLineInput(variant_id=product.default_variant.id, quantity=Decimal("1"))],
                payments=[PaymentInput(method=PaymentMethod.TELEBIRR, amount=Decimal("500"))],
                sold_at=half_an_hour_ago,
            ),
        ).sale
        sale_id = sale.id
        arrival_id = _money_came_in(shop, arrived_at=half_an_hour_ago).id
        shop.session.commit()

        def match(session, ctx):
            return settle(session, shop.tenant_id)

        def void(session, ctx):
            return void_sale(session, ctx, sale_id, reason="Typed twice").id

        order = (match, void) if matched_first else (void, match)
        outcome = _one_after_the_other(shop, *order)

        assert outcome["second" if matched_first else "first"] == sale_id, outcome
        assert outcome["first" if matched_first else "second"] == (1 if matched_first else 0)
        shop.session.expire_all()
        assert shop.session.get(MoneyArrival, arrival_id).payment_id is None
    finally:
        shop.close()


# --------------------------------------------------------------------------- #
# A customer's debts, from two sides at once (services/credit, debt_closing)
# --------------------------------------------------------------------------- #


class _Indebted(_Shop):
    """Kebede owes 100 for one sale and 300 for the next, both an hour old."""

    def __init__(self) -> None:
        from datetime import timedelta

        super().__init__()
        self.hour_ago = utcnow() - timedelta(hours=1)
        product = self.business.add_product("Rice", selling_price="1", opening_stock="5000")
        self.variant_id = product.default_variant.id
        self.customer_id = self.business.add_customer("Kebede Alemu").id
        self.sales, self.debts = [], []
        for minutes, amount in enumerate((100, 300)):
            made = create_sale(
                self.session,
                self.business.ctx,
                SaleInput(
                    lines=[SaleLineInput(variant_id=self.variant_id, quantity=Decimal(amount))],
                    payments=[],
                    customer_id=self.customer_id,
                    sold_at=self.hour_ago,
                ),
            )
            self.sales.append(made.sale.id)
            self.debts.append(made.credit_transaction.id)
            # One after the other: what is older is paid first.
            made.credit_transaction.created_at = self.hour_ago + timedelta(minutes=minutes)
        self.session.commit()

    def pay(self, amount, method=PaymentMethod.CASH, **more):
        from app.services.credit import record_customer_payment

        def _pay(session, ctx):
            made = record_customer_payment(
                session, ctx, self.customer_id, amount=Decimal(amount), method=method, **more
            )
            return [payment.id for payment in made]

        return _pay

    def left(self) -> Decimal:
        from app.services.credit import customer_outstanding

        self.session.expire_all()
        return customer_outstanding(self.session, self.tenant_id, self.customer_id)

    def adds_up(self) -> bool:
        """Every debt's ``amount_paid`` is what its standing payments come to."""
        from app.models.credit import CreditTransaction

        self.session.expire_all()
        for debt_id in self.debts:
            debt = self.session.get(CreditTransaction, debt_id)
            paid = sum(
                (p.amount for p in debt.payments if not p.is_reversed), Decimal(0)
            )
            if debt.amount_paid != paid:
                return False
        return True


@needs_row_locks
def test_two_people_cannot_both_take_what_is_left(engine):
    shop = _Indebted()
    try:
        outcome = _one_after_the_other(shop, shop.pay("350"), shop.pay("350"))
        assert len(outcome["first"]) == 2, outcome["first"]
        assert getattr(outcome["second"], "code", None) == "overpayment", outcome["second"]
        assert shop.left() == Decimal("50")
        assert shop.adds_up()
    finally:
        shop.close()


@needs_row_locks
def test_one_payment_for_two_debts_sent_twice_at_once_is_one(engine):
    shop = _Indebted()
    try:
        pay = shop.pay("350", idempotency_key="the-same-tap")
        outcome = _one_after_the_other(shop, pay, pay)
        assert outcome["first"] == outcome["second"]
        assert shop.left() == Decimal("50")
    finally:
        shop.close()


@needs_row_locks
def test_an_old_debt_sent_twice_at_once_is_one(engine):
    from app.services.credit import write_down_debt

    shop = _Indebted()
    try:
        def write(session, ctx):
            return write_down_debt(
                session, ctx, shop.customer_id, amount=Decimal("900"), idempotency_key="line-3"
            ).id

        outcome = _one_after_the_other(shop, write, write)
        assert outcome["first"] == outcome["second"], outcome
        assert shop.left() == Decimal("1300")
    finally:
        shop.close()


@needs_row_locks
@pytest.mark.parametrize("by_itself_first", [True, False])
def test_the_same_money_by_itself_and_by_hand_is_taken_off_once(engine, by_itself_first):
    """The page closes the debt as somebody at the counter writes it down."""
    from app.services.payment_check import settle

    shop = _Indebted()
    try:
        _money_came_in(
            shop, "400", payer_name="KEBEDE ALEMU BEKELE",
            arrived_at=utcnow() - (utcnow() - shop.hour_ago) / 2,
        )
        shop.session.commit()

        def by_itself(session, ctx):
            return settle(session, shop.tenant_id)

        by_hand = shop.pay("400", PaymentMethod.TELEBIRR)
        order = (by_itself, by_hand) if by_itself_first else (by_hand, by_itself)
        outcome = _one_after_the_other(shop, *order)
        if by_itself_first:
            assert outcome["first"] == 1
            # Nothing is left for the second, or it is told the money is down.
            assert getattr(outcome["second"], "code", None) in ("already_down", "overpayment")
        else:
            assert len(outcome["first"]) == 2, outcome
        assert shop.left() == Decimal("0")
        assert shop.adds_up()
    finally:
        shop.close()


@needs_row_locks
@pytest.mark.parametrize("void_first", [True, False])
@pytest.mark.parametrize("method", [PaymentMethod.CASH, PaymentMethod.TELEBIRR])
def test_a_sale_voided_while_its_debt_is_paid(engine, void_first, method):
    """Neither waits for the other for ever, and the books agree afterwards."""
    from app.services.sales import void_sale

    shop = _Indebted()
    try:
        def void(session, ctx):
            return void_sale(session, ctx, shop.sales[0], reason="Typed twice").id

        pay = shop.pay("350", method)
        outcome = _one_after_the_other(shop, *((void, pay) if void_first else (pay, void)))
        if void_first:
            assert outcome["first"] == shop.sales[0]
            assert getattr(outcome["second"], "code", None) == "overpayment", outcome["second"]
            assert shop.left() == Decimal("300")
        else:
            assert len(outcome["first"]) == 2, outcome["first"]
            assert outcome["second"] == shop.sales[0], outcome["second"]
            # What went to the voided sale is handed back with it.
            assert shop.left() == Decimal("50")
    finally:
        shop.close()


@needs_row_locks
@pytest.mark.parametrize("return_first", [True, False])
@pytest.mark.parametrize("method", [PaymentMethod.CASH, PaymentMethod.TELEBIRR])
def test_goods_come_back_while_their_debt_is_paid(engine, return_first, method):
    from app.models.sales import SaleLine
    from app.services.sales import ReturnLineInput, SaleReturnInput, create_sale_return

    shop = _Indebted()
    try:
        line = shop.session.query(SaleLine).filter_by(sale_id=shop.sales[1]).one().id
        shop.session.commit()

        def bring_back(session, ctx):
            return create_sale_return(
                session,
                ctx,
                shop.sales[1],
                SaleReturnInput(
                    lines=[ReturnLineInput(sale_line_id=line, quantity=Decimal("200"))],
                    reason="Too many",
                ),
            ).id

        pay = shop.pay("400", method)
        order = (bring_back, pay) if return_first else (pay, bring_back)
        outcome = _one_after_the_other(shop, *order)
        if return_first:
            assert isinstance(outcome["first"], uuid.UUID), outcome["first"]
            assert getattr(outcome["second"], "code", None) == "overpayment", outcome["second"]
            assert shop.left() == Decimal("200")
        else:
            assert len(outcome["first"]) == 2, outcome["first"]
            assert isinstance(outcome["second"], uuid.UUID), outcome["second"]
            assert shop.left() == Decimal("0")
    finally:
        shop.close()


@needs_row_locks
@pytest.mark.parametrize("money_first", [True, False])
def test_the_money_comes_as_the_customer_gives_its_number(engine, money_first):
    from app.models.contacts import Customer
    from app.models.payment_check import MoneyArrival
    from app.models.platform import Tenant
    from app.services import debt_closing

    shop = _Indebted()
    try:
        def says(session, ctx):
            return str(
                debt_closing.say_paid(
                    session,
                    session.get(Tenant, shop.tenant_id),
                    session.get(Customer, shop.customer_id),
                    number="DAB1C2D3E4",
                    amount=Decimal("150"),
                ).state
            )

        def comes(session, ctx):
            from app.services.payment_check import one_at_a_time

            one_at_a_time(session, shop.tenant_id)
            arrival = MoneyArrival(
                tenant_id=shop.tenant_id,
                bank="telebirr",
                method=PaymentMethod.TELEBIRR,
                amount=Decimal("150"),
                reference="DAB1C2D3E4",
                arrived_at=utcnow(),
            )
            session.add(arrival)
            session.flush()
            debt_closing.money_came_for_claims(
                session, session.get(Tenant, shop.tenant_id), [arrival]
            )
            return arrival.id

        outcome = _one_after_the_other(shop, *((comes, says) if money_first else (says, comes)))
        assert outcome["second" if money_first else "first"] == (
            "taken" if money_first else "waiting"
        )
        assert shop.left() == Decimal("250")
        assert shop.adds_up()
    finally:
        shop.close()


@needs_row_locks
@pytest.mark.parametrize("undo_first", [True, False])
def test_money_undone_on_two_debts_as_they_are_paid_again(engine, undo_first):
    """Undoing holds both debts, and so does paying: in one order, so neither is stuck."""
    from app.services.credit import record_customer_payment, reverse_payment

    shop = _Indebted()
    try:
        first = record_customer_payment(
            shop.session,
            shop.business.ctx,
            shop.customer_id,
            amount=Decimal("350"),
            method=PaymentMethod.TELEBIRR,
        )
        wrong = first[-1].id
        shop.session.commit()

        def undo(session, ctx):
            return reverse_payment(session, ctx, wrong, reason="Another Kebede").id

        pay = shop.pay("50")
        outcome = _one_after_the_other(shop, *((undo, pay) if undo_first else (pay, undo)))
        assert outcome["first" if undo_first else "second"] == wrong, outcome
        assert len(outcome["second" if undo_first else "first"]) == 1, outcome
        assert shop.left() == Decimal("350")
        assert shop.adds_up()
    finally:
        shop.close()


# --------------------------------------------------------------------------- #
# Five goods to count, on two phones
# --------------------------------------------------------------------------- #


@needs_row_locks
def test_two_who_begin_at_once_count_the_same_goods(engine):
    from app.services import spot_check

    shop = _Shop()
    try:
        for number in range(12):
            shop.business.add_product(f"Goods {number}", selling_price="20", opening_stock="8")
        branch_id = shop.business.branch.id
        shop.session.commit()

        def begin(session, ctx):
            check = spot_check.start(session, ctx, branch_id)
            return check.id, {item.variant_id for item in check.items}

        outcome = _one_after_the_other(shop, begin, begin)

        assert isinstance(outcome["first"], tuple), outcome["first"]
        assert outcome["second"] == outcome["first"], outcome["second"]
        assert len(outcome["first"][1]) == 5
    finally:
        shop.close()


@needs_row_locks
def test_two_who_count_the_same_goods_at_once_do_not_make_two_counts(engine):
    """Two different numbers, both the first: one is kept, the other is told."""
    from app.core.errors import ConflictError
    from app.services import spot_check

    shop = _Shop()
    try:
        shop.business.add_product("Socket", selling_price="180", opening_stock="18")
        check = spot_check.start(shop.session, shop.business.ctx, shop.business.branch.id)
        item_id = check.items[0].id
        shop.session.commit()

        def says(number):
            def work(session, ctx):
                spot_check.count(session, ctx, item_id, counted=Decimal(number), tries=0)
                return "counted"

            return work

        outcome = _one_after_the_other(shop, says(16), says(18))

        assert outcome["first"] == "counted", outcome["first"]
        assert isinstance(outcome["second"], ConflictError), outcome["second"]
        shop.session.expire_all()
        item = shop.session.get(spot_check.SpotCheckItem, item_id)
        assert (item.tries, item.counted) == (1, Decimal(16))
    finally:
        shop.close()


@needs_row_locks
def test_two_people_cannot_both_raise_the_same_price(engine):
    """The second would have raised the price that the first just made."""
    from app.services import price_warning

    shop = _Shop()
    try:
        cement = shop.business.add_product("Cement", selling_price="2150", purchase_price="2180")
        nails = shop.business.add_product("Nails", selling_price="180", purchase_price="150")
        goods = [cement.default_variant.id, nails.default_variant.id]
        shop.session.commit()

        def raise_to(*to, key=None):
            def work(session, ctx):
                # In whatever order the list came, they are locked in one.
                lines = [
                    price_warning.NewPrice(variant_id=one, pack_id=None, old=old, new=new)
                    for one, old, new in zip(
                        goods, (Decimal("2150"), Decimal("180")), map(Decimal, to), strict=True
                    )
                ]
                return price_warning.raise_prices(
                    session, ctx, lines[::-1] if key else lines, idempotency_key=key
                )

            return work

        outcome = _one_after_the_other(shop, raise_to(2300, 190), raise_to(2400, 200, key="b"))

        assert [one["price"] for one in outcome["first"]["prices"]] == ["2300.00", "190.00"]
        assert outcome["second"]["prices"] == [], outcome["second"]
        assert {one["price"] for one in outcome["second"]["skipped"]} == {"2300.00", "190.00"}

        # And a raise that a phone sends twice at once is one raise.
        def again(session, ctx):
            line = price_warning.NewPrice(
                variant_id=goods[0], pack_id=None, old=Decimal("2300"), new=Decimal("2350")
            )
            return price_warning.raise_prices(session, ctx, [line], idempotency_key="twice")

        outcome = _one_after_the_other(shop, again, again)
        assert outcome["second"] == outcome["first"], outcome["second"]
        assert [one["price"] for one in outcome["first"]["prices"]] == ["2350.00"]
    finally:
        shop.close()
