"""How a day went, in one answer (services/day_answer, docs/evening-message.md)."""

from __future__ import annotations

import re
import string
from collections.abc import Iterator
from datetime import timedelta
from decimal import Decimal

import pytest
from sqlalchemy import select

from app.core.errors import PermissionDenied
from app.core.ethiopian import WEEKDAYS, say_time, say_weekday
from app.core.permissions import Permission, RoleName
from app.models.access import User
from app.models.contacts import Customer
from app.models.expenses import ExpenseCategory
from app.models.inventory import MovementReason
from app.models.sales import PaymentMethod
from app.services import credit, day_answer
from app.services.day_answer import Kind, Place, State
from app.services.expenses import ExpenseInput, record_expense
from app.services.inventory import adjust_stock
from app.services.sales import ReturnLineInput, SaleReturnInput, create_sale_return
from tests.evenings import Evening, evening_clock
from tests.test_payment_check import Clock


@pytest.fixture
def clock(monkeypatch) -> Iterator[Clock]:
    with evening_clock(monkeypatch) as clock:
        yield clock


@pytest.fixture
def shop(client, business, clock) -> Evening:
    return Evening(client, business, clock)


@pytest.fixture
def watched(client, business, clock) -> Evening:
    """With a phone that passes on what Telebirr and CBE say came in."""
    return Evening(client, business, clock, banks=("telebirr", "cbe"))


def _kinds(answer: day_answer.Answer, kind: Kind) -> list[str]:
    return [line.text for line in answer.lines if line.kind == kind]


# --------------------------------------------------------------------------- #
# The one answer
# --------------------------------------------------------------------------- #


def test_when_everything_was_looked_at_and_is_right_all_is_good(watched):
    watched.used_to_count_at(19)
    watched.sale(("cash", 8200))
    watched.comes_in(5550)
    watched.sale(("telebirr", 5550))
    watched.at(19, 30)
    watched.counts(8200)
    watched.passes_on()
    watched.at(20)

    answer = watched.answer()
    assert answer.state == State.GOOD
    assert answer.looks == 0
    assert answer.lines[0].text == "All is good. Sold today: 13,750 birr."
    assert _kinds(answer, Kind.GOOD) == [
        "The drawer is right.",
        "The money of 1 payment came in: 5,550 birr.",
    ]
    assert _kinds(answer, Kind.FIGURE) == ["2 sales: cash 8,200 · Telebirr 5,550"]

    amharic = watched.answer("am")
    assert amharic.lines[0].text == "ሁሉም ልክ ነው። የዛሬ ሽያጭ፦ 13,750 ብር።"
    assert _kinds(amharic, Kind.GOOD) == [
        "መሳቢያው ልክ ነው።",
        "የ1 ክፍያ ገንዘብ ገብቷል፦ 5,550 ብር።",
    ]
    assert _kinds(amharic, Kind.FIGURE) == ["2 ሽያጭ፦ በጥሬ ገንዘብ 8,200 · በቴሌብር 5,550"]


def test_what_nobody_looked_at_is_never_called_right(shop):
    # No drawer counted, no phone reading messages: the figures and no verdict.
    shop.sale(("cash", 300))
    shop.sale(("telebirr", 200))
    shop.at(20)
    answer = shop.answer()
    assert answer.state == State.PLAIN
    assert answer.lines[0].text == "Sold today: 500 birr."
    assert _kinds(answer, Kind.UNCHECKED) == [
        "The drawer was not counted. In Suqe: More › End of day.",
        "Not checked: 200 birr by Telebirr.",
    ]

    # With the drawer right, that much is, and no more is claimed.
    shop.counts(300)
    answer = shop.answer()
    assert answer.state == State.FINE
    assert answer.lines[0].text == "What was checked is right. Sold today: 500 birr."
    assert _kinds(answer, Kind.GOOD) == ["The drawer is right."]
    assert _kinds(answer, Kind.UNCHECKED) == ["Not checked: 200 birr by Telebirr."]
    assert shop.answer("am").lines[0].text == "የታየው ሁሉ ልክ ነው። የዛሬ ሽያጭ፦ 500 ብር።"


