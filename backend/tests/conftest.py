"""Test fixtures.

The suite runs on SQLite so it needs no external services; the models are kept
portable for exactly this reason.  PostgreSQL is what Docker Compose and
deployment run.
"""

from __future__ import annotations

import os
import uuid
from datetime import date
from decimal import Decimal

os.environ.setdefault("DATABASE_URL", "sqlite://")
os.environ.setdefault("SECRET_KEY", "test-secret-key-not-for-production")
os.environ.setdefault("STORAGE_LOCAL_ROOT", "./var/test-uploads")
os.environ.setdefault("DEFAULT_TRIAL_DAYS", "14")

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, event, select
from sqlalchemy.orm import Session
from sqlalchemy.pool import StaticPool

from app.core.clock import local_today
from app.core.db import Base, get_db
from app.core.permissions import RoleName
from app.core.security import create_access_token
from app.core.tenancy import AuthContext, build_auth_context
from app.main import app as fastapi_app
from app.models.access import BranchAssignment, MembershipStatus, Role, TenantMembership, User
from app.models.organisation import Branch, StockLocation
from app.services.onboarding import register_business

#: Set TEST_DATABASE_URL to run the same suite against PostgreSQL, which also
#: exercises the ``SELECT ... FOR UPDATE`` paths SQLite skips.
TEST_DATABASE_URL = os.environ.get("TEST_DATABASE_URL", "sqlite://")


@pytest.fixture(scope="session")
def engine():
    if TEST_DATABASE_URL.startswith("sqlite"):
        engine = create_engine(
            TEST_DATABASE_URL,
            connect_args={"check_same_thread": False},
            poolclass=StaticPool,
        )

        @event.listens_for(engine, "connect")
        def _fk_on(dbapi_connection, _record):  # noqa: ANN001
            # SQLite ignores foreign keys unless asked; PostgreSQL always enforces them.
            cursor = dbapi_connection.cursor()
            cursor.execute("PRAGMA foreign_keys=ON")
            cursor.close()
            # The driver begins a transaction only before it writes, so the
            # savepoint each test runs in was the outermost thing open, and
            # a commit inside the app — keeping a count of wrong code tries
            # — released it for real and left the rows in every later test.
            # Begin explicitly instead, as SQLAlchemy's own SQLite notes do.
            dbapi_connection.isolation_level = None

        @event.listens_for(engine, "begin")
        def _begin(connection):  # noqa: ANN001
            connection.exec_driver_sql("BEGIN")
    else:
        engine = create_engine(TEST_DATABASE_URL, poolclass=StaticPool)

    import app.models  # noqa: F401  (registers every mapper)

    Base.metadata.drop_all(engine)
    Base.metadata.create_all(engine)
    yield engine
    Base.metadata.drop_all(engine)


@pytest.fixture
def db(engine) -> Session:
    """A session on a transaction that is rolled back after each test.

    Its own transactions are savepoints on that one, so that what commits and
    rolls back by itself, as the worker does, does here as it does there.
    """
    connection = engine.connect()
    transaction = connection.begin()
    session = Session(
        bind=connection,
        autoflush=False,
        expire_on_commit=False,
        join_transaction_mode="create_savepoint",
    )

    yield session

    session.close()
    transaction.rollback()
    connection.close()


@pytest.fixture(scope="session", autouse=True)
def _quick_passwords():
    """Passwords are hashed the same way, only not made slow to guess.

    Every test makes people with passwords, and at full strength each one
    takes a third of a second: most of the time the suite would take.
    """
    from app.core import security

    full_strength = security.bcrypt.gensalt
    security.bcrypt.gensalt = lambda: full_strength(rounds=4)
    yield
    security.bcrypt.gensalt = full_strength


@pytest.fixture(autouse=True)
def _fresh_rate_limits():
    """Every test starts with empty rate-limit windows, no cached app policy and no bot."""
    from app.api.v1.routers.evening_message import code_limiter
    from app.api.v1.routers.payment_check import phone_limiter, wrong_key_limiter
    from app.core.app_version import forget_policy
    from app.core.deps import login_limiter, phone_code_limiter, public_limiter, signup_limiter
    from app.services.sms import LogSmsSender
    from app.services.telegram import set_telegram
    from app.services.telegram_bot import chat_limiter, wrong_code_limiter

    limiters = (
        code_limiter,
        chat_limiter,
        wrong_code_limiter,
        login_limiter,
        public_limiter,
        phone_code_limiter,
        signup_limiter,
        phone_limiter,
        wrong_key_limiter,
    )
    for limiter in limiters:
        limiter.reset()
    forget_policy()
    LogSmsSender.sent.clear()
    set_telegram(None)
    yield
    for limiter in limiters:
        limiter.reset()
    forget_policy()
    LogSmsSender.sent.clear()
    set_telegram(None)


