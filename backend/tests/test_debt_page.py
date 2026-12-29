"""The customer's own page, the message that takes them to it, and what they say there.

(services/debt_page, services/debt_closing, docs/debt-page.md)
"""

from __future__ import annotations

from collections.abc import Iterator
from datetime import UTC, date, datetime, timedelta
from decimal import Decimal

import pytest
from sqlalchemy import func, select

from app.core.config import settings
from app.core.permissions import Permission, RoleName
from app.models.credit import FollowUpActivity
from app.models.payment_check import ClaimState, PaymentClaim
from app.models.platform import AuditEvent, TenantStatus
from app.models.system import NotificationKind
from app.services import debt_page
from tests.debts import CREDIT, CUSTOMERS, Shop, one_clock
from tests.test_payment_check import API, Clock

PUBLIC = "/api/v1/public/debts"
AMHARIC = {"Accept-Language": "am"}


@pytest.fixture
def clock(monkeypatch) -> Iterator[Clock]:
    with one_clock(monkeypatch) as clock:
        yield clock


@pytest.fixture
def shop(client, business, clock) -> Shop:
    return Shop(client, business, clock)


def _token(shop, customer, headers=None) -> str:
    answer = shop.client.post(f"{CUSTOMERS}/{customer.id}/page", headers=headers or shop.owner)
    assert answer.status_code == 200, answer.text
    link = answer.json()["link"]
    assert link.startswith(f"{settings.public_base_url}/d/")
    return link.rsplit("/", 1)[1]


def _opens(shop, customer, headers=None, *, from_the_shop=False) -> dict:
    """What the customer sees at their link: no session, only the address."""
    answer = shop.client.get(
        f"{PUBLIC}/{_token(shop, customer)}",
        params={"shop": 1} if from_the_shop else {},
        headers=headers or {},
    )
    assert answer.status_code == 200, answer.text
    return answer.json()


def _adds_up(page: dict) -> bool:
    total = Decimal(page["before"]["left"]) if page["before"] else Decimal(0)
    for entry in page["entries"] + page["earlier"]:
        amount = Decimal(entry["amount"])
        total += -amount if entry["takes_off"] else amount
    return total == Decimal(page["left"])


def _kinds(page: dict) -> list[tuple]:
    return [
        (one["kind"], f"{'-' if one['takes_off'] else ''}{one['amount']}")
        for one in page["entries"]
    ]


# --------------------------------------------------------------------------- #
# The page
# --------------------------------------------------------------------------- #


def test_it_says_what_was_taken_what_was_paid_and_what_is_left(shop):
    cement = shop.business.add_product(
        "Cement", local_name="ሲሚንቶ", selling_price="2200", opening_stock="50"
    )
    kebede = shop.business.add_customer("Kebede", phone="+251911230017", notes="Pays late")
    due = shop.clock.day + timedelta(days=9)
    shop.business.sell(cement, "2", paid="0", customer_id=kebede.id, due_date=due)
    shop.clock.on(days=1)
    shop.paid(kebede, 1000, "telebirr", reference="DAB1C2D3E4", note="Paid by a cousin")

    page = _opens(shop, kebede)
    assert page["customer"] == {"name": "Kebede"}
    assert page["shop"]["name"] == shop.business.tenant.name
    assert page["currency"] == "ETB"
    assert page["left"] == "3400.00"
    assert page["due"] == {
        "on": due.isoformat(), "amount": "3400.00", "is_all": True, "state": "coming",
    }
    paid, took = page["entries"]
    assert paid == {
        "kind": "paid",
        "on": shop.clock.day.isoformat(),
        "amount": "1000.00",
        "takes_off": True,
        "items": [],
        "more_items": 0,
        "what_for": None,
        "method": "telebirr",
    }
    assert took["kind"] == "took"
    assert took["amount"] == "4400.00"
    assert took["takes_off"] is False
    (item,) = took["items"]
    assert item["name"] == "Cement"
    assert Decimal(item["quantity"]) == 2
    assert item["total"] == "4400.00"
    assert page["earlier"] == []
    assert page["before"] is None
    assert _adds_up(page)
    # Said in the reader's language where the shop has given an Amharic name.
    amharic = _opens(shop, kebede, headers=AMHARIC)
    assert amharic["entries"][1]["items"][0]["name"] == "ሲሚንቶ"


def test_goods_are_named_in_the_readers_letters_whichever_box_they_were_typed_in(shop):
    sugar = shop.business.add_product("ስኳር", local_name="Sugar", opening_stock="50")
    kebede = shop.business.add_customer("Kebede", phone="+251911230017")
    shop.business.sell(sugar, "2", paid="0", customer_id=kebede.id)
    # Renamed since: what was sold keeps the words it was sold in.
    sugar.name = "ነጭ ስኳር"
    shop.business.db.flush()
    named = {
        language: _opens(shop, kebede, headers=headers)["entries"][0]["items"][0]["name"]
        for language, headers in (("en", {}), ("am", AMHARIC))
    }
    assert named == {"en": "Sugar", "am": "ስኳር"}


