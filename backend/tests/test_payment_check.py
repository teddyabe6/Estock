"""Money that came in, and the sales it was for (docs/payment-check.md)."""

from __future__ import annotations

import uuid
from datetime import UTC, datetime, time, timedelta
from decimal import Decimal
from hashlib import sha256
from zoneinfo import ZoneInfo

import pytest
from sqlalchemy import select

from app.core.permissions import Permission, RoleName
from app.models.access import MembershipStatus
from app.models.payment_check import MatchedHow, MoneyArrival, PaymentPhone
from app.models.sales import Payment
from app.services import payment_check
from app.services import sales as sales_service

ADDIS = ZoneInfo("Africa/Addis_Ababa")
API = "/api/v1/payment-check"


class Clock:
    """Noon today in Addis Ababa, moved on by hand."""

    def __init__(self) -> None:
        today = datetime.now(ADDIS).date()
        self.now = datetime.combine(today, time(12, 0), tzinfo=ADDIS).astimezone(UTC)

    def __call__(self) -> datetime:
        return self.now

    def on(self, **by) -> None:
        self.now += timedelta(**by)

    @property
    def day(self):
        return self.now.astimezone(ADDIS).date()


@pytest.fixture
def clock(monkeypatch) -> Clock:
    clock = Clock()
    monkeypatch.setattr(payment_check, "utcnow", clock)
    monkeypatch.setattr(sales_service, "utcnow", clock)
    return clock


class Till:
    """A shop with a phone that passes messages on, and somebody selling."""

    def __init__(self, client, business, clock, *, banks=("telebirr", "cbe")) -> None:
        self.client, self.business, self.clock = client, business, clock
        self.owner = business.headers()
        self.seller_user, _ = business.add_user(RoleName.SALESPERSON)
        self.seller = business.headers(self.seller_user)
        self.product = business.add_product("Soap", selling_price="1", opening_stock="100000")
        self.key = None
        self.phone_id = None
        if banks:
            self.start(banks)

    def start(self, banks):
        started = self.client.post(
            f"{API}/phones",
            json={"name": "Samsung A12", "banks": list(banks), "app_version": "0.4.0+1"},
            headers=self.owner,
        )
        assert started.status_code == 201, started.text
        self.key, self.phone_id = started.json()["key"], started.json()["id"]
        return started.json()

    def message(self, amount, *, bank="telebirr", who="Dawit Tesfaye", number="DAB1C2D3E4", **more):
        """One message, as the phone passes it on the moment it comes."""
        words = f"{bank}{amount}{who}{number}{self.clock.now}{more}"
        return {
            "bank": bank,
            "amount": str(amount),
            "payer_name": who,
            "payer_number": "0017",
            "reference": number,
            "received_at": self.clock.now.isoformat(),
            "fingerprint": sha256(words.encode()).hexdigest(),
            **more,
        }

    def passes_on(self, *messages, key=None, **more):
        return self.client.post(
            f"{API}/phone/arrivals",
            json={"arrivals": list(messages), "phone_clock": self.clock.now.isoformat(), **more},
            headers={"X-Phone-Key": key or self.key},
        )

    def comes_in(self, amount, **more) -> str:
        """Money comes in, and is known here; its id."""
        answer = self.passes_on(self.message(amount, **more))
        assert answer.status_code == 200, answer.text
        assert answer.json()["new"] == 1
        return str(self.arrivals()[-1].id)

    def arrivals(self) -> list[MoneyArrival]:
        return list(
            self.business.db.execute(
                select(MoneyArrival)
                .where(MoneyArrival.tenant_id == self.business.tenant.id)
                .order_by(MoneyArrival.created_at)
            ).scalars()
        )

    def asks(self, amount, method="telebirr", headers=None) -> dict:
        answer = self.client.get(
            f"{API}/find",
            params={"amount": str(amount), "method": method},
            headers=headers or self.seller,
        )
        assert answer.status_code == 200, answer.text
        return answer.json()

    def types(self, number, amount, method="telebirr", headers=None):
        return self.client.post(
            f"{API}/number",
            json={"number": number, "amount": str(amount), "method": method},
            headers=headers or self.seller,
        )

    def sells(self, amount, method="telebirr", *, headers=None, **payment):
        body = {
            "lines": [
                {"variant_id": str(self.product.default_variant.id), "quantity": str(amount)}
            ],
            "payments": [{"method": method, "amount": str(amount), **payment}],
        }
        return self.client.post("/api/v1/sales", json=body, headers=headers or self.seller)

    def sold(self, amount, method="telebirr", **payment) -> dict:
        answer = self.sells(amount, method, **payment)
        assert answer.status_code == 201, answer.text
        return answer.json()["sale"]

    def evening(self, headers=None, **params) -> dict:
        answer = self.client.get(
            f"{API}/day",
            params={"day": self.clock.day.isoformat(), **params},
            headers=headers or self.owner,
        )
        assert answer.status_code == 200, answer.text
        return answer.json()

    def payment(self, sale: dict) -> Payment:
        payment = self.business.db.get(Payment, uuid.UUID(sale["payments"][0]["id"]))
        self.business.db.refresh(payment)
        return payment


