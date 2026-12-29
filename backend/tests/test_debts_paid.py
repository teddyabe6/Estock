"""One payment for several debts, old debts, and money that pays by itself.

(services/credit, services/debt_closing, docs/debt-page.md)
"""

from __future__ import annotations

from collections.abc import Iterator
from datetime import timedelta
from decimal import Decimal

import pytest
from sqlalchemy import select

from app.core.permissions import Permission, RoleName
from app.models.inventory import StockMovement
from app.models.payment_check import MatchedHow
from app.models.platform import AuditEvent, TenantStatus
from app.models.sales import Sale
from app.models.system import NotificationKind
from app.services import credit, payment_check
from tests.debts import CREDIT, CUSTOMERS, Shop, one_clock
from tests.test_payment_check import API, Clock


@pytest.fixture
def clock(monkeypatch) -> Iterator[Clock]:
    with one_clock(monkeypatch) as clock:
        yield clock


@pytest.fixture
def shop(client, business, clock) -> Shop:
    return Shop(client, business, clock)


# --------------------------------------------------------------------------- #
# One payment for all somebody owes
# --------------------------------------------------------------------------- #


def test_what_has_to_be_paid_soonest_goes_first(shop):
    day = shop.clock.day
    kebede = shop.owes(
        "Kebede", 100, 200, 300, due=[None, day + timedelta(days=9), day + timedelta(days=2)]
    )
    said = shop.paid(kebede, 350)
    assert said == {**said, "amount": "350.00", "debts_paid": 2, "left": "250.00"}
    # The one for the day after tomorrow, then 50 of next week's; the one
    # with no day last.
    assert shop.balances(kebede) == ["100.00", "150.00", "0.00"]
    assert shop.left(kebede) == "250.00"

    one, other = shop.payments(kebede)
    assert one.handover_id is not None
    assert one.handover_id == other.handover_id


def test_a_payment_that_fits_one_debt_is_one_payment(shop):
    kebede = shop.owes("Kebede", 100, 200)
    shop.paid(kebede, 100)
    (payment,) = shop.payments(kebede)
    assert payment.handover_id is None
    # The oldest, where none has a day.
    assert shop.balances(kebede) == ["0.00", "200.00"]


def test_more_than_they_owe_is_refused(shop):
    kebede = shop.owes("Kebede", 100, 200)
    answer = shop.pays(kebede, 301)
    assert answer.status_code == 422
    assert answer.json()["code"] == "overpayment"
    assert answer.json()["details"]["balance"] == "300.00"
    assert shop.payments(kebede) == []


def test_sent_twice_it_is_one_payment(shop):
    kebede = shop.owes("Kebede", 100, 200)
    first = shop.paid(kebede, 300, idempotency_key="tap-1")
    again = shop.paid(kebede, 300, idempotency_key="tap-1")
    assert again == first
    assert again["amount"] == "300.00"
    assert len(shop.payments(kebede)) == 2
    # And once it was undone, sending it again does not take it a second time.
    shop.client.post(
        f"{CREDIT}/payments/{first['payment_id']}/reverse",
        json={"reason": "Wrong person"},
        headers=shop.owner,
    )
    late = shop.paid(kebede, 300, idempotency_key="tap-1")
    assert late == {**first, "left": "300.00"}
    assert len(shop.payments(kebede)) == 2


def test_only_for_debts_where_this_person_works(shop):
    kebede = shop.owes("Kebede", 100)
    branch, _ = shop.business.add_branch("Piassa")
    shop.clock.on(minutes=1)
    far = credit.create_credit_transaction(
        shop.business.db,
        shop.business.ctx,
        kind=credit.CreditKind.RECEIVABLE,
        amount=Decimal("500"),
        branch_id=branch.id,
        customer_id=kebede.id,
    )
    answer = shop.pays(kebede, 200, headers=shop.seller)
    assert answer.status_code == 422
    assert answer.json()["details"]["balance"] == "100.00"
    assert shop.pays(kebede, 100, headers=shop.seller).status_code == 201
    shop.business.db.expire_all()
    assert far.balance == Decimal("500")
    # The owner's covers both.
    shop.paid(kebede, 500)
    assert shop.left(kebede) == "0.00"


def test_somebody_who_may_not_take_payments_is_refused(shop):
    kebede = shop.owes("Kebede", 100)
    user, person = shop.business.add_user(RoleName.SALESPERSON)
    shop.business.grant(person.membership, Permission.CREDIT_PAYMENT_RECORD, granted=False)
    assert shop.pays(kebede, 50, headers=shop.business.headers(user)).status_code == 403


