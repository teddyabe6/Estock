"""The banks' wording: what is money that came in, and what is not.

``tests/data/bank_message_examples.json`` holds the messages.  The phone's own tests
read the same file with the same rules, so the two can never disagree.
"""

from __future__ import annotations

import json
import re
from decimal import Decimal
from pathlib import Path

import pytest

from app.models.sales import PaymentMethod
from app.services import bank_messages

MESSAGES = json.loads(
    (Path(__file__).parent / "data" / "bank_message_examples.json").read_text(encoding="utf-8")
)["messages"]


def _named(message: dict) -> str:
    return message["name"]


@pytest.mark.parametrize("message", MESSAGES, ids=_named)
def test_a_message_is_read_as_its_bank_meant_it(message):
    reading = bank_messages.read(message["sender"], message["text"])
    assert reading.result == message["result"]
    assert reading.bank == message.get("bank")
    if message["result"] == bank_messages.MONEY:
        assert reading.amount == Decimal(message["amount"])
        assert reading.payer == message["payer"]
        assert reading.payer_number == message["payer_number"]
        assert reading.reference == message["reference"]


def test_a_phone_reads_only_the_banks_its_owner_chose():
    sent = bank_messages.rules_for_phone(["telebirr"])
    assert [bank["key"] for bank in sent["banks"]] == ["telebirr"]
    assert "about" not in sent
    cbe = next(m for m in MESSAGES if m.get("bank") == "cbe")
    telebirr = next(m for m in MESSAGES if m.get("bank") == "telebirr")
    assert bank_messages.read(cbe["sender"], cbe["text"], using=sent).result == "other"
    assert bank_messages.read(telebirr["sender"], telebirr["text"], using=sent).result == "money"


def test_the_balance_is_never_what_is_read():
    """The amount is the payment's, whatever order a bank says things in."""
    for message in MESSAGES:
        if message["result"] != "money":
            continue
        balances = re.findall(
            r"(?:balance[^0-9]{0,20}|bal:[^0-9]{0,8}|ሂሳብ +|qabdan Qarshii )([0-9][0-9,]*\.?[0-9]*)",
            message["text"],
        )
        reading = bank_messages.read(message["sender"], message["text"])
        assert str(reading.amount) not in {b.replace(",", "") for b in balances}, message["name"]


def test_every_bank_is_whole_and_every_pattern_works_on_every_phone():
    keys = [bank["key"] for bank in bank_messages.banks()]
    assert len(keys) == len(set(keys))
    senders = [
        bank_messages.tidy_sender(sender)
        for bank in bank_messages.banks()
        for sender in set(map(bank_messages.tidy_sender, bank["senders"]))
    ]
    assert len(senders) == len(set(senders)), "one sender, two banks"
    ways = {method.value for method in PaymentMethod}
    for bank in bank_messages.banks():
        assert bank["method"] in ways
        assert bank["name"] and bank["name_am"] and bank["senders"]
        assert bank.get("common") or bank.get("money_in")

    def patterns(node, part=""):
        if isinstance(node, dict):
            for name, inner in node.items():
                if name not in ("words", "about", "senders"):
                    yield from patterns(inner, name)
        elif isinstance(node, list):
            for inner in node:
                yield from patterns(inner, part)
        elif isinstance(node, str) and part in PARTS:
            yield part, node

    PARTS = {"has_amount", "before_balance", "refuse", "money_in", "payer", "payer_number", "reference"}
    seen = list(patterns(bank_messages.rules()))
    assert len(seen) > 40
    for part, pattern in seen:
        groups = re.compile(pattern).groups
        assert groups == (0 if part in ("has_amount", "before_balance", "refuse") else 1), pattern
        # Read alike by Python, Java and Android 7.
        assert not re.search(r"\\[sdwbSDWB]|\(\?<|\(\?P|\(\?[a-z]", pattern), pattern
        # A negated letter class must name both cases: Android's own engine
        # does not fold case inside one.
        assert "[^a-z]" not in pattern, pattern


def test_the_payment_page_is_the_banks_own():
    assert (
        bank_messages.receipt_url("telebirr", "DAB1C2D3E4")
        == "https://transactioninfo.ethiotelecom.et/receipt/DAB1C2D3E4"
    )
    assert bank_messages.receipt_url("cbe", "FT26090Y2Q8F") is None
    assert bank_messages.receipt_url("telebirr", None) is None


def test_the_words_shown_of_a_message_not_read_name_nobody():
    """What an owner may send us has bank words in it, and no names or numbers."""
    shown = set(bank_messages.rules()["words"])
    for name in ("hana", "girma", "dawit", "tesfaye", "selam", "bekele", "abdi", "kedir", "meron"):
        assert name not in shown
    assert not any(re.search(r"[0-9]", word) for word in shown)
    assert all(word == word.lower() for word in shown)