@pytest.fixture
def till(client, business, clock) -> Till:
    return Till(client, business, clock)


# --------------------------------------------------------------------------- #
# The phone
# --------------------------------------------------------------------------- #


def test_the_owner_turns_a_phone_on_and_the_till_knows(client, business, clock):
    till = Till(client, business, clock, banks=None)
    session = client.get("/api/v1/auth/session", headers=till.seller).json()
    assert session["payment_check"] == {"at_till": False, "ways": []}

    started = till.start(["telebirr", "cbe"])
    session = client.get("/api/v1/auth/session", headers=till.seller).json()
    assert session["payment_check"] == {"at_till": True, "ways": ["telebirr", "bank_transfer"]}

    # Told once, and kept here only as a hash.
    phone = business.db.execute(select(PaymentPhone)).scalar_one()
    assert started["key"] not in (phone.key_hash, phone.banks_json)
    assert phone.key_hash == sha256(started["key"].encode()).hexdigest()
    # The phone gets the wording of the banks it reads and no others.
    assert [bank["key"] for bank in started["rules"]["banks"]] == ["telebirr", "cbe"]
    rules = client.get(f"{API}/phone/rules", headers={"X-Phone-Key": started["key"]}).json()
    assert rules == started["rules"]

    settings = client.get(API, headers=till.owner).json()
    assert [p["name"] for p in settings["phones"]] == ["Samsung A12"]
    assert settings["phones"][0]["is_mine"] is True
    assert settings["phones"][0]["is_quiet"] is False
    assert "key" not in str(settings["phones"][0].keys() - {"key"})
    known = {bank["key"]: bank["is_known"] for bank in settings["banks"]}
    assert known["telebirr"] is True
    assert known["wegagen"] is False


def test_only_the_owner_may_have_a_phone_pass_money_on(client, business, clock):
    till = Till(client, business, clock, banks=None)
    manager, _ = business.add_user(RoleName.MANAGER, all_branches=True)
    for headers in (till.seller, business.headers(manager)):
        assert client.get(API, headers=headers).status_code == 403
        assert client.patch(API, json={"at_till": True}, headers=headers).status_code == 403
        answer = client.post(
            f"{API}/phones", json={"name": "Mine", "banks": ["telebirr"]}, headers=headers
        )
        assert answer.status_code == 403


def test_a_phone_needs_a_bank_we_can_read(client, business, clock):
    till = Till(client, business, clock, banks=None)
    answer = client.post(
        f"{API}/phones", json={"name": "Mine", "banks": ["bank of nowhere"]}, headers=till.owner
    )
    assert answer.status_code == 422
    assert answer.json()["code"] == "no_bank"


def test_the_same_message_counts_once_and_so_does_the_same_payment(till):
    message = till.message(500)
    assert till.passes_on(message).json()["new"] == 1
    assert till.passes_on(message, message).json()["new"] == 0
    # The bank told a second phone, or the app was installed afresh.
    second = till.start(["telebirr"])["key"]
    till.clock.on(minutes=1)
    assert till.passes_on(till.message(500), key=second).json()["new"] == 0
    # The same number at another bank is another payment.
    assert till.passes_on(till.message(500, bank="telebirr", number="DAB1C2D3E5")).status_code == 200
    assert len(till.arrivals()) == 2


def test_two_payments_of_one_amount_with_no_number_are_two(till):
    first = till.message(500, number=None)
    second = till.message(500, number=None, who="Selam Bekele")
    assert till.passes_on(first, second).json()["new"] == 2


def test_only_the_chosen_banks_and_only_from_when_it_was_turned_on(till):
    assert till.passes_on(till.message(500, bank="awash")).json()["new"] == 0
    before = till.message(
        500, received_at=(till.clock.now - timedelta(hours=1)).isoformat(), number="OLD1234567"
    )
    assert till.passes_on(before).json()["new"] == 0
    till.clock.on(days=6)
    late = till.message(500, received_at=(till.clock.now - timedelta(days=5)).isoformat())
    assert till.passes_on(late).json()["new"] == 0
    assert till.arrivals() == []


def test_a_phone_with_the_wrong_time_is_put_right(till):
    """Its clock is a year behind; a message is still a minute old."""
    wrong = till.clock.now - timedelta(days=365)
    message = till.message(500, received_at=(wrong - timedelta(minutes=1)).isoformat())
    till.clock.on(minutes=3)
    answer = till.client.post(
        f"{API}/phone/arrivals",
        json={"arrivals": [message], "phone_clock": wrong.isoformat()},
        headers={"X-Phone-Key": till.key},
    )
    assert answer.json()["new"] == 1
    assert till.arrivals()[0].arrived_at == till.clock.now - timedelta(minutes=1)