def test_undone_it_is_undone_on_every_debt(shop):
    kebede = shop.owes("Kebede", 100, 200)
    shop.paid(kebede, 250)
    second = shop.debts(kebede)[1]
    (part,) = shop.client.get(
        f"{CREDIT}/transactions/{second.id}/payments", headers=shop.owner
    ).json()
    # On one debt it says what it was a part of.
    assert part["amount"] == "150.00"
    assert part["handover_amount"] == "250.00"
    undone = shop.client.post(
        f"{CREDIT}/payments/{part['id']}/reverse",
        json={"reason": "Wrong person"},
        headers=shop.seller,
    )
    assert undone.status_code == 200, undone.text
    assert shop.balances(kebede) == ["100.00", "200.00"]
    assert all(one.is_reversed for one in shop.payments(kebede))


def test_undoing_it_needs_every_branch_it_went_to(shop):
    kebede = shop.owes("Kebede", 100)
    branch, _ = shop.business.add_branch("Piassa")
    credit.create_credit_transaction(
        shop.business.db,
        shop.business.ctx,
        kind=credit.CreditKind.RECEIVABLE,
        amount=Decimal("500"),
        branch_id=branch.id,
        customer_id=kebede.id,
    )
    shop.paid(kebede, 600)
    here = next(
        one for one in shop.payments(kebede) if one.branch_id == shop.business.branch.id
    )
    answer = shop.client.post(
        f"{CREDIT}/payments/{here.id}/reverse", json={"reason": "Oops"}, headers=shop.seller
    )
    assert answer.status_code == 403
    assert not any(one.is_reversed for one in shop.payments(kebede))


def test_money_the_till_saw_is_for_the_whole_of_it(shop):
    kebede = shop.owes("Kebede", 100, 200)
    money = shop.comes_in(250, bank="cbe", number="FT25030A1B2C")
    shop.paid(kebede, 250, "telebirr", arrival_id=money)
    parts = shop.payments(kebede)
    assert [str(one.method) for one in parts] == ["bank_transfer"] * 2
    assert {one.reference for one in parts} == {"FT25030A1B2C"}
    assert all(one.money_seen_at for one in parts)

    evening = shop.evening()
    (listed,) = evening["arrivals"]
    assert listed["state"] == "tied"
    assert listed["over"] is None
    assert listed["payment"]["amount"] == "250.00"
    assert listed["payment"]["customer_name"] == "Kebede"
    assert listed["payment"]["debt_reference"] is None
    assert evening["payments"] == []


def test_too_little_money_for_the_whole_of_it_is_refused(shop):
    kebede = shop.owes("Kebede", 100, 200)
    money = shop.comes_in(200)
    answer = shop.pays(kebede, 250, "telebirr", arrival_id=money)
    assert answer.json()["code"] == "money_short"


def test_its_money_comes_later_by_its_number_or_its_amount(shop):
    kebede = shop.owes("Kebede", 100, 200, 300, 400)
    shop.paid(kebede, 250, "telebirr", reference="DAB1C2D3E4")
    waiting = shop.evening()
    # One line, whole, however many debts it paid.
    assert [one["amount"] for one in waiting["payments"]] == ["250.00"]
    assert waiting["waiting"] == {"count": 1, "total": "250.00"}
    shop.comes_in(250, number="DAB1C2D3E4")
    assert shop.evening()["payments"] == []

    shop.paid(kebede, 370, "telebirr", is_another=True)
    shop.clock.on(minutes=2)
    shop.comes_in(370, number=None, who="Somebody Else")
    shop.clock.on(minutes=20)
    evening = shop.evening()
    assert evening["payments"] == []
    assert {one["how"] for one in evening["arrivals"]} == {"number", "amount"}


def test_the_owner_saw_it_in_the_account(shop):
    kebede = shop.owes("Kebede", 100, 200)
    shop.paid(kebede, 250, "telebirr")
    shop.clock.on(minutes=20)
    (unseen,) = shop.evening()["payments"]
    url = f"{API}/payments/{unseen['payment_id']}/seen"
    assert shop.client.put(url, headers=shop.owner).status_code == 204
    evening = shop.evening()
    assert evening["payments"] == []
    assert evening["seen_by_hand"] == {"count": 1, "total": "250.00"}
    assert shop.client.delete(url, headers=shop.owner).status_code == 204
    assert shop.evening()["no_money"] == {"count": 1, "total": "250.00"}


