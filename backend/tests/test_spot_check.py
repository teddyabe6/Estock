"""Five goods a day that the app picks, counted against the books.

(services/spot_check, docs/five-items.md)
"""

from __future__ import annotations

import json
import random
from collections import Counter
from datetime import datetime, time, timedelta
from decimal import Decimal

import pytest
from sqlalchemy import select

from app.core.permissions import Permission, RoleName
from app.models.inventory import MovementReason, StockMovement
from app.models.platform import AuditEvent
from app.services import spot_check
from app.services.spot_check import things_to_count
from tests.evenings import evening_clock
from tests.shelves import SPOT, Shelves
from tests.test_payment_check import ADDIS


@pytest.fixture
def shop(client, business, monkeypatch) -> Shelves:
    monkeypatch.setattr(spot_check, "chance", random.Random(5))
    with evening_clock(monkeypatch) as clock:
        yield Shelves(client, business, clock)


def _names(branch: dict) -> list[str]:
    return sorted(item["name"] for item in branch["items"])


def _next_day(shop: Shelves, days: int = 1) -> None:
    shop.clock.on(days=days)


# --------------------------------------------------------------------------- #
# Picking them
# --------------------------------------------------------------------------- #


def test_five_are_picked_when_somebody_begins(shop):
    shop.has_many(*[f"Goods {number}" for number in range(12)])

    before = shop.looks()
    assert before["may_count"] is True
    assert before["how_many"] == 5
    [branch] = before["branches"]
    assert branch["is_started"] is False
    assert branch["items"] == []

    begun = shop.begins()

    assert begun["is_started"] is True
    assert begun["started_by"] == shop.seller_name
    assert len(begun["items"]) == 5
    assert len(set(_names(begun))) == 5
    assert {item["state"] for item in begun["items"]} == {"to_count"}
    assert shop.looks()["branches"] == [begun]


def test_the_same_five_stay_whoever_begins_again(shop):
    shop.has_many(*[f"Goods {number}" for number in range(12)])
    begun = shop.begins()

    assert shop.begins() == begun
    assert _names(shop.begins(shop.owner)) == _names(begun)

    _next_day(shop)
    assert shop.looks()["branches"][0]["is_started"] is False
    assert len(shop.begins()["items"]) == 5


def test_only_what_can_be_counted_quickly_is_asked_for(shop):
    """No sugar by the kilo, nothing the books have none of, nor 300 of one."""
    shop.has("Sugar", unit_of_measure="kg", quantity=24)
    shop.has("Oil", unit_of_measure=" Litre ", quantity=20)
    shop.has("ስኳር", unit_of_measure="ኪሎ", quantity=20)
    shop.has("Rope", quantity="2.5")
    shop.has("Nails", quantity=300)
    shop.has("Sold out", quantity=0)
    shop.has("Haircut", quantity=0, track_stock=False)
    shop.has("Old", quantity=5).is_active = False
    shop.has("Socket", quantity=18)
    shop.has("Bulb", quantity=100)
    shop.db.flush()

    assert _names(shop.begins()) == ["Bulb", "Socket"]


def test_whole_cartons_are_counted_as_cartons(shop):
    """240 bars in cartons of 24 are ten things to count."""
    from app.services.catalogue import PackInput

    shop.has(
        "Soap",
        quantity=243,
        packs=[
            PackInput(name="Six", units=Decimal(6)),
            PackInput(name="Carton", units=Decimal(24)),
        ],
    )
    shop.has("Rice", quantity=9, packs=[PackInput(name="Half", units=Decimal("1.5"))])

    begun = shop.begins()

    assert shop.item(begun, "Soap")["pack"] == {"name": "Carton", "units": "24"}
    assert shop.item(begun, "Rice")["pack"] is None
    assert things_to_count(Decimal(243), Decimal(24)) == 13
    assert things_to_count(Decimal(-5), None) == 5


def test_a_shop_with_nothing_to_count_is_told_why(shop):
    shop.has("Sold out", quantity=0)
    refused = shop.begins(fine=False)
    assert refused.status_code == 409
    assert refused.json()["message"] == "No stock is written down here yet. Count your stock first."

    shop.has("Sugar", unit_of_measure="kg", quantity=24)
    refused = shop.begins(fine=False)
    assert refused.status_code == 409
    assert "by weight" in refused.json()["message"]
    assert shop.looks()["branches"][0]["is_started"] is False