def test_nothing_that_was_not_asked_for_is_kept(till):
    """Whatever a phone sends, there is nowhere for a balance or an account to go."""
    message = till.message(
        500, payer_number="251900000017", balance="142306.95", text="Dear Hana you have received"
    )
    assert till.passes_on(message).json()["new"] == 1
    arrival = till.arrivals()[0]
    assert arrival.payer_number == "0017"
    kept = " ".join(
        str(getattr(arrival, column.key)) for column in MoneyArrival.__table__.columns
    )
    assert "142306" not in kept
    assert "Dear" not in kept
    assert "2519" not in kept


def test_a_phone_that_checks_in_with_nothing_is_seen(till):
    till.clock.on(hours=4)
    assert till.asks(500)["is_quiet"] is True
    assert till.passes_on().json()["new"] == 0
    found = till.asks(500)
    assert found["is_quiet"] is False
    assert found["last_seen_at"] == till.clock.now.isoformat()


def test_a_phone_is_stopped_from_the_owners_account(till):
    gone = till.client.delete(f"{API}/phones/{till.phone_id}", headers=till.owner)
    assert gone.status_code == 200
    assert gone.json()["phones"] == []
    # Nothing would answer the till any more, so it stops asking.
    assert gone.json()["at_till"] is False
    refused = till.passes_on(till.message(500))
    assert refused.status_code == 401
    assert refused.json()["code"] == "phone_stopped"


def test_a_phone_stops_itself_with_nobody_signed_in(till):
    assert till.client.delete(f"{API}/phone", headers={"X-Phone-Key": till.key}).status_code == 204
    assert till.passes_on().status_code == 401


def test_a_phone_stops_when_its_owner_leaves(till):
    till.business.membership.status = MembershipStatus.DISABLED
    till.business.db.flush()
    assert till.passes_on(till.message(500)).status_code == 401
    session = till.client.get("/api/v1/auth/session", headers=till.seller).json()
    assert session["payment_check"]["ways"] == []


def test_a_made_up_key_is_refused_and_soon_not_answered(client, business):
    for _ in range(30):
        answer = client.post(
            f"{API}/phone/arrivals", json={"arrivals": []}, headers={"X-Phone-Key": "guess"}
        )
        assert answer.status_code == 401
    answer = client.post(
        f"{API}/phone/arrivals", json={"arrivals": []}, headers={"X-Phone-Key": "guess"}
    )
    assert answer.status_code == 429
    assert client.post(f"{API}/phone/arrivals", json={"arrivals": []}).status_code == 429


def test_banks_added_later_are_watched_from_then(till):
    till.clock.on(hours=1)
    changed = till.client.patch(
        f"{API}/phones/{till.phone_id}", json={"banks": ["cbe", "awash"]}, headers=till.owner
    )
    assert changed.status_code == 200
    assert [bank["key"] for bank in changed.json()["rules"]["banks"]] == ["cbe", "awash"]
    phone = till.business.db.get(PaymentPhone, uuid.UUID(till.phone_id))
    since = payment_check.banks_since(phone)
    assert list(since) == ["cbe", "awash"]
    assert since["awash"] - since["cbe"] == timedelta(hours=1)


def test_what_a_phone_watched_before_still_counts_for_those_days(till):
    """An owner who stops telebirr does not make its unpaid sales disappear."""
    unpaid = till.sold(300)
    till.clock.on(hours=1)
    banks = f"{API}/phones/{till.phone_id}"
    till.client.patch(banks, json={"banks": ["cbe"]}, headers=till.owner)
    assert till.passes_on(till.message(500)).json()["new"] == 0
    till.clock.on(minutes=5)
    till.sold(400)
    till.clock.on(minutes=20)
    assert [one["sale_number"] for one in till.evening()["payments"]] == [unpaid["number"]]
    # Chosen again, it counts from then.
    till.client.patch(banks, json={"banks": ["cbe", "telebirr"]}, headers=till.owner)
    till.sold(200)
    till.clock.on(minutes=20)
    assert [one["amount"] for one in till.evening()["payments"]] == ["200.00", "300.00"]


def test_a_shop_that_is_closing_takes_no_more_in(till):
    from app.models.platform import TenantStatus

    till.business.tenant.status = TenantStatus.RESTRICTED
    till.business.db.flush()
    # Late with its fee: what comes in meanwhile is not lost.
    assert till.passes_on(till.message(500)).status_code == 200
    till.business.tenant.status = TenantStatus.ACTIVE
    till.business.tenant.deletion_requested_at = till.clock.now
    till.business.db.flush()
    assert till.passes_on(till.message(500)).status_code == 401
    till.business.tenant.deletion_requested_at = None
    till.business.tenant.status = TenantStatus.SUSPENDED
    till.business.db.flush()
    assert till.passes_on(till.message(500)).status_code == 401


# --------------------------------------------------------------------------- #
# At the till
# --------------------------------------------------------------------------- #


