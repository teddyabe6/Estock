"""A shop whose customers owe it, for the tests of debts and their pages."""

from __future__ import annotations

import uuid
from collections.abc import Iterator
from contextlib import contextmanager
from decimal import Decimal

from sqlalchemy import event, select
from sqlalchemy.orm import Mapper

from app.core import clock as clock_module
from app.models.credit import CreditTransaction
from app.models.payment_check import MoneyArrival
from app.models.sales import Payment
from app.models.system import Notification
from app.services import credit, debt_closing, debt_page, payment_check
from app.services import sales as sales_service
from tests.test_payment_check import Clock, Till

CUSTOMERS = "/api/v1/customers"
CREDIT = "/api/v1/credit"


@contextmanager
def one_clock(monkeypatch, *more) -> Iterator[Clock]:
    """One clock for everything: what is written down is from its time too."""
    clock = Clock()
    for module in (payment_check, sales_service, credit, debt_closing, debt_page, *more):
        monkeypatch.setattr(module, "utcnow", clock)
    monkeypatch.setattr(
        clock_module,
        "local_now",
        lambda tz_name: clock.now.astimezone(clock_module.tzinfo_for(tz_name)),
    )

    def _stamp(mapper, connection, target):  # noqa: ANN001
        if hasattr(target, "created_at") and target.created_at is None:
            target.created_at = clock.now

    event.listen(Mapper, "before_insert", _stamp)
    yield clock
    event.remove(Mapper, "before_insert", _stamp)


class Shop(Till):
    """A shop whose customers owe it, and a phone that passes money on."""

    def owes(self, name, *amounts, phone=None, due=None, **customer):
        """A customer, and a sale on credit for each amount, a minute apart."""
        one = self.business.add_customer(name, phone=phone, **customer)
        for index, amount in enumerate(amounts):
            due_date = due[index] if due else None
            self.takes(one, amount, due_date=due_date)
        return one

    def takes(self, customer, amount, *, paid="0", due_date=None):
        self.clock.on(minutes=1)
        return self.business.sell(
            self.product, str(amount), paid=paid, customer_id=customer.id, due_date=due_date
        ).credit_transaction

    def debts(self, customer) -> list[CreditTransaction]:
        rows = self.business.db.execute(
            select(CreditTransaction)
            .where(CreditTransaction.customer_id == customer.id)
            .order_by(CreditTransaction.reference)
        ).scalars()
        return list(rows)

    def left(self, customer) -> str:
        """What they owe, as their screen in the app says it."""
        answer = self.client.get(f"{CUSTOMERS}/{customer.id}/history", headers=self.owner)
        assert answer.status_code == 200, answer.text
        return str(Decimal(answer.json()["outstanding_balance"]).quantize(Decimal("0.01")))

    def balances(self, customer) -> list[str]:
        self.business.db.expire_all()
        return [str(debt.balance) for debt in self.debts(customer)]

    def pays(self, customer, amount, method="cash", *, headers=None, **more):
        return self.client.post(
            f"{CUSTOMERS}/{customer.id}/payments",
            json={"amount": str(amount), "method": method, **more},
            headers=headers or self.owner,
        )

    def paid(self, customer, amount, method="cash", **more) -> dict:
        answer = self.pays(customer, amount, method, **more)
        assert answer.status_code == 201, answer.text
        return answer.json()

    def payments(self, customer) -> list[Payment]:
        self.business.db.expire_all()
        return list(
            self.business.db.execute(
                select(Payment)
                .where(
                    Payment.customer_id == customer.id,
                    Payment.credit_transaction_id.is_not(None),
                )
                .order_by(Payment.created_at, Payment.id)
            ).scalars()
        )

    def arrival(self, arrival_id) -> MoneyArrival:
        self.business.db.expire_all()
        return self.business.db.get(MoneyArrival, uuid.UUID(arrival_id))

    def notices(self, kind) -> list[Notification]:
        return list(
            self.business.db.execute(
                select(Notification).where(
                    Notification.tenant_id == self.business.tenant.id, Notification.kind == kind
                )
            ).scalars()
        )