def test_what_did_not_fit_comes_back_first(shop):
    goods = shop.has_many(*[f"Goods {number:02}" for number in range(40)])
    begun = shop.begins()
    missing = begun["items"][:2]
    for item in missing:
        shop.counts_wrong(item, 8)
    shop.all_right(begun, but=[item["name"] for item in missing])

    _next_day(shop)
    again = shop.begins()

    names = {item["name"] for item in missing}
    assert names <= set(_names(again))
    # Put right in between, one is looked at once more, to see that it stays so.
    for name in names:
        shop.books(goods[name], 8)
        assert shop.counts(shop.item(again, name), 8)["state"] == "right"
    _next_day(shop)
    third = {frozenset(_names(_picks(shop))) for _ in range(20)}
    assert not any(names <= picked for picked in third)


def _picks(shop: Shelves) -> dict:
    """What would be asked for now, without beginning."""
    ctx = shop.business.ctx
    picked = spot_check._pick(
        shop.db, ctx, shop.business.branch, shop.business.location, shop.clock.now
    )
    by_id = {
        choice.variant_id: shop.db.get(spot_check.ProductVariant, choice.variant_id)
        for choice in picked
    }
    return {"items": [{"name": variant.product.name} for variant in by_id.values()]}


def test_at_most_three_of_what_did_not_fit(shop):
    shop.has_many(*[f"Goods {number:02}" for number in range(40)])
    begun = shop.begins()
    for item in begun["items"]:
        shop.counts_wrong(item, 7)
    _next_day(shop)

    known = set(_names(begun))
    for _ in range(20):
        came_back = known & set(_names(_picks(shop)))
        # The others can still come up by chance, like anything counted lately.
        assert len(came_back) >= 3
    assert any(set(_names(_picks(shop))) - known for _ in range(5))


def test_what_nobody_puts_right_is_not_asked_for_every_day(shop):
    """Two days the same two missing, and nobody changed the books: enough."""
    shop.has_many(*[f"Goods {number:02}" for number in range(40)])
    begun = shop.begins()
    [name] = [begun["items"][0]["name"]]
    shop.counts_wrong(begun["items"][0], 8)
    shop.all_right(begun, but=[name])
    _next_day(shop)
    again = shop.begins()
    shop.counts_wrong(shop.item(again, name), 8)
    shop.all_right(again, but=[name])
    _next_day(shop)

    times = sum(name in _names(_picks(shop)) for _ in range(40))
    assert times < 10


def test_goods_put_right_are_looked_at_once_more(shop):
    shop.has_many(*[f"Goods {number:02}" for number in range(40)])
    begun = shop.begins()
    name = begun["items"][0]["name"]
    missing = shop.counts_wrong(begun["items"][0], 8)
    shop.puts_right(missing)
    shop.all_right(begun, but=[name])
    _next_day(shop)

    assert all(name in _names(_picks(shop)) for _ in range(10))


def test_one_that_the_books_have_less_than_nothing_of(shop):
    goods = shop.has_many(*[f"Goods {number:02}" for number in range(30)])
    for number in range(6):
        shop.books(goods[f"Goods {number:02}"], -3)

    below = {f"Goods {number:02}" for number in range(6)}
    counted = [len(below & set(_names(_picks(shop)))) for _ in range(40)]
    assert min(counted) == 1
    assert sum(counted) / len(counted) < 1.5


def _came_up(shop: Shelves, times: int = 300) -> Counter:
    """How often each kind of goods, by the first word of its name, was picked."""
    return Counter(name.split()[0] for _ in range(times) for name in _names(_picks(shop)))


def test_what_sells_comes_up_more_often(shop):
    for number in range(20):
        shop.has(f"Still {number:02}")
        shop.sells(shop.has(f"Sold {number:02}"))
    came_up = _came_up(shop)
    assert came_up["Sold"] > came_up["Still"] * 1.8


def test_what_is_dear_comes_up_more_often(shop):
    for number in range(20):
        shop.has(f"Cheap {number:02}", price="10")
        if number < 10:
            shop.has(f"Dear {number:02}", price="900")
    came_up = _came_up(shop)
    assert came_up["Dear"] > came_up["Cheap"] / 2 * 1.4


