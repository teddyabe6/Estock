"""What the evening's answer says of the day's few goods.

(services/day_answer, services/evening_message, docs/five-items.md)
"""

from __future__ import annotations

import random
from datetime import timedelta
from decimal import Decimal

import pytest

from app.core.permissions import Permission
from app.services import spot_check
from app.services.day_answer import Kind, Place, State
from tests.evenings import Evening, evening_clock, plain
from tests.shelves import Shelves

NAMES = ("Bulb 9 W", "Cable", "Plug", "Switch")


class Night:
    """A shop in the evening, whose shelves are counted by somebody who sells there."""

    def __init__(self, client, business, clock) -> None:
        self.shop = Evening(client, business, clock)
        self.shelves = Shelves(client, business, clock)
        self.clock = clock
        self.socket = self.shelves.has(
            "Socket", quantity=18, price="180", local_name="ሶኬት"
        )
        for name in NAMES:
            self.shelves.has(name, quantity=10, price="50")
        self.shop.at(19, 30)

    def begins(self, headers=None) -> dict:
        return self.shelves.begins(headers)

    def missing(self, counted=16, name="Socket", branch=None, headers=None) -> dict:
        branch = branch or self.shelves.looks(self.shelves.owner)["branches"][0]
        return self.shelves.counts_wrong(self.shelves.item(branch, name), counted, headers)

    def all_but(self, *names, branch=None, headers=None) -> None:
        branch = branch or self.shelves.looks(self.shelves.owner)["branches"][0]
        self.shelves.all_right(branch, headers, but=names)

    def lines(self, language="en", **more):
        """What is said of the shelves."""
        return [
            line for line in self.shop.answer(language, **more).lines if line.place == Place.SHELF
        ]

    def says(self, language="en", **more) -> list[str]:
        return [line.text for line in self.lines(language, **more)]

    def counted_before(self, *days: int, hour=19) -> None:
        """Counted, all of it right, so many days ago."""
        now = self.clock.now
        for back in sorted(days, reverse=True):
            self.clock.now = now
            self.shop.at(hour, days=-back)
            self.begins()
            self.all_but()
        self.clock.now = now


@pytest.fixture
def night(client, business, monkeypatch) -> Night:
    monkeypatch.setattr(spot_check, "chance", random.Random(3))
    with evening_clock(monkeypatch) as clock:
        yield Night(client, business, clock)


# --------------------------------------------------------------------------- #
# Counted
# --------------------------------------------------------------------------- #


def test_goods_that_are_missing_are_something_to_look_at(night):
    night.begins()
    night.missing(16)
    night.all_but("Socket")

    answer = night.shop.answer()

    assert answer.state == State.LOOK
    assert night.says() == [
        "Socket: 2 missing, worth 360 birr. Counted 16, and 18 should be there.",
        "4 of the 5 items are right.",
    ]
    assert [line.kind for line in night.lines()] == [Kind.LOOK, Kind.GOOD]
    assert night.says("am") == [
        "ሶኬት፦ 2 ጎድሏል፤ ዋጋው 360 ብር ነው። የተቆጠረው 16፣ የሚጠበቀው 18።",
        "ከ5 ዕቃዎች 4ቱ ልክ ናቸው።",
    ]


def test_all_of_them_right(night):
    night.begins()
    night.all_but()

    assert night.shop.answer().state == State.GOOD
    assert night.says() == ["5 items on the shelf are right."]
    assert night.says("am") == ["በመደርደሪያ ያሉት 5 ዕቃዎች ልክ ናቸው።"]


def test_several_missing_are_one_thing_to_look_at(night):
    night.begins()
    night.missing(16)
    night.missing(9, "Cable")
    night.missing(7, "Plug")
    night.missing(0, "Switch")
    night.all_but("Socket", "Cable", "Plug", "Switch")

    assert night.shop.answer().looks == 1
    # What is worth most comes first.
    assert night.says() == [
        "Missing from the shelf: Switch 10, Socket 2, Plug 3 and 1 more. Worth 1,060 birr.",
        "1 of the 5 items is right.",
    ]
    assert night.says("am")[0] == "ከመደርደሪያ የጎደለ፦ Switch 10፣ ሶኬት 2፣ Plug 3 እና ሌሎች 1። ዋጋው 1,060 ብር ነው።"