def test_money_that_just_came_in_is_the_customers(till):
    assert till.asks(1250) == {
        "is_watched": True,
        "is_quiet": False,
        "last_seen_at": till.clock.now.isoformat(),
        "taken": None,
        "arrivals": [],
    }
    arrival = till.comes_in(1250)
    till.clock.on(seconds=20)
    found = till.asks(1250)
    assert found["taken"] == arrival
    assert found["arrivals"][0]["payer_name"] == "Dawit Tesfaye"
    assert found["arrivals"][0]["payer_number"] == "0017"

    sale = till.sold(1250, arrival_id=arrival)
    assert sale["payments"][0]["reference"] == "DAB1C2D3E4"
    assert sale["payments"][0]["money_seen_at"] is not None
    assert till.arrivals()[0].matched_how == MatchedHow.TILL
    assert till.arrivals()[0].matched_by_id == till.seller_user.id
    # Gone from the till, and from any other.
    assert till.asks(1250)["arrivals"] == []


def test_the_same_money_never_pays_for_two_sales(till):
    arrival = till.comes_in(500)
    first = till.sold(500, arrival_id=arrival)
    again = till.sells(500, arrival_id=arrival)
    assert again.status_code == 409
    assert again.json()["code"] == "money_used"
    assert first["number"] in again.json()["message"]


def test_the_till_hears_of_no_other_amount(till):
    till.comes_in(9000)
    assert till.asks(500)["arrivals"] == []
    # Nor may whoever sells open the whole list.
    answer = till.client.get(f"{API}/day", headers=till.seller)
    assert answer.status_code == 403


def test_two_of_one_amount_are_told_apart_by_a_person(till):
    till.comes_in(500)
    till.clock.on(minutes=1)
    till.comes_in(500, who="Selam Bekele", number="DAB1C2D3E5")
    found = till.asks(500)
    assert found["taken"] is None
    assert [one["payer_name"] for one in found["arrivals"]] == ["Selam Bekele", "Dawit Tesfaye"]


def test_money_from_a_while_ago_is_shown_but_not_taken_by_itself(till):
    till.comes_in(500)
    till.clock.on(minutes=8)
    found = till.asks(500)
    assert found["taken"] is None
    assert found["arrivals"][0]["minutes_ago"] == 8
    till.clock.on(hours=1)
    assert till.asks(500)["arrivals"] == []


def test_a_message_that_waited_for_the_phone_is_as_old_as_the_payment(till):
    """The phone was off for two hours: what it hears of now is not this customer's."""
    till.clock.on(hours=3)
    till.comes_in(500, sent_at=(till.clock.now - timedelta(hours=2)).isoformat())
    found = till.asks(500)
    assert found["taken"] is None
    assert found["arrivals"][0]["minutes_ago"] == 120
    # A network whose clock is ahead of ours is not believed.
    till.comes_in(
        700, number="DAB1C2D3E5", sent_at=(till.clock.now + timedelta(hours=3)).isoformat()
    )
    assert till.asks(700)["taken"] is not None


def test_a_customer_may_pay_into_the_other_account(till):
    arrival = till.comes_in(500, bank="cbe", number="FT26090Y2Q8F")
    found = till.asks(500, "telebirr")
    assert found["taken"] is None
    assert found["arrivals"][0]["is_other_way"] is True
    sale = till.sold(500, "telebirr", arrival_id=arrival)
    # The books say where the money is.
    assert sale["payments"][0]["method"] == "bank_transfer"


def test_too_little_money_is_not_enough(till):
    arrival = till.comes_in(400)
    short = till.sells(500, arrival_id=arrival)
    assert short.status_code == 422
    assert short.json()["code"] == "money_short"
    assert short.json()["message"] == "Only 400.00 birr came in, not 500.00."


def test_a_sale_is_never_stopped_because_no_message_came(till):
    sale = till.sold(500)
    assert sale["payments"][0]["money_seen_at"] is None


def test_a_sale_kept_on_a_phone_is_saved_whatever_became_of_the_money(till):
    arrival = till.comes_in(500)
    till.sold(500, arrival_id=arrival)
    made = till.clock.now
    till.clock.on(minutes=30)
    body = {
        "lines": [{"variant_id": str(till.product.default_variant.id), "quantity": "500"}],
        "payments": [{"method": "telebirr", "amount": "500", "arrival_id": arrival}],
        "sold_at": made.isoformat(),
        "sent_at": till.clock.now.isoformat(),
        "idempotency_key": "kept-1",
    }
    late = till.client.post("/api/v1/sales", json=body, headers=till.seller)
    assert late.status_code == 201, late.text
    assert late.json()["sale"]["payments"][0]["money_seen_at"] is None


def test_sending_one_sale_twice_does_not_use_the_money_twice(till):
    arrival = till.comes_in(500)
    body = {
        "lines": [{"variant_id": str(till.product.default_variant.id), "quantity": "500"}],
        "payments": [{"method": "telebirr", "amount": "500", "arrival_id": arrival}],
        "idempotency_key": "once",
    }
    first = till.client.post("/api/v1/sales", json=body, headers=till.seller)
    second = till.client.post("/api/v1/sales", json=body, headers=till.seller)
    assert first.status_code == second.status_code == 201
    assert first.json()["sale"]["id"] == second.json()["sale"]["id"]


