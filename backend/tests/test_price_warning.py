"""What a shop sells too cheaply since it last bought, and raising prices.

(services/price_warning, docs/price-warning.md)
"""

from __future__ import annotations

import json
from decimal import Decimal

import pytest
from sqlalchemy import select

from app.core.permissions import Permission, RoleName
from app.models import catalogue as catalogue_models
from app.models.catalogue import (
    PriceChange,
    PriceRaise,
    PricingBasis,
    PricingRule,
    PricingScope,
)
from app.models.platform import AuditEvent
from app.services import price_warning, purchasing
from app.services.price_warning import new_price, raised, step_for, verdict
from tests.buying import Buying
from tests.debts import one_clock


@pytest.fixture
def shop(client, business, monkeypatch) -> Buying:
    with one_clock(monkeypatch, price_warning, purchasing, catalogue_models) as clock:
        yield Buying(client, business, clock)


def money(*amounts):
    return [None if one is None else Decimal(one) for one in amounts]


# --------------------------------------------------------------------------- #
# The rules, by themselves
# --------------------------------------------------------------------------- #


@pytest.mark.parametrize(
    ("price", "cost", "priced_at", "kept_at", "said"),
    [
        # Below the cost, always.
        ("2150", "2180", "2050", None, "loss"),
        ("100", "120", None, None, "loss"),
        ("100", "100", "90", None, "loss"),
        # A quarter of what it used to earn is gone, or a little less than that.
        ("2150", "2075", "2050", None, "less"),
        ("2150", "2074.99", "2050", None, None),
        ("200", "110", "100", None, None),
        ("200", "125", "100", None, "less"),
        # It earned nothing much before, or nobody knows what it did.
        ("100", "95", None, None, None),
        ("100", "95", "0", None, None),
        ("100", "80", "90", None, None),
        # Left as it is, it earns what it did then: a quarter of that has to go.
        ("2150", "2100", "2050", "2100", None),
        ("2150", "2112", "2050", "2100", None),
        ("2150", "2113", "2050", "2100", "less"),
        # Left while it still earned something, and now it does not.
        ("2150", "2151", "2050", "2100", "loss"),
        # Left at a loss: only once it is 2% dearer again.
        ("2150", "2180", "2050", "2180", None),
        ("2150", "2223.59", "2050", "2180", None),
        ("2150", "2223.60", "2050", "2180", "loss"),
        # Sold for what it costs, and left so.
        ("100", "100", "100", "100", None),
    ],
)
def test_what_is_too_cheap(price, cost, priced_at, kept_at, said):
    assert verdict(*money(price, cost, priced_at, kept_at)) == said


@pytest.mark.parametrize(
    ("price", "before", "now", "proposed"),
    [
        # As round as the price is now.
        ("2150", "2050", "2180", "2300.00"),
        ("1250", "1150", "1230", "1350.00"),
        ("180", "150", "165", "200.00"),
        ("43", "38", "41", "46.00"),
        ("12.50", "9", "10.50", "14.50"),
        ("899", "700", "790", "1015.00"),
        ("113.50", "80", "95", "135.00"),
        ("12500", "11000", "12000", "13500.00"),
        # No finer than half a birr, unless the price is.
        ("2", "1.50", "1.65", "2.50"),
        ("1.25", "1", "1.10", "1.50"),
        ("0.80", "0.50", "0.60", "1.00"),
        ("7.35", "5", "6", "8.80"),
        # Rounding is never more than the raise itself.
        ("1000", "980", "986", "1005.00"),
        # Always above the cost, and above the price.
        ("100", "99", "100.40", "101.00"),
        ("5", "4.50", "4.65", "5.50"),
    ],
)
def test_a_new_price_earns_the_same_share_again(price, before, now, proposed):
    price, before, now, proposed = money(price, before, now, proposed)
    found = new_price(price, now, now * price / before)
    assert found == proposed
    assert found > max(price, now)


def test_with_nothing_to_go_by_it_is_the_next_price_above_the_cost():
    assert new_price(*money("100", "120", None)) == Decimal("125")
    assert new_price(*money("100", "125", None)) == Decimal("130")
    assert new_price(*money("100", "100", None)) == Decimal("100.50")
    # More than the books can hold is no price.
    assert new_price(*money("999999999999.99", "999999999999.99", None)) is None


@pytest.mark.parametrize(
    ("price", "rate", "found"),
    [
        ("2150", "0.03", "2200.00"),
        ("2150", "0.05", "2250.00"),
        ("100", "0.03", "103.00"),
        ("100", "0.05", "105.00"),
        ("180", "0.05", "190.00"),
        ("45", "0.10", "50.00"),
        ("12", "0.05", "12.50"),
        ("12500", "0.03", "12900.00"),
        ("42000", "0.03", "43000.00"),
        # Too little to change it.
        ("2", "0.03", None),
        ("10", "0.02", None),
    ],
)
def test_so_many_percent_higher(price, rate, found):
    assert raised(Decimal(price), Decimal(rate)) == (Decimal(found) if found else None)


def test_the_shops_own_rounding_is_kept_to():
    # 103 is no price in a shop that rounds to fives; one that is not in
    # fives now stays as fine as it is, and one in hundreds as round.
    assert raised(*money("100", "0.03", "5")) == Decimal("105")
    assert raised(*money("100", "0.02", "5")) is None
    assert raised(*money("43", "0.10", "5")) == Decimal("47")
    assert step_for(*money("2200", "110", "5")) == Decimal("100")


# --------------------------------------------------------------------------- #
# After a purchase
# --------------------------------------------------------------------------- #