def test_more_than_the_books_say(night):
    night.begins()
    night.missing(20)
    night.all_but("Socket")

    assert night.lines()[0].kind == Kind.LOOK
    assert night.says()[0] == (
        "Socket: 2 more than the books say. Counted 20, and 18 should be there. "
        "A delivery may not be written down."
    )
    assert night.says("am")[0] == (
        "ሶኬት፦ ከሚጠበቀው 2 ይበልጣል። የተቆጠረው 20፣ የሚጠበቀው 18። ያልተመዘገበ ግዢ ሊኖር ይችላል።"
    )


def test_some_missing_and_others_too_many_are_two_things(night):
    """Often one was sold and the other written down."""
    night.begins()
    night.missing(9, "Plug")
    night.missing(11, "Switch")
    night.missing(12, "Cable")
    night.all_but("Plug", "Switch", "Cable")

    assert night.says() == [
        "Plug: 1 missing, worth 50 birr. Counted 9, and 10 should be there.",
        "More than the books say: Cable 2, Switch 1. A delivery may not be written down.",
        "2 of the 5 items are right.",
    ]


def test_goods_without_a_price_are_only_missing(night):
    night.shelves.has("Gift", quantity=3, price="0")
    for name in NAMES:
        night.shelves.books(night.shop.db.query(spot_check.Product).filter_by(name=name).one(), 0)
    night.begins()
    night.missing(1, "Gift")
    night.all_but("Gift")

    assert night.says()[0] == "Gift: 2 missing. Counted 1, and 3 should be there."


def test_books_below_nothing(night):
    night.shelves.books(night.socket, -2)
    night.begins()
    night.missing(3)
    night.all_but("Socket")

    assert night.says()[0] == (
        "Socket: 5 more than the books say. Counted 3, and the books say -2. "
        "A delivery may not be written down."
    )


def test_a_note_with_the_count_is_mentioned_and_not_repeated(night):
    night.begins()
    item = night.missing(16)
    night.shelves.ask("PUT", f"/items/{item['id']}/note", json={"note": "Almaz broke two"})
    night.all_but("Socket")

    assert night.says()[0].endswith("There is a note with the count.")
    assert "Almaz" not in " ".join(night.shop.says())


def test_nobody_who_counts_is_named(night):
    night.begins()
    night.missing(16)
    night.all_but("Socket")
    assert night.shelves.seller_name not in " ".join(night.shop.says())


def test_counted_once_and_left_at_that(night):
    branch = night.begins()
    night.shelves.counts(night.shelves.item(branch, "Socket"), 16)
    night.all_but("Socket")
    night.clock.on(minutes=20)

    assert night.says()[0] == (
        "Socket: 2 missing, worth 360 birr. Counted 16, and 18 should be there. "
        "It was counted only once."
    )


def test_it_fits_only_since_the_app_said_the_number(night):
    """Not a word of blame: the owner reads what was counted, and when."""
    night.begins()
    item = night.missing(16)
    night.shelves.counts(item, 18)
    night.all_but("Socket")

    assert night.shop.answer().state == State.FINE
    assert night.says() == [
        "4 of the 5 items are right.",
        "Socket: 16 at first, then 18 once the app had said the number.",
    ]
    assert night.lines()[1].kind == Kind.UNCHECKED
    assert night.says("am")[1] == (
        "ሶኬት፦ መጀመሪያ 16 ተቆጠረ። መተግበሪያው ቁጥሩን ከተናገረ በኋላ 18 ሆነ።"
    )


def test_a_sale_that_came_in_later_is_no_loss(night):
    made = night.clock.now - timedelta(hours=1)
    night.begins()
    night.missing(16)
    night.all_but("Socket")
    night.shelves.sells(night.socket, 2, made=made)

    assert night.says() == ["5 items on the shelf are right."]


