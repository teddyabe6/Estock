"""Reading a bank's SMS: did money come in, how much, and from whom.

The wording is kept in ``app/data/bank_messages.json`` and sent from here to
the owner's phone, which does the reading: a bank changes a sentence, we put
it right on the server, and every phone reads it from its next check-in,
with no new app.  :func:`read` is the same reading as the phone's
(``mobile/android/bank_messages``, ``BankReader.kt``), so that a change of
wording can be tried here; one file of messages holds both to the same
answers.

A message is money that came in only when it is from one of the banks the
owner chose *and* says so in words we know.  Everything after the word for
balance is left alone: no balance is read, kept or sent anywhere.
"""

from __future__ import annotations

import json
import re
from collections.abc import Iterable
from dataclasses import dataclass
from decimal import Decimal
from functools import lru_cache
from pathlib import Path

RULES_FILE = Path(__file__).resolve().parents[1] / "data" / "bank_messages.json"

MONEY = "money"
OTHER = "other"
UNREAD = "unread"

#: What is on a line but cannot be seen, and is dropped.
_UNSEEN = dict.fromkeys(
    [0x00AD, 0xFEFF, *range(0x200B, 0x2010), *range(0x202A, 0x202F), *range(0x2060, 0x2065)]
)
_LINE_BREAKS = "\n\r\u2028\u2029\u0085\u000b\u000c"
_SPACES = "\t \u00a0\u1680\u202f\u205f\u3000" + "".join(map(chr, range(0x2000, 0x200B)))
#: Longest a payer's name is kept.
_NAME_LIMIT = 80


@dataclass(frozen=True, slots=True)
class Reading:
    result: str
    bank: str | None = None
    amount: Decimal | None = None
    payer: str | None = None
    payer_number: str | None = None
    reference: str | None = None


@lru_cache(maxsize=1)
def rules() -> dict:
    return json.loads(RULES_FILE.read_text(encoding="utf-8"))


def rules_version() -> int:
    return int(rules()["version"])


def banks() -> list[dict]:
    """Every bank we can read, in the order an owner picks from."""
    return rules()["banks"]


def bank(key: str | None) -> dict | None:
    return next((one for one in banks() if one["key"] == key), None)


def bank_name(key: str | None, language: str = "en") -> str:
    found = bank(key)
    if found is None:
        return key or ""
    return found["name_am"] if language == "am" else found["name"]


def method_of(key: str) -> str | None:
    """The way of paying that money seen by this bank's message is."""
    found = bank(key)
    return found["method"] if found else None


def receipt_url(key: str | None, reference: str | None) -> str | None:
    """The bank's own page for one payment, for the banks that have one."""
    found = bank(key)
    if not found or not reference or not found.get("receipt"):
        return None
    return found["receipt"].replace("{reference}", reference)


def rules_for_phone(keys: Iterable[str]) -> dict:
    """The rules for the banks one phone watches, and none of the others."""
    wanted = set(keys)
    everything = rules()
    return {
        **{name: part for name, part in everything.items() if name != "about"},
        "banks": [one for one in everything["banks"] if one["key"] in wanted],
    }


# --------------------------------------------------------------------------- #
# The reading, as the phone does it
# --------------------------------------------------------------------------- #


def tidy(text: str) -> str:
    """One kind of space, one between words, and nothing that cannot be seen."""
    out: list[str] = []
    gap = ""
    for char in text.translate(_UNSEEN):
        if char in _LINE_BREAKS:
            gap = "\n"
        elif char in _SPACES:
            gap = gap or " "
        else:
            if gap and out:
                out.append(gap)
            gap = ""
            out.append(char)
    return "".join(out)


def tidy_sender(sender: str | None) -> str:
    """``CBE Birr``, ``CBEBirr`` and ``CBE-BIRR`` are one sender."""
    return "".join(char for char in (sender or "").upper() if char.isalnum())


@lru_cache(maxsize=512)
def _compiled(pattern: str) -> re.Pattern[str]:
    return re.compile(pattern, re.IGNORECASE | re.DOTALL)


def _first(patterns: Iterable[str], text: str) -> str | None:
    for pattern in patterns:
        found = _compiled(pattern).search(text)
        if found:
            return found.group(1)
    return None


def _patterns(from_rules: dict, one: dict, part: str) -> list[str]:
    """The bank's own patterns first, then the ones it shares with the rest."""
    shared = from_rules["common"].get(part, []) if one.get("common") else []
    return [*one.get(part, []), *shared]


def _name(raw: str | None) -> str | None:
    name = " ".join((raw or "").split()).strip(" .,;:-'\"")[:_NAME_LIMIT].strip()
    return name if sum(char.isalpha() for char in name) >= 2 else None


def read(sender: str | None, text: str, *, using: dict | None = None) -> Reading:
    """What one message says.  ``using`` is what a phone was sent, when trying that."""
    using = using or rules()
    who = tidy_sender(sender)
    one = next(
        (
            bank
            for bank in using["banks"]
            if who and who in {tidy_sender(name) for name in bank["senders"]}
        ),
        None,
    )
    if one is None:
        return Reading(OTHER)

    whole = tidy(text)
    cut = _compiled(using["before_balance"]).search(whole)
    head = whole[: cut.start()].strip() if cut and cut.start() > 0 else whole

    if any(_compiled(p).search(head) for p in [*using["refuse"], *one.get("refuse", [])]):
        return Reading(OTHER)
    raw = _first(_patterns(using, one, "money_in"), head)
    amount = Decimal(raw.replace(",", "")) if raw else None
    if not amount:
        known_shape = _compiled(using["has_amount"]).search(head)
        return Reading(UNREAD, bank=one["key"]) if known_shape else Reading(OTHER)

    reference = _first(_patterns(using, one, "reference"), whole)
    return Reading(
        MONEY,
        bank=one["key"],
        amount=amount.quantize(Decimal("0.01")),
        payer=_name(_first(_patterns(using, one, "payer"), head)),
        payer_number=_first(_patterns(using, one, "payer_number"), head),
        reference=reference.upper() if reference else None,
    )