@pytest.fixture
def client(db) -> TestClient:
    """A TestClient sharing the test's session, so API writes are rolled back."""

    def override_get_db():
        yield db

    fastapi_app.dependency_overrides[get_db] = override_get_db
    # Not ``with``: that starts the app up afresh, which has nothing to start
    # and takes FastAPI a second of looking through every route.
    test_client = TestClient(fastapi_app)
    yield test_client
    test_client.close()
    fastapi_app.dependency_overrides.clear()


def operator_login(client, db, email: str, password: str):
    """Sign an operator in to the console as a person with the app would.

    The password, then the second step: set up on the spot the first time,
    a code from the app after that.  Returns the last answer, a session or
    the refusal.
    """
    from app.core import second_step
    from app.models.platform import PlatformAdmin

    answer = client.post("/api/v1/platform/login", json={"email": email, "password": password})
    if answer.status_code != 200:
        return answer
    body = answer.json()
    if body.get("second_step") == "setup":
        code = second_step.code_at(body["secret"], second_step.current_step())
        return client.post(
            "/api/v1/platform/login/second-step",
            json={"setup_token": body["setup_token"], "code": code},
        )
    if body.get("second_step") == "code":
        admin = db.execute(
            select(PlatformAdmin).where(PlatformAdmin.email == email.strip().lower())
        ).scalar_one()
        # A code not taken before, however quickly the test signs in again.
        admin.second_step_last = None
        db.flush()
        code = second_step.code_at(
            second_step.unseal(admin.second_step_secret), second_step.current_step()
        )
        return client.post(
            "/api/v1/platform/login", json={"email": email, "password": password, "code": code}
        )
    return answer


def operator_headers(client, db, email: str, password: str) -> dict:
    answer = operator_login(client, db, email, password)
    assert answer.status_code == 200, answer.text
    return {"Authorization": f"Bearer {answer.json()['access_token']}"}