def test_what_takes_long_to_count_comes_up_less(shop):
    for number in range(20):
        shop.has(f"Few {number:02}", quantity=12)
        shop.has(f"Many {number:02}", quantity=90)
    came_up = _came_up(shop)
    assert came_up["Few"] > came_up["Many"] * 2


def test_what_was_counted_lately_waits_its_turn(shop):
    shop.has_many(*[f"Goods {number:02}" for number in range(15)])
    begun = shop.begins()
    shop.all_right(begun)
    _next_day(shop)
    again = sum(len(set(_names(begun)) & set(_names(_picks(shop)))) for _ in range(100))
    # By chance alone it would be 5 of 15 each time.
    assert again / 100 < 1


def test_only_the_goods_of_the_branch_are_picked(shop):
    there, location = shop.business.add_branch("Piassa")
    here = shop.has("Only here", quantity=4)
    spot_only = shop.has("Only there", quantity=0)
    shop.db.flush()
    from app.services.inventory import StockPosting, post_movement

    post_movement(
        shop.db,
        shop.business.ctx,
        StockPosting(
            variant_id=spot_only.default_variant.id,
            location_id=location.id,
            quantity=Decimal(3),
            reason=MovementReason.OPENING,
        ),
    )

    begun = shop.begins(shop.owner, branch=there)

    assert _names(begun) == ["Only there"]
    assert _names(shop.begins(shop.owner)) == ["Only here"]
    assert shop.counts(begun["items"][0], 3, shop.owner)["state"] == "right"
    assert shop.left(here) == 4


# --------------------------------------------------------------------------- #
# Counting
# --------------------------------------------------------------------------- #


@pytest.fixture
def socket(shop):
    """Eighteen sockets at 180 birr, by the books."""
    return shop.has("Socket", quantity=18, price="180", local_name="ሶኬት")


def _never_says(answer, number: str) -> bool:
    text = answer if isinstance(answer, str) else json.dumps(answer)
    return f'"{number}"' not in text and f'"{number}.000"' not in text


def test_a_number_that_does_not_fit_is_asked_for_once_more_without_a_hint(shop, socket):
    [item] = shop.begins()["items"]
    assert _never_says(item, "18")
    assert item["local_name"] == "ሶኬት"

    first = shop.counts(item, 16)

    assert first["state"] == "again"
    assert first["tries"] == 1
    # Neither what the books say, nor how far off it was, nor in which direction.
    assert _never_says(first, "18") and _never_says(first, "-2") and _never_says(first, "2")
    assert first["counted"] is first["should_be"] is first["difference"] is first["worth"] is None
    assert _never_says(shop.looks(), "18")

    second = shop.counts(first, 16)

    assert second["state"] == "missing"
    assert second["counted"] == "16"
    assert second["should_be"] == "18"
    assert second["difference"] == "-2"
    assert second["worth"] == "360.00"
    assert second["first_counted"] is None
    assert second["counted_by"] == shop.seller_name


def test_a_number_that_fits_is_right_at_once(shop, socket):
    [item] = shop.begins()["items"]

    counted = shop.counts(item, 18)

    assert counted["state"] == "right"
    assert counted["counted"] == "18"
    assert counted["difference"] is None
    assert shop.looks()["branches"][0]["counted_by"] == shop.seller_name


def test_the_second_number_counts_and_the_first_is_kept(shop, socket):
    [item] = shop.begins()["items"]

    counted = shop.counts(shop.counts(item, 16), 18)

    assert counted["state"] == "right"
    assert counted["first_counted"] == "16"
    # Nobody had said what should be there, so nothing is odd about it.
    assert counted["fits_since_told"] is False


def test_more_than_the_books_say(shop, socket):
    [item] = shop.begins()["items"]

    counted = shop.counts_wrong(item, 20)

    assert (counted["state"], counted["difference"]) == ("more", "2")
    assert counted["worth"] is None


def test_what_is_sold_between_the_two_counts_is_taken_into_account(shop, socket):
    [item] = shop.begins()["items"]
    first = shop.counts(item, 16)
    shop.sells(socket, 3)

    second = shop.counts(first, 15)

    assert second["state"] == "right"