def test_buying_dearer_says_what_sells_too_cheaply(shop):
    building = shop.kind("Building")
    cement = shop.has(
        "Cement PPC", cost=2050, price=2150, unit_of_measure="quintal", kind="Building"
    )
    nails = shop.has("Nails", cost=150, price=180)
    supplier = shop.business.add_supplier("Derba")

    answer = shop.buys((cement, 20, 2180), (nails, 5, 150), supplier_id=str(supplier.id))

    [said] = answer["too_low"]
    assert said == {
        "product_id": str(cement.id),
        "variant_id": str(cement.default_variant.id),
        "pack_id": None,
        "name": "Cement PPC",
        "local_name": None,
        "variant_name": None,
        "pack_name": None,
        "units": "1",
        "unit_of_measure": "quintal",
        "category_id": str(building.id),
        "category_name": "Building",
        "reason": "loss",
        "price": "2150.00",
        "cost": "2180.00",
        "with_transport": False,
        "earned": "100.00",
        "proposed": "2300.00",
        "is_doubtful": False,
        "bought_at": answer["purchase"]["received_at"].replace("Z", "+00:00"),
        "purchase": {
            "id": answer["purchase"]["id"],
            "number": answer["purchase"]["number"],
            "supplier": "Derba",
        },
    }
    assert shop.looks()["items"] == [said]
    assert shop.price(cement) == Decimal("2150.00")


def test_goods_that_still_earn_well_are_not_mentioned(shop):
    cover = shop.has("Phone cover", cost=100, price=200)
    sugar = shop.has("Sugar", cost=90, price=100)
    assert shop.too_low((cover, 10, 110), (sugar, 10, 92)) == []
    # Bought for less, neither.
    assert shop.too_low((cover, 10, 80), (sugar, 10, 85)) == []
    assert shop.listed() == []


def test_much_less_is_said_with_what_it_used_to_earn(shop):
    cement = shop.has("Cement", cost=2050, price=2150)
    [said] = shop.too_low((cement, 5, 2100))
    assert (said["reason"], said["earned"], said["proposed"]) == ("less", "100.00", "2200.00")


def test_small_steps_add_up_until_the_price_is_changed(shop):
    cement = shop.has("Cement", cost=2050, price=2150)
    assert shop.too_low((cement, 5, 2060)) == []
    assert shop.too_low((cement, 5, 2070)) == []
    [said] = shop.too_low((cement, 5, 2080))
    assert said["earned"] == "100.00"

    # Whatever way the price is changed, it is held against the cost of now.
    shop.sets(cement, selling_price=2200)
    assert shop.listed() == []
    assert shop.too_low((cement, 5, 2100)) == []
    [said] = shop.too_low((cement, 5, 2115))
    assert said["earned"] == "120.00"


def test_a_corrected_cost_takes_it_off_the_list(shop):
    cement = shop.has("Cement", cost=2050, price=2150)
    [said] = shop.too_low((cement, 5, 2810))
    assert said["cost"] == "2810.00"

    # It was 2,081 on the paper.
    shop.sets(cement, purchase_price=2050)
    assert shop.listed() == []
    # A cost that was typed by hand is no longer that purchase's.
    shop.sets(cement, purchase_price=2200)
    again = shop.item("Cement")
    assert (again["cost"], again["purchase"], again["bought_at"]) == ("2200.00", None, None)


def test_goods_without_a_cost_stand_against_the_first_one(shop):
    rope = shop.has("Rope", price=100)
    assert shop.too_low((rope, 5, 80)) == []
    [said] = shop.too_low((rope, 5, 90))
    assert (said["reason"], said["earned"]) == ("less", "20.00")

    # Nothing is what somebody writes who does not know it.
    wire = shop.has("Wire", cost=0, price=100)
    assert shop.too_low((wire, 5, 80)) == []
    [said] = shop.too_low((wire, 5, 90))
    assert (said["reason"], said["earned"]) == ("less", "20.00")


def test_goods_without_a_price_are_not_too_cheap(shop):
    new = shop.has("New", price=None)
    free = shop.has("Bag", cost=1, price=0)
    assert shop.too_low((new, 5, 90), (free, 5, 2)) == []
    # Its first price is held against what it costs by then.
    shop.sets(new, selling_price=100)
    assert shop.listed() == []
    [said] = shop.too_low((new, 5, 94))
    assert said["earned"] == "10.00"


def test_transport_is_part_of_what_it_costs(shop):
    cement = shop.has("Cement", cost=2050, price=2150)
    [said] = shop.too_low((cement, 10, 2100), transport=800)
    assert (said["cost"], said["with_transport"], said["reason"]) == ("2180.00", True, "loss")
    # The purchase is named although its own price is not the cost shown.
    assert said["purchase"]["number"]


def test_a_shop_that_sets_prices_from_its_rule_is_not_told_twice(shop):
    shop.db.add(
        PricingRule(
            tenant_id=shop.business.tenant.id,
            scope=PricingScope.BUSINESS,
            basis=PricingBasis.MARKUP,
            rate=Decimal("0.10"),
        )
    )
    shop.db.flush()
    cement = shop.has("Cement", cost=2000, price=2100, left=None)
    answer = shop.buys((cement, 5, 2200), reprice_from_cost=True)
    assert answer["repriced_variant_ids"] == [str(cement.default_variant.id)]
    assert answer["too_low"] == []
    assert shop.price(cement) == Decimal("2420.00")