def test_a_day_with_nothing_in_it_says_so_in_one_line(shop):
    shop.at(20)
    answer = shop.answer()
    assert answer.state == State.EMPTY
    assert answer.is_empty
    assert [line.text for line in answer.lines] == [
        "Nothing was sold today.",
        f"{shop.business.tenant.name} · Tuesday, {day_answer.say_day(shop.clock.day, 'en', today=shop.clock.day)}",
    ]
    assert shop.answer("am").lines[0].text == "ዛሬ የተሸጠ ነገር የለም።"


def test_before_the_day_is_over_it_is_so_far_and_no_drawer_is_missed(shop):
    shop.used_to_count_at(11)
    assert shop.answer(is_over=False).lines[0].text == "Nothing is sold yet today."
    shop.sale(("cash", 300))
    answer = shop.answer(is_over=False)
    assert answer.lines[0].text == "Sold so far today: 300 birr."
    assert _kinds(answer, Kind.LOOK) == _kinds(answer, Kind.UNCHECKED) == []
    assert day_answer.as_html(answer).startswith("<b>🕒 Sold so far today: 300 birr.</b>")
    assert shop.answer("am", is_over=False).lines[0].text == "የዛሬ ሽያጭ እስካሁን፦ 300 ብር።"

    # A drawer that is short is, at any hour.
    shop.counts(280)
    answer = shop.answer(is_over=False)
    assert answer.lines[0].text == "Look at 1 thing. Sold so far today: 300 birr."
    assert day_answer.as_html(answer).startswith("<b>⚠️ Look at 1 thing.")


# --------------------------------------------------------------------------- #
# The drawer
# --------------------------------------------------------------------------- #


def test_a_drawer_that_is_short_or_over_says_by_how_much(shop):
    shop.sale(("cash", 8200))
    shop.counts(8080, note="Gave Selam 120 for the taxi")
    answer = shop.answer()
    assert answer.state == State.LOOK
    assert _kinds(answer, Kind.LOOK) == [
        "The drawer is 120 birr short. Counted 8,080, and 8,200 should be there. "
        "There is a note with the count."
    ]
    assert answer.lines[2].place == Place.CASH
    assert _kinds(shop.answer("am"), Kind.LOOK) == [
        "ከመሳቢያው 120 ብር ጎድሏል። የተቆጠረው 8,080፣ የሚጠበቀው 8,200። ከቆጠራው ጋር ማስታወሻ አለ።"
    ]

    shop.counts(8300)
    assert _kinds(shop.answer(), Kind.LOOK) == [
        "The drawer has 100 birr more than it should. "
        "Counted 8,300, and 8,200 should be there. A sale may not be written down."
    ]
    assert _kinds(shop.answer("am"), Kind.LOOK) == [
        "የመሳቢያው ገንዘብ ከሚጠበቀው 100 ብር ይበልጣል። የተቆጠረው 8,300፣ የሚጠበቀው 8,200። ያልተመዘገበ ሽያጭ ሊኖር ይችላል።"
    ]


def test_a_drawer_that_is_mostly_counted_and_was_not_is_something_to_look_at(shop):
    shop.used_to_count_at(19)
    shop.sale(("cash", 8200))
    shop.at(20)
    answer = shop.answer()
    assert _kinds(answer, Kind.LOOK) == [
        "The drawer was not counted. 8,200 birr should be in it."
    ]
    assert _kinds(shop.answer("am"), Kind.LOOK) == [
        "መሳቢያው አልተቆጠረም። 8,200 ብር ሊኖርበት ይገባል።"
    ]


def test_a_shop_that_counts_after_the_message_has_forgotten_nothing(shop):
    shop.used_to_count_at(21, 15)
    shop.sale(("cash", 8200))
    shop.at(20)
    answer = shop.answer()
    assert _kinds(answer, Kind.LOOK) == []
    assert _kinds(answer, Kind.UNCHECKED) == ["The drawer is not counted yet."]
    assert _kinds(shop.answer("am"), Kind.UNCHECKED) == ["መሳቢያው ገና አልተቆጠረም።"]
    # By its own hour it has.
    shop.at(21, 30)
    assert len(_kinds(shop.answer(), Kind.LOOK)) == 1
    # So has a day that is long over.
    yesterday = shop.clock.day
    shop.at(8, days=1)
    assert len(_kinds(shop.answer(day=yesterday), Kind.LOOK)) == 1