def test_a_sale_written_down_afterwards_makes_it_fit(shop, socket):
    [item] = shop.begins()["items"]
    missing = shop.counts_wrong(item, 16)
    shop.sells(socket, 2)
    assert shop.looks()["branches"][0]["items"][0]["state"] == "missing"

    counted = shop.counts(missing, 16)

    assert counted["state"] == "right"
    assert counted["fits_since_told"] is False


def test_a_number_that_fits_only_since_the_app_said_it_is_marked(shop, socket):
    """Two that turned up behind a box, or somebody who types what is wanted."""
    [item] = shop.begins()["items"]
    missing = shop.counts_wrong(item, 16)

    counted = shop.counts(missing, 18)

    assert counted["state"] == "right"
    assert counted["fits_since_told"] is True
    assert counted["first_counted"] == "16"


def test_the_same_the_other_way_round(shop, socket):
    [item] = shop.begins()["items"]
    more = shop.counts_wrong(item, 20)
    assert shop.counts(more, 18)["fits_since_told"] is True


def test_a_delivery_written_down_afterwards_is_not_marked(shop, socket):
    [item] = shop.begins()["items"]
    more = shop.counts_wrong(item, 20)
    shop.books(socket, 20)
    assert shop.counts(more, 20)["fits_since_told"] is False


def test_an_answer_that_got_lost_is_not_a_second_count(shop, socket):
    """The phone sends the same again: it still has to be counted once more."""
    [item] = shop.begins()["items"]
    shop.counts(item, 16)

    again = shop.counts(item, 16, tries=0)

    assert (again["state"], again["tries"]) == ("again", 1)
    assert _never_says(again, "18")


def test_two_who_count_the_same_do_not_undo_each_other(shop, socket):
    [item] = shop.begins()["items"]
    shop.counts(item, 16)

    refused = shop.counts(item, 18, shop.owner, tries=0, fine=False)

    assert refused.status_code == 409
    assert "Somebody else" in refused.json()["message"]
    assert shop.looks()["branches"][0]["items"][0]["tries"] == 1


def test_a_number_below_nothing_is_no_count(shop, socket):
    [item] = shop.begins()["items"]
    assert shop.counts(item, -1, fine=False).status_code == 422
    assert shop.counts(item, "abc", fine=False).status_code == 422
    assert shop.looks()["branches"][0]["items"][0]["tries"] == 0


def test_none_left_is_a_count(shop, socket):
    [item] = shop.begins()["items"]
    counted = shop.counts_wrong(item, 0)
    assert (counted["difference"], counted["counted"], counted["worth"]) == ("-18", "0", "3240.00")


def test_why_it_may_be_can_be_said(shop, socket):
    [item] = shop.begins()["items"]
    shop.counts_wrong(item, 16)

    path = f"/items/{item['id']}/note"
    said = shop.ask("PUT", path, json={"note": "  2 broke \n this morning "})
    assert shop.one(said, item)["note"] == "2 broke this morning"
    assert shop.looks(shop.owner)["branches"][0]["items"][0]["note"] == "2 broke this morning"

    assert shop.ask("PUT", path, json={"note": "x" * 301}, fine=False).status_code == 422
    assert shop.one(shop.ask("PUT", path, json={"note": " "}), item)["note"] is None


def test_the_owner_sees_what_whoever_counts_does_not_yet(shop, socket):
    """The first number does not fit: told to the owner, not to the counter."""
    [item] = shop.begins()["items"]
    shop.counts(item, 16)

    [seen] = shop.looks(shop.owner)["branches"][0]["items"]

    assert seen["state"] == "again"
    assert (seen["counted"], seen["should_be"], seen["difference"]) == ("16", "18", "-2")
    assert seen["may_put_right"] is False
    # The owner who counts is asked again like anybody else.
    shop.db.query(spot_check.SpotCheckItem).update({"tries": 0, "counted": None})
    shop.db.commit()
    mine = shop.counts({**item, "tries": 0}, 16, shop.owner)
    assert mine["should_be"] is None


# --------------------------------------------------------------------------- #
# Sales made without a connection
# --------------------------------------------------------------------------- #


def test_a_sale_that_came_in_later_explains_what_was_missing(shop, socket):
    made = shop.clock.now - timedelta(minutes=30)
    [item] = shop.begins()["items"]
    shop.counts_wrong(item, 16)
    shop.clock.on(hours=1)

    shop.sells(socket, 2, made=made)

    [seen] = shop.looks()["branches"][0]["items"]
    assert (seen["state"], seen["explained"]) == ("right", "2")
    assert seen["difference"] is None
    assert seen["fits_since_told"] is False


