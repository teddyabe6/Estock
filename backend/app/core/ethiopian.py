"""Days as a person says them, in the calendar they count by (PRD 16).

The same sums as the phone's ``lib/core/calendar.dart`` and the web's
``lib/calendar.ts``: the Ethiopian year has twelve months of thirty days and a
thirteenth, ጳጉሜ, of five, or six before a leap year.

For sentences that leave the server as they are read, such as the message a
shop sends a customer, or the one its owner reads every evening.  What the
apps show, they work out themselves.
"""

from __future__ import annotations

from datetime import date

#: The day number (``date.toordinal``) the Ethiopian years are counted from.
_EPOCH = 1723856 - 1721425

#: Monday first, as ``date.weekday`` counts.
WEEKDAYS = ("ሰኞ", "ማክሰኞ", "ረቡዕ", "ሐሙስ", "ዓርብ", "ቅዳሜ", "እሑድ")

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


def say_weekday(day: date, language: str) -> str:
    """``ማክሰኞ`` or ``Tuesday``."""
    return WEEKDAYS[day.weekday()] if language == "am" else f"{day:%A}"


def say_time(minutes: int, language: str) -> str:
    """A time of day, given in minutes after midnight: ``ማታ 2:00`` or ``20:00``.

    In Amharic by the clock people live by, which counts twelve hours from
    dawn and twelve from dusk.  As the phone's ``ethiopianClock`` says it.
    """
    hour, minute = divmod(minutes % (24 * 60), 60)
    if language != "am":
        return f"{hour:02d}:{minute:02d}"
    if 6 <= hour < 12:
        part = "ጠዋት"
    elif hour == 12:
        part = "ቀን"
    elif 12 < hour < 18:
        part = "ከሰዓት"
    elif hour >= 18:
        part = "ማታ"
    else:
        part = "ሌሊት"
    return f"{part} {(hour - 6) % 12 or 12}:{minute:02d}"