def test_nothing_of_the_shops_own_is_on_it(shop):
    """No cost, no note staff wrote, nobody else, and not whose phone paid."""
    other = shop.owes("Somebody Private", 777)
    kebede = shop.owes(
        "Kebede", 4400, phone="+251911230017", notes="Pays late", company="Kebede Trading"
    )
    shop.paid(other, 77)
    money = shop.comes_in(1000, who="ALMAZ GIRMA", payer_number="5566")
    shop.paid(kebede, 1000, "telebirr", arrival_id=money, note="A cousin's phone")
    answer = shop.client.get(f"{PUBLIC}/{_token(shop, kebede)}")
    assert answer.headers["cache-control"] == "no-store"
    text = answer.text
    for secret in (
        "Private", "777", "Pays late", "ALMAZ", "5566", "DAB1C2D3E4", "cousin", "cost",
        "230017", str(kebede.id), str(shop.business.tenant.id), "User",
    ):
        assert secret not in text, secret


def test_one_handing_over_is_one_line(shop):
    kebede = shop.owes("Kebede", 100, 200, 300)
    shop.paid(kebede, 550)
    page = _opens(shop, kebede)
    assert _kinds(page) == [
        ("paid", "-550.00"), ("took", "300.00"), ("took", "200.00"), ("took", "100.00"),
    ]
    assert page["left"] == "50.00"
    assert _adds_up(page)


def test_what_was_paid_off_long_ago_is_under_earlier(shop):
    kebede = shop.owes("Kebede", 100)
    shop.paid(kebede, 100)
    shop.clock.on(days=40)
    shop.takes(kebede, 250)
    page = _opens(shop, kebede)
    assert _kinds(page) == [("took", "250.00")]
    assert [one["kind"] for one in page["earlier"]] == ["paid", "took"]
    assert _adds_up(page)
    # With all of it paid, the page shows what was just paid off, not nothing.
    shop.clock.on(days=1)
    shop.paid(kebede, 250)
    page = _opens(shop, kebede)
    assert page["left"] == "0.00"
    assert page["due"] is None
    assert page["can_say_paid"] is False
    assert _kinds(page) == [("paid", "-250.00"), ("took", "250.00")]
    assert len(page["earlier"]) == 2


def test_what_was_undone_or_voided_is_not_on_it(shop):
    kebede = shop.owes("Kebede", 100, 200)
    wrong = shop.paid(kebede, 150)
    shop.client.post(
        f"{CREDIT}/payments/{wrong['payment_id']}/reverse",
        json={"reason": "Another Kebede"},
        headers=shop.owner,
    )
    first = shop.debts(kebede)[0]
    shop.client.post(
        f"/api/v1/sales/{first.sale_id}/void", json={"reason": "Mistake"}, headers=shop.owner
    )
    page = _opens(shop, kebede)
    assert _kinds(page) == [("took", "200.00")]
    assert page["left"] == "200.00"
    assert _adds_up(page)


def test_an_old_debt_says_what_it_was_for_and_one_taken_back_is_gone(shop):
    kebede = shop.business.add_customer("Kebede")
    url = f"{CUSTOMERS}/{kebede.id}/debts"
    long_ago = shop.clock.day - timedelta(days=60)
    kept = {
        "amount": "1500", "what_for": "Cement, 3 quintals", "issued_on": long_ago.isoformat(),
    }
    assert shop.client.post(url, json=kept, headers=shop.owner).status_code == 201
    wrong = shop.client.post(url, json={"amount": "9000"}, headers=shop.owner).json()
    assert _opens(shop, kebede)["left"] == "10500.00"
    shop.client.post(
        f"{CREDIT}/transactions/{wrong['id']}/cancel",
        json={"reason": "Written by mistake"},
        headers=shop.owner,
    )
    page = _opens(shop, kebede)
    (entry,) = page["entries"]
    assert entry["kind"] == "old"
    assert entry["what_for"] == "Cement, 3 quintals"
    assert entry["on"] == long_ago.isoformat()
    assert page["left"] == "1500.00"
    assert _adds_up(page)


def test_goods_brought_back_and_a_debt_the_shop_let_go(shop):
    kebede = shop.owes("Kebede", 1000, 300)
    first, second = shop.debts(kebede)
    sale = shop.client.get(f"/api/v1/sales/{first.sale_id}", headers=shop.owner).json()
    back = shop.client.post(
        f"/api/v1/sales/{first.sale_id}/returns",
        json={
            "lines": [{"sale_line_id": sale["lines"][0]["id"], "quantity": "400"}],
            "reason": "Too many",
        },
        headers=shop.owner,
    )
    assert back.status_code == 201, back.text
    shop.paid(kebede, 100)
    shop.client.post(
        f"{CREDIT}/transactions/{second.id}/cancel",
        json={"reason": "A gift for the wedding"},
        headers=shop.owner,
    )
    page = _opens(shop, kebede)
    assert sorted(_kinds(page)) == [
        ("let_go", "-300.00"),
        ("paid", "-100.00"),
        ("returned", "-400.00"),
        ("took", "1000.00"),
        ("took", "300.00"),
    ]
    assert page["left"] == "500.00"
    assert _adds_up(page)
    # Why the shop let it go is the shop's own.
    assert "wedding" not in str(page)


def test_goods_brought_back_after_they_were_paid_for(shop):
    """The refund is on the page too, so its lines still come to nothing."""
    kebede = shop.owes("Kebede", 1000)
    shop.paid(kebede, 800)
    (debt,) = shop.debts(kebede)
    sale = shop.client.get(f"/api/v1/sales/{debt.sale_id}", headers=shop.owner).json()
    back = shop.client.post(
        f"/api/v1/sales/{debt.sale_id}/returns",
        json={
            "lines": [{"sale_line_id": sale["lines"][0]["id"], "quantity": "500"}],
            "reason": "Too many",
        },
        headers=shop.owner,
    )
    assert back.status_code == 201, back.text
    page = _opens(shop, kebede)
    assert _adds_up(page), page
    assert Decimal(page["left"]) == Decimal(shop.left(kebede))