def test_a_voided_sale_leaves_the_money_with_the_other_debts(shop):
    kebede = shop.owes("Kebede", 100, 200)
    money = shop.comes_in(250)
    shop.paid(kebede, 250, "telebirr", arrival_id=money)
    first = shop.debts(kebede)[0]
    voided = shop.client.post(
        f"/api/v1/sales/{first.sale_id}/void", json={"reason": "Mistake"}, headers=shop.owner
    )
    assert voided.status_code == 200, voided.text
    (listed,) = shop.evening()["arrivals"]
    assert listed["state"] == "tied"
    # 150 of it still pays the second; 100 is over, for somebody to give back.
    assert listed["payment"]["amount"] == "150.00"
    assert listed["over"] == "100.00"


# --------------------------------------------------------------------------- #
# Old debts, from the paper notebook
# --------------------------------------------------------------------------- #


def _old(shop, customer, amount, *, headers=None, **more):
    return shop.client.post(
        f"{CUSTOMERS}/{customer.id}/debts",
        json={"amount": str(amount), **more},
        headers=headers or shop.seller,
    )


def test_an_old_debt_is_written_down_with_no_sale(shop):
    kebede = shop.business.add_customer("Kebede")
    db = shop.business.db
    before = (
        len(db.execute(select(Sale)).scalars().all()),
        len(db.execute(select(StockMovement)).scalars().all()),
    )
    day = shop.clock.day
    answer = _old(
        shop,
        kebede,
        1500,
        issued_on=(day - timedelta(days=40)).isoformat(),
        due_date=(day + timedelta(days=5)).isoformat(),
        what_for="  Cement,  3 quintals ",
    )
    assert answer.status_code == 201, answer.text
    debt = answer.json()
    assert debt["what_for"] == "Cement, 3 quintals"
    assert debt["balance"] == "1500.00"
    assert debt["sale_id"] is None
    assert debt["counterparty_name"] == "Kebede"
    assert debt["issued_on"] == (day - timedelta(days=40)).isoformat()
    assert shop.left(kebede) == "1500.00"
    after = (
        len(db.execute(select(Sale)).scalars().all()),
        len(db.execute(select(StockMovement)).scalars().all()),
    )
    assert after == before
    # From here on a debt like any other: in the totals, and it can be paid.
    summary = shop.client.get(f"{CREDIT}/summary", headers=shop.owner).json()
    assert Decimal(summary["total_outstanding"]) == Decimal("1500")
    shop.paid(kebede, 500)
    assert shop.left(kebede) == "1000.00"


def test_of_one_days_debts_the_last_is_listed_first(shop):
    selam = shop.owes("Selam Bekele", 100, 200, 300)
    history = shop.client.get(f"{CUSTOMERS}/{selam.id}/history", headers=shop.owner).json()
    taken = [Decimal(one["original_amount"]) for one in history["credit_transactions"]]
    assert taken == [300, 200, 100]

    # And in the file for a spreadsheet.
    file = shop.client.get(f"{CREDIT}/transactions/export", headers=shop.owner).text
    listed = [one.reference for one in reversed(shop.debts(selam))]
    assert [line.split(",")[0] for line in file.splitlines()[1:]] == listed


def test_an_old_debt_sent_twice_is_one(shop):
    kebede = shop.business.add_customer("Kebede")
    first = _old(shop, kebede, 1500, idempotency_key="page-1-line-3").json()
    again = _old(shop, kebede, 1500, idempotency_key="page-1-line-3").json()
    assert first["id"] == again["id"]
    assert shop.left(kebede) == "1500.00"


def test_an_old_debt_needs_a_person_and_a_day_that_was(shop):
    walk_in = shop.business.add_customer("Walk-in", is_walk_in=True)
    assert _old(shop, walk_in, 100).json()["code"] == "walk_in_no_credit"
    kebede = shop.business.add_customer("Kebede")
    tomorrow = (shop.clock.day + timedelta(days=1)).isoformat()
    assert _old(shop, kebede, 100, issued_on=tomorrow).json()["code"] == "debt_in_future"
    assert _old(shop, kebede, 100, issued_on="1990-01-01").json()["code"] == "debt_too_old"
    assert _old(shop, kebede, 0).status_code == 422