def test_the_same_purchase_sent_twice_says_the_same(shop):
    cement = shop.has("Cement", cost=2050, price=2150)
    first = shop.buys((cement, 5, 2180), idempotency_key="one")
    again = shop.buys((cement, 5, 2180), idempotency_key="one")
    assert again["too_low"] == first["too_low"] != []


# --------------------------------------------------------------------------- #
# Packs
# --------------------------------------------------------------------------- #


def test_a_carton_with_its_own_price_is_looked_at_by_itself(shop):
    soap = shop.has("Soap", cost=40, price=50, packs=[("Carton", 24, 1100), ("Six", 6, None)])
    said = shop.too_low((soap, 2, 1040, "Carton"))
    # A piece went from 40 to 43.33: a third of its 10 birr. A carton from 960
    # to the 1,040 it was bought for, and not to 24 rounded pieces.
    assert [(shop.said(one), one["reason"], one["cost"], one["proposed"]) for one in said] == [
        ("Soap, Carton", "less", "1040.00", "1200.00"),
        ("Soap", "less", "43.33", "54.00"),
    ]
    assert said[0]["units"] == "24.000"
    assert said[0]["earned"] == "140.00"
    assert said[0]["purchase"] == said[1]["purchase"] != None  # noqa: E711


def test_a_carton_costs_its_pieces_when_those_were_bought_last(shop):
    soap = shop.has("Soap", cost=40, price=70, packs=[("Carton", 24, 1100)])
    shop.buys((soap, 2, 1000, "Carton"))
    [said] = shop.too_low((soap, 10, 45))
    assert (shop.said(said), said["cost"]) == ("Soap, Carton", "1080.00")
    # And with the transport of all its pieces.
    [said] = shop.too_low((soap, 1, 1000, "Carton"), transport=72)
    assert (said["cost"], said["with_transport"]) == ("1072.00", True)


def test_a_pack_of_another_size_counts_as_priced_anew(shop):
    soap = shop.has("Soap", cost=40, price=60, packs=[("Carton", 24, 1100)])
    shop.buys((soap, 24, 44))
    assert shop.listed() == ["Soap, Carton"]
    carton = shop.pack(soap, "Carton")
    pack = {"id": str(carton.id), "name": "Carton", "units": "22", "selling_price": "1100"}
    shop.ask(
        "PATCH", f"/api/v1/variants/{soap.default_variant.id}", json={"packs": [pack]}
    )
    assert shop.listed() == []


def test_saving_a_product_as_it_was_settles_nothing(shop):
    soap = shop.has("Soap", cost=40, price=60, packs=[("Carton", 24, 1100)])
    shop.buys((soap, 24, 44))
    carton = shop.pack(soap, "Carton")
    pack = {"id": str(carton.id), "name": "Carton", "units": "24", "selling_price": "1100.00"}
    shop.ask(
        "PATCH",
        f"/api/v1/variants/{soap.default_variant.id}",
        json={"packs": [pack], "selling_price": "60"},
    )
    assert shop.listed() == ["Soap, Carton"]


# --------------------------------------------------------------------------- #
# What to propose when nobody knows what it used to earn
# --------------------------------------------------------------------------- #


def _always_at_a_loss(shop, name="Oil", **more):
    """Sold below its cost all along, so it never earned a share."""
    return shop.has(name, cost=1000, price=900, **more)


def test_the_price_rule_says_it_first(shop):
    oil = _always_at_a_loss(shop, kind="Food")
    for number in range(3):
        shop.has(f"Other {number}", cost=100, price=150, kind="Food")
    shop.db.add(
        PricingRule(
            tenant_id=shop.business.tenant.id,
            scope=PricingScope.BUSINESS,
            basis=PricingBasis.MARKUP,
            rate=Decimal("0.20"),
        )
    )
    shop.db.flush()
    [said] = shop.too_low((oil, 5, 1000))
    assert (said["earned"], said["proposed"]) == (None, "1200.00")


def test_then_what_goods_of_its_kind_mostly_earn(shop):
    oil = _always_at_a_loss(shop, kind="Food")
    for number, price in enumerate((105, 110, 160)):
        shop.has(f"Food {number}", cost=100, price=price, kind="Food")
    for number in range(5):
        shop.has(f"Paint {number}", cost=100, price=150, kind="Paint")
    [said] = shop.too_low((oil, 5, 1000))
    assert said["proposed"] == "1100.00"

    # A kind with too few of them to say: what goods earn in all of the shop.
    lamp = _always_at_a_loss(shop, "Lamp", kind="Lamps")
    [said] = shop.too_low((lamp, 5, 1000))
    assert said["proposed"] == "1500.00"


def test_and_else_the_next_price_above_the_cost(shop):
    oil = _always_at_a_loss(shop)
    [said] = shop.too_low((oil, 5, 1010))
    assert said["proposed"] == "1020.00"


def test_a_cost_that_doubled_may_be_a_slip_of_the_finger(shop):
    # A carton's price, typed for a piece.
    soap = shop.has("Soap", cost=40, price=50)
    [said] = shop.too_low((soap, 24, 1000))
    assert said["is_doubtful"] is True
    [said] = shop.too_low((soap, 24, "79.99"))
    assert said["is_doubtful"] is False
    [said] = shop.too_low((soap, 24, 80))
    assert said["is_doubtful"] is True


# --------------------------------------------------------------------------- #
# The list
# --------------------------------------------------------------------------- #


def test_the_most_to_lose_comes_first(shop):
    a = shop.has("A few left", cost=100, price=120, left=2)
    b = shop.has("Many left", cost=100, price=120, left=500)
    c = shop.has("Less, and very many", cost=100, price=140, left=9000)
    d = shop.has("Same as A few", cost=100, price=120, left=2)
    shop.buys((a, 1, 125), (b, 1, 125), (c, 1, 120), (d, 1, 125))
    assert shop.listed() == ["Many left", "A few left", "Same as A few", "Less, and very many"]