def test_put_right_it_is_told_once_and_stays_missing(night):
    """Not also as something taken off by hand, and not as if nothing were gone."""
    night.begins()
    item = night.missing(16)
    night.all_but("Socket")
    manager, _ = night.shop.manager()
    night.shelves.puts_right(item, manager)

    said = night.shop.says()

    assert sum("Socket" in line for line in said) == 1
    assert not any("by hand" in line for line in said)
    assert night.says()[0].startswith("Socket: 2 missing")


# --------------------------------------------------------------------------- #
# Not counted, or not all of them
# --------------------------------------------------------------------------- #


def test_goods_that_were_left_out_are_named(night):
    night.begins()
    night.all_but("Socket", "Plug")
    night.clock.on(minutes=20)

    assert night.lines()[0].kind == Kind.LOOK
    left, right = night.says()
    assert left.startswith("2 of the 5 items were not counted: ")
    assert "Socket" in left and "Plug" in left
    assert right == "3 of the 5 items are right."


def test_begun_and_nothing_counted(night):
    """Somebody looked which goods it is about, and left it at that."""
    night.begins()
    night.clock.on(minutes=20)

    assert night.says() == ["The five items were not counted."]
    assert night.lines()[0].kind == Kind.LOOK


def test_what_you_left_out_yourself_is_no_alarm(night):
    night.begins(night.shelves.owner)
    night.all_but("Socket", headers=night.shelves.owner)
    night.clock.on(minutes=20)

    assert [line.kind for line in night.lines()] == [Kind.GOOD, Kind.UNCHECKED]
    assert night.says()[1] == "1 of the 5 items was not counted: Socket."
    assert night.says("am")[1] == "ከ5 ዕቃዎች 1ዱ አልተቆጠረም፦ ሶኬት።"


def test_while_somebody_counts_nothing_is_told_yet(night):
    """The first number of the socket may be a sale that is being rung up."""
    branch = night.begins()
    night.shelves.counts(night.shelves.item(branch, "Socket"), 16)

    assert night.says() == ["The five items are being counted."]
    assert night.lines()[0].kind == Kind.UNCHECKED
    assert night.says(is_over=False) == []


def test_during_the_day_only_what_is_wrong_is_told(night):
    night.counted_before(1, 2, 3, 4, 5)
    night.shop.sale(("cash", 100))
    assert night.says(is_over=False) == []

    night.begins()
    night.missing(16)
    night.all_but("Socket")
    assert night.says(is_over=False)[0].startswith("Socket: 2 missing")


def test_a_shop_that_never_counts_hears_nothing_of_it(night):
    night.shop.sale(("cash", 100))
    assert night.says() == []


def test_a_shop_that_counts_every_day_is_told_when_nobody_did(night):
    night.counted_before(1, 2, 3, 5, hour=18)
    night.shop.sale(("cash", 100))

    assert night.says() == ["The five items were not counted."]
    assert night.lines()[0].kind == Kind.LOOK
    assert night.says("am") == ["የዕለቱ 5 ዕቃዎች አልተቆጠሩም።"]


def test_a_shop_that_counts_now_and_then_is_only_reminded(night):
    night.counted_before(2, 5, hour=18)
    night.shop.sale(("cash", 100))

    assert night.lines()[0].kind == Kind.UNCHECKED
    assert night.says() == ["The five items were not counted."]


def test_before_its_usual_hour_nobody_has_forgotten(night):
    night.counted_before(1, 2, 3, 4, hour=21)
    night.shop.sale(("cash", 100))

    assert night.says() == ["The five items are not counted yet."]
    assert night.lines()[0].kind == Kind.UNCHECKED


def test_a_day_without_a_sale_is_not_counted(night):
    night.counted_before(1, 2, 3, 4)
    assert night.says() == []


def test_a_week_without_it_and_it_is_forgotten(night):
    night.counted_before(8, 9, 10, 11)
    night.shop.sale(("cash", 100))
    assert night.says() == []