def test_it_can_explain_a_part(shop, socket):
    made = shop.clock.now - timedelta(minutes=30)
    [item] = shop.begins()["items"]
    shop.counts_wrong(item, 13)
    shop.sells(socket, 2, made=made)

    [seen] = shop.looks()["branches"][0]["items"]

    assert (seen["state"], seen["difference"], seen["should_be"]) == ("missing", "-3", "16")
    assert (seen["explained"], seen["worth"]) == ("2", "540.00")


def test_it_never_makes_goods_missing_or_too_many(shop, socket):
    """A clock that was wrong, or a sale of goods that never left the shelf."""
    made = shop.clock.now - timedelta(minutes=30)
    [item] = shop.begins()["items"]
    assert shop.counts(item, 18)["state"] == "right"
    shop.sells(socket, 2, made=made)

    [seen] = shop.looks()["branches"][0]["items"]
    assert (seen["state"], seen["explained"]) == ("right", None)


def test_more_sold_than_were_missing_is_not_too_many(shop, socket):
    made = shop.clock.now - timedelta(minutes=30)
    [item] = shop.begins()["items"]
    shop.counts_wrong(item, 16)
    shop.sells(socket, 5, made=made)

    [seen] = shop.looks()["branches"][0]["items"]
    assert (seen["state"], seen["explained"]) == ("right", "2")


def test_a_sale_made_after_the_count_explains_nothing(shop, socket):
    [item] = shop.begins()["items"]
    shop.counts_wrong(item, 16)
    shop.sells(socket, 2)

    [seen] = shop.looks()["branches"][0]["items"]
    assert (seen["state"], seen["difference"], seen["explained"]) == ("missing", "-2", None)


# --------------------------------------------------------------------------- #
# Who, and when
# --------------------------------------------------------------------------- #


def test_whoever_sells_or_counts_stock_may_count(shop, socket):
    for role in (RoleName.OWNER, RoleName.MANAGER, RoleName.SALESPERSON, RoleName.STOCK_USER):
        user, _ = shop.business.add_user(role)
        assert shop.looks(shop.business.headers(user))["may_count"] is True, role


def test_somebody_who_may_do_neither_only_looks(shop, socket):
    user, ctx = shop.business.add_user(RoleName.SALESPERSON)
    shop.business.grant(ctx.membership, Permission.SALE_CREATE, granted=False)
    headers = shop.business.headers(user)

    assert shop.looks(headers)["may_count"] is False
    assert shop.begins(headers, fine=False).status_code == 403
    [item] = shop.begins()["items"]
    assert shop.counts(item, 16, headers, fine=False).status_code == 403


def test_another_branch_is_not_theirs(shop, socket):
    there, _ = shop.business.add_branch("Piassa")
    [item] = shop.begins()["items"]
    user, _ = shop.business.add_user(RoleName.SALESPERSON, branches=[there])
    headers = shop.business.headers(user)

    assert [one["name"] for one in shop.looks(headers)["branches"]] == ["Piassa"]
    assert shop.looks(headers, branch=shop.business.branch, fine=False).status_code == 403
    assert shop.begins(headers, fine=False).status_code == 403
    assert shop.counts(item, 16, headers, fine=False).status_code == 403


def test_another_shop_finds_nothing(shop, socket, other_business):
    [item] = shop.begins()["items"]
    headers = other_business.headers()

    assert shop.counts(item, 16, headers, fine=False).status_code == 404
    assert shop.puts_right(item, headers, fine=False).status_code == 404
    assert shop.begins(headers, fine=False).status_code == 404
    assert shop.looks(headers, branch=shop.business.branch, fine=False).status_code == 404


def test_a_closed_branch_is_not_counted(shop, socket):
    there, _ = shop.business.add_branch("Piassa")
    there.is_active = False
    shop.db.commit()

    assert len(shop.looks(shop.owner)["branches"]) == 1
    refused = shop.begins(shop.owner, branch=there, fine=False)
    assert refused.json()["message"] == "This branch is closed."