def test_a_proforma_turned_into_a_sale_takes_its_money_too(till):
    arrival = till.comes_in(500)
    made = till.client.post(
        "/api/v1/shop/quotations",
        json={
            "customer_name": "Selam Bekele",
            "lines": [{"variant_id": str(till.product.default_variant.id), "quantity": "500"}],
        },
        headers=till.owner,
    )
    assert made.status_code in (200, 201), made.text
    sale = till.client.post(
        f"/api/v1/shop/quotations/{made.json()['id']}/convert",
        json={"payments": [{"method": "telebirr", "amount": "500", "arrival_id": arrival}]},
        headers=till.owner,
    )
    assert sale.status_code == 200, sale.text
    assert sale.json()["sale"]["payments"][0]["money_seen_at"] is not None


# --------------------------------------------------------------------------- #
# The number on the customer's phone
# --------------------------------------------------------------------------- #


def test_a_number_whose_message_came_is_the_money(till):
    arrival = till.comes_in(500)
    found = till.types("dab1c2d3e4", 500)
    assert found.status_code == 200
    assert found.json()["arrival"]["id"] == arrival


@pytest.mark.parametrize(
    "typed",
    [
        " DAB1 C2D3 E4 ",
        "https://transactioninfo.ethiotelecom.et/receipt/DAB1C2D3E4",
        "Dear Selam You have transferred ETB 500.00 to Hana (2519****0011) on 15/03/2026 "
        "10:20:30. Your transaction number is DAB1C2D3E4. The service fee is ETB 1.74",
    ],
)
def test_a_number_is_found_in_whatever_is_pasted(till, typed):
    till.comes_in(500)
    assert till.types(typed, 500).json()["reference"] == "DAB1C2D3E4"


def test_a_banks_number_is_found_in_its_link():
    link = "https://apps.cbe.com.et:100/?id=FT26090Y2Q8F00000166"
    assert payment_check.tidy_number(link) == "FT26090Y2Q8F"
    assert payment_check.tidy_number("2209012000164277") == "2209012000164277"
    assert payment_check.tidy_number("  ") is None


def test_a_new_number_shows_where_the_bank_itself_tells(till):
    found = till.types("DAB1C2D3E9", 500).json()
    assert found == {
        "reference": "DAB1C2D3E9",
        "arrival": None,
        "receipt_url": "https://transactioninfo.ethiotelecom.et/receipt/DAB1C2D3E9",
    }
    # Several banks answer to "bank transfer", so there is no one page.
    assert till.types("FT26090Y2Q8F", 500, "bank_transfer").json()["receipt_url"] is None


def test_what_is_no_number_is_said_so(till):
    for typed in ("paid", "12345", "ABCDEFGHIJ"):
        answer = till.types(typed, 500)
        assert answer.status_code == 422
        assert answer.json()["code"] == "not_a_number"


def test_a_number_is_never_taken_twice(till):
    """The oldest trick: last week's payment, shown again."""
    arrival = till.comes_in(500)
    sale = till.sold(500, arrival_id=arrival)
    used = till.types("DAB1C2D3E4", 500)
    assert used.status_code == 409
    assert sale["number"] in used.json()["message"]
    assert till.sells(500, reference="DAB1C2D3E4").json()["code"] == "money_used"


def test_a_number_typed_with_no_message_is_not_taken_twice_either(client, business, clock):
    """An owner with an iPhone: nothing passes messages on, the numbers still count."""
    till = Till(client, business, clock, banks=None)
    turned = client.patch(API, json={"at_till": True}, headers=till.owner)
    assert turned.json()["at_till"] is True
    session = client.get("/api/v1/auth/session", headers=till.seller).json()
    assert session["payment_check"] == {"at_till": True, "ways": []}

    first = till.sold(500, reference="DAB1C2D3E4")
    assert till.types("DAB1C2D3E4", 500).status_code == 409
    second = till.sells(500, reference="dab1 c2d3 e4")
    assert second.status_code == 409
    assert first["number"] in second.json()["message"]


def test_a_number_counts_however_it_was_typed_until_its_sale_is_voided(
    client, business, clock
):
    till = Till(client, business, clock, banks=None)
    client.patch(API, json={"at_till": True}, headers=till.owner)
    first = till.sold(500, reference="dab1 c2d3 e4")
    assert till.types("DAB1C2D3E4", 500).status_code == 409

    voided = client.post(
        f"/api/v1/sales/{first['id']}/void", json={"reason": "Typed twice"}, headers=till.owner
    )
    assert voided.status_code == 200, voided.text
    assert till.types("DAB1C2D3E4", 500).status_code == 200


def test_a_shop_that_does_not_check_writes_any_number_it_likes(client, business, clock):
    till = Till(client, business, clock, banks=None)
    till.sold(500, reference="DAB1C2D3E4")
    till.sold(500, reference="DAB1C2D3E4")


def test_a_number_waiting_for_its_message_gets_it_at_once(till):
    sale = till.sold(500, reference="DAB1C2D3E4")
    assert sale["payments"][0]["money_seen_at"] is None
    till.clock.on(minutes=1)
    till.comes_in(500)
    assert till.payment(sale).money_seen_at is not None
    assert till.arrivals()[0].matched_how == MatchedHow.NUMBER