def test_what_is_sold_out_waits_until_it_is_bought_again(shop):
    cement = shop.has("Cement", cost=2050, price=2150)
    delivery = shop.has("Delivery", cost=100, price=120, track_stock=False, left=None)
    shop.buys((cement, 10, 2180), (delivery, 1, 130))
    shop.sold_out(cement)
    # Bought only lately, it will be bought again.
    assert shop.listed() == ["Cement", "Delivery"]
    shop.clock.on(days=31)
    assert shop.listed() == ["Delivery"]
    assert shop.too_low((cement, 1, 2180))[0]["name"] == "Cement"
    assert shop.listed() == ["Cement", "Delivery"]


def test_goods_taken_off_the_list_are_gone_from_this_one(shop):
    cement = shop.has("Cement", cost=2050, price=2150)
    shop.buys((cement, 10, 2180))
    cement.is_active = False
    shop.db.flush()
    assert shop.listed() == []


def test_home_says_how_many_wait(shop):
    a, b, c = (shop.has(name, cost=100, price=140) for name in "ABC")
    assert shop.ask("GET", "/api/v1/dashboard")["prices"] == {"loss": 0, "less": 0}
    shop.buys((a, 1, 150), (b, 1, 120), (c, 1, 125))
    assert shop.ask("GET", "/api/v1/dashboard")["prices"] == {"loss": 1, "less": 2}


# --------------------------------------------------------------------------- #
# Correcting a cost
# --------------------------------------------------------------------------- #


def test_a_slip_is_corrected_in_the_number_on_the_list(shop):
    cement = shop.has("Cement", cost=2050, price=2150)
    [said] = shop.too_low((cement, 20, 21800))
    assert (said["cost"], said["is_doubtful"]) == ("21800.00", True)

    answer = shop.corrects(said, 2180)
    now = shop.item("Cement")
    # Dearer than it sells for, even so: the answer says it at once.
    assert (answer["cost"], answer["too_low"]) == ("2180.00", [now])
    assert (now["cost"], now["proposed"], now["is_doubtful"]) == ("2180.00", "2300.00", False)
    # That number stands on no purchase, and profit is reckoned from it.
    assert now["purchase"] is None
    assert cement.default_variant.average_cost == Decimal("2180")

    assert shop.corrects(said, 2050)["too_low"] == []
    assert shop.listed() == []
    trail = shop.db.execute(
        select(AuditEvent.summary)
        .where(AuditEvent.action == "product.cost_corrected")
        .order_by(AuditEvent.created_at)
    ).scalars()
    assert list(trail) == [
        "Cost of Cement corrected from 21800.00 to 2180.00",
        "Cost of Cement corrected from 2180.00 to 2050.00",
    ]


def test_a_carton_is_corrected_as_a_carton(shop):
    soap = shop.has("Soap", cost="35.83", price=45, packs=[("Carton", 24, 960)])
    said = {shop.said(one): one for one in shop.too_low((soap, 10, 9250, "Carton"))}
    assert (said["Soap"]["cost"], said["Soap, Carton"]["cost"]) == ("385.42", "9250.00")
    salt = shop.has("Salt", cost=10, price=12)
    shop.too_low((salt, 10, 12))
    answer = shop.corrects(said["Soap, Carton"], 925)
    # The pieces hang on the same number; the salt has nothing to do with it.
    assert [shop.said(one) for one in answer["too_low"]] == ["Soap, Carton", "Soap"]
    # To the cent what was paid, and not 24 rounded pieces.
    assert (shop.item("Soap, Carton")["cost"], shop.item("Soap")["cost"]) == ("925.00", "38.54")


def test_the_transport_is_part_of_the_number_that_is_corrected(shop):
    cement = shop.has("Cement", cost=2050, price=2150)
    [said] = shop.too_low((cement, 10, 21000), transport=800)
    assert (said["cost"], said["with_transport"]) == ("21080.00", True)
    shop.corrects(said, 2180)
    now = shop.item("Cement")
    assert (now["cost"], now["with_transport"]) == ("2180.00", True)
    assert cement.default_variant.purchase_price == Decimal("2100.00")

    # 800 for each, where it was 800 for all: the slip was in the transport.
    [said] = shop.too_low((cement, 10, 100), transport=80000)
    assert said["cost"] == "8100.00"
    shop.corrects(said, 2180)
    now = shop.item("Cement")
    assert (now["cost"], now["with_transport"]) == ("2180.00", False)


def test_a_price_does_not_stand_against_the_slip(shop):
    """The first cost of all was wrong, and is not what it is held against."""
    rope = shop.has("Rope", price=100, packs=[("Roll", 10, 900)])
    said = {shop.said(one): one for one in shop.too_low((rope, 5, 800))}
    shop.corrects(said["Rope"], 80)
    assert shop.listed() == []
    assert [shop.said(one) for one in shop.too_low((rope, 5, 85))] == ["Rope, Roll", "Rope"]
    # Left as it is because of a slip: that is forgotten with it.
    [said] = [one for one in shop.too_low((rope, 5, 850)) if one["pack_id"] is None]
    shop.leaves(said)
    shop.corrects(said, 85)
    assert "Rope" in shop.listed()