def test_begun_before_midnight_it_can_be_finished_after(shop, socket):
    [item] = shop.begins()["items"]
    day = shop.looks()["day"]
    shop.clock.now = datetime.combine(
        shop.clock.day + timedelta(days=1), time(0, 20), tzinfo=ADDIS
    )

    assert shop.looks(day=day)["may_count"] is True
    assert shop.counts(item, 18)["state"] == "right"
    assert shop.looks()["branches"][0]["is_started"] is False


def test_a_day_long_over_is_only_looked_at(shop, socket):
    [item] = shop.begins()["items"]
    shop.counts(item, 16)
    day = shop.looks()["day"]
    _next_day(shop, 2)

    refused = shop.counts({**item, "tries": 1}, 16, fine=False)
    assert refused.json()["message"] == "That day is over. Count today's items."
    assert shop.looks(day=day, fine=False).status_code == 403

    seen = shop.looks(shop.owner, day=day)
    assert seen["may_count"] is False
    # Counted only once, and it stays at that: it says what it came to.
    [item] = seen["branches"][0]["items"]
    assert (item["state"], item["tries"], item["difference"]) == ("missing", 1, "-2")
    assert item["may_put_right"] is False


def test_a_day_that_has_not_come_yet(shop):
    tomorrow = shop.clock.day + timedelta(days=1)
    refused = shop.looks(day=tomorrow.isoformat(), fine=False)
    assert refused.json()["message"] == "That day has not come yet."


def test_a_shop_that_has_not_paid_may_look_but_not_count(shop, socket):
    from app.models.platform import TenantStatus

    [item] = shop.begins()["items"]
    shop.business.tenant.status = TenantStatus.SUSPENDED
    shop.db.commit()

    assert shop.looks()["may_count"] is False
    assert shop.counts(item, 16, fine=False).status_code == 402
    assert shop.puts_right(item, fine=False).status_code == 402


def test_support_may_look_but_not_count(shop, socket):
    from tests.test_permissions import _support_headers

    [item] = shop.begins()["items"]
    headers = _support_headers(shop.business)

    seen = shop.looks(headers)
    assert (seen["may_count"], seen["may_put_right"]) == (False, False)
    assert shop.counts(item, 16, headers, fine=False).status_code == 403


# --------------------------------------------------------------------------- #
# Putting the books right
# --------------------------------------------------------------------------- #


def test_the_stock_changes_only_when_somebody_puts_it_right(shop, socket):
    [item] = shop.begins()["items"]
    missing = shop.counts_wrong(item, 16)
    assert missing["may_put_right"] is False
    assert shop.left(socket) == 18
    assert shop.looks(shop.owner)["branches"][0]["items"][0]["may_put_right"] is True

    right = shop.puts_right(item)

    assert shop.left(socket) == 16
    # The goods are still gone: what changed is what the books say.
    assert (right["state"], right["difference"]) == ("missing", "-2")
    assert right["put_right_by"] == shop.business.owner.full_name
    assert right["may_put_right"] is False
    movement = shop.db.execute(
        select(StockMovement).where(StockMovement.reason == MovementReason.COUNT_ADJUSTMENT)
    ).scalar_one()
    assert movement.note == "Counted 16, and the books said 18"
    assert movement.source_type == "spot_check"


def test_whoever_only_sells_cannot_put_it_right(shop, socket):
    [item] = shop.begins()["items"]
    shop.counts_wrong(item, 16)
    assert shop.puts_right(item, shop.seller, fine=False).status_code == 403
    assert shop.left(socket) == 18


def test_putting_it_right_twice_is_once(shop, socket):
    [item] = shop.begins()["items"]
    shop.counts_wrong(item, 16)
    shop.puts_right(item)
    shop.puts_right(item)
    assert shop.left(socket) == 16


def test_put_right_is_the_end_of_it_for_the_day(shop, socket):
    """Otherwise two missing, put right and counted again would read as nothing missing."""
    [item] = shop.begins()["items"]
    missing = shop.counts_wrong(item, 16)
    shop.puts_right(item)

    refused = shop.counts(missing, 16, fine=False)

    assert refused.status_code == 409
    assert shop.looks()["branches"][0]["items"][0]["state"] == "missing"


def test_more_than_the_books_say_is_put_right_too(shop, socket):
    [item] = shop.begins()["items"]
    shop.counts_wrong(item, 21)
    shop.sells(socket, 1)
    shop.puts_right(item)
    assert shop.left(socket) == 20


