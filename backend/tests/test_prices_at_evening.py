"""What the evening's answer says of goods that sell for less than they cost.

(services/day_answer, services/price_warning, docs/price-warning.md)
"""

from __future__ import annotations

from datetime import timedelta

import pytest

from app.core.permissions import Permission, RoleName
from app.models import catalogue as catalogue_models
from app.services import price_warning, purchasing
from app.services.day_answer import Kind, Place, State
from tests.buying import Buying
from tests.evenings import Evening, evening_clock, plain


class Night:
    """A shop in the evening that bought during the day."""

    def __init__(self, client, business, clock) -> None:
        self.shop = Evening(client, business, clock)
        self.buying = Buying(client, business, clock)
        self.clock = clock
        self.cement = self.buying.has(
            "Cement PPC", cost=2050, price=2150, local_name="ሲሚንቶ", unit_of_measure="quintal"
        )
        self.nails = self.buying.has("Nails", cost=150, price=180)
        self.paint = self.buying.has("Paint", cost=1500, price=1850)
        self.shop.at(16)

    def lines(self, language="en", **more):
        """What is said of prices."""
        return [
            line for line in self.shop.answer(language, **more).lines if line.place == Place.PRICES
        ]

    def says(self, language="en", **more) -> list[str]:
        return [line.text for line in self.lines(language, **more)]


@pytest.fixture
def night(client, business, monkeypatch) -> Night:
    with evening_clock(monkeypatch) as clock:
        for module in (price_warning, purchasing, catalogue_models):
            monkeypatch.setattr(module, "utcnow", clock)
        yield Night(client, business, clock)


def test_goods_bought_above_their_price_are_something_to_look_at(night):
    night.buying.buys((night.cement, 5, 2180), (night.nails, 5, 170))
    night.shop.at(20)

    answer = night.shop.answer()

    assert answer.state == State.LOOK
    [line] = night.lines()
    # The nails still earn something, and what cement costs is not written.
    assert (line.kind, line.text) == (
        Kind.LOOK,
        "Cement PPC sells for less than you now pay for it.",
    )
    assert "2,180" not in " ".join(one.text for one in answer.lines[:4])
    assert night.says("am") == ["ሲሚንቶ አሁን ከሚገዙበት ባነሰ ዋጋ ይሸጣል።"]


def test_several_are_one_line_with_the_most_to_lose_first(night):
    night.buying.buys((night.cement, 5, 2180), (night.nails, 5, 190), (night.paint, 1, 1900))
    assert night.says() == [
        "3 goods sell for less than you now pay for them: Paint, Cement PPC, Nails."
    ]
    assert night.says("am") == [
        "3 ዕቃዎች አሁን ከሚገዙበት ባነሰ ዋጋ ይሸጣሉ፦ Paint፣ ሲሚንቶ፣ Nails።"
    ]


def test_a_carton_and_its_pieces_are_one_of_the_goods(night):
    soap = night.buying.has("Soap", cost=40, price=50, packs=[("Carton", 24, 1100)])
    night.buying.buys((soap, 2, 1300, "Carton"))
    assert night.says() == ["Soap sells for less than you now pay for it."]


def test_once_the_price_is_right_nothing_is_said(night):
    [said] = night.buying.too_low((night.cement, 5, 2180))
    night.buying.raises((said, said["proposed"]))
    assert night.says() == []


def test_nor_of_goods_that_are_left_so_or_sell_for_what_they_cost(night):
    said = night.buying.too_low((night.cement, 5, 2180), (night.nails, 5, 180))
    [cement] = [one for one in said if one["name"] == "Cement PPC"]
    night.buying.leaves(cement)
    assert night.says() == []


def test_only_of_that_day_or_since_the_last_message(night):
    abebe = night.shop.connects()
    night.shop.at(20)
    night.shop.passes()
    night.shop.at(20, 30)
    night.buying.buys((night.cement, 5, 2180))

    # On the next day: bought after the message, so nobody was told yet.
    night.shop.at(12, days=1)
    assert night.says() == []
    night.shop.at(20)
    night.shop.passes()
    assert "Cement PPC sells for less than you now pay for it." in plain(abebe.reads[-1])

    # And after that it was said.
    night.shop.at(20, days=1)
    night.shop.passes()
    assert "Cement PPC" not in plain(abebe.reads[-1])
    # Whoever looks at that day again still finds it, until it is put right.
    assert night.says(day=night.clock.day - timedelta(days=2)) == [
        "Cement PPC sells for less than you now pay for it."
    ]


def test_who_may_not_see_costs_is_not_told(night):
    night.buying.buys((night.cement, 5, 2180))
    _, ctx = night.shop.business.add_user(RoleName.MANAGER)
    assert len(night.lines(ctx=ctx)) == 1
    ctx.permissions = frozenset(ctx.permissions) - {Permission.COST_VIEW}
    assert night.lines(ctx=ctx) == []


def test_nor_who_looks_after_another_branch(night):
    merkato, _ = night.shop.business.add_branch("Merkato")
    night.buying.buys((night.cement, 5, 2180), branch_id=str(merkato.id))
    _, here = night.shop.business.add_user(
        RoleName.MANAGER, branches=[night.shop.business.branch]
    )
    _, there = night.shop.business.add_user(RoleName.MANAGER, branches=[merkato])
    assert night.lines(ctx=here) == []
    assert len(night.lines(ctx=there)) == 1