# --------------------------------------------------------------------------- #
# Left alone, they find each other
# --------------------------------------------------------------------------- #


def test_money_finds_the_sale_of_its_amount_once_nobody_is_waiting(till):
    sale = till.sold(500)
    till.clock.on(minutes=2)
    till.comes_in(500)
    till.clock.on(minutes=10)
    till.passes_on()
    assert till.payment(sale).money_seen_at is None
    till.clock.on(minutes=10)
    till.passes_on()
    assert till.payment(sale).money_seen_at is not None
    assert till.arrivals()[0].matched_how == MatchedHow.AMOUNT


def test_it_goes_to_the_nearest_sale_and_only_one(till):
    early = till.sold(500)
    till.clock.on(minutes=20)
    near = till.sold(500)
    till.clock.on(minutes=1)
    till.comes_in(500)
    till.clock.on(minutes=30)
    till.passes_on()
    assert till.payment(near).money_seen_at is not None
    assert till.payment(early).money_seen_at is None


@pytest.mark.parametrize("wrong", ["amount", "way", "time", "number"])
def test_money_is_not_given_to_a_sale_that_differs(till, wrong):
    sale = {
        "amount": lambda: till.sold(499),
        "way": lambda: till.sold(500, "cbe_birr"),
        "time": lambda: till.sold(500),
        "number": lambda: till.sold(500, reference="DAB1C2D3E5"),
    }[wrong]()
    till.clock.on(minutes=61 if wrong == "time" else 2)
    till.comes_in(500)
    till.clock.on(minutes=20)
    till.passes_on()
    assert till.payment(sale).money_seen_at is None


def test_the_hourly_run_ties_what_no_phone_asked_about(till):
    sale = till.sold(500)
    till.comes_in(500)
    till.clock.on(minutes=20)
    assert payment_check.settle_every_shop(till.business.db) == 1
    assert till.payment(sale).money_seen_at is not None


# --------------------------------------------------------------------------- #
# The evening
# --------------------------------------------------------------------------- #


def test_the_day_shows_what_has_no_other_half(till):
    cash = till.sold(50, "cash")
    paid = till.sold(1250, arrival_id=till.comes_in(1250))
    till.comes_in(700, who="Selam Bekele", number="DAB1C2D3E5")
    unpaid = till.sold(300)
    till.clock.on(minutes=20)
    till.comes_in(80, number="DAB1C2D3E6")
    fresh = till.sold(90)

    day = till.evening()
    assert day["is_on"] is True
    assert day["came_in"] == {"count": 3, "total": "2030.00"}
    assert day["with_sale"] == {"count": 1, "total": "1250.00"}
    assert day["no_sale"] == {"count": 1, "total": "700.00"}
    assert day["no_money"] == {"count": 1, "total": "300.00"}
    assert day["waiting"] == {"count": 1, "total": "90.00"}
    assert [(one["amount"], one["state"]) for one in day["arrivals"]] == [
        ("80.00", "new"),
        ("700.00", "alone"),
        ("1250.00", "tied"),
    ]
    tied = day["arrivals"][-1]
    assert tied["payment"]["sale_number"] == paid["number"]
    assert tied["payment"]["taken_by"] == "Salesperson User"
    assert tied["payment"]["from_money"] is False
    assert tied["how"] == "till"
    assert tied["over"] is None
    assert [(p["sale_number"], p["is_new"]) for p in day["payments"]] == [
        (fresh["number"], True),
        (unpaid["number"], False),
    ]
    assert cash["number"] not in str(day)
    assert day["may_decide"] is True


def test_more_money_than_the_sale_is_said(till):
    till.sold(1000, arrival_id=till.comes_in(1250))
    till.clock.on(minutes=20)
    assert till.evening()["arrivals"][0]["over"] == "250.00"


def test_a_day_before_the_phone_was_on_expects_nothing(client, business, clock):
    till = Till(client, business, clock, banks=None)
    till.sold(500)
    assert till.evening()["is_on"] is False
    clock.on(hours=1)
    till.start(["telebirr"])
    till.sold(200, "bank_transfer")
    clock.on(minutes=20)
    day = till.evening()
    assert day["is_on"] is True
    # Not the sale from before, nor one paid a way no phone watches.
    assert day["payments"] == []


def test_a_manager_sees_the_day_but_not_the_owners_choices(till):
    manager, _ = till.business.add_user(RoleName.MANAGER, all_branches=True)
    headers = till.business.headers(manager)
    arrival = till.comes_in(700)
    till.clock.on(minutes=20)
    day = till.evening(headers=headers)
    assert day["no_sale"]["count"] == 1
    assert day["may_decide"] is False
    answer = till.client.put(f"{API}/arrivals/{arrival}/aside", headers=headers)
    assert answer.status_code == 403