def test_whoever_wrote_it_down_may_take_it_back_for_an_hour(shop):
    kebede = shop.business.add_customer("Kebede")
    debt = _old(shop, kebede, 1500).json()
    assert debt["may_take_back"] is True
    url = f"{CREDIT}/transactions/{debt['id']}/cancel"
    other, _ = shop.business.add_user(RoleName.SALESPERSON)
    body = {"reason": "Written by mistake"}
    assert (
        shop.client.post(url, json=body, headers=shop.business.headers(other)).status_code == 403
    )
    assert shop.client.post(url, json=body, headers=shop.seller).status_code == 200
    assert shop.left(kebede) == "0.00"

    late = _old(shop, kebede, 1500).json()
    shop.clock.on(minutes=61)
    url = f"{CREDIT}/transactions/{late['id']}"
    assert shop.client.get(url, headers=shop.seller).json()["may_take_back"] is False
    assert shop.client.post(f"{url}/cancel", json=body, headers=shop.seller).status_code == 403
    assert shop.client.post(f"{url}/cancel", json=body, headers=shop.owner).status_code == 200


def test_once_something_is_paid_on_it_only_the_owner_lets_it_go(shop):
    kebede = shop.business.add_customer("Kebede")
    debt = _old(shop, kebede, 1500).json()
    shop.paid(kebede, 10)
    url = f"{CREDIT}/transactions/{debt['id']}/cancel"
    answer = shop.client.post(url, json={"reason": "Mistake"}, headers=shop.seller)
    assert answer.status_code == 403


def test_a_sale_on_credit_is_never_taken_back_that_way(shop):
    kebede = shop.owes("Kebede")
    answer = shop.client.post(
        "/api/v1/sales",
        json={
            "lines": [
                {"variant_id": str(shop.product.default_variant.id), "quantity": "100"}
            ],
            "payments": [],
            "customer_id": str(kebede.id),
        },
        headers=shop.seller,
    )
    assert answer.status_code == 201, answer.text
    (debt,) = shop.debts(kebede)
    assert debt.created_by_id == shop.seller_user.id
    url = f"{CREDIT}/transactions/{debt.id}/cancel"
    assert (
        shop.client.post(url, json={"reason": "Mistake"}, headers=shop.seller).status_code == 403
    )


# --------------------------------------------------------------------------- #
# What was taken apart
# --------------------------------------------------------------------------- #


def test_taken_apart_it_stays_apart(shop):
    """It once went straight back: the evening page tied them again as it opened."""
    shop.sold(500)
    shop.clock.on(minutes=2)
    money = shop.comes_in(500, number=None)
    shop.clock.on(minutes=20)
    (tied,) = shop.evening()["arrivals"]
    assert tied["state"] == "tied"
    done = shop.client.delete(
        f"{API}/arrivals/{money}/payment/{tied['payment']['payment_id']}", headers=shop.owner
    )
    assert done.status_code == 204
    for _ in range(2):
        evening = shop.evening()
        assert [one["state"] for one in evening["arrivals"]] == ["alone"]
        assert evening["no_money"]["count"] == 1
        shop.clock.on(minutes=20)


def test_a_sale_made_again_takes_the_money_of_the_one_that_was_voided(shop):
    sale = shop.sold(500)
    shop.clock.on(minutes=1)
    shop.comes_in(500, number=None)
    shop.clock.on(minutes=16)
    assert shop.evening()["arrivals"][0]["state"] == "tied"
    shop.client.post(
        f"/api/v1/sales/{sale['id']}/void", json={"reason": "Wrong goods"}, headers=shop.owner
    )
    shop.clock.on(minutes=1)
    again = shop.sold(500)
    shop.clock.on(minutes=16)
    (tied,) = shop.evening()["arrivals"]
    assert tied["payment"]["sale_number"] == again["number"]


# --------------------------------------------------------------------------- #
# Money that pays by itself
# --------------------------------------------------------------------------- #

KEBEDE = "KEBEDE ALEMU BEKELE"


def test_somebody_pays_exactly_what_they_owe_and_the_debt_closes(shop):
    kebede = shop.owes("አቶ ከበደ አለሙ", 400, 600)
    shop.clock.on(minutes=5)
    money = shop.comes_in(1000, bank="cbe", who=KEBEDE, payer_number="0741", number="FT25030A1B2C")
    shop.clock.on(minutes=14)
    shop.evening()
    assert shop.left(kebede) == "1000.00", "a till may still be waiting for it"
    shop.clock.on(minutes=2)
    (listed,) = shop.evening()["arrivals"]
    assert listed["state"] == "tied"
    assert listed["how"] == "payer"
    assert listed["payment"]["is_debt"] is True
    assert listed["payment"]["taken_by"] is None
    assert listed["payment"]["from_money"] is True
    assert listed["payment"]["customer_name"] == "አቶ ከበደ አለሙ"
    assert shop.left(kebede) == "0.00"

    arrival = shop.arrival(money)
    for payment in shop.payments(kebede):
        assert payment.paid_at == arrival.arrived_at
        assert payment.created_by_id is None
        assert payment.reference == "FT25030A1B2C"
        assert str(payment.method) == "bank_transfer"
        assert payment.money_seen_at is not None
    (notice,) = shop.notices(NotificationKind.DEBT_PAID)
    assert notice.user_id == shop.business.owner.id
    assert notice.title == "አቶ ከበደ አለሙ paid 1,000 birr"
    assert notice.body == (
        "It came by bank transfer from KEBEDE ALEMU BEKELE. · Nothing is left to pay."
    )
    assert notice.link == f"/contacts?customer={kebede.id}"
    # And on the debt itself it says that nobody wrote it down.
    debt = shop.debts(kebede)[0]
    (paid,) = shop.client.get(
        f"{CREDIT}/transactions/{debt.id}/payments", headers=shop.owner
    ).json()
    assert paid["by_itself"] is True


