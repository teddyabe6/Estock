"""Sentences the product says to people."""

from decimal import Decimal

from app.core.wording import count_of, need, plain_quantity


def test_a_count_and_its_noun_agree():
    assert count_of(1, "item") == "1 item"
    assert count_of(3, "item") == "3 items"
    assert count_of(0, "item") == "0 items"
    # A plural that is not "add an s" is given, not guessed.
    assert count_of(2, "shelf", "shelves") == "2 shelves"


def test_the_verb_follows_the_count():
    assert f"{count_of(1, 'product')} {need(1)} restocking" == "1 product needs restocking"
    assert f"{count_of(4, 'product')} {need(4)} restocking" == "4 products need restocking"


def test_a_quantity_reads_as_a_person_writes_it():
    # Kept to three places for goods sold by weight; never said that way.
    assert plain_quantity(Decimal("19.000")) == "19"
    assert plain_quantity(Decimal("2.500")) == "2.5"
    assert plain_quantity(Decimal("0.250")) == "0.25"
    assert plain_quantity(Decimal("1200.000")) == "1,200"
    assert plain_quantity(Decimal("0.000")) == "0"
    assert plain_quantity(Decimal("-0.000")) == "0"
    assert plain_quantity(5) == "5"