def test_a_cost_is_corrected_by_who_may_change_prices(shop):
    cement = shop.has("Cement", cost=2050, price=2150)
    [said] = shop.too_low((cement, 20, 21800))
    shop.corrects(said, 2180, shop.person(RoleName.SALESPERSON), says=403)
    shop.corrects(said, 0, says=422)
    cement.is_active = False
    shop.db.flush()
    gone = shop.corrects(said, 2180, says=404)
    assert gone["message"] == "This is no longer among your goods."


# --------------------------------------------------------------------------- #
# Leaving it
# --------------------------------------------------------------------------- #


def test_left_as_it_is_nothing_is_said_until_it_costs_more(shop):
    bread = shop.has("Bread", cost=10, price=12, left=100)
    [said] = shop.too_low((bread, 50, 13))
    assert shop.leaves(said)["before"] is None
    assert shop.listed() == []
    assert shop.too_low((bread, 50, 13)) == []
    assert shop.too_low((bread, 50, "13.20")) == []
    assert len(shop.too_low((bread, 50, "13.26"))) == 1


def test_leaving_it_can_be_undone(shop):
    bread = shop.has("Bread", cost=10, price=12)
    [said] = shop.too_low((bread, 50, 13))
    before = shop.leaves(said)["before"]
    shop.leaves(said, cost=before)
    assert shop.listed() == ["Bread"]
    trail = shop.db.execute(
        select(AuditEvent.summary)
        .where(AuditEvent.action == "product.price_left")
        .order_by(AuditEvent.created_at)
    ).scalars()
    assert list(trail) == [
        "Price of Bread left at 12.00, which costs 13.00",
        "Price of Bread looked at again",
    ]


def test_a_purchase_made_meanwhile_is_still_news(shop):
    """Left at the cost on the screen, and not at one nobody has seen yet."""
    bread = shop.has("Bread", cost=10, price=12)
    [said] = shop.too_low((bread, 50, 13))
    shop.buys((bread, 50, 15))
    shop.leaves(said)
    assert shop.item("Bread")["cost"] == "15.00"
    # Nor at more than it ever cost.
    shop.leaves(said, cost="999")
    assert len(shop.too_low((bread, 50, "15.40"))) == 1


def test_a_new_price_ends_the_leaving(shop):
    bread = shop.has("Bread", cost=10, price=12)
    [said] = shop.too_low((bread, 50, 13))
    shop.leaves(said)
    shop.sets(bread, selling_price="12.50")
    assert shop.listed() == ["Bread"]


# --------------------------------------------------------------------------- #
# Raising prices
# --------------------------------------------------------------------------- #


def test_one_tap_raises_one_price(shop):
    cement = shop.has("Cement", cost=2050, price=2150)
    [said] = shop.too_low((cement, 5, 2180))
    done = shop.raises((said, said["proposed"]))
    assert done["prices"] == [
        {"variant_id": said["variant_id"], "pack_id": None, "price": "2300.00"}
    ]
    assert done["skipped"] == []
    assert shop.price(cement) == Decimal("2300.00")
    assert shop.listed() == []
    # Kept as every change is, for sales made on a phone without a connection.
    [change] = shop.db.execute(select(PriceChange)).scalars()
    assert (change.old_price, change.new_price) == tuple(money("2150.00", "2300.00"))
    summary = shop.db.execute(
        select(AuditEvent.summary).where(AuditEvent.action == "product.price_changed")
    ).scalar_one()
    assert summary == "Price of Cement changed from 2150.00 to 2300.00"


def test_many_are_raised_at_once_a_carton_too(shop):
    soap = shop.has("Soap", cost=40, price=50, packs=[("Carton", 24, 1100)])
    nails = shop.has("Nails", cost=150, price=180)
    said = shop.too_low((soap, 2, 1040, "Carton"), (nails, 5, 165))
    done = shop.raises(*[(one, one["proposed"]) for one in said])
    assert len(done["prices"]) == 3
    assert shop.price(soap) == Decimal("54.00")
    assert shop.pack(soap, "Carton").selling_price == Decimal("1200.00")
    assert shop.price(nails) == Decimal("200.00")
    event = shop.db.execute(
        select(AuditEvent).where(AuditEvent.action == "product.prices_raised")
    ).scalar_one()
    assert event.summary == "3 prices raised"
    assert json.loads(event.payload_json) == {"scope": "picked", "count": 3, "left_out": 0}


def test_a_price_somebody_else_changed_stays_as_they_made_it(shop):
    cement = shop.has("Cement", cost=2050, price=2150, local_name="ሲሚንቶ")
    nails = shop.has("Nails", cost=150, price=180)
    said = shop.too_low((cement, 5, 2180), (nails, 5, 165))
    shop.sets(cement, selling_price=2400)
    done = shop.raises(*[(one, one["proposed"]) for one in said])
    assert [one["price"] for one in done["prices"]] == ["200.00"]
    assert done["skipped"] == [
        {
            "variant_id": str(cement.default_variant.id),
            "pack_id": None,
            "name": "Cement",
            "local_name": "ሲሚንቶ",
            "variant_name": None,
            "pack_name": None,
            "price": "2400.00",
        }
    ]
    assert shop.price(cement) == Decimal("2400.00")


def test_when_every_price_was_changed_there_is_no_raise(shop):
    cement = shop.has("Cement", cost=2050, price=2150)
    done = shop.raises((cement, 2300, 2100))
    assert (done["id"], done["prices"], len(done["skipped"])) == (None, [], 1)
    assert shop.looks()["raises"] == []