def test_one_debt_of_several_is_exact_too(shop):
    kebede = shop.owes("Kebede Alemu", 400, 600)
    shop.comes_in(600, who=KEBEDE, payer_number=None)
    shop.clock.on(minutes=16)
    shop.evening()
    # The 600 is one of theirs, but it pays what comes first.
    assert shop.left(kebede) == "400.00"


def test_part_of_a_debt_from_their_own_phone_waits_for_a_sale_first(shop):
    kebede = shop.owes("ከበደ", 4400, phone="+251911230017")
    shop.comes_in(1000, who=KEBEDE)
    shop.clock.on(minutes=70)
    shop.evening()
    assert shop.left(kebede) == "4400.00"
    shop.clock.on(minutes=6)
    shop.evening()
    assert shop.left(kebede) == "3400.00"
    (notice,) = shop.notices(NotificationKind.DEBT_PAID)
    assert notice.body == "It came by telebirr from KEBEDE ALEMU BEKELE. · 3,400 birr is left to pay."


@pytest.mark.parametrize(
    ("name", "phone", "amount", "why_not"),
    [
        ("Kebede", None, 1000, "one word of a name, and a part of the debt"),
        ("Kebede", None, 4400, "one word of a name, though the amount is exact"),
        ("Kebede Alemu", None, 1000, "the whole name, but any amount"),
        ("Kebede Alemu", "+251911239999", 1000, "another phone, and any amount"),
        ("Selam", "+251911230017", 1000, "their phone's last digits, another name, any amount"),
        ("Alemu Kebede", None, 4400, "the same words the other way round are another person"),
    ],
)
def test_where_it_is_not_plain_who_paid_nothing_is_done(shop, name, phone, amount, why_not):
    customer = shop.owes(name, 4400, phone=phone)
    shop.comes_in(amount, who=KEBEDE)
    shop.clock.on(minutes=90)
    evening = shop.evening()
    assert shop.left(customer) == "4400.00", why_not
    assert evening["no_sale"]["count"] == 1
    assert shop.notices(NotificationKind.DEBT_PAID) == []


def test_two_customers_it_may_be_from_is_nobody(shop):
    one = shop.owes("Kebede Alemu", 1000)
    other = shop.owes("ከበደ አለሙ", 1000)
    shop.comes_in(1000, who=KEBEDE, payer_number=None)
    shop.clock.on(minutes=90)
    shop.evening()
    assert (shop.left(one), shop.left(other)) == ("1000.00", "1000.00")


def test_whoever_paid_for_them_before_is_known_again(shop):
    """A wife's phone, a brother's account: nothing of theirs agrees with the name."""
    kebede = shop.owes("ከበደ", 4400, phone="+251911230017")
    first = shop.comes_in(1000, who="ALMAZ GIRMA", payer_number="5566", number="DAB1C2D3E4")
    shop.paid(kebede, 1000, "telebirr", arrival_id=first)
    shop.clock.on(days=3)
    shop.comes_in(700, who="ALMAZ GIRMA", payer_number="5566", number="DAB1C2D3E5")
    shop.clock.on(minutes=80)
    shop.evening()
    assert shop.left(kebede) == "2700.00"
    # Another Almaz, with another phone, is not the same.
    shop.comes_in(700, who="ALMAZ GIRMA", payer_number="1111", number="DAB1C2D3E6")
    shop.clock.on(minutes=80)
    shop.evening()
    assert shop.left(kebede) == "2700.00"