def test_a_manager_of_one_branch_sees_no_other_branchs_sales(till):
    other, _ = till.business.add_branch("Bole")
    manager, _ = till.business.add_user(RoleName.MANAGER, branches=[other])
    till.sold(500, arrival_id=till.comes_in(500))
    till.sold(300)
    till.comes_in(700, number="DAB1C2D3E5")
    till.clock.on(minutes=20)
    day = till.evening(headers=till.business.headers(manager))
    # Money no sale was found for may be theirs; what is tied elsewhere is not.
    assert [one["amount"] for one in day["arrivals"]] == ["700.00"]
    assert day["payments"] == []
    main = str(till.business.branch.id)
    answer = till.client.get(
        f"{API}/day", params={"branch_id": main}, headers=till.business.headers(manager)
    )
    assert answer.status_code == 403


def test_a_person_ties_money_to_its_sale_and_unties_it(till):
    sale = till.sold(500, "bank_transfer")
    arrival = till.comes_in(500)
    till.clock.on(minutes=20)
    payment = sale["payments"][0]["id"]
    url = f"{API}/arrivals/{arrival}/payment/{payment}"
    assert till.client.put(url, headers=till.owner).status_code == 204
    day = till.evening()
    assert day["payments"] == []
    assert day["arrivals"][0]["how"] == "person"

    assert till.client.delete(url, headers=till.owner).status_code == 204
    day = till.evening()
    assert day["no_sale"]["count"] == 1
    assert day["no_money"]["count"] == 1


def test_an_old_page_does_not_untie_what_was_put_right_since(till):
    wrong = till.sold(500, "bank_transfer")["payments"][0]["id"]
    right = till.sold(500, "bank_transfer")["payments"][0]["id"]
    arrival = till.comes_in(500)
    till.clock.on(minutes=20)
    tied = f"{API}/arrivals/{arrival}/payment"
    till.client.put(f"{tied}/{wrong}", headers=till.owner)
    till.client.delete(f"{tied}/{wrong}", headers=till.owner)
    till.client.put(f"{tied}/{right}", headers=till.owner)
    assert till.client.delete(f"{tied}/{wrong}", headers=till.owner).status_code == 204
    assert till.evening()["arrivals"][0]["payment"]["payment_id"] == right


def test_one_sale_paid_in_two_transfers_is_seen_when_both_are(till):
    sale = till.sold(1000)
    first = till.comes_in(400)
    second = till.comes_in(600, number="DAB1C2D3E5")
    till.clock.on(minutes=20)
    payment = sale["payments"][0]["id"]
    till.client.put(f"{API}/arrivals/{first}/payment/{payment}", headers=till.owner)
    assert till.payment(sale).money_seen_at is None
    day = till.evening()
    assert (day["payments"][0]["amount"], day["payments"][0]["came_in"]) == ("1000.00", "400.00")
    assert day["no_money"] == {"count": 1, "total": "600.00"}
    till.client.put(f"{API}/arrivals/{second}/payment/{payment}", headers=till.owner)
    assert till.payment(sale).money_seen_at is not None
    # It is paid; nothing more belongs to it.
    third = till.comes_in(1, number="DAB1C2D3E6")
    more = till.client.put(f"{API}/arrivals/{third}/payment/{payment}", headers=till.owner)
    assert more.status_code == 409
    assert more.json()["code"] == "already_seen"


def test_money_that_is_not_the_shops_forgets_who_sent_it(till):
    arrival = till.comes_in(700)
    till.clock.on(minutes=20)
    url = f"{API}/arrivals/{arrival}/aside"
    assert till.client.put(url, headers=till.owner).status_code == 204
    day = till.evening()
    assert day["no_sale"]["count"] == 0
    assert day["came_in"]["count"] == 0
    assert day["set_aside"] == {"count": 1, "total": "700.00"}
    assert day["arrivals"][0]["payer_name"] is None
    assert day["arrivals"][0]["payer_number"] is None
    # Not offered to the till, nor tied, while it is aside.
    assert till.asks(700)["arrivals"] == []
    assert till.sells(700, arrival_id=arrival).status_code == 409
    assert till.client.delete(url, headers=till.owner).status_code == 204
    assert till.evening()["no_sale"]["count"] == 1


def test_the_owner_says_they_saw_the_money_themselves(till):
    sale = till.sold(500)
    till.clock.on(minutes=20)
    url = f"{API}/payments/{sale['payments'][0]['id']}/seen"
    assert till.client.put(url, headers=till.seller).status_code == 403
    assert till.client.put(url, headers=till.owner).status_code == 204
    day = till.evening()
    assert day["payments"] == []
    # It is not money a message told of, so it does not count as come in.
    assert day["came_in"]["count"] == 0
    assert day["seen_by_hand"] == {"count": 1, "total": "500.00"}
    assert till.client.delete(url, headers=till.owner).status_code == 204
    assert till.evening()["no_money"]["count"] == 1


def test_a_voided_sale_gives_its_money_back_to_be_seen(till):
    sale = till.sold(500, arrival_id=till.comes_in(500))
    till.client.post(
        f"/api/v1/sales/{sale['id']}/void", json={"reason": "Brought back"}, headers=till.owner
    )
    till.clock.on(minutes=20)
    day = till.evening()
    # The money is still in the account: somebody has to give it back.
    assert day["no_sale"] == {"count": 1, "total": "500.00"}
    assert day["payments"] == []