def test_a_very_long_list_is_cut_and_still_adds_up(shop, monkeypatch):
    monkeypatch.setattr(debt_page, "MOST_ENTRIES", 4)
    kebede = shop.owes("Kebede", 100, 200, 300, 400, 500, 600)
    page = _opens(shop, kebede)
    assert len(page["entries"]) == 4
    assert page["before"] == {"count": 2, "left": "300.00"}
    assert page["left"] == "2100.00"
    assert _adds_up(page)


def test_a_long_sale_says_how_many_more(shop, monkeypatch):
    monkeypatch.setattr(debt_page, "MOST_ITEMS", 2)
    kebede = shop.business.add_customer("Kebede")
    products = [shop.business.add_product(f"Thing {n}", selling_price="10") for n in range(5)]
    made = shop.client.post(
        "/api/v1/sales",
        json={
            "lines": [
                {"variant_id": str(one.default_variant.id), "quantity": "1"} for one in products
            ],
            "payments": [],
            "customer_id": str(kebede.id),
        },
        headers=shop.owner,
    )
    assert made.status_code == 201, made.text
    (entry,) = _opens(shop, kebede)["entries"]
    assert len(entry["items"]) == 2
    assert entry["more_items"] == 3


@pytest.mark.parametrize(
    ("days", "state"), [(3, "coming"), (0, "today"), (-2, "past")]
)
def test_when_it_is_to_be_paid(shop, days, state):
    day = shop.clock.day + timedelta(days=days)
    kebede = shop.owes("Kebede", 100, 200, due=[day, None])
    due = _opens(shop, kebede)["due"]
    assert due == {"on": day.isoformat(), "amount": "100.00", "is_all": False, "state": state}


def test_of_days_gone_by_the_last_counts_for_all_of_them(shop):
    day = shop.clock.day
    kebede = shop.owes(
        "Kebede", 100, 200, 400,
        due=[day - timedelta(days=30), day - timedelta(days=2), day + timedelta(days=5)],
    )
    due = _opens(shop, kebede)["due"]
    assert due["on"] == (day - timedelta(days=2)).isoformat()
    assert due["amount"] == "300.00"
    assert due["state"] == "past"


def test_money_that_came_this_morning_is_off_when_they_look(shop):
    kebede = shop.owes("Kebede Alemu", 1000)
    token = _token(shop, kebede)
    shop.comes_in(1000, who="KEBEDE ALEMU BEKELE", payer_number=None)
    shop.clock.on(minutes=16)
    page = shop.client.get(f"{PUBLIC}/{token}").json()
    assert page["left"] == "0.00"
    assert page["entries"][0]["kind"] == "paid"


def test_the_shop_knows_that_they_looked_and_not_that_it_looked_itself(shop):
    kebede = shop.owes("Kebede", 100)

    def opened():
        answer = shop.client.get(f"{CUSTOMERS}/{kebede.id}/history", headers=shop.owner)
        return answer.json()["debt_page"]["opened_at"]

    assert opened() is None
    _opens(shop, kebede, from_the_shop=True)
    assert opened() is None
    _opens(shop, kebede)
    first = opened()
    assert first is not None
    shop.clock.on(minutes=5)
    _opens(shop, kebede)
    assert opened() == first, "the same visit"
    shop.clock.on(hours=5)
    _opens(shop, kebede)
    assert opened() != first


def test_a_closed_link_opens_nothing_and_the_next_one_is_another(shop):
    kebede = shop.owes("Kebede", 100)
    old = _token(shop, kebede)
    assert _token(shop, kebede) == old, "one link, however often it is sent"
    assert len(old) == 16
    closed = shop.client.delete(f"{CUSTOMERS}/{kebede.id}/page", headers=shop.owner)
    assert closed.status_code == 204
    gone = shop.client.get(f"{PUBLIC}/{old}", headers=AMHARIC)
    assert gone.status_code == 404
    assert gone.json()["code"] == "page_closed"
    assert gone.json()["message"].startswith("ይህ ገጽ ተዘግቷል።")
    assert _token(shop, kebede) != old
    assert shop.client.get(f"{PUBLIC}/{old}").status_code == 404


@pytest.mark.parametrize("token", ["x", "23456789abcdefgh", "a" * 400, "%00", "None"])
def test_an_address_nobody_was_given_opens_nothing(client, business, token):
    assert client.get(f"{PUBLIC}/{token}").status_code == 404


def test_the_customer_with_no_name_has_no_page(shop):
    walk_in = shop.business.add_customer("Walk-in", is_walk_in=True)
    answer = shop.client.post(f"{CUSTOMERS}/{walk_in.id}/page", headers=shop.owner)
    assert answer.status_code == 422
    assert answer.json()["code"] == "no_page"
    history = shop.client.get(f"{CUSTOMERS}/{walk_in.id}/history", headers=shop.owner)
    assert history.json()["debt_page"] is None


def test_a_shop_that_is_shut_shows_no_pages_and_one_that_is_read_only_does(shop):
    kebede = shop.owes("Kebede", 100)
    token = _token(shop, kebede)
    tenant = shop.business.tenant
    tenant.status = TenantStatus.RESTRICTED
    shop.business.db.flush()
    page = shop.client.get(f"{PUBLIC}/{token}")
    assert page.status_code == 200
    assert page.json()["can_say_paid"] is False
    said = shop.client.post(
        f"{PUBLIC}/{token}/paid", json={"number": "DAB1C2D3E4", "amount": "50"}
    )
    assert said.status_code == 404
    tenant.status = TenantStatus.SUSPENDED
    shop.business.db.flush()
    shut = shop.client.get(f"{PUBLIC}/{token}")
    assert shut.status_code == 404
    assert shut.json()["code"] == "shop_closed"