class Business:
    """A registered business with helpers for building test scenarios."""

    def __init__(self, db: Session, name: str, email: str, phone: str = "0911223344"):
        self.db = db
        result = register_business(
            db,
            business_name=name,
            full_name=f"Owner of {name}",
            email=email,
            password="test-password-123",
            phone=phone,
        )
        db.flush()
        self.tenant = result.tenant
        self.owner = result.user
        self.membership = result.membership
        self.branch = result.branch
        self.location = result.location
        self.ctx = build_auth_context(self.owner, self.tenant, self.membership)

    # -- authority -------------------------------------------------------- #

    def token(self, user: User | None = None) -> str:
        return create_access_token(
            subject=(user or self.owner).id, tenant_id=self.tenant.id
        )

    def headers(self, user: User | None = None) -> dict:
        return {"Authorization": f"Bearer {self.token(user)}"}

    def add_user(
        self,
        role: RoleName,
        *,
        email: str | None = None,
        branches: list[Branch] | None = None,
        all_branches: bool = False,
    ) -> tuple[User, AuthContext]:
        email = email or f"{role.value}-{uuid.uuid4().hex[:6]}@example.com"
        user = User(
            email=email,
            full_name=f"{role.value.title()} User",
            password_hash=None,
            is_active=True,
        )
        self.db.add(user)
        self.db.flush()
        role_row = (
            self.db.query(Role)
            .filter(Role.tenant_id == self.tenant.id, Role.name == role.value)
            .one()
        )
        membership = TenantMembership(
            tenant_id=self.tenant.id,
            user_id=user.id,
            role_id=role_row.id,
            status=MembershipStatus.ACTIVE,
            has_all_branches=all_branches,
        )
        self.db.add(membership)
        self.db.flush()
        for branch in branches or ([] if all_branches else [self.branch]):
            self.db.add(
                BranchAssignment(membership_id=membership.id, branch_id=branch.id)
            )
        self.db.flush()
        self.db.refresh(membership)
        return user, build_auth_context(user, self.tenant, membership)

    def put_on_plan(
        self,
        *,
        max_branches: int | None = None,
        max_users: int | None = None,
        max_products: int | None = None,
        code: str | None = None,
        monthly_price: Decimal | str | int = 0,
        name: str = "Test plan",
    ):
        """Attach a plan with the given ceilings and price to this business."""
        from app.models.platform import Subscription, SubscriptionPlan

        plan = SubscriptionPlan(
            code=code or f"test-{uuid.uuid4().hex[:8]}",
            name=name,
            monthly_price=Decimal(str(monthly_price)),
            max_branches=max_branches,
            max_users=max_users,
            max_products=max_products,
        )
        self.db.add(plan)
        self.db.flush()
        subscription = self.db.execute(
            select(Subscription).where(Subscription.tenant_id == self.tenant.id)
        ).scalar_one_or_none()
        if subscription is None:
            subscription = Subscription(tenant_id=self.tenant.id)
            self.db.add(subscription)
        subscription.plan_id = plan.id
        self.db.flush()
        return plan

    def grant(self, membership: TenantMembership, permission, *, granted: bool = True) -> None:
        """Add or revoke one permission on top of a membership's role bundle."""
        from app.models.access import UserPermissionGrant

        self.db.add(
            UserPermissionGrant(
                membership_id=membership.id, permission=permission, granted=granted
            )
        )
        self.db.flush()
        self.db.refresh(membership)

    def add_branch(self, name: str) -> tuple[Branch, StockLocation]:
        branch = Branch(tenant_id=self.tenant.id, name=name)
        self.db.add(branch)
        self.db.flush()
        location = StockLocation(
            tenant_id=self.tenant.id, branch_id=branch.id, name=name, is_default=True
        )
        self.db.add(location)
        self.db.flush()
        return branch, location

    # -- catalogue -------------------------------------------------------- #

    def add_product(
        self,
        name: str = "Test Product",
        *,
        selling_price: Decimal | str = "100.00",
        purchase_price: Decimal | str | None = "60.00",
        opening_stock: Decimal | str | None = "10",
        **kwargs,
    ):
        from app.services.catalogue import ProductInput, create_product

        product = create_product(
            self.db,
            self.ctx,
            ProductInput(
                name=name,
                selling_price=Decimal(selling_price) if selling_price is not None else None,
                purchase_price=Decimal(purchase_price) if purchase_price is not None else None,
                opening_stock=Decimal(opening_stock) if opening_stock is not None else None,
                **kwargs,
            ),
        )
        self.db.flush()
        return product

    def add_customer(self, name: str = "Test Customer", **kwargs):
        from app.models.contacts import Customer

        customer = Customer(tenant_id=self.tenant.id, name=name, **kwargs)
        self.db.add(customer)
        self.db.flush()
        return customer

    def add_supplier(self, name: str = "Test Supplier", **kwargs):
        from app.models.contacts import Supplier

        supplier = Supplier(tenant_id=self.tenant.id, name=name, **kwargs)
        self.db.add(supplier)
        self.db.flush()
        return supplier

    def sell(self, product, quantity="1", paid=None, **kwargs):
        """Record a sale of one product, paid in cash unless told otherwise."""
        from app.models.sales import PaymentMethod
        from app.services.sales import PaymentInput, SaleInput, SaleLineInput, create_sale

        variant = product.default_variant
        payments = []
        if paid is not None and Decimal(paid) > 0:
            payments.append(
                PaymentInput(method=PaymentMethod.CASH, amount=Decimal(paid))
            )
        elif paid is None:
            total = Decimal(variant.selling_price or 0) * Decimal(quantity)
            payments.append(PaymentInput(method=PaymentMethod.CASH, amount=total))

        return create_sale(
            self.db,
            self.ctx,
            SaleInput(
                lines=[SaleLineInput(variant_id=variant.id, quantity=Decimal(quantity))],
                payments=payments,
                **kwargs,
            ),
        )


class Counted:
    """SQL issued while the block runs, grouped by the table read or written."""

    def __init__(self) -> None:
        self.statements: list[str] = []

    def matching(self, fragment: str) -> int:
        return sum(1 for s in self.statements if fragment in s)

    @property
    def total(self) -> int:
        return len(self.statements)


@pytest.fixture
def counted(engine):
    counter = Counted()
    recording = {"on": False}

    @event.listens_for(engine, "before_cursor_execute")
    def _record(conn, cursor, statement, parameters, context, executemany):  # noqa: ANN001
        if recording["on"]:
            counter.statements.append(" ".join(statement.split()))

    def start():
        counter.statements.clear()
        recording["on"] = True
        return counter

    yield start
    recording["on"] = False
    event.remove(engine, "before_cursor_execute", _record)


@pytest.fixture
def business(db) -> Business:
    return Business(db, "Addis Retail", "owner@addisretail.et")


@pytest.fixture
def other_business(db) -> Business:
    """A second, unrelated business used to prove tenant isolation."""
    return Business(db, "Bahir Dar Traders", "owner@bahirdar.et", phone="0922334455")


@pytest.fixture
def today() -> date:
    """The day where the shops are, whatever it is where the tests run."""
    return local_today(None)