def test_one_late_count_does_not_make_a_shop_that_counts_late(shop):
    shop.used_to_count_at(19)
    shop.at(8)
    # Yesterday's was counted this morning, once.
    shop.counts(0, day=shop.clock.day - timedelta(days=1))
    shop.sale(("cash", 100))
    shop.at(20)
    assert len(_kinds(shop.answer(), Kind.LOOK)) == 1


def test_a_day_with_no_cash_has_no_drawer_to_count(shop):
    shop.used_to_count_at(19)
    shop.sale(("telebirr", 500))
    shop.at(20)
    assert _kinds(shop.answer(), Kind.LOOK) == []


def test_a_drawer_begins_with_the_change_it_mostly_does(shop):
    shop.counts(500, opening=500)
    shop.at(9, days=1)
    shop.sale(("cash", 100))
    shop.at(20)
    assert _kinds(shop.answer(), Kind.LOOK) == ["The drawer was not counted. 600 birr should be in it."]


# --------------------------------------------------------------------------- #
# Money that did not come, or came for nothing
# --------------------------------------------------------------------------- #


def test_sales_whose_money_never_came_are_counted_and_added_up(watched):
    watched.sale(("telebirr", 900))
    watched.sale(("bank_transfer", 600))
    watched.comes_in(1200, number="ALONE00001")
    watched.clock.on(minutes=30)
    # This one is a minute old: its message may be on its way.
    watched.sale(("telebirr", 70))
    watched.clock.on(minutes=1)
    answer = watched.answer()
    assert _kinds(answer, Kind.LOOK) == [
        "The money of 2 sales did not come in: 1,500 birr.",
        "1,200 birr came in without a sale.",
    ]
    assert {line.place for line in answer.lines if line.kind == Kind.LOOK} == {Place.MONEY_IN}
    assert _kinds(watched.answer("am"), Kind.LOOK) == [
        "የ2 ሽያጭ ገንዘብ አልገባም፦ 1,500 ብር።",
        "1,200 ብር ያለ ሽያጭ ገብቷል።",
    ]


def test_the_part_that_came_in_is_not_missed(watched):
    sale = watched.sale(("telebirr", 500))
    watched.db.commit()
    arrival = watched.comes_in(300)
    answer = watched.client.put(
        f"/api/v1/payment-check/arrivals/{arrival}/payment/{sale.payments[0].id}",
        headers=watched.owner,
    )
    assert answer.status_code == 204, answer.text
    watched.clock.on(minutes=30)
    assert _kinds(watched.answer(), Kind.LOOK) == [
        "The money of 1 sale did not come in: 200 birr."
    ]


def test_a_silent_phone_is_the_thing_to_look_at_not_the_sales_after_it(watched):
    watched.at(13, 5)
    watched.comes_in(100)
    watched.sale(("telebirr", 100))
    watched.at(15)
    watched.sale(("telebirr", 900))
    watched.at(20)
    answer = watched.answer()
    assert _kinds(answer, Kind.LOOK) == [
        "The phone that reads the bank's messages was last heard from 13:05. "
        "1 payment after that is not checked: 900 birr."
    ]
    assert _kinds(answer, Kind.GOOD) == ["The money of 1 payment came in: 100 birr."]
    assert _kinds(watched.answer("am"), Kind.LOOK) == [
        "የባንክ መልዕክት ከሚያነበው ስልክ መጨረሻ መረጃ የመጣው ከሰዓት 7:05 ነው። "
        "ከዚያ በኋላ 1 ክፍያ አልተረጋገጠም፦ 900 ብር።"
    ]


def test_a_phone_that_fell_silent_later_says_nothing_of_a_day_before(watched):
    watched.comes_in(100)
    watched.sale(("telebirr", 100))
    day = watched.clock.day
    watched.at(9, days=1)
    watched.passes_on()
    watched.at(20)
    assert _kinds(watched.answer(day=day), Kind.LOOK) == []
    assert len(_kinds(watched.answer(), Kind.LOOK)) == 1