# --------------------------------------------------------------------------- #
# Debts
# --------------------------------------------------------------------------- #


@pytest.fixture
def debt(till):
    customer = till.business.add_customer("Selam Bekele")
    result = till.business.sell(till.product, "1000", paid="0", customer_id=customer.id)
    return result.credit_transaction


def test_a_debt_paid_back_is_looked_up_too(till, debt):
    arrival = till.comes_in(400)
    url = f"/api/v1/credit/transactions/{debt.id}/payments"
    body = {"method": "telebirr", "amount": "400", "arrival_id": arrival}
    assert till.client.post(url, json=body, headers=till.seller).status_code == 201
    again = till.client.post(url, json=body, headers=till.seller)
    assert again.status_code == 409
    till.clock.on(minutes=20)
    tied = till.evening()["arrivals"][0]
    assert tied["payment"]["is_debt"] is True
    assert tied["payment"]["customer_name"] == "Selam Bekele"

    # Undone, its money is free again.
    payment = till.business.db.get(Payment, till.arrivals()[0].payment_id)
    undone = till.client.post(
        f"/api/v1/credit/payments/{payment.id}/reverse",
        json={"reason": "Wrong person"},
        headers=till.owner,
    )
    assert undone.status_code == 200, undone.text
    assert till.arrivals()[0].payment_id is None


# --------------------------------------------------------------------------- #
# Whose it is
# --------------------------------------------------------------------------- #


def test_another_shops_money_does_not_exist_here(client, business, other_business, clock):
    ours = Till(client, business, clock)
    theirs = Till(client, other_business, clock)
    arrival = theirs.comes_in(500)
    assert ours.asks(500)["arrivals"] == []
    assert ours.sells(500, arrival_id=arrival).status_code == 404
    assert ours.types("DAB1C2D3E4", 500).json()["arrival"] is None
    # The same number may be used once in each shop; whose it is is not told.
    ours.sold(500, reference="DAB1C2D3E4")
    assert theirs.asks(500)["taken"] == arrival
    sale = ours.sold(500, "bank_transfer")
    payment = sale["payments"][0]["id"]
    for method, url in (
        ("PUT", f"{API}/arrivals/{arrival}/payment/{payment}"),
        ("DELETE", f"{API}/arrivals/{arrival}/payment/{payment}"),
        ("PUT", f"{API}/arrivals/{arrival}/aside"),
        ("DELETE", f"{API}/phones/{theirs.phone_id}"),
        ("PATCH", f"{API}/phones/{theirs.phone_id}"),
    ):
        body = {"banks": ["cbe"]} if method == "PATCH" else None
        answer = client.request(method, url, json=body, headers=ours.owner)
        assert answer.status_code == 404, (method, url)
    assert client.put(f"{API}/payments/{payment}/seen", headers=theirs.owner).status_code == 404


def test_support_looks_and_changes_nothing(till):
    from app.core.security import create_access_token

    token = create_access_token(
        subject=till.business.owner.id,
        tenant_id=till.business.tenant.id,
        extra_claims={"support": True},
    )
    support = {"Authorization": f"Bearer {token}"}
    till.sold(500)
    arrival = till.comes_in(500)
    till.clock.on(minutes=20)
    day = till.evening(headers=support)
    assert day["no_sale"]["count"] == 1
    assert till.arrivals()[0].payment_id is None
    assert till.client.put(f"{API}/arrivals/{arrival}/aside", headers=support).status_code == 403
    assert till.client.delete(f"{API}/phones/{till.phone_id}", headers=support).status_code == 403


def test_who_paid_is_forgotten_when_no_sale_was_found(till):
    till.comes_in(500)
    till.sold(300, arrival_id=till.comes_in(300, number="DAB1C2D3E5"))
    till.clock.on(days=91)
    assert payment_check.forget_payers(till.business.db) == 1
    till.business.db.expire_all()
    alone, tied = sorted(till.arrivals(), key=lambda one: -one.amount)
    assert alone.payer_name is None
    assert alone.payer_number is None
    assert alone.amount == Decimal("500.00")
    # A sale's own record keeps who paid for it.
    assert tied.payer_name == "Dawit Tesfaye"


def test_somebody_given_the_right_may_run_a_phone_until_it_is_taken(till):
    user, ctx = till.business.add_user(RoleName.MANAGER, all_branches=True)
    till.business.grant(ctx.membership, Permission.SETTINGS_MANAGE)
    started = till.client.post(
        f"{API}/phones",
        json={"name": "Partner", "banks": ["awash"]},
        headers=till.business.headers(user),
    )
    assert started.status_code == 201, started.text
    key = started.json()["key"]
    assert till.passes_on(till.message(500, bank="awash"), key=key).status_code == 200
    ctx.membership.permission_grants.clear()
    till.business.db.flush()
    assert till.passes_on(key=key).status_code == 401