def test_the_page_costs_the_same_however_much_they_took(shop, counted):
    small, big = shop.owes("Small", 100), shop.owes("Big", *([50] * 12))
    shop.paid(big, 425)
    tokens = [_token(shop, small), _token(shop, big)]
    shop.client.get(f"{PUBLIC}/{tokens[0]}")
    asked = []
    for token in tokens:
        counter = counted()
        assert shop.client.get(f"{PUBLIC}/{token}").status_code == 200
        asked.append(counter.total)
    assert asked[1] <= asked[0] + 1, asked


# --------------------------------------------------------------------------- #
# The message
# --------------------------------------------------------------------------- #


def _message(shop, customer, kind="reminder", *, headers=None, **more) -> dict:
    answer = shop.client.post(
        f"{CUSTOMERS}/{customer.id}/message",
        json={"kind": kind, **more},
        headers=headers or shop.seller,
    )
    assert answer.status_code == 200, answer.text
    return answer.json()


def test_a_reminder_is_polite_and_in_both_languages(shop):
    shop.business.tenant.name = "ሙሉ ሱቅ"
    kebede = shop.owes("አቶ ከበደ", 4400, phone="+251911230017", telegram_username="@kebede_a")
    shop.paid(kebede, "999.50")
    said = _message(shop, kebede)
    assert said["texts"]["am"] == {
        "opening": "ሰላም አቶ ከበደ፣ በሙሉ ሱቅ የቀረዎት ዱቤ 3,400.50 ብር ነው።",
        "words": "ሲመችዎት ይክፈሉን። እናመሰግናለን።",
        "our_words": "ሲመችዎት ይክፈሉን። እናመሰግናለን።",
    }
    assert said["texts"]["en"]["opening"] == (
        "Hello አቶ ከበደ, you have 3,400.50 birr left to pay at ሙሉ ሱቅ."
    )
    assert said["texts"]["en"]["words"] == "Please pay when you can. Thank you."
    assert said["link"].endswith(_token(shop, kebede))
    assert said["phone"] == "+251911230017"
    assert said["telegram_username"] == "kebede_a"
    assert said["language"] == "en"
    assert _message(shop, kebede, headers={**shop.seller, **AMHARIC})["language"] == "am"
    assert said["may_keep_words"] is False
    assert _message(shop, kebede, headers=shop.owner)["may_keep_words"] is True


def test_a_reminder_says_the_day_as_the_reader_counts_it(shop):
    shop.business.tenant.name = "Mulu"
    shop.clock.now = datetime(2027, 1, 11, 9, 0, tzinfo=UTC)
    kebede = shop.owes("Kebede", 100, due=[date(2027, 1, 18)])
    openings = {
        lang: text["opening"] for lang, text in _message(shop, kebede)["texts"].items()
    }
    assert openings == {
        "am": "ሰላም Kebede፣ በMulu የቀረዎት ዱቤ 100 ብር ነው። የመክፈያ ቀኑ ጥር 10 ነው።",
        "en": "Hello Kebede, you have 100 birr left to pay at Mulu. The day to pay is 18 January.",
    }
    shop.clock.now = datetime(2027, 1, 18, 9, 0, tzinfo=UTC)
    assert _message(shop, kebede)["texts"]["am"]["opening"].endswith("የመክፈያ ቀኑ ዛሬ ነው።")
    shop.clock.now = datetime(2027, 1, 20, 9, 0, tzinfo=UTC)
    late = _message(shop, kebede)["texts"]
    assert late["am"]["opening"].endswith("የመክፈያ ቀኑ ጥር 10 ነበር።")
    assert late["en"]["opening"].endswith("The day to pay was 18 January.")
    # A part of it, while the rest has no day yet.
    shop.takes(kebede, 900)
    part = _message(shop, kebede)["texts"]
    assert part["am"]["opening"].endswith("ከዚህ ውስጥ የ100 ብር መክፈያ ቀን ጥር 10 ነበር።")
    assert part["en"]["opening"].endswith("The day to pay 100 birr of it was 18 January.")


def test_after_a_sale_on_credit_and_after_a_payment(shop):
    shop.business.tenant.name = "Mulu"
    kebede = shop.owes("Kebede", 400, 600)
    second = shop.debts(kebede)[1]
    taken = _message(shop, kebede, "taken", credit_id=str(second.id))
    assert taken["texts"]["am"] == {
        "opening": "ሰላም Kebede፣ ዛሬ ከMulu የ600 ብር ዕቃ ወስደዋል። የቀረዎት ዱቤ 1,000 ብር ነው።",
        "words": None,
        "our_words": None,
    }
    part = shop.paid(kebede, 700)
    thanks = _message(shop, kebede, "thanks", payment_id=part["payment_id"])
    # The whole of what they handed over, though it went to two debts.
    assert thanks["texts"]["en"]["opening"] == (
        "Hello Kebede, your 700 birr has reached Mulu. Thank you. You have 300 birr left to pay."
    )
    rest = shop.paid(kebede, 300)
    done = _message(shop, kebede, "thanks", payment_id=rest["payment_id"])
    assert done["texts"]["am"]["opening"] == (
        "ሰላም Kebede፣ የከፈሉት 300 ብር ለMulu ደርሷል። እናመሰግናለን። ዱቤዎን ከፍለው ጨርሰዋል።"
    )
    nothing = shop.client.post(
        f"{CUSTOMERS}/{kebede.id}/message", json={"kind": "reminder"}, headers=shop.seller
    )
    assert nothing.json()["code"] == "nothing_owed"