def test_only_the_ways_somebody_watches_are_said_to_have_come_in(watched):
    watched.comes_in(100)
    watched.sale(("telebirr", 100))
    watched.sale(("cbe_birr", 40))
    watched.sale(("card", 60))
    watched.clock.on(minutes=30)
    answer = watched.answer()
    assert _kinds(answer, Kind.GOOD) == ["The money of 1 payment came in: 100 birr."]
    assert _kinds(answer, Kind.UNCHECKED) == ["Not checked: 40 birr by CBE Birr, 60 birr by card."]
    assert answer.state == State.FINE
    assert _kinds(watched.answer("am"), Kind.UNCHECKED) == [
        "ያልተረጋገጠ፦ በሲቢኢ ብር 40 ብር፣ በካርድ 60 ብር።"
    ]


# --------------------------------------------------------------------------- #
# What was undone or put right by hand
# --------------------------------------------------------------------------- #


def test_what_others_cancelled_is_said_and_what_you_did_yourself_is_not(shop):
    _, manager = shop.manager()
    mine, theirs, another = (shop.sale(("cash", amount)) for amount in (100, 700, 500))
    shop.cancels(mine)
    assert _kinds(shop.answer(), Kind.LOOK) == []
    shop.cancels(theirs, ctx=manager)
    assert _kinds(shop.answer(), Kind.LOOK) == ["1 sale was cancelled: 700 birr."]
    shop.cancels(another, ctx=manager)
    answer = shop.answer()
    assert _kinds(answer, Kind.LOOK) == ["2 sales were cancelled: 1,200 birr."]
    assert [line.place for line in answer.lines if line.kind == Kind.LOOK] == [Place.CANCELLED]
    assert _kinds(shop.answer("am"), Kind.LOOK) == ["2 ሽያጭ ተሰርዟል፦ 1,200 ብር።"]
    # The manager reads of the owner's, and not of their own.
    assert _kinds(shop.answer(ctx=manager), Kind.LOOK) == ["1 sale was cancelled: 100 birr."]


def _adjusts(shop, product, quantity, ctx, reason=MovementReason.ADJUSTMENT):
    adjust_stock(
        shop.db,
        ctx,
        variant_id=product.default_variant.id,
        location_id=shop.business.location.id,
        quantity=Decimal(quantity),
        reason=reason,
        note="Counted again",
    )


def test_goods_taken_off_by_hand_are_named_the_most_first(shop):
    _, manager = shop.manager()
    socket = shop.business.add_product("Socket", local_name="ሶኬት", opening_stock="50")
    cable = shop.business.add_product("Cable", opening_stock="90", unit_of_measure="m")
    _adjusts(shop, socket, -2, manager)
    _adjusts(shop, cable, "-12.5", manager, MovementReason.DAMAGE)
    answer = shop.answer()
    assert _kinds(answer, Kind.LOOK) == ["Taken off the stock by hand: Cable 12.5 m, Socket 2."]
    assert [line.place for line in answer.lines if line.kind == Kind.LOOK] == [Place.STOCK]
    assert _kinds(shop.answer("am"), Kind.LOOK) == ["በእጅ የተቀነሰ ዕቃ፦ Cable 12.5 ሜትር፣ ሶኬት 2።"]
    assert not answer.is_empty

    # The same, had the shop typed each name in the other box.
    socket.name, socket.local_name = socket.local_name, socket.name
    shop.db.flush()
    assert _kinds(shop.answer(), Kind.LOOK) == _kinds(answer, Kind.LOOK)
    assert _kinds(shop.answer("am"), Kind.LOOK) == ["በእጅ የተቀነሰ ዕቃ፦ Cable 12.5 ሜትር፣ ሶኬት 2።"]

    # Put back, it comes to nothing; the owner's own is not news to them.
    _adjusts(shop, cable, "12.5", manager)
    _adjusts(shop, socket, -5, shop.business.ctx)
    assert _kinds(shop.answer(), Kind.LOOK) == ["Taken off the stock by hand: Socket 2."]

    for name in ("Lamp", "Fuse", "Tape", "Glue"):
        _adjusts(shop, shop.business.add_product(name, opening_stock="9"), -3, manager)
    assert _kinds(shop.answer(), Kind.LOOK) == [
        "Taken off the stock by hand: Fuse 3, Glue 3, Lamp 3 and 2 more."
    ]


