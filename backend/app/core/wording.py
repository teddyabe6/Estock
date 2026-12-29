"""Small helpers for sentences the product says to people."""

from __future__ import annotations

import re
from decimal import Decimal

from app.core.amharic import UNITS


def count_of(number: int, one: str, many: str | None = None) -> str:
    """``3 items``, ``1 item`` — a count and its noun, agreeing.

    "3 item(s)" hands the reader a sum to finish.  Everything a shopkeeper
    reads here was written for them, and a sentence that has not decided
    whether it is talking about one thing or several was not.
    """
    return f"{number} {one if number == 1 else (many or one + 's')}"


def need(number: int) -> str:
    """The verb to go with a count: one product *needs*, two *need*."""
    return "needs" if number == 1 else "need"


def plain_quantity(quantity: Decimal | int | str) -> str:
    """``19`` for 19.000, ``2.5`` for 2.500, ``1,200`` — as a person writes it.

    Quantities are kept to three places for goods sold by weight, and
    "19.000 available" reads as nineteen thousand wherever a point groups
    the thousands.
    """
    number = Decimal(quantity)
    if number == 0:
        return "0"
    return format(number.normalize(), ",f")


def say_unit(unit: str, language: str) -> str:
    """``pack`` or ``ፓኬት``; a unit a shop typed for itself, as it typed it."""
    return UNITS.get(unit.strip().lower(), unit) if language == "am" else unit


_ETHIOPIC = re.compile("[\u1200-\u137f]")


def say_goods(name: str, other: str | None, language: str) -> str:
    """Of a product's two names, the one in the reader's own letters.

    A shop types ስኳር in either box and "Sugar" in the other, and the phone
    app leads with whichever fits the screen (``Product.shownName``).
    """
    other = (other or "").strip()
    in_amharic = bool(_ETHIOPIC.search(name))
    if not other or in_amharic == bool(_ETHIOPIC.search(other)):
        return name
    return name if in_amharic == (language == "am") else other


def plain_money(amount: Decimal | int | str) -> str:
    """``3,400``, or ``3,400.50`` when there are cents: as a person writes it."""
    said = f"{Decimal(amount):,.2f}"
    return said.removesuffix(".00")


def say_amount(amount: Decimal, currency: str, language: str) -> str:
    """``3,400 birr`` or ``3,400 ብር``."""
    unit = {"en": "birr", "am": "ብር"}[language] if currency == "ETB" else currency
    return f"{plain_money(amount)} {unit}"