def test_a_message_is_only_about_this_customer(shop):
    kebede, selam = shop.owes("Kebede", 400), shop.owes("Selam", 600)
    theirs = shop.debts(selam)[0]
    payment = shop.paid(selam, 100)
    for body in (
        {"kind": "taken", "credit_id": str(theirs.id)},
        {"kind": "thanks", "payment_id": payment["payment_id"]},
    ):
        answer = shop.client.post(
            f"{CUSTOMERS}/{kebede.id}/message", json=body, headers=shop.owner
        )
        assert answer.status_code == 404, body
    for body in ({"kind": "taken"}, {"kind": "thanks"}, {"kind": "shout"}):
        answer = shop.client.post(
            f"{CUSTOMERS}/{kebede.id}/message", json=body, headers=shop.owner
        )
        assert answer.status_code in (404, 422), body


def test_the_shops_own_words_are_the_owners_to_keep(shop):
    kebede = shop.owes("Kebede", 400)
    url = f"{CREDIT}/reminder-words"
    ours = {"language": "am", "words": "  እባክዎ እስከ   ቅዳሜ ይክፈሉን። "}
    assert shop.client.put(url, json=ours, headers=shop.seller).status_code == 403
    kept = shop.client.put(url, json=ours, headers=shop.owner)
    assert kept.json() == {"words": "እባክዎ እስከ ቅዳሜ ይክፈሉን።"}
    texts = _message(shop, kebede)["texts"]
    assert texts["am"]["words"] == "እባክዎ እስከ ቅዳሜ ይክፈሉን።"
    assert texts["am"]["our_words"] == "ሲመችዎት ይክፈሉን። እናመሰግናለን።"
    assert texts["en"]["words"] == "Please pay when you can. Thank you."
    # Empty, or the same as ours: ours again, whatever it becomes one day.
    shop.client.put(url, json={"language": "am", "words": " "}, headers=shop.owner)
    assert _message(shop, kebede)["texts"]["am"]["words"] == "ሲመችዎት ይክፈሉን። እናመሰግናለን።"
    assert shop.business.tenant.reminder_words_am is None


def _sent(shop, customer, *, headers=None, **more):
    answer = shop.client.post(
        f"{CUSTOMERS}/{customer.id}/message/sent",
        json={"language": "am", **more},
        headers=headers or shop.seller,
    )
    assert answer.status_code == 201, answer.text
    return answer.json()["id"]


def _notes(shop) -> int:
    return shop.business.db.execute(select(func.count()).select_from(FollowUpActivity)).scalar_one()


def test_a_message_that_was_sent_is_kept_with_every_debt_it_was_about(shop):
    kebede = shop.owes("Kebede", 400, 600)
    assert _message(shop, kebede)["last_message_at"] is None
    note = _sent(shop, kebede)
    assert _notes(shop) == 2
    said = _message(shop, kebede)
    assert said["last_message_at"] is not None
    # Their page opens in the language they were written to in.
    assert said["language"] == "am"
    assert _opens(shop, kebede)["language"] == "am"
    # Nobody else says it was not sent, and saying it twice does nothing.
    url = f"{CUSTOMERS}/{kebede.id}/message/sent/{note}"
    assert shop.client.delete(url, headers=shop.owner).status_code == 204
    assert _notes(shop) == 2
    for _ in range(2):
        assert shop.client.delete(url, headers=shop.seller).status_code == 204
        assert _notes(shop) == 0
    assert _message(shop, kebede)["last_message_at"] is None


def test_thanks_for_the_last_payment_is_kept_with_what_it_paid(shop):
    kebede = shop.owes("Kebede", 400, 600)
    done = shop.paid(kebede, 1000)
    assert _sent(shop, kebede, payment_id=done["payment_id"]) is not None
    assert _notes(shop) == 2
    # With nothing owed and no payment to speak of there is nothing to keep it with.
    selam = shop.business.add_customer("Selam")
    assert _sent(shop, selam) is None


def test_who_may_write_to_a_customer(shop, other_business):
    kebede = shop.owes("Kebede", 400)
    stock, _ = shop.business.add_user(RoleName.STOCK_USER)
    quiet, person = shop.business.add_user(RoleName.SALESPERSON)
    shop.business.grant(person.membership, Permission.CREDIT_FOLLOWUP, granted=False)
    for headers, wanted in (
        (shop.business.headers(stock), 403),
        (shop.business.headers(quiet), 403),
        (other_business.headers(), 404),
        ({}, 401),
    ):
        for method, path, body in (
            ("POST", "page", None),
            ("DELETE", "page", None),
            ("POST", "message", {"kind": "reminder"}),
            ("POST", "message/sent", {"language": "am"}),
        ):
            answer = shop.client.request(
                method, f"{CUSTOMERS}/{kebede.id}/{path}", json=body, headers=headers
            )
            assert answer.status_code == wanted, (path, answer.text)
    # And who may not see debts is told of no page.
    shop.business.grant(person.membership, Permission.CREDIT_VIEW, granted=False)
    history = shop.client.get(
        f"{CUSTOMERS}/{kebede.id}/history", headers=shop.business.headers(quiet)
    )
    assert history.status_code == 200
    assert history.json()["debt_page"] is None
    assert history.json()["outstanding_balance"] is None