def test_goods_brought_back_broken_are_a_return_and_not_a_loss(shop):
    _, manager = shop.manager()
    socket = shop.business.add_product("Socket", selling_price="100", opening_stock="50")
    sale = shop.sale(("cash", 300), product=socket)
    create_sale_return(
        shop.db,
        manager,
        sale.id,
        SaleReturnInput(
            lines=[
                ReturnLineInput(sale_line_id=sale.lines[0].id, quantity=Decimal(1), restock=False)
            ],
            reason="Broken",
        ),
    )
    answer = shop.answer()
    assert _kinds(answer, Kind.LOOK) == []
    assert "Goods brought back: 100 birr" in _kinds(answer, Kind.FIGURE)
    assert "Paid out: 100 birr (given back 100)" in _kinds(answer, Kind.FIGURE)


# --------------------------------------------------------------------------- #
# The figures
# --------------------------------------------------------------------------- #


def test_the_figures_say_how_it_was_paid_what_is_owed_and_what_went_out(shop):
    customer = shop.business.add_customer("Almaz", phone="+251911000001")
    shop.sale(("cash", 8200))
    shop.sale(("telebirr", 2050), ("cash", 500), amount=5550, customer=customer)
    record_expense(
        shop.db,
        shop.business.ctx,
        ExpenseInput(category=ExpenseCategory.TRANSPORT, amount=Decimal(450)),
    )
    assert _kinds(shop.answer(), Kind.FIGURE) == [
        "2 sales: cash 8,700 · Telebirr 2,050 · on credit 3,000",
        "Paid out: 450 birr (expenses 450)",
    ]

    # Paid back the same evening, it is told as that and not as cash at the till.
    shop.clock.on(hours=2)
    debt = shop.debts(customer)[0]
    credit.record_payment(
        shop.db, shop.business.ctx, debt.id, amount=Decimal(1000), method=PaymentMethod.CASH
    )
    assert _kinds(shop.answer(), Kind.FIGURE) == [
        "2 sales: cash 8,700 · Telebirr 2,050 · on credit 3,000",
        "Debts paid back: 1,000 birr",
        "Paid out: 450 birr (expenses 450)",
    ]
    assert _kinds(shop.answer("am"), Kind.FIGURE) == [
        "2 ሽያጭ፦ በጥሬ ገንዘብ 8,700 · በቴሌብር 2,050 · በዱቤ 3,000",
        "የተከፈለ ዱቤ፦ 1,000 ብር",
        "የወጣ ገንዘብ፦ 450 ብር (ወጪ 450)",
    ]


def test_the_answer_agrees_with_what_the_app_says_was_sold(shop):
    shop.sale(("cash", 8200))
    shop.cancels(shop.sale(("cash", 300)))
    shop.db.commit()
    home = shop.client.get("/api/v1/dashboard", headers=shop.owner).json()
    assert Decimal(home["today"]["net_sales"]) == 8200
    assert shop.answer().lines[0].text == "Sold today: 8,200 birr."


def test_only_what_was_sold_today_is_said_to_run_out(shop):
    low = shop.business.add_product("Oil", opening_stock="3", min_stock="2", reorder_level="5")
    shop.business.add_product("Salt", opening_stock="1", min_stock="2", reorder_level="5")
    assert _kinds(shop.answer(), Kind.FIGURE) == []
    shop.sale(("cash", 100), product=low)
    assert "Running out: Oil" in _kinds(shop.answer(), Kind.FIGURE)
    assert "እያለቀ ያለ ዕቃ፦ Oil" in _kinds(shop.answer("am"), Kind.FIGURE)
    # It is news on the day, and only on the day.
    day = shop.clock.day
    shop.at(9, days=1)
    assert not any("Running out" in line for line in _kinds(shop.answer(day=day), Kind.FIGURE))


# --------------------------------------------------------------------------- #
# Several branches, and who may see which
# --------------------------------------------------------------------------- #