def test_somebody_who_pays_for_two_customers_proves_neither(shop):
    one, other = shop.owes("Kebede", 4400), shop.owes("Selam", 4400)
    for customer, number in ((one, "DAB1C2D3E4"), (other, "DAB1C2D3E5")):
        money = shop.comes_in(1000, who="ALMAZ GIRMA", payer_number="5566", number=number)
        shop.paid(customer, 1000, "telebirr", arrival_id=money)
    shop.comes_in(700, who="ALMAZ GIRMA", payer_number="5566", number="DAB1C2D3E6")
    shop.clock.on(minutes=90)
    shop.evening()
    assert (shop.left(one), shop.left(other)) == ("3400.00", "3400.00")


def test_a_sale_that_may_be_waiting_for_the_money_comes_first(shop):
    kebede = shop.owes("Kebede Alemu", 1000)
    # Pressed the wrong way of paying: it is not matched by its amount alone.
    shop.sold(1000, "bank_transfer")
    shop.comes_in(1000, who=KEBEDE)
    shop.clock.on(minutes=90)
    evening = shop.evening()
    assert shop.left(kebede) == "1000.00"
    assert evening["no_sale"]["count"] == 1


def test_a_sale_of_that_amount_takes_it_before_the_debt(shop):
    kebede = shop.owes("Kebede Alemu", 1000)
    sale = shop.sold(1000)
    shop.comes_in(1000, who=KEBEDE, number=None)
    shop.clock.on(minutes=16)
    (listed,) = shop.evening()["arrivals"]
    assert listed["payment"]["sale_number"] == sale["number"]
    assert shop.left(kebede) == "1000.00"


def test_written_down_before_its_money_came_it_is_not_taken_off_twice(shop):
    """They held up their phone; the bank's message came five hours later."""
    kebede = shop.owes("Kebede Alemu", 1000)
    shop.paid(kebede, 400, "telebirr")
    shop.clock.on(hours=5)
    shop.comes_in(400, who=KEBEDE, payer_number=None)
    shop.clock.on(minutes=16)
    (listed,) = shop.evening()["arrivals"]
    assert listed["state"] == "tied" or shop.left(kebede) == "600.00"
    assert shop.left(kebede) == "600.00"
    assert len(shop.payments(kebede)) == 1


def test_written_down_by_hand_after_it_paid_by_itself_somebody_is_asked(shop):
    kebede = shop.owes("Kebede Alemu", 1000, phone="+251911230017")
    shop.comes_in(400, who=KEBEDE)
    shop.clock.on(minutes=80)
    shop.evening()
    assert shop.left(kebede) == "600.00"
    shop.clock.on(hours=4)
    asked = shop.pays(kebede, 400, "telebirr", headers=shop.seller)
    assert asked.status_code == 409
    assert asked.json()["code"] == "already_down"
    assert asked.json()["message"].startswith("400 birr from this customer already came in")
    (debt,) = shop.debts(kebede)
    on_the_debt = f"{CREDIT}/transactions/{debt.id}/payments"
    body = {"amount": "400", "method": "telebirr"}
    assert (
        shop.client.post(on_the_debt, json=body, headers=shop.seller).json()["code"]
        == "already_down"
    )
    assert shop.left(kebede) == "600.00"
    # Cash is cash, another amount is another payment, and so is another number.
    assert shop.pays(kebede, 10, "telebirr").status_code == 201
    assert shop.pays(kebede, 400, "cash").status_code == 201
    # And it may be another payment of the same amount after all.
    assert shop.pays(kebede, 190, "telebirr", reference="DAB9999999").status_code == 201
    assert shop.left(kebede) == "0.00"


def test_said_to_be_another_payment_it_is_written_down(shop):
    kebede = shop.owes("Kebede Alemu", 1000, phone="+251911230017")
    shop.comes_in(400, who=KEBEDE)
    shop.clock.on(minutes=80)
    shop.evening()
    assert shop.pays(kebede, 400, "telebirr").status_code == 409
    assert shop.pays(kebede, 400, "telebirr", is_another=True).status_code == 201
    assert shop.left(kebede) == "200.00"


def test_not_for_this_debt_it_is_owed_as_before_and_left_alone(shop):
    kebede = shop.owes("Kebede Alemu", 400, 600)
    money = shop.comes_in(1000, who=KEBEDE, payer_number=None)
    shop.clock.on(minutes=16)
    (tied,) = shop.evening()["arrivals"]
    assert shop.left(kebede) == "0.00"
    done = shop.client.delete(
        f"{API}/arrivals/{money}/payment/{tied['payment']['payment_id']}", headers=shop.owner
    )
    assert done.status_code == 204, done.text
    assert shop.left(kebede) == "1000.00"
    for _ in range(2):
        shop.clock.on(hours=1)
        assert [one["state"] for one in shop.evening()["arrivals"]] == ["alone"]
        assert shop.left(kebede) == "1000.00"