# --------------------------------------------------------------------------- #
# Where customers pay
# --------------------------------------------------------------------------- #

PAY_TO = "/api/v1/business/pay-to"
ACCOUNTS = [
    {"bank": "telebirr", "account_name": "Mulu Bekele", "account_number": "0911 22 33 44"},
    {"bank": "cbe", "account_name": "", "account_number": "1000123456789"},
]


def test_the_owner_says_where_customers_pay(shop):
    kebede = shop.owes("Kebede", 400)
    assert _message(shop, kebede)["has_accounts"] is False
    assert shop.client.get(PAY_TO, headers=shop.seller).json()["accounts"] == []
    body = {"accounts": [*ACCOUNTS, {"bank": "", "account_number": " "}]}
    assert shop.client.put(PAY_TO, json=body, headers=shop.seller).status_code == 403
    kept = shop.client.put(PAY_TO, json=body, headers={**shop.owner, **AMHARIC})
    assert kept.status_code == 200, kept.text
    assert kept.json()["accounts"] == [
        {
            "bank": "telebirr",
            "bank_name": "ቴሌብር",
            "account_name": "Mulu Bekele",
            "account_number": "0911 22 33 44",
        },
        {
            "bank": "cbe",
            "bank_name": kept.json()["accounts"][1]["bank_name"],
            "account_name": None,
            "account_number": "1000123456789",
        },
    ]
    assert kept.json()["may_change"] is True
    assert "telebirr" in [bank["key"] for bank in kept.json()["banks"]]
    page = _opens(shop, kebede)
    assert [one["account_number"] for one in page["accounts"]] == [
        "0911 22 33 44", "1000123456789",
    ]
    assert _message(shop, kebede)["has_accounts"] is True
    told = shop.business.db.execute(
        select(AuditEvent).where(AuditEvent.action == "tenant.pay_to_changed")
    ).scalars().all()
    assert len(told) == 1
    assert "1000123456789" in told[0].summary
    # The same again is no change.
    shop.client.put(PAY_TO, json={"accounts": ACCOUNTS}, headers=shop.owner)
    shop.client.put(PAY_TO, json={"accounts": []}, headers=shop.owner)
    assert _opens(shop, kebede)["accounts"] == []


@pytest.mark.parametrize(
    ("accounts", "code"),
    [
        ([{"bank": "", "account_number": "1000123456789"}], "no_bank"),
        ([{"bank": "cbe", "account_number": "12"}], "no_account_number"),
        ([{"bank": "cbe", "account_name": "Mulu"}], "no_account_number"),
        ([{"bank": "cbe", "account_number": f"10001234567{n}"} for n in range(7)], None),
    ],
)
def test_an_account_somebody_could_not_pay_into_is_refused(shop, accounts, code):
    answer = shop.client.put(PAY_TO, json={"accounts": accounts}, headers=shop.owner)
    assert answer.status_code == 422
    if code:
        assert answer.json()["code"] == code


# --------------------------------------------------------------------------- #
# "I have paid"
# --------------------------------------------------------------------------- #


def _says(shop, customer, number, amount, headers=None):
    return shop.client.post(
        f"{PUBLIC}/{_token(shop, customer)}/paid",
        json={"number": number, "amount": str(amount)},
        headers=headers or {},
    )


def _claims(shop) -> list[PaymentClaim]:
    shop.business.db.expire_all()
    return list(
        shop.business.db.execute(select(PaymentClaim).order_by(PaymentClaim.created_at)).scalars()
    )


def test_money_that_is_here_already_is_taken_off_at_once(shop):
    kebede = shop.owes("Kebede", 1000)
    money = shop.comes_in(400, who="ALMAZ GIRMA")
    # The bank's whole message, as "share" pastes it.
    said = _says(
        shop, kebede,
        "Dear Almaz, you have transferred ETB 400.00. Your transaction number is DAB1C2D3E4.",
        400,
    )
    assert said.status_code == 200, said.text
    assert said.json()["state"] == "taken"
    assert said.json()["page"]["left"] == "600.00"
    assert said.json()["page"]["claims"] == []
    assert shop.arrival(money).payment_id == shop.payments(kebede)[0].id
    # The amount is what came, not what they said.
    selam = shop.owes("Selam", 1000)
    shop.comes_in(300, number="DAB1C2D3E5")
    assert _says(shop, selam, "dab1c2d3e5", 900).json()["page"]["left"] == "700.00"
    # Told again, it is the same payment, and nobody is told that it is another.
    again = _says(shop, kebede, "DAB1C2D3E4", 400)
    assert again.json()["state"] == "taken"
    assert shop.left(kebede) == "600.00"


def test_a_number_whose_money_is_not_here_waits_and_closes_when_it_comes(shop):
    kebede = shop.owes("Kebede", 1000)
    said = _says(shop, kebede, "DAB1C2D3E4", 400)
    assert said.json()["state"] == "waiting"
    page = said.json()["page"]
    assert page["left"] == "1000.00", "only what they say, until somebody has seen it"
    assert page["claims"] == [
        {
            "amount": "400.00",
            "number": "DAB1C2D3E4",
            "state": "waiting",
            "on": shop.clock.day.isoformat(),
        }
    ]
    (notice,) = shop.notices(NotificationKind.PAYMENT_CLAIM)
    assert notice.title == "Kebede says they paid 400 birr"
    assert notice.body == "Look in your account, then say if it came."
    assert notice.link == f"/contacts?customer={kebede.id}"
    # Sent again it is still one.
    assert _says(shop, kebede, "DAB1C2D3E4", 400).json()["state"] == "waiting"
    assert len(shop.notices(NotificationKind.PAYMENT_CLAIM)) == 1

    shop.clock.on(hours=2)
    shop.comes_in(400, who="ALMAZ GIRMA")
    (claim,) = _claims(shop)
    assert claim.state == ClaimState.TAKEN
    assert shop.left(kebede) == "600.00"
    assert len(shop.notices(NotificationKind.DEBT_PAID)) == 1
    assert _opens(shop, kebede)["claims"] == []