def test_each_branch_is_named_when_there_are_several(shop):
    bole, _ = shop.business.add_branch("Bole")
    shop.db.commit()
    shop.used_to_count_at(19)
    shop.used_to_count_at(19, branch=bole)
    ctx = shop.business.ctx
    main = shop.business.branch
    shop.sale(("cash", 100))
    stock = shop.business.add_product("Tea", selling_price="10", opening_stock="0")
    adjust_stock(
        shop.db, ctx, variant_id=stock.default_variant.id,
        location_id=bole.default_location.id, quantity=Decimal(50),
        reason=MovementReason.ADJUSTMENT, note="Moved in",
    )
    shop.sale(("cash", 300), product=stock, branch=bole)
    shop.counts(100, branch=main)
    shop.at(20)
    answer = shop.answer()
    assert _kinds(answer, Kind.LOOK) == [
        "Bole: the drawer was not counted. 300 birr should be in it."
    ]
    assert _kinds(answer, Kind.GOOD) == [f"The drawers are right: {main.name}."]
    assert _kinds(answer, Kind.FIGURE)[1:] == ["Bole: 300 birr (1)", f"{main.name}: 100 birr (1)"]
    assert _kinds(shop.answer("am"), Kind.LOOK) == ["Bole፦ መሳቢያው አልተቆጠረም። 300 ብር ሊኖርበት ይገባል።"]

    # A manager of one branch reads of that one.
    _, manager = shop.manager(branches=[bole])
    answer = shop.answer(ctx=manager)
    assert answer.lines[0].text == "Look at 1 thing. Sold today: 300 birr."
    assert _kinds(answer, Kind.LOOK) == ["The drawer was not counted. 300 birr should be in it."]
    assert main.name not in day_answer.as_html(answer).replace(shop.business.tenant.name, "")

    # Closed for good, a branch is named only on a day it still sold.
    bole.is_active = False
    shop.db.commit()
    assert "Bole: 300 birr (1)" in _kinds(shop.answer(), Kind.FIGURE)
    shop.at(20, days=1)
    shop.sale(("cash", 5))
    assert "Bole" not in day_answer.as_html(shop.answer())


def test_a_branch_that_sold_nothing_says_that(shop):
    shop.business.add_branch("Bole")
    shop.sale(("cash", 100))
    assert "Bole: nothing sold" in _kinds(shop.answer(), Kind.FIGURE)
    assert "Bole፦ የተሸጠ የለም" in _kinds(shop.answer("am"), Kind.FIGURE)


def test_who_may_not_see_the_sales_gets_no_answer(shop):
    _, seller = shop.business.add_user(RoleName.SALESPERSON)
    with pytest.raises(PermissionDenied):
        shop.answer(ctx=seller)


# --------------------------------------------------------------------------- #
# Whoever waits for an answer
# --------------------------------------------------------------------------- #


def test_customers_who_say_they_paid_and_orders_are_told_as_waiting(shop):
    from app.models.payment_check import PaymentClaim

    customer = shop.owes("Almaz", 900, phone="+251911000001")
    shop.db.add(
        PaymentClaim(
            tenant_id=shop.business.tenant.id,
            customer_id=customer.id,
            amount=Decimal(300),
            method=PaymentMethod.TELEBIRR,
            reference="DAB1C2D3E4",
        )
    )
    shop.db.commit()
    answer = shop.answer()
    assert _kinds(answer, Kind.WAITING) == ["1 customer says they have paid: 300 birr."]
    assert _kinds(shop.answer("am"), Kind.WAITING) == ["1 ደንበኛ እንደከፈለ ገልጿል፦ 300 ብር።"]
    # Waiting is not something wrong.
    assert answer.state == State.PLAIN
    # Nor is it part of a day that is past.
    day = shop.clock.day
    shop.at(9, days=1)
    assert _kinds(shop.answer(day=day), Kind.WAITING) == []


# --------------------------------------------------------------------------- #
# After the last message
# --------------------------------------------------------------------------- #


