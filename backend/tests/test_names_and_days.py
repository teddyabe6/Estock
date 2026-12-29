"""Names in two alphabets, and days in two calendars (app/core/names, ethiopian)."""

from __future__ import annotations

from datetime import date, timedelta

import pytest

from app.core.ethiopian import MONTHS, say_day, to_ethiopian
from app.core.names import words_in_common, words_of
from app.core.wording import plain_money


@pytest.mark.parametrize(
    ("shop", "bank", "words"),
    [
        # As banks write names, beside how shops write them.
        ("ከበደ አለሙ", "KEBEDE ALEMU BEKELE", 2),
        ("Ato Kebbede Alemu", "KEBEDE ALEMU BEKELE", 2),
        ("ወ/ሮ ሰላማዊት ተስፋዬ", "SELAMAWIT TESFAYE HAILU", 2),
        ("ዳዊት ገብረማርያም", "DAWIT GEBREMARIAM", 2),
        ("ጸጋዬ መኮንን", "TSEGAYE MEKONNEN", 2),
        ("ጠና ቀለመወርቅ", "TENA KELEMEWORK", 2),
        ("ሽመልስ ጫላ", "SHIMELIS CHALA", 2),
        ("ቴዎድሮስ ኃይሌ", "THEODROS HAILE", 2),
        ("ዘነበች ፍቅሬ", "ZENEBECH FIKRE", 2),
        ("Kebede", "KEBEDE ALEMU BEKELE", 1),
        ("Kebede Bekele", "KEBEDE ALEMU BEKELE", 2),
        # Another person, though the words are there.
        ("Alemu Kebede", "KEBEDE ALEMU BEKELE", 1),
        ("Almaz Girma", "KEBEDE ALEMU BEKELE", 0),
        ("", "KEBEDE ALEMU BEKELE", 0),
        (None, None, 0),
        # What a company and a bank are called by says nothing of which one.
        ("Selam Trading PLC", "NILE TRADING PLC", 0),
    ],
)
def test_how_many_words_two_names_share(shop, bank, words):
    assert words_in_common(shop, bank) == words
    assert words_in_common(bank, shop) == words


def test_titles_and_marks_are_not_words_of_a_name():
    assert words_of("Ato Kebede (Merkato) 0911") == words_of("ከበደ መርካቶ")
    assert words_of("አቶ") == []
    assert words_of("12 * — 🙂") == []


@pytest.mark.parametrize(
    ("day", "ethiopian"),
    [
        (date(2026, 9, 11), (2019, 1, 1)),
        # New year is a day later after a leap year.
        (date(2027, 9, 12), (2020, 1, 1)),
        (date(2027, 9, 11), (2019, 13, 6)),
        (date(2027, 1, 7), (2019, 4, 29)),
        (date(2027, 1, 18), (2019, 5, 10)),
        (date(2026, 9, 10), (2018, 13, 5)),
    ],
)
def test_the_day_in_the_ethiopian_calendar(day, ethiopian):
    assert to_ethiopian(day) == ethiopian


def test_no_day_is_missed_or_counted_twice():
    day, before = date(2019, 1, 1), to_ethiopian(date(2018, 12, 31))
    for _ in range(4000):
        year, month, number = to_ethiopian(day)
        was_year, was_month, was_number = before
        assert 1 <= month <= 13
        assert 1 <= number <= (30 if month < 13 else 6)
        follows = (
            (year, month, number) == (was_year, was_month, was_number + 1)
            or (year, month, number) == (was_year, was_month + 1, 1)
            or (month, number, was_month) == (1, 1, 13) and year == was_year + 1
        )
        assert follows, (before, (year, month, number))
        day, before = day + timedelta(days=1), (year, month, number)
    assert len(MONTHS) == 13


def test_a_day_is_said_with_its_year_only_when_it_is_another():
    today = date(2027, 1, 11)
    assert say_day(date(2027, 1, 18), "am", today=today) == "ጥር 10"
    assert say_day(date(2027, 1, 18), "en", today=today) == "18 January"
    assert say_day(date(2026, 9, 10), "am", today=today) == "ጳጉሜ 5, 2018"
    assert say_day(date(2026, 12, 9), "en", today=today) == "9 December 2026"


def test_money_as_a_person_writes_it():
    assert plain_money("3400.00") == "3,400"
    assert plain_money("3400.50") == "3,400.50"
    assert plain_money(0) == "0"
    assert plain_money("1234567.1") == "1,234,567.10"