def test_a_number_that_was_used_is_refused_without_saying_whose(shop):
    kebede, selam = shop.owes("Kebede", 1000), shop.owes("Selam", 1000)
    shop.paid(selam, 400, "telebirr", arrival_id=shop.comes_in(400))
    used = _says(shop, kebede, "DAB1C2D3E4", 400)
    assert used.status_code == 409
    assert used.json()["code"] == "money_used"
    assert "Selam" not in used.text
    assert "sale" not in used.json()["message"]
    # Their own is told as theirs: somebody wrote it down at the counter.
    mine = _says(shop, selam, "DAB1C2D3E4", 400, headers=AMHARIC)
    assert mine.json()["code"] == "already_here"
    assert mine.json()["message"] == "ይህ ክፍያ ደርሷል። ከዱቤዎ ተቀንሷል።"
    assert _claims(shop) == []


@pytest.mark.parametrize("number", ["0911223344 x", "hello", "", "12"])
def test_what_is_no_number_is_said_so(shop, number):
    kebede = shop.owes("Kebede", 1000)
    answer = _says(shop, kebede, number, 400)
    assert answer.status_code in (200, 422)
    if answer.status_code == 200:
        # Digits enough to be some bank's: somebody looks.
        assert answer.json()["state"] == "waiting"


def test_at_most_three_wait_at_a_time(shop):
    kebede = shop.owes("Kebede", 9000)
    for n in range(3):
        assert _says(shop, kebede, f"DAB1C2D3E{n}", 100).status_code == 200
    answer = _says(shop, kebede, "DAB1C2D3E9", 100)
    assert answer.status_code == 409
    assert answer.json()["code"] == "too_many_claims"


def test_somebody_standing_at_the_till_does_not_give_their_money_away(shop):
    """The number read off another's phone, while that sale waits for its money."""
    kebede = shop.owes("Kebede", 1000)
    shop.sold(400)
    shop.comes_in(400, who="ALMAZ GIRMA")
    assert _says(shop, kebede, "DAB1C2D3E4", 400).json()["state"] == "waiting"
    assert shop.left(kebede) == "1000.00"


def test_the_shop_looks_and_says_that_it_came(shop):
    kebede = shop.owes("Kebede", 1000)
    _says(shop, kebede, "DAB1C2D3E4", 400)
    waiting = shop.client.get(f"{CREDIT}/claims", headers=shop.seller).json()
    assert [(one["customer_name"], one["amount"], one["number"]) for one in waiting] == [
        ("Kebede", "400.00", "DAB1C2D3E4")
    ]
    assert waiting[0]["method"] == "telebirr"
    assert "DAB1C2D3E4" in waiting[0]["receipt_url"]
    history = shop.client.get(f"{CUSTOMERS}/{kebede.id}/history", headers=shop.seller).json()
    assert history["debt_page"]["claims"][0]["id"] == waiting[0]["id"]

    url = f"{CUSTOMERS}/{kebede.id}/claims/{waiting[0]['id']}"
    for _ in range(2):
        done = shop.client.post(url, json={"came": True}, headers=shop.seller)
        assert done.status_code == 200, done.text
        assert done.json()["state"] == "taken"
        assert done.json()["left"] == "600.00"
    (payment,) = shop.payments(kebede)
    assert payment.reference == "DAB1C2D3E4"
    assert payment.created_by_id == shop.seller_user.id
    other = shop.client.post(url, json={"came": False}, headers=shop.seller)
    assert other.status_code == 409
    assert other.json()["code"] == "already_answered"
    assert shop.client.get(f"{CREDIT}/claims", headers=shop.seller).json() == []
    # Its message comes after all: the same money, not another payment.
    shop.clock.on(hours=1)
    shop.comes_in(400, who="ALMAZ GIRMA")
    assert shop.left(kebede) == "600.00"
    assert shop.evening()["arrivals"][0]["state"] == "tied"


def test_the_shop_looks_and_it_did_not_come(shop):
    kebede = shop.owes("Kebede", 1000)
    _says(shop, kebede, "FT25030A1B2C", 400)
    (claim,) = _claims(shop)
    url = f"{CUSTOMERS}/{kebede.id}/claims/{claim.id}"
    said = shop.client.post(url, json={"came": False}, headers=shop.seller)
    assert said.json()["state"] == "refused"
    assert said.json()["method"] == "bank_transfer"
    assert shop.left(kebede) == "1000.00"
    # The page says so for a week, so that they can send the right number.
    assert _opens(shop, kebede)["claims"][0]["state"] == "refused"
    assert _says(shop, kebede, "FT25030A1B2D", 400).json()["state"] == "waiting"
    shop.clock.on(days=8)
    assert [one["state"] for one in _opens(shop, kebede)["claims"]] == ["waiting"]