def test_what_happened_after_yesterdays_message_is_in_todays(shop):
    _, manager = shop.manager()
    shop.sale(("cash", 1000))
    told_at = shop.at(20)
    shop.at(20, 30)
    late = [shop.sale(("cash", amount)) for amount in (700, 500)]
    shop.cancels(late[0], ctx=manager)
    shop.at(20, days=1)
    answer = shop.answer(told_at=told_at)
    assert _kinds(answer, Kind.LOOK) == [
        "After yesterday's message, 1 sale was cancelled: 700 birr."
    ]
    assert _kinds(answer, Kind.FIGURE) == ["After yesterday's message, 1 more sale: 500 birr."]
    assert answer.lines[0].text == "Look at 1 thing. Nothing was sold today."
    assert not answer.is_empty
    amharic = shop.answer("am", told_at=told_at)
    assert _kinds(amharic, Kind.LOOK) == ["ከትናንቱ መልዕክት በኋላ 1 ሽያጭ ተሰርዟል፦ 700 ብር።"]
    # Told longer ago than yesterday, it does not say yesterday.
    shop.at(20, days=1)
    assert _kinds(shop.answer(told_at=told_at), Kind.FIGURE) == [
        "After the last message, 1 more sale: 500 birr."
    ]
    # Asked for by itself, a day is only that day.
    assert _kinds(shop.answer(), Kind.FIGURE) == []


def test_money_that_was_still_waited_for_then_is_told_the_next_day(watched):
    watched.at(19, 55)
    watched.passes_on()
    watched.sale(("telebirr", 900))
    told_at = watched.at(20)
    assert _kinds(watched.answer(), Kind.LOOK) == []
    watched.at(21)
    watched.comes_in(250)
    watched.at(20, days=1)
    watched.passes_on()
    assert _kinds(watched.answer(told_at=told_at), Kind.LOOK) == [
        "After yesterday's message, the money of 1 sale did not come in: 900 birr.",
        "After yesterday's message, 250 birr came in without a sale.",
    ]


def test_a_drawer_that_was_still_to_be_counted_and_never_was(shop):
    shop.used_to_count_at(21, 15)
    shop.sale(("cash", 1000))
    told_at = shop.at(20)
    shop.at(20, days=1)
    assert _kinds(shop.answer(told_at=told_at), Kind.LOOK) == [
        "The drawer was not counted on Tuesday."
    ]
    assert _kinds(shop.answer("am", told_at=told_at), Kind.LOOK) == ["ማክሰኞ መሳቢያው አልተቆጠረም።"]


def test_a_drawer_that_was_said_to_be_missed_is_not_said_again(shop):
    shop.used_to_count_at(19)
    shop.sale(("cash", 1000))
    told_at = shop.at(20)
    assert len(_kinds(shop.answer(), Kind.LOOK)) == 1
    shop.at(20, days=1)
    assert _kinds(shop.answer(told_at=told_at), Kind.LOOK) == []


# --------------------------------------------------------------------------- #
# How it is said
# --------------------------------------------------------------------------- #


def test_nobody_is_named_on_telegram(watched):
    _, manager = watched.manager()
    customer = watched.owes("Almaz Kebede", 900, phone="+251911000001")
    watched.pays(customer, 100, "telebirr", reference="PAID000001")
    watched.comes_in(400, who="Dawit Tesfaye")
    watched.sale(("telebirr", 200))
    watched.cancels(watched.sale(("cash", 100)), ctx=manager)
    watched.counts(10, ctx=manager, note="Dawit took 90")
    watched.clock.on(minutes=40)
    names = set(watched.db.execute(select(User.full_name)).scalars())
    names |= set(watched.db.execute(select(Customer.name)).scalars())
    names |= {"Dawit", "Tesfaye", "Almaz", "251911000001", "0017"}
    for language in ("en", "am"):
        answer = watched.answer(language)
        assert answer.looks >= 4
        text = day_answer.as_html(answer)
        assert [name for name in names if name in text] == []


def test_a_name_with_signs_in_it_does_not_break_the_message(shop):
    shop.business.tenant.name = "Tools & <b>More</b>"
    shop.sale(("cash", 100))
    text = day_answer.as_html(shop.answer())
    assert "Tools &amp; &lt;b&gt;More&lt;/b&gt; · " in text
    assert text.count("<b>") == text.count("</b>") == 1