def test_goods_that_are_gone_are_left_out_without_a_name(shop):
    soap = shop.has("Soap", cost=40, price=60, packs=[("Carton", 24, 1100)])
    [said] = shop.too_low((soap, 24, 44))
    shop.ask("PATCH", f"/api/v1/variants/{soap.default_variant.id}", json={"packs": []})
    done = shop.raises((said, 1300))
    assert done["prices"] == []
    assert (done["skipped"][0]["name"], done["skipped"][0]["price"]) == (None, None)


def test_a_phone_that_did_not_hear_the_answer_raises_once(shop):
    cement = shop.has("Cement", cost=2050, price=2150)
    nails = shop.has("Nails", cost=150, price=180)
    said = [(cement, 2300), (nails, 200, 175)]
    first = shop.raises(*said, idempotency_key="same")
    again = shop.raises((cement, 2300, 2150), said[1], idempotency_key="same")
    assert again == first
    assert (len(again["prices"]), len(again["skipped"])) == (1, 1)
    assert len(list(shop.db.execute(select(PriceRaise)).scalars())) == 1


@pytest.mark.parametrize(
    ("lines", "message"),
    [
        ([], "Choose at least one price."),
        ([(2150,)], "The new price must be higher than the price now."),
        ([(2100,)], "The new price must be higher than the price now."),
        ([(2300,), (2400,)], "The same price is in the list twice."),
        ([(2300,)] * 3001, "Raise at most 3,000 prices at a time."),
    ],
)
def test_what_is_no_raise_is_refused(shop, lines, message):
    cement = shop.has("Cement", cost=2050, price=2150)
    refused = shop.raises(*[(cement, *line) for line in lines], says=422)
    assert refused["message"] == message
    assert shop.price(cement) == Decimal("2150.00")


def test_a_price_is_more_than_nothing_and_has_two_decimals(shop):
    cement = shop.has("Cement", cost=2050, price=2150)
    for to in ("0", "-5", "2300.005", "NaN", "1" + "0" * 13):
        shop.raises((cement, to), says=422)


# --------------------------------------------------------------------------- #
# Putting them back
# --------------------------------------------------------------------------- #


def test_a_raise_can_be_put_back(shop):
    soap = shop.has("Soap", cost=40, price=50, packs=[("Carton", 24, 1100)])
    said = shop.too_low((soap, 2, 1040, "Carton"))
    shop.leaves(said[1])
    done = shop.raises(*[(one, one["proposed"]) for one in said])
    assert shop.listed() == []

    back = shop.puts_back(done["id"])

    assert sorted(one["price"] for one in back["prices"]) == ["1100.00", "50.00"]
    assert back["skipped"] == []
    assert shop.price(soap) == Decimal("50.00")
    # As it was before: the carton is on the list, and the piece was left.
    assert shop.listed() == ["Soap, Carton"]
    assert shop.looks()["raises"] == []
    # Asked twice, it says the same and does nothing.
    assert shop.puts_back(done["id"])["prices"] == back["prices"]


def test_a_price_changed_again_since_is_not_put_back(shop):
    a = shop.has("A", cost=100, price=120)
    b = shop.has("B", cost=100, price=120)
    done = shop.raises((a, 130), (b, 130))
    shop.sets(b, selling_price=140)
    back = shop.puts_back(done["id"])
    assert [(one["variant_id"], one["price"]) for one in back["prices"]] == [
        (str(a.default_variant.id), "120.00")
    ]
    assert [(one["name"], one["price"]) for one in back["skipped"]] == [("B", "140.00")]
    assert shop.price(b) == Decimal("140.00")


def test_after_a_week_it_is_too_late(shop):
    a = shop.has("A", cost=100, price=120)
    done = shop.raises((a, 130))
    shop.clock.on(days=7)
    assert shop.looks()["raises"] == []
    refused = shop.puts_back(done["id"], says=409)
    assert "more than 7 days ago" in refused["message"]
    assert shop.price(a) == Decimal("130.00")


def test_the_last_raises_say_who_when_and_what(shop):
    paint = shop.kind("Paint")
    shop.has("White", cost=100, price=120, kind="Paint", local_name="ነጭ")
    shop.has("Blue", cost=100, price=200, kind="Paint")
    listed = shop.list_of(scope="kind", category_id=paint.id, rate="0.05")
    shop.raises(
        *[(one, one["to"]) for one in listed["lines"]],
        scope="kind",
        category_id=str(paint.id),
        rate="0.05",
    )
    [alone] = [one for one in shop.list_of()["lines"] if one["name"] == "White"]
    shop.raises((alone, 150))

    last, before = shop.looks()["raises"]
    assert last["only"] == {
        "name": "White",
        "local_name": "ነጭ",
        "variant_name": None,
        "pack_name": None,
        "from": "125.00",
        "to": "150.00",
    }
    assert (last["scope"], last["count"], last["name"], last["rate"]) == ("picked", 1, None, None)
    assert (before["scope"], before["count"], before["name"]) == ("kind", 2, "Paint")
    assert (before["rate"], before["only"]) == ("0.05", None)
    assert before["by"] == shop.business.owner.full_name
    assert last["made_at"] > before["made_at"]


def test_a_raise_of_a_pack_that_is_gone_is_not_listed(shop):
    soap = shop.has("Soap", cost=40, price=60, packs=[("Carton", 24, 1100)])
    [carton] = [one for one in shop.list_of()["lines"] if one["pack_name"]]
    shop.raises((carton, 1200))
    assert shop.looks()["raises"][0]["only"]["pack_name"] == "Carton"
    shop.ask("PATCH", f"/api/v1/variants/{soap.default_variant.id}", json={"packs": []})
    assert shop.looks()["raises"] == []