def test_undone_on_the_debt_it_is_left_alone_too(shop):
    kebede = shop.owes("Kebede Alemu", 1000)
    shop.comes_in(1000, who=KEBEDE, payer_number=None)
    shop.clock.on(minutes=16)
    shop.evening()
    (payment,) = shop.payments(kebede)
    undone = shop.client.post(
        f"{CREDIT}/payments/{payment.id}/reverse",
        json={"reason": "Not from them"},
        headers=shop.seller,
    )
    assert undone.status_code == 200
    shop.clock.on(hours=2)
    assert [one["state"] for one in shop.evening()["arrivals"]] == ["alone"]
    assert shop.left(kebede) == "1000.00"


def test_more_than_they_owe_is_for_somebody_to_look_at(shop):
    kebede = shop.owes("Kebede Alemu", 1000, phone="+251911230017")
    shop.comes_in(1500, who=KEBEDE)
    shop.clock.on(minutes=90)
    assert shop.evening()["no_sale"]["count"] == 1
    assert shop.left(kebede) == "1000.00"


def test_money_from_before_the_debt_was_for_something_else(shop):
    kebede = shop.business.add_customer("Kebede Alemu", phone="+251911230017")
    shop.comes_in(1000, who=KEBEDE)
    shop.takes(kebede, 1000)
    shop.clock.on(minutes=90)
    shop.evening()
    assert shop.left(kebede) == "1000.00"


def test_an_old_debt_written_down_today_was_owed_yesterday(shop):
    kebede = shop.business.add_customer("Kebede Alemu")
    shop.comes_in(1000, who=KEBEDE, payer_number=None)
    shop.clock.on(minutes=1)
    yesterday = (shop.clock.day - timedelta(days=1)).isoformat()
    assert _old(shop, kebede, 1000, issued_on=yesterday).status_code == 201
    shop.clock.on(minutes=16)
    shop.evening()
    assert shop.left(kebede) == "0.00"


def test_a_bank_that_names_itself_names_nobody(shop):
    customer = shop.owes("Commercial Bank", 1000, phone="+251911230017")
    shop.comes_in(1000, who="Commercial Bank of Ethiopia", payer_number=None)
    shop.clock.on(minutes=90)
    shop.evening()
    assert shop.left(customer) == "1000.00"


def test_the_end_of_an_account_is_not_the_end_of_a_phone(shop):
    kebede = shop.owes("Kebede", 4400, phone="+251911230741")
    shop.comes_in(1000, bank="cbe", who=KEBEDE, payer_number="0741", number="FT25030A1B2C")
    shop.clock.on(minutes=90)
    shop.evening()
    assert shop.left(kebede) == "4400.00"


def test_a_shop_that_is_read_only_changes_nothing(shop):
    kebede = shop.owes("Kebede Alemu", 1000)
    shop.comes_in(1000, who=KEBEDE, payer_number=None)
    shop.business.tenant.status = TenantStatus.RESTRICTED
    shop.business.db.flush()
    shop.clock.on(minutes=16)
    assert payment_check.settle(shop.business.db, shop.business.tenant.id) == 0
    assert shop.left(kebede) == "1000.00"


def test_the_hourly_run_closes_them_too(shop):
    kebede = shop.owes("Kebede Alemu", 1000)
    shop.comes_in(1000, who=KEBEDE, payer_number=None)
    shop.clock.on(minutes=16)
    assert payment_check.settle_every_shop(shop.business.db) == 1
    assert shop.left(kebede) == "0.00"


def test_another_shops_customer_is_never_looked_at(client, business, other_business, clock):
    ours = Shop(client, business, clock)
    theirs = Shop(client, other_business, clock)
    kebede = theirs.owes("Kebede Alemu", 1000, phone="+251911230017")
    money = ours.comes_in(1000, who=KEBEDE)
    clock.on(minutes=90)
    ours.evening()
    theirs.evening()
    assert theirs.left(kebede) == "1000.00"
    assert (
        client.get(f"{API}/arrivals/{money}/customers", headers=theirs.owner).status_code == 404
    )
    answer = client.post(
        f"{API}/arrivals/{money}/debt",
        json={"customer_id": str(kebede.id)},
        headers=ours.owner,
    )
    assert answer.status_code == 404


# --------------------------------------------------------------------------- #
# Somebody says whose it is
# --------------------------------------------------------------------------- #