def test_only_what_is_left_unexplained_is_put_right(shop, socket):
    made = shop.clock.now - timedelta(minutes=30)
    [item] = shop.begins()["items"]
    shop.counts_wrong(item, 13)
    shop.sells(socket, 2, made=made)

    shop.puts_right(item)

    assert shop.left(socket) == 13


def test_what_fits_or_was_counted_once_is_not_put_right(shop, socket):
    [item] = shop.begins()["items"]
    first = shop.counts(item, 16)
    refused = shop.puts_right(item, fine=False)
    assert refused.json()["message"] == "Count it once more first."
    shop.counts(first, 18)
    refused = shop.puts_right(item, fine=False)
    assert "nothing to put right" in refused.json()["message"]
    assert shop.left(socket) == 18


def test_stock_changed_by_hand_since_is_not_changed_twice(shop, socket):
    [item] = shop.begins()["items"]
    missing = shop.counts_wrong(item, 16)
    shop.by_hand(socket, -2)

    [seen] = shop.looks(shop.owner)["branches"][0]["items"]
    assert seen["may_put_right"] is False
    refused = shop.puts_right(item, fine=False)
    assert "Count these goods again" in refused.json()["message"]
    assert shop.left(socket) == 16
    assert shop.counts(missing, 16)["state"] == "right"


def test_a_count_that_cannot_be_true_any_more_is_not_put_right(shop, socket):
    """Sixteen counted, and seventeen sold since."""
    [item] = shop.begins()["items"]
    shop.counts_wrong(item, 16)
    shop.sells(socket, 17)

    refused = shop.puts_right(item, fine=False)

    assert refused.status_code == 409
    assert "Count these goods again" in refused.json()["message"]
    assert shop.left(socket) == 1


# --------------------------------------------------------------------------- #
# What it leaves behind
# --------------------------------------------------------------------------- #


def test_every_number_is_kept_for_the_owner(shop, socket):
    [item] = shop.begins()["items"]
    shop.counts(shop.counts(item, 15), 16)
    shop.puts_right(item)

    events = shop.db.execute(
        select(AuditEvent)
        .where(AuditEvent.action.like("spot_check.%"))
        .order_by(AuditEvent.created_at, AuditEvent.action)
    ).scalars().all()

    assert [event.action for event in events] == [
        "spot_check.started",
        "spot_check.counted",
        "spot_check.counted",
        "spot_check.put_right",
    ]
    branch = shop.business.branch.name
    assert events[1].summary == f"Socket counted at {branch}: 15, and the books said 18"
    assert json.loads(events[2].payload_json)["counted"] == "16"


def test_when_it_last_fitted_says_since_when_it_is_gone(shop, socket):
    [item] = shop.begins()["items"]
    shop.counts(item, 18)
    fitted_on = shop.looks()["day"]
    _next_day(shop, 3)
    [item] = shop.begins()["items"]

    missing = shop.counts_wrong(item, 16)

    assert missing["right_before"] == {"day": fitted_on, "by": shop.seller_name}


def test_whoever_counts_is_reminded_and_nobody_else(shop, socket):
    def waiting(headers=None):
        answer = shop.client.get("/api/v1/dashboard", headers=headers or shop.seller)
        assert answer.status_code == 200, answer.text
        return answer.json()["to_count"]

    assert waiting() == []
    [item] = shop.begins()["items"]
    [one] = waiting()
    assert (one["is_started"], one["left"]) == (True, 1)
    assert one["branch_id"] == str(shop.business.branch.id)
    # Once with a number that does not fit is not done yet.
    first = shop.counts(item, 16)
    assert waiting()[0]["left"] == 1
    shop.counts(first, 16)
    assert waiting() == []

    _next_day(shop)
    [one] = waiting()
    assert (one["is_started"], one["left"]) == (False, 5)
    assert waiting(shop.owner) == []
    _next_day(shop, 20)
    assert waiting() == []


def test_it_is_said_in_amharic(shop, socket):
    [item] = shop.begins()["items"]
    shop.counts(item, 16)
    answer = shop.client.post(
        f"{SPOT}/items/{item['id']}/put-right",
        headers={**shop.owner, "Accept-Language": "am"},
    )
    assert answer.json()["message"] == "መጀመሪያ አንድ ጊዜ እንደገና ይቁጠሩ።"