def test_only_the_last_five_are_listed(shop):
    goods = [shop.has(f"Goods {number}", cost=100, price=120) for number in range(7)]
    for one in goods:
        shop.raises((one, 130))
    assert [one["only"]["name"] for one in shop.looks()["raises"]] == [
        "Goods 6", "Goods 5", "Goods 4", "Goods 3", "Goods 2",
    ]  # fmt: skip


# --------------------------------------------------------------------------- #
# A whole kind of goods
# --------------------------------------------------------------------------- #


def test_the_kinds_that_became_dearer_come_first(shop):
    shop.has("Pen", cost=10, price=15, kind="Books")
    shop.has("Book", cost=30, price=45, kind="Books")
    cement = shop.has("Cement", cost=2050, price=2150, kind="Building")
    shop.has("Soap", cost=40, price=50, packs=[("Carton", 24, 1100)])
    shop.has("No price", kind="Empty")
    shop.buys((cement, 5, 2060))
    assert [
        (one["scope"], one["name"], one["goods"], one["dearer"]) for one in shop.kinds()
    ] == [
        ("kind", "Building", 1, 1),
        ("kind", "Books", 2, 0),
        # A carton and its pieces are one of the goods.
        ("no_kind", None, 1, 0),
        ("all", None, 4, 1),
    ]


def test_a_shop_without_kinds_has_only_all_of_it(shop):
    assert shop.kinds() == []
    shop.has("Soap", cost=40, price=50)
    assert [one["scope"] for one in shop.kinds()] == ["all"]


def test_a_kind_starts_with_how_much_dearer_it_became(shop):
    building = shop.kind("Building")
    goods = {
        name: shop.has(name, cost=cost, price=price, kind="Building")
        for name, cost, price in [
            ("Cement", 2000, 2150),
            ("Nails", 150, 180),
            ("Paint", 1500, 1850),
            ("Screw", "0.50", "0.80"),
        ]
    }
    shop.has("Bread", cost=10, price=12, kind="Food")
    # Dearer by 4%, 6% and 20%: mostly by 6%.
    shop.buys((goods["Cement"], 5, 2080), (goods["Nails"], 5, 159), (goods["Paint"], 5, 1800))

    listed = shop.list_of(scope="kind", category_id=building.id)

    assert (listed["name"], listed["goods"], listed["dearer"]) == ("Building", 4, 3)
    assert (listed["rate"], listed["rise"]) == ("0.06", "0.060")
    assert [(one["name"], one["price"], one["to"]) for one in listed["lines"]] == [
        ("Cement", "2150.00", "2300.00"),
        ("Nails", "180.00", "190.00"),
        ("Paint", "1850.00", "1950.00"),
        # Too little to change it.
        ("Screw", "0.80", None),
    ]
    assert [one["is_dearer"] for one in listed["lines"]] == [True, True, True, False]


def test_where_nothing_became_dearer_it_starts_with_five_percent(shop):
    shop.has("Bread", cost=10, price=12)
    listed = shop.list_of(scope="all")
    assert (listed["rate"], listed["rise"], listed["dearer"]) == ("0.05", None, 0)
    assert (listed["name"], listed["category_id"]) == (None, None)


def test_goods_of_no_kind_can_be_raised_too(shop):
    shop.has("Bread", cost=10, price=12, kind="Food")
    shop.has("Soap", cost=40, price=50, packs=[("Carton", 24, 1100), ("Six", 6, None)])
    listed = shop.list_of(scope="no_kind", rate="0.1")
    assert [(shop.said(one), one["to"]) for one in listed["lines"]] == [
        ("Soap", "55.00"),
        ("Soap, Carton", "1200.00"),
    ]
    assert (listed["goods"], listed["rate"]) == (1, "0.1")


def test_a_price_changed_today_is_marked(shop):
    a = shop.has("A", cost=100, price=120)
    shop.has("B", cost=100, price=120)
    shop.sets(a, selling_price=130)
    assert [one["just_changed"] for one in shop.list_of()["lines"]] == [True, False]
    shop.clock.on(hours=24)
    assert [one["just_changed"] for one in shop.list_of()["lines"]] == [False, False]


def test_a_price_that_was_put_back_today_was_not_changed(shop):
    """What was tried and taken back is raised again without ticking it."""
    a = shop.has("A", cost=100, price=120)
    done = shop.raises((a, 130))
    assert [one["just_changed"] for one in shop.list_of()["lines"]] == [True]
    shop.clock.on(minutes=5)
    shop.puts_back(done["id"])
    assert [one["just_changed"] for one in shop.list_of()["lines"]] == [False]
    # Up, down and up again: it is not what it was a day ago.
    shop.clock.on(minutes=5)
    shop.raises((a, 125))
    assert [one["just_changed"] for one in shop.list_of()["lines"]] == [True]


def test_raising_a_kind_is_kept_with_its_kind(shop):
    food = shop.kind("Food")
    bread = shop.has("Bread", cost=10, price=12, kind="Food")
    done = shop.raises((bread, 13), scope="kind", category_id=str(food.id), rate="0.05")
    made = shop.db.execute(select(PriceRaise)).scalar_one()
    assert str(made.id) == done["id"]
    assert (str(made.scope), made.category_id, made.rate) == ("kind", food.id, Decimal("0.05"))


# --------------------------------------------------------------------------- #
# Who
# --------------------------------------------------------------------------- #