def _who(shop, money, headers=None):
    answer = shop.client.get(f"{API}/arrivals/{money}/customers", headers=headers or shop.owner)
    assert answer.status_code == 200, answer.text
    return answer.json()


def _for_debt(shop, money, customer, headers=None):
    return shop.client.post(
        f"{API}/arrivals/{money}/debt",
        json={"customer_id": str(customer.id)},
        headers=headers or shop.owner,
    )


def test_the_likeliest_come_first_and_each_says_why(shop):
    abebe = shop.owes("Abebe", 300)
    exact = shop.owes("Zewdu", 1000)
    named = shop.owes("Kebede", 4400)
    phone = shop.owes("Selam", 800, phone="+251911230017")
    money = shop.comes_in(1000, who=KEBEDE)
    listed = _who(shop, money)
    assert [one["name"] for one in listed] == ["Selam", "Kebede", "Zewdu", "Abebe"]
    assert [one["why"] for one in listed] == [["phone"], ["name"], ["amount"], []]
    assert listed[1] == {
        "customer_id": str(named.id),
        "name": "Kebede",
        "phone": None,
        "owed": "4400.00",
        "why": ["name"],
    }
    assert {one["customer_id"] for one in listed} == {
        str(one.id) for one in (abebe, exact, named, phone)
    }


def test_said_to_be_for_a_debt_it_is_taken_off(shop):
    kebede = shop.owes("Kebede", 400, 600)
    money = shop.comes_in(700, who="ALMAZ GIRMA")
    assert _for_debt(shop, money, kebede, headers=shop.seller).status_code == 403
    assert _for_debt(shop, money, kebede).status_code == 204
    assert _for_debt(shop, money, kebede).status_code == 204, "pressed twice"
    assert shop.left(kebede) == "300.00"
    (listed,) = shop.evening()["arrivals"]
    assert listed["how"] == "person"
    assert listed["payment"]["amount"] == "700.00"
    assert shop.notices(NotificationKind.DEBT_PAID) == [], "whoever pressed it knows"
    told = [
        one.summary
        for one in shop.business.db.execute(
            select(AuditEvent).where(AuditEvent.action == "money.tied")
        ).scalars()
    ]
    assert told == ["700.00 ETB that came in taken off what Kebede owes"]
    # Undone, it can be given to another.  What it wrote down went with it, so
    # there is nothing to tie it to again: the apps have to know that.
    assert listed["payment"]["from_money"] is True
    selam = shop.owes("Selam", 5000)
    payment = listed["payment"]["payment_id"]
    url = f"{API}/arrivals/{money}/payment/{payment}"
    assert shop.client.delete(url, headers=shop.owner).status_code == 204
    assert shop.client.put(url, headers=shop.owner).status_code == 404
    assert _for_debt(shop, money, selam).status_code == 204
    assert (shop.left(kebede), shop.left(selam)) == ("1000.00", "4300.00")


def test_more_than_the_debt_pays_it_and_the_rest_is_over(shop):
    kebede = shop.owes("Kebede", 400)
    money = shop.comes_in(1000)
    assert _for_debt(shop, money, kebede).status_code == 204
    assert shop.left(kebede) == "0.00"
    (listed,) = shop.evening()["arrivals"]
    assert listed["over"] == "600.00"
    assert listed["payment"]["amount"] == "400.00"


def test_money_that_is_used_or_not_the_shops_pays_no_debt(shop):
    kebede = shop.owes("Kebede", 1000)
    money = shop.comes_in(500)
    shop.sold(500, arrival_id=money)
    assert _for_debt(shop, money, kebede).json()["code"] == "money_used"
    aside = shop.comes_in(300, number="DAB1C2D3E5")
    shop.client.put(f"{API}/arrivals/{aside}/aside", headers=shop.owner)
    assert _for_debt(shop, aside, kebede).status_code == 409
    paid = shop.owes("Selam")
    free = shop.comes_in(200, number="DAB1C2D3E6")
    assert _for_debt(shop, free, paid).json()["code"] == "nothing_owed"
    assert shop.left(kebede) == "1000.00"


def test_its_own_payment_written_down_before_is_that_money(shop):
    kebede = shop.owes("Kebede", 1000)
    shop.paid(kebede, 400, "telebirr")
    shop.clock.on(hours=5)
    money = shop.comes_in(400, who="ALMAZ GIRMA")
    assert _for_debt(shop, money, kebede).status_code == 204
    assert shop.left(kebede) == "600.00"
    assert len(shop.payments(kebede)) == 1
    assert shop.arrival(money).matched_how == MatchedHow.PERSON