def test_whoever_may_not_see_the_stock_reads_nothing_of_it(night):
    night.begins()
    night.missing(16)
    night.all_but("Socket")
    _, ctx = night.shop.manager()
    night.shop.business.grant(ctx.membership, Permission.STOCK_VIEW, granted=False)
    from app.core.tenancy import build_auth_context

    ctx = build_auth_context(ctx.user, ctx.tenant, ctx.membership)
    assert night.says(ctx=ctx) == []


def test_with_more_branches_each_is_named(night):
    there, location = night.shop.business.add_branch("Piassa")
    third, elsewhere = night.shop.business.add_branch("Bole")
    from app.models.inventory import MovementReason
    from app.services.inventory import StockPosting, post_movement

    for place in (location, elsewhere):
        post_movement(
            night.shop.db,
            night.shop.business.ctx,
            StockPosting(
                variant_id=night.socket.default_variant.id,
                location_id=place.id,
                quantity=Decimal(6),
                reason=MovementReason.OPENING,
            ),
        )
    here = night.begins()
    night.missing(16, branch=here)
    night.all_but("Socket", branch=here)
    owner = night.shelves.owner
    piassa = night.shelves.begins(owner, branch=there)
    night.shelves.counts(piassa["items"][0], 6, owner)
    bole = night.shelves.begins(owner, branch=third)
    night.shelves.counts(bole["items"][0], 6, owner)

    name = night.shop.business.branch.name
    assert night.says() == [
        f"{name} · Socket: 2 missing, worth 360 birr. Counted 16, and 18 should be there.",
        "The items on the shelf are right: Bole, Piassa.",
    ]


# --------------------------------------------------------------------------- #
# Counted after the message
# --------------------------------------------------------------------------- #


@pytest.fixture
def told(night):
    """The owner reads their message at eight, and nothing is counted yet."""
    night.reader = night.shop.connects()
    night.shop.sale(("cash", 100))
    night.shop.at(20)
    assert night.shop.passes() == 1
    night.read = len(night.reader.reads)
    return night


def _news(night: Night) -> list[str]:
    """What came since anybody looked."""
    night.shop.passes()
    new = night.reader.reads[night.read :]
    night.read = len(night.reader.reads)
    return new


def test_goods_counted_after_the_message_are_told_by_themselves(told):
    told.shop.at(20, 40)
    told.begins()
    told.missing(16)
    assert _news(told) == []
    told.all_but("Socket")
    assert _news(told) == []

    told.clock.on(minutes=3)
    [news] = _news(told)

    first, *more = plain(news).split("\n")
    assert first.startswith("⚠️ Counted at 20:40 · Socket: 2 missing, worth 360 birr.")
    assert more[0] == "✔️ 4 of the 5 items are right."
    assert told.shop.business.tenant.name in more[1]
    assert not told.shop.telegram.said[-1].get("disable_notification")
    told.clock.on(minutes=30)
    assert _news(told) == []


def test_all_right_it_comes_quietly(told):
    told.begins()
    told.all_but()
    told.clock.on(minutes=3)

    [news] = _news(told)

    assert plain(news).startswith("✅ Counted at 20:00 · 5 items on the shelf are right.")
    assert told.shop.telegram.said[-1]["disable_notification"]


def test_a_count_that_was_not_finished_is_told_when_nobody_goes_on(told):
    told.begins()
    told.all_but("Socket", "Plug")
    told.clock.on(minutes=10)
    assert _news(told) == []

    told.clock.on(minutes=8)
    [news] = _news(told)
    assert "2 of the 5 items were not counted" in news

    # And once more when somebody finishes it after all.
    told.missing(16)
    told.all_but("Socket", "Bulb 9 W", "Cable", "Switch")
    told.clock.on(minutes=3)
    [news] = _news(told)
    assert "Socket: 2 missing" in news


def test_a_count_going_on_as_the_message_goes_is_told_whole_later(night):
    reader = night.shop.connects()
    night.shop.sale(("cash", 100))
    night.shop.at(19, 58)
    branch = night.begins()
    night.shelves.counts(night.shelves.item(branch, "Socket"), 16)
    night.shop.at(20)
    night.shop.passes()
    assert "The five items are being counted." in reader.reads[-1]
    assert "Socket" not in reader.reads[-1]

    first = night.shelves.item(night.shelves.looks()["branches"][0], "Socket")
    night.shelves.counts(first, 18)
    night.all_but("Socket")
    night.clock.on(minutes=3)
    night.shop.passes()
    assert "5 items on the shelf are right." in reader.reads[-1]


