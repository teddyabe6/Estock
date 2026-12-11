"""Phone numbers in the one form the rest of the system compares (PRD 16)."""

from __future__ import annotations

import re

#: Ethiopian numbers, local (09..., 07...) or international (+251...).
ET_PHONE_RE = re.compile(r"^(?:\+251|251|0)?(9|7)\d{8}$")


def normalise_et_phone(value: str | None) -> str | None:
    """Store Ethiopian numbers in one canonical ``+251...`` form.

    Two customers who type ``0911 22 33 44`` and ``+251911223344`` are the same
    person, and matching a storefront request to a customer record depends on
    that.  Non-Ethiopian numbers are kept as entered rather than rejected.
    """
    if not value:
        return None
    cleaned = re.sub(r"[\s\-()]", "", value.strip())
    if not ET_PHONE_RE.match(cleaned):
        return cleaned or None
    digits = cleaned.lstrip("+")
    if digits.startswith("251"):
        digits = digits[3:]
    digits = digits.lstrip("0")
    return f"+251{digits}"


#: A mobile number, the only kind an SMS reaches: Ethio Telecom's begin 9
#: and Safaricom's 7 (the prefix the regulator gave it), nine digits in all
#: after +251.  A landline (011..., 022...) or a foreign number is not one.
ET_MOBILE_RE = re.compile(r"^\+251[79]\d{8}$")

NOT_A_MOBILE = "Use an Ethio Telecom (09…) or Safaricom (07…) mobile number, like 0911 22 33 44"


def ethiopian_mobile(value: str | None) -> str | None:
    """An Ethio Telecom or Safaricom mobile number as ``+2519...``/``+2517...``.

    None for nothing typed; ValueError for anything that is not one.  Moving
    a number to the other network keeps its prefix, so the prefix says which
    network a number started on, not where it is now; either is accepted.
    """
    normal = normalise_et_phone(value)
    if normal is None:
        return None
    if not ET_MOBILE_RE.match(normal):
        raise ValueError(NOT_A_MOBILE)
    return normal


def mobile_operator(phone: str) -> str | None:
    """Which network gave out the number: Ethio Telecom or Safaricom."""
    if phone.startswith("+2519"):
        return "Ethio Telecom"
    if phone.startswith("+2517"):
        return "Safaricom"
    return None


#: Telegram's rule for a username: 5 to 32 letters, digits or _, starting
#: with a letter.
TELEGRAM_RE = re.compile(r"^[A-Za-z][A-Za-z0-9_]{4,31}$")
_TELEGRAM_PREFIX = re.compile(r"^(?:https?://)?(?:www\.)?(?:t\.me/|telegram\.me/)|^@", re.I)


def telegram_username(value: str | None) -> str | None:
    """``merkato_shop`` from ``@merkato_shop``, ``t.me/merkato_shop`` or the name.

    A buyer taps a link built from it, so a name Telegram would not accept is
    refused here rather than turned into a link to nobody.
    """
    if value is None:
        return None
    name = _TELEGRAM_PREFIX.sub("", value.strip()).strip("/ ")
    if not name:
        return None
    if not TELEGRAM_RE.match(name):
        raise ValueError(
            "A Telegram username is 5 to 32 letters, numbers or _, and starts with a letter"
        )
    return name


def telegram_or_none(value: str | None) -> str | None:
    """The bare name to build a buyer's link from, or None.

    A name saved before names were checked may be ``@name`` or a link; it is
    shown cleaned, and one Telegram would not accept is not shown at all.
    """
    try:
        return telegram_username(value)
    except ValueError:
        return None


def masked(phone: str) -> str:
    """``0911 •• •• 44``: enough to recognise one's own number, no more."""
    local = "0" + phone[4:] if phone.startswith("+251") else phone
    if len(local) != 10:
        return local
    return f"{local[:4]} •• •• {local[-2:]}"