def test_whoever_sells_sees_nothing_of_it(shop):
    cement = shop.has("Cement", cost=2050, price=2150)
    [said] = shop.too_low((cement, 5, 2180))
    for role in (RoleName.SALESPERSON, RoleName.STOCK_USER):
        them = shop.person(role)
        shop.looks(them, says=403)
        shop.kinds(them, says=403)
        shop.list_of(them, says=403)
        shop.raises((said, 2300), headers=them, says=403)
        shop.leaves(said, them, says=403)
        assert "prices" not in shop.ask("GET", "/api/v1/dashboard", them)
    assert shop.price(cement) == Decimal("2150.00")


def test_a_manager_sees_and_raises(shop):
    cement = shop.has("Cement", cost=2050, price=2150)
    manager = shop.person(RoleName.MANAGER)
    [said] = shop.too_low((cement, 5, 2180), headers=manager)
    done = shop.raises((said, 2300), headers=manager)
    assert shop.looks(manager)["raises"][0]["by"] == "Manager User"
    shop.puts_back(done["id"], manager)
    assert shop.looks(manager)["may_change"] is True


def test_somebody_who_may_only_look_is_not_reminded(shop):
    cement = shop.has("Cement", cost=2050, price=2150)
    user, _ = shop.business.add_user(RoleName.MANAGER)
    membership = next(one for one in user.memberships if one.tenant_id == shop.business.tenant.id)
    shop.business.grant(membership, Permission.PRODUCT_MANAGE, granted=False)
    them = shop.business.headers(user)
    assert shop.too_low((cement, 5, 2180), headers=them) == []
    seen = shop.looks(them)
    assert (len(seen["items"]), seen["may_change"]) == (1, False)
    assert "prices" not in shop.ask("GET", "/api/v1/dashboard", them)
    shop.raises((seen["items"][0], 2300), headers=them, says=403)


def test_the_purchase_is_named_only_to_who_may_open_it(shop):
    cement = shop.has("Cement", cost=2050, price=2150)
    other, _ = shop.business.add_branch("Merkato")
    shop.buys((cement, 5, 2180), branch_id=str(other.id))
    here = shop.person(RoleName.MANAGER, branches=[shop.business.branch])
    assert shop.item("Cement")["purchase"]["number"]
    said = shop.item("Cement", here)
    assert (said["purchase"], bool(said["bought_at"])) == (None, True)


def test_a_shop_that_may_only_read_can_look_and_not_raise(shop):
    from app.models.platform import TenantStatus

    cement = shop.has("Cement", cost=2050, price=2150)
    [said] = shop.too_low((cement, 5, 2180))
    shop.business.tenant.status = TenantStatus.RESTRICTED
    shop.db.flush()
    seen = shop.looks()
    assert (len(seen["items"]), seen["may_change"]) == (1, False)
    shop.raises((said, 2300), says=402)


def test_another_shops_goods_are_not_there(shop, other_business):
    theirs = other_business.add_product("Theirs", selling_price="100", purchase_price="150")
    kind = other_business.db.execute(
        select(catalogue_models.Category).where(
            catalogue_models.Category.tenant_id == other_business.tenant.id
        )
    ).scalars().first()
    done = shop.raises((theirs, 200))
    assert (done["prices"], done["skipped"][0]["name"]) == ([], None)
    assert theirs.default_variant.selling_price == Decimal("100.00")
    assert shop.listed() == []
    item = {
        "variant_id": str(theirs.default_variant.id), "pack_id": None, "cost": "150",
    }  # fmt: skip
    shop.leaves(item, says=404)
    if kind is not None:
        shop.list_of(scope="kind", category_id=kind.id, says=404)
    # Nor their raises.
    made = shop.client.post(
        "/api/v1/prices/raise",
        headers=other_business.headers(),
        json={
            "lines": [
                {"variant_id": str(theirs.default_variant.id), "price": "100", "to": "160"}
            ]
        },
    ).json()
    shop.puts_back(made["id"], says=404)
    assert shop.looks()["raises"] == []


def test_a_pack_of_other_goods_is_not_raised(shop):
    soap = shop.has("Soap", cost=40, price=50, packs=[("Carton", 24, 1100)])
    nails = shop.has("Nails", cost=150, price=180)
    line = {
        "variant_id": str(nails.default_variant.id),
        "pack_id": str(shop.pack(soap, "Carton").id),
        "price": "1100",
    }
    assert shop.raises((line, 1300))["prices"] == []
    assert shop.pack(soap, "Carton").selling_price == Decimal("1100.00")


# --------------------------------------------------------------------------- #
# A large shop
# --------------------------------------------------------------------------- #


def test_the_list_takes_as_many_questions_for_ten_as_for_one(shop, counted):
    def dearer(number, name):
        goods = [shop.has(f"{name} {n}", cost=100, price=120) for n in range(number)]
        shop.buys(*[(one, 1, 125) for one in goods])

    dearer(1, "One")
    counter = counted()
    assert len(shop.listed()) == 1
    for_one = counter.total
    counter.statements.clear()
    dearer(10, "Ten")
    counter.statements.clear()
    assert len(shop.listed()) == 11
    assert counter.total == for_one


def test_raising_three_hundred_prices_is_a_handful_of_questions(shop, counted):
    goods = [shop.has(f"Goods {n:03}", cost=100, price=120, left=None) for n in range(300)]
    listed = shop.list_of(rate="0.1")
    assert len(listed["lines"]) == 300
    counter = counted()
    done = shop.raises(*[(one, one["to"]) for one in listed["lines"]], scope="all", rate="0.1")
    assert len(done["prices"]) == 300
    assert counter.matching("SELECT product_") + counter.matching("SELECT price_") < 12
    assert shop.price(goods[299]) == Decimal("130.00")