def test_two_branches_one_of_them_slow(night):
    """The quick one is in the message, the slow one still comes after it."""
    there, location = night.shop.business.add_branch("Piassa")
    from app.models.inventory import MovementReason
    from app.services.inventory import StockPosting, post_movement

    for product in (night.socket, night.shop.db.query(spot_check.Product).filter_by(name="Plug").one()):
        post_movement(
            night.shop.db,
            night.shop.business.ctx,
            StockPosting(
                variant_id=product.default_variant.id,
                location_id=location.id,
                quantity=Decimal(6),
                reason=MovementReason.OPENING,
            ),
        )
    manager, _ = night.shop.manager()
    reader = night.shop.connects()
    night.shop.at(19, 50)
    slow = night.shelves.begins(manager, branch=there)
    night.shelves.counts(night.shelves.item(slow, "Plug"), 6, manager)
    night.shop.at(19, 57)
    quick = night.begins()
    night.all_but(branch=quick)
    night.shop.at(20)
    night.shop.passes()
    assert "The items on the shelf are right: " in reader.reads[-1]
    assert "Piassa: the five items are being counted." in reader.reads[-1]
    before = len(reader.reads)

    night.shop.at(20, 9)
    night.shop.passes()

    [news] = reader.reads[before:]
    assert "Piassa · 1 of the 2 items was not counted: Socket." in plain(news)


def test_who_counted_is_not_told_what_they_counted(told):
    owner = told.shelves.owner
    told.begins(owner)
    told.missing(16, headers=owner)
    told.all_but("Socket", headers=owner)
    told.clock.on(minutes=3)
    assert _news(told) == []


def test_a_drawer_and_goods_counted_together_are_one_message(told):
    manager, ctx = told.shop.manager()
    told.shop.counts(60, ctx=ctx)
    told.begins()
    told.all_but()
    told.clock.on(minutes=3)

    [news] = _news(told)

    first, second, _ = plain(news).split("\n")
    assert first.startswith("⚠️ Counted at 20:00: the drawer is 40 birr short.")
    assert second == "✅ Counted at 20:00 · 5 items on the shelf are right."


def test_what_was_in_the_message_is_not_told_twice(night):
    reader = night.shop.connects()
    night.begins()
    night.missing(16)
    night.all_but("Socket")
    night.shop.at(20)
    night.shop.passes()
    assert "Socket: 2 missing" in reader.reads[-1]
    before = len(reader.reads)

    night.clock.on(minutes=5)
    night.shop.passes()
    assert len(reader.reads) == before


def test_who_was_told_before_there_were_goods_in_it(told):
    """The first evening after the server was updated."""
    row = told.shop.reader()
    row.goods_told_at = None
    told.shop.db.commit()
    told.begins()
    told.all_but()
    told.clock.on(minutes=3)
    assert len(_news(told)) == 1


def test_goods_nobody_counted_after_all_are_in_the_next_message(night):
    reader = night.shop.connects()
    night.counted_before(1, 2, 3, 4, hour=21)
    night.shop.sale(("cash", 100))
    night.shop.at(20)
    night.shop.passes()
    assert "The five items are not counted yet." in reader.reads[-1]

    night.shop.at(15, days=1)
    night.shop.sale(("cash", 100))
    night.shop.at(20)
    night.shop.passes()

    assert "The five items were not counted on Tuesday." in reader.reads[-1]


def test_begun_and_never_counted_is_in_the_next_message(told):
    told.shop.at(20, 30)
    told.begins()
    told.clock.on(hours=1)
    assert _news(told) == []

    told.shop.at(20, days=1)
    [news] = _news(told)
    assert "The five items were not counted on Tuesday." in news
    told.shop.at(20, days=1)
    assert "were not counted on" not in _news(told)[0]