def test_not_found_is_said_until_the_right_number_comes(shop):
    kebede = shop.owes("Kebede", 1000)

    def answered(number, came):
        _says(shop, kebede, number, 400)
        claim = next(one for one in _claims(shop) if one.state == "waiting")
        url = f"{CUSTOMERS}/{kebede.id}/claims/{claim.id}"
        assert shop.client.post(url, json={"came": came}, headers=shop.seller).status_code == 200

    def shown() -> list[tuple[str, str]]:
        return [(one["number"], one["state"]) for one in _opens(shop, kebede)["claims"]]

    answered("FT25030A1B2C", False)
    assert shown() == [("FT25030A1B2C", "refused")]
    # The same one again: looked for once more, and not also "not found".
    assert _says(shop, kebede, "FT25030A1B2C", 400).json()["state"] == "waiting"
    assert shown() == [("FT25030A1B2C", "waiting")]
    claim = next(one for one in _claims(shop) if one.state == "waiting")
    url = f"{CUSTOMERS}/{kebede.id}/claims/{claim.id}"
    shop.client.post(url, json={"came": False}, headers=shop.seller)
    assert shown() == [("FT25030A1B2C", "refused")]
    # The right number, and its money came: nothing is wrong any more.
    answered("FT25030A1B2D", True)
    assert shown() == []


def test_more_than_is_left_closes_what_is_left(shop):
    kebede = shop.owes("Kebede", 1000)
    _says(shop, kebede, "DAB1C2D3E4", 1500)
    (claim,) = _claims(shop)
    url = f"{CUSTOMERS}/{kebede.id}/claims/{claim.id}"
    assert shop.client.post(url, json={"came": True}, headers=shop.seller).json()["left"] == "0.00"


def test_an_answer_is_for_this_customer_in_this_shop(shop, other_business):
    kebede, selam = shop.owes("Kebede", 1000), shop.owes("Selam", 1000)
    _says(shop, kebede, "DAB1C2D3E4", 400)
    (claim,) = _claims(shop)
    body = {"came": True}
    wrong = f"{CUSTOMERS}/{selam.id}/claims/{claim.id}"
    assert shop.client.post(wrong, json=body, headers=shop.owner).status_code == 404
    right = f"{CUSTOMERS}/{kebede.id}/claims/{claim.id}"
    theirs = other_business.headers()
    assert shop.client.post(right, json=body, headers=theirs).status_code == 404
    assert shop.client.get(f"{CREDIT}/claims", headers=theirs).json() == []
    stock, _ = shop.business.add_user(RoleName.STOCK_USER)
    clerk = shop.business.headers(stock)
    assert shop.client.post(right, json=body, headers=clerk).status_code == 403


def test_the_same_number_at_two_shops_is_two_payments(client, business, other_business, clock):
    ours, theirs = Shop(client, business, clock), Shop(client, other_business, clock)
    ours.comes_in(400)
    here, there = ours.owes("Kebede", 1000), theirs.owes("Kebede", 1000)
    assert _says(theirs, there, "DAB1C2D3E4", 400).json()["state"] == "waiting"
    assert _says(ours, here, "DAB1C2D3E4", 400).json()["state"] == "taken"
    assert theirs.left(there) == "1000.00"


def test_the_evening_does_not_guess_while_a_claim_waits(shop):
    """What came is Kebede's by its number, whatever sale wants that amount."""
    kebede = shop.owes("Kebede", 1000)
    _says(shop, kebede, "DAB1C2D3E4", 400)
    shop.clock.on(hours=1)
    shop.comes_in(400, who="ALMAZ GIRMA")
    shop.clock.on(minutes=1)
    shop.sold(400)
    shop.clock.on(minutes=20)
    (listed,) = shop.evening()["arrivals"]
    assert listed["how"] == "number"
    assert listed["payment"]["customer_name"] == "Kebede"


def test_whoever_owes_nothing_has_nothing_to_say(shop):
    kebede = shop.owes("Kebede", 100)
    shop.paid(kebede, 100)
    assert _says(shop, kebede, "DAB1C2D3E4", 400).json()["code"] == "nothing_owed"


def test_a_customers_say_is_erased_with_the_shop(shop):
    from app.services.account_deletion import erase_shop

    kebede = shop.owes("Kebede", 400, 600)
    shop.paid(kebede, 500)
    _says(shop, kebede, "DAB1C2D3E4", 400)
    erase_shop(shop.business.db, shop.business.tenant)
    left = shop.business.db.execute(select(func.count()).select_from(PaymentClaim)).scalar_one()
    assert left == 0


def test_guessing_addresses_is_slow(shop):
    """Said as often as one likes from one place, it stops being heard."""
    kebede = shop.owes("Kebede", 1000)
    token = _token(shop, kebede)
    codes = {
        shop.client.post(
            f"{PUBLIC}/{token}/paid", json={"number": "hello", "amount": "1"}
        ).status_code
        for _ in range(70)
    }
    assert 429 in codes


def test_the_evening_page_knows_what_was_said_by_number(shop):
    """``how`` tells the evening's list why the money is where it is."""
    kebede = shop.owes("Kebede", 1000)
    shop.comes_in(400, who="ALMAZ GIRMA")
    _says(shop, kebede, "DAB1C2D3E4", 400)
    (listed,) = shop.evening()["arrivals"]
    assert (listed["state"], listed["how"]) == ("tied", "number")
    url = f"{API}/arrivals/{listed['id']}/payment/{listed['payment']['payment_id']}"
    assert shop.client.delete(url, headers=shop.owner).status_code == 204
    assert shop.left(kebede) == "1000.00"