def test_a_long_name_is_cut_and_a_long_list_ends(shop):
    _, manager = shop.manager()
    shop.business.tenant.name = "Merkato " * 14
    for number in range(12):
        branch, _ = shop.business.add_branch(f"Branch number {number:02d} with a name")
        shop.counts(5, ctx=manager, branch=branch, opening=10)
    answer = shop.answer()
    assert answer.lines[0].text.startswith("Look at 12 things.")
    assert len(_kinds(answer, Kind.LOOK)) == day_answer.MOST_LISTED
    assert _kinds(answer, Kind.NOTE) == ["and 4 more"]
    assert len(day_answer.as_html(answer)) < 4096
    assert answer.lines[1].text.startswith("Merkato Merkato Merkato Merkato Merkato…")


def test_the_message_stands_in_blocks_with_what_to_look_at_first(watched):
    watched.used_to_count_at(19)
    watched.comes_in(100)
    watched.sale(("telebirr", 100))
    watched.sale(("telebirr", 900))
    watched.sale(("cash", 500))
    watched.at(14, 30)
    watched.passes_on()
    watched.at(19)
    watched.passes_on()
    watched.at(20)
    text = day_answer.as_html(watched.answer())
    blocks = text.split("\n\n")
    assert blocks[0].startswith("<b>⚠️ Look at 2 things. Sold today: 1,500 birr.</b>\n")
    assert blocks[1] == (
        "1. The drawer was not counted. 500 birr should be in it.\n"
        "2. The money of 1 sale did not come in: 900 birr."
    )
    assert blocks[2] == "✔️ The money of 1 payment came in: 100 birr."
    assert blocks[3] == "3 sales: cash 500 · Telebirr 1,000"


def test_every_sentence_is_there_in_both_languages_with_the_same_gaps():
    def gaps(text: str) -> set[str]:
        return {name for _, name, _, _ in string.Formatter().parse(text) if name}

    english, amharic = day_answer.SAID["en"], day_answer.SAID["am"]
    assert english.keys() == amharic.keys()
    for key in english:
        assert gaps(english[key]) == gaps(amharic[key]), key
    assert day_answer.WAYS["en"].keys() == day_answer.WAYS["am"].keys()
    assert set(PaymentMethod) - set(day_answer.WAYS["en"]) == {PaymentMethod.CREDIT_NOTE}


def test_amharic_sentences_are_short_and_plain():
    for key, text in day_answer.SAID["am"].items():
        for sentence in re.split(r"[።?]", text):
            assert len(sentence.split()) <= 12, key
        # A gap is never glued to a word that a day or a time would not take.
        assert not re.search(r"[ከበለየ]\{(when|weekday)\}", text), key
        assert not re.search(r"[A-Za-z]", re.sub(r"\{\w+\}", "", text)), key


def test_days_and_hours_are_said_as_people_say_them(shop):
    monday = shop.clock.day - timedelta(days=1)
    assert [say_weekday(monday + timedelta(days=n), "am") for n in range(7)] == list(WEEKDAYS)
    assert say_weekday(monday, "en") == "Monday"
    said = {
        0: "ሌሊት 6:00", 5 * 60 + 59: "ሌሊት 11:59", 6 * 60: "ጠዋት 12:00", 7 * 60 + 30: "ጠዋት 1:30",
        12 * 60: "ቀን 6:00", 13 * 60 + 5: "ከሰዓት 7:05", 18 * 60: "ማታ 12:00", 20 * 60: "ማታ 2:00",
        23 * 60 + 30: "ማታ 5:30",
    }
    assert {minutes: say_time(minutes, "am") for minutes in said} == said
    assert say_time(20 * 60, "en") == "20:00"


def test_what_the_reader_may_not_see_elsewhere_is_left_out(shop):
    """A manager without the stock or the debts reads of neither."""
    user, _ = shop.business.add_user(RoleName.MANAGER, all_branches=True)
    membership = next(m for m in user.memberships)
    for permission in (Permission.STOCK_VIEW, Permission.CREDIT_VIEW, Permission.SHOP_VIEW):
        shop.business.grant(membership, permission, granted=False)
    from app.services.onboarding import load_auth_context

    low = shop.business.add_product("Oil", opening_stock="3", min_stock="2", reorder_level="5")
    shop.sale(("cash", 100), product=low)
    ctx = load_auth_context(shop.db, user, shop.business.tenant.id)
    assert _kinds(shop.answer(ctx=ctx), Kind.FIGURE) == ["1 sale: cash 100"]
