"""Days as a person says them, in the calendar they count by (PRD 16).

The same sums as the phone's ``lib/core/calendar.dart`` and the web's
``lib/calendar.ts``: the Ethiopian year has twelve months of thirty days and a
thirteenth, ጳጉሜ, of five, or six before a leap year.

For sentences that leave the server as they are read, such as the message a
shop sends a customer.  What the apps show, they work out themselves.
"""

from __future__ import annotations

from datetime import date

#: The day number (``date.toordinal``) the Ethiopian years are counted from.
_EPOCH = 1723856 - 1721425

MONTHS = (
    "መስከረም",
    "ጥቅምት",
    "ህዳር",
    "ታህሳስ",
    "ጥር",
    "የካቲት",
    "መጋቢት",
    "ሚያዝያ",
    "ግንቦት",
    "ሰኔ",
    "ሐምሌ",
    "ነሐሴ",
    "ጳጉሜ",
)


def to_ethiopian(day: date) -> tuple[int, int, int]:
    """The Ethiopian year, month and day that a day falls on."""
    days = day.toordinal() - _EPOCH
    cycle = days % 1461
    in_year = cycle % 365 + 365 * (cycle // 1460)
    year = 4 * (days // 1461) + cycle // 365 - cycle // 1460
    return year, in_year // 30 + 1, in_year % 30 + 1


def say_day(day: date, language: str, *, today: date) -> str:
    """``ጥር 10`` or ``18 January``, with the year only when it is another one."""
    if language == "am":
        year, month, number = to_ethiopian(day)
        said = f"{MONTHS[month - 1]} {number}"
        return said if year == to_ethiopian(today)[0] else f"{said}, {year}"
    said = f"{day.day} {day:%B}"
    return said if day.year == today.year else f"{said} {day.year}"
