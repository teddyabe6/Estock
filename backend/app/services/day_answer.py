"""How a day went, in one answer: all is good, or where to look.

(docs/evening-message.md)

What was sold, what should be in each drawer and which money came in are
worked out where the apps have them from (``services/reports``,
``services/cash``, ``services/payment_check``), so the message and the screens
cannot disagree.  This puts it into words, and says only of what somebody or
something looked at that it is right.

It leaves the shop: it is read on Telegram.  So no customer and nobody who
works here is ever named in it.
"""

from __future__ import annotations

import uuid
from collections.abc import Collection, Sequence
from dataclasses import dataclass, field
from datetime import date, datetime, timedelta
from decimal import Decimal
from enum import StrEnum
from html import escape
from statistics import median

from sqlalchemy import func, or_, select
from sqlalchemy.orm import Session

from app.core.clock import day_end, day_start, local_date, local_today, tzinfo_for
from app.core.db import utcnow
from app.core.ethiopian import say_day, say_time, say_weekday
from app.core.permissions import Permission
from app.core.tenancy import AuthContext, tenant_query
from app.core.wording import plain_money, plain_quantity, say_amount, say_goods, say_unit
from app.models.cash import CashCount
from app.models.catalogue import Product, ProductVariant
from app.models.inventory import StockMovement
from app.models.organisation import Branch
from app.models.payment_check import PaymentClaim
from app.models.sales import (
    Payment,
    PaymentDirection,
    PaymentMethod,
    Sale,
    SaleLine,
    SaleStatus,
)
from app.models.spot_check import SpotCheck
from app.services import (
    cash,
    commerce,
    debt_closing,
    payment_check,
    price_warning,
    reports,
    spot_check,
)
from app.services.inventory import changed_by_hand, low_stock_items

ZERO = Decimal("0.00")

#: A drawer that was counted on any day of the last month is one that is
#: counted: the evening it is not, somebody forgot, or would rather not.
USUALLY = timedelta(days=30)
#: Its usual hour is taken from this many counts.
LAST_COUNTS = 9
#: The day's few goods are looked for where they were counted in the week before,
#: and missed where that was on most of its days.
A_WEEK = timedelta(days=7)
MOST_DAYS = 4
#: The most branches, drawers or things to look at that are listed one by one.
MOST_LISTED = 8
#: The most goods named in one line.
MOST_NAMED = 3
#: A name is cut here: the message is read on a phone.
LONGEST_NAME = 40


class State(StrEnum):
    #: Something to look at.
    LOOK = "look"
    #: All of it was looked at, and it is right.
    GOOD = "good"
    #: What was looked at is right; something else was not looked at.
    FINE = "fine"
    #: Nothing was looked at: what was sold, and no more.
    PLAIN = "plain"
    #: Nothing was sold.
    EMPTY = "empty"


class Kind(StrEnum):
    #: The one answer.  First, because a phone shows only the first words.
    ANSWER = "answer"
    #: Which shop, which day.
    SHOP = "shop"
    LOOK = "look"
    GOOD = "good"
    UNCHECKED = "unchecked"
    #: What the day came to.
    FIGURE = "figure"
    #: Somebody waits for the reader.
    WAITING = "waiting"
    NOTE = "note"


class Place(StrEnum):
    """Where in the apps a line is looked into."""

    CASH = "cash"
    MONEY_IN = "money_in"
    SALES = "sales"
    #: The sales that somebody cancelled that day, whenever they were made.
    CANCELLED = "cancelled"
    #: The few goods counted that day (services/spot_check).
    SHELF = "shelf"
    #: What somebody took off the stock, or put on it, by hand that day.
    STOCK = "stock"
    DEBTS = "debts"
    ORDERS = "orders"
    RESTOCK = "restock"
    #: Goods that sell for less than they cost since they were last bought
    #: (services/price_warning).
    PRICES = "prices"


@dataclass(frozen=True, slots=True)
class Line:
    kind: Kind
    text: str
    place: Place | None = None

    def as_dict(self) -> dict:
        return {
            "kind": str(self.kind),
            "text": self.text,
            "place": str(self.place) if self.place else None,
        }


@dataclass(slots=True)
class Answer:
    day: date
    state: State
    is_over: bool
    lines: list[Line]
    #: Nothing at all happened: no sale, no money, no change.
    is_empty: bool = False
    #: The latest that a drawer in it was counted.
    counted_to: datetime | None = None
    #: And the latest that a count of goods in it came to rest.
    goods_to: datetime | None = None

    @property
    def looks(self) -> int:
        return sum(1 for line in self.lines if line.kind == Kind.LOOK)

    def as_dict(self) -> dict:
        return {
            "day": self.day.isoformat(),
            "state": str(self.state),
            "is_over": self.is_over,
            "looks": self.looks,
            "lines": [line.as_dict() for line in self.lines],
        }


# --------------------------------------------------------------------------- #
# The words
# --------------------------------------------------------------------------- #

SAID = {
    "en": {
        "look_one": "Look at 1 thing.",
        "look_many": "Look at {count} things.",
        "good": "All is good.",
        "fine": "What was checked is right.",
        "sold_today": "Sold today: {amount}.",
        "sold_then": "Sold: {amount}.",
        "sold_so_far": "Sold so far today: {amount}.",
        "none_today": "Nothing was sold today.",
        "none_then": "Nothing was sold.",
        "none_so_far": "Nothing is sold yet today.",
        "shop": "{shop} · {weekday}, {day}",
        "at_branch": "{branch}: {what}",
        "late": "After yesterday's message, {what}",
        "later": "After the last message, {what}",
        "drawer_short": "The drawer is {amount} short.",
        "drawer_over": "The drawer has {amount} more than it should.",
        "over_why": "A sale may not be written down.",
        "counted_against": "Counted {counted}, and {expected} should be there.",
        "has_note": "There is a note with the count.",
        "drawer_not_counted": "The drawer was not counted.",
        "drawer_not_yet": "The drawer is not counted yet.",
        "drawer_never_counted": "The drawer was not counted on {weekday}.",
        "should_be": "{amount} should be in it.",
        "drawer_right": "The drawer is right.",
        "drawers_right": "The drawers are right: {branches}.",
        "how_to_count": "In Suqe: More › End of day.",
        "no_money_one": "The money of 1 sale did not come in: {amount}.",
        "no_money_many": "The money of {count} sales did not come in: {amount}.",
        "no_sale": "{amount} came in without a sale.",
        "phone_quiet": "The phone that reads the bank's messages was last heard from {when}.",
        "blind_one": "1 payment after that is not checked: {amount}.",
        "blind_many": "{count} payments after that are not checked: {amount}.",
        "came_in_one": "The money of 1 payment came in: {amount}.",
        "came_in_many": "The money of {count} payments came in: {amount}.",
        "not_checked": "Not checked: {ways}.",
        "by_way": "{amount} by {way}",
        "goods_missing": "{name}: {count} missing, worth {amount}.",
        "goods_missing_plain": "{name}: {count} missing.",
        "goods_missing_list": "Missing from the shelf: {goods}.",
        "goods_worth": "Worth {amount}.",
        "goods_more": "{name}: {count} more than the books say.",
        "goods_more_list": "More than the books say: {goods}.",
        "goods_more_why": "A delivery may not be written down.",
        "goods_against_below": "Counted {counted}, and the books say {expected}.",
        "goods_once": "It was counted only once.",
        "goods_since_told": (
            "{name}: {first} at first, then {counted} once the app had said the number."
        ),
        "goods_right_one": "1 item on the shelf is right.",
        "goods_right_many": "{count} items on the shelf are right.",
        "goods_right_of_one": "1 of the {all} items is right.",
        "goods_right_of_many": "{count} of the {all} items are right.",
        "goods_right_at": "The items on the shelf are right: {branches}.",
        "goods_left_one": "1 of the {all} items was not counted: {goods}.",
        "goods_left_many": "{count} of the {all} items were not counted: {goods}.",
        "goods_not_counted": "The five items were not counted.",
        "goods_not_yet": "The five items are not counted yet.",
        "goods_going_on": "The five items are being counted.",
        "goods_never_counted": "The five items were not counted on {weekday}.",
        "goods_at": "{branch} · {what}",
        "goods_now_counted": "Counted at {when} · {what}",
        "cancelled_one": "1 sale was cancelled: {amount}.",
        "cancelled_many": "{count} sales were cancelled: {amount}.",
        "lowered": "Taken off the stock by hand: {goods}.",
        "below_cost_one": "{goods} sells for less than you now pay for it.",
        "below_cost_many": "{count} goods sell for less than you now pay for them: {goods}.",
        "sales_one": "1 sale: {ways}",
        "sales_many": "{count} sales: {ways}",
        "way": "{way} {amount}",
        "on_credit": "on credit {amount}",
        "more_sold_one": "1 more sale: {amount}.",
        "more_sold_many": "{count} more sales: {amount}.",
        "debts_paid": "Debts paid back: {amount}",
        "paid_out": "Paid out: {amount} ({what})",
        "expenses": "expenses {amount}",
        "suppliers": "suppliers {amount}",
        "refunds": "given back {amount}",
        "brought_back": "Goods brought back: {amount}",
        "branch_sold": "{branch}: {amount} ({count})",
        "branch_none": "{branch}: nothing sold",
        "running_out": "Running out: {goods}",
        "claims_one": "1 customer says they have paid: {amount}.",
        "claims_many": "{count} customers say they have paid: {amount}.",
        "orders_one": "1 online order needs you.",
        "orders_many": "{count} online orders need you.",
        "and_more": "{names} and {count} more",
        "more": "and {count} more",
        "now_counted": "Counted at {when}: {what}",
    },
    "am": {
        "look_one": "1 ነገር ይመልከቱ።",
        "look_many": "{count} ነገሮችን ይመልከቱ።",
        "good": "ሁሉም ልክ ነው።",
        "fine": "የታየው ሁሉ ልክ ነው።",
        "sold_today": "የዛሬ ሽያጭ፦ {amount}።",
        "sold_then": "ሽያጭ፦ {amount}።",
        "sold_so_far": "የዛሬ ሽያጭ እስካሁን፦ {amount}።",
        "none_today": "ዛሬ የተሸጠ ነገር የለም።",
        "none_then": "የተሸጠ ነገር የለም።",
        "none_so_far": "ዛሬ እስካሁን የተሸጠ ነገር የለም።",
        "shop": "{shop} · {weekday}፣ {day}",
        "at_branch": "{branch}፦ {what}",
        "late": "ከትናንቱ መልዕክት በኋላ {what}",
        "later": "ከመጨረሻው መልዕክት በኋላ {what}",
        "drawer_short": "ከመሳቢያው {amount} ጎድሏል።",
        "drawer_over": "የመሳቢያው ገንዘብ ከሚጠበቀው {amount} ይበልጣል።",
        "over_why": "ያልተመዘገበ ሽያጭ ሊኖር ይችላል።",
        "counted_against": "የተቆጠረው {counted}፣ የሚጠበቀው {expected}።",
        "has_note": "ከቆጠራው ጋር ማስታወሻ አለ።",
        "drawer_not_counted": "መሳቢያው አልተቆጠረም።",
        "drawer_not_yet": "መሳቢያው ገና አልተቆጠረም።",
        "drawer_never_counted": "{weekday} መሳቢያው አልተቆጠረም።",
        "should_be": "{amount} ሊኖርበት ይገባል።",
        "drawer_right": "መሳቢያው ልክ ነው።",
        "drawers_right": "መሳቢያዎቹ ልክ ናቸው፦ {branches}።",
        "how_to_count": "በሱቄ፦ ተጨማሪ › የቀኑ መዝጊያ።",
        "no_money_one": "የ1 ሽያጭ ገንዘብ አልገባም፦ {amount}።",
        "no_money_many": "የ{count} ሽያጭ ገንዘብ አልገባም፦ {amount}።",
        "no_sale": "{amount} ያለ ሽያጭ ገብቷል።",
        "phone_quiet": "የባንክ መልዕክት ከሚያነበው ስልክ መጨረሻ መረጃ የመጣው {when} ነው።",
        "blind_one": "ከዚያ በኋላ 1 ክፍያ አልተረጋገጠም፦ {amount}።",
        "blind_many": "ከዚያ በኋላ {count} ክፍያ አልተረጋገጠም፦ {amount}።",
        "came_in_one": "የ1 ክፍያ ገንዘብ ገብቷል፦ {amount}።",
        "came_in_many": "የ{count} ክፍያ ገንዘብ ገብቷል፦ {amount}።",
        "not_checked": "ያልተረጋገጠ፦ {ways}።",
        "by_way": "{way} {amount}",
        "goods_missing": "{name}፦ {count} ጎድሏል፤ ዋጋው {amount} ነው።",
        "goods_missing_plain": "{name}፦ {count} ጎድሏል።",
        "goods_missing_list": "ከመደርደሪያ የጎደለ፦ {goods}።",
        "goods_worth": "ዋጋው {amount} ነው።",
        "goods_more": "{name}፦ ከሚጠበቀው {count} ይበልጣል።",
        "goods_more_list": "ከሚጠበቀው በላይ የተገኘ፦ {goods}።",
        "goods_more_why": "ያልተመዘገበ ግዢ ሊኖር ይችላል።",
        "goods_against_below": "የተቆጠረው {counted}፣ የተመዘገበው {expected}።",
        "goods_once": "የተቆጠረው አንዴ ብቻ ነው።",
        "goods_since_told": (
            "{name}፦ መጀመሪያ {first} ተቆጠረ። መተግበሪያው ቁጥሩን ከተናገረ በኋላ {counted} ሆነ።"
        ),
        "goods_right_one": "በመደርደሪያ ያለው 1 ዕቃ ልክ ነው።",
        "goods_right_many": "በመደርደሪያ ያሉት {count} ዕቃዎች ልክ ናቸው።",
        "goods_right_of_one": "ከ{all} ዕቃዎች 1ዱ ልክ ነው።",
        "goods_right_of_many": "ከ{all} ዕቃዎች {count}ቱ ልክ ናቸው።",
        "goods_right_at": "በመደርደሪያ ያሉት ዕቃዎች ልክ ናቸው፦ {branches}።",
        "goods_left_one": "ከ{all} ዕቃዎች 1ዱ አልተቆጠረም፦ {goods}።",
        "goods_left_many": "ከ{all} ዕቃዎች {count}ቱ አልተቆጠሩም፦ {goods}።",
        "goods_not_counted": "የዕለቱ 5 ዕቃዎች አልተቆጠሩም።",
        "goods_not_yet": "የዕለቱ 5 ዕቃዎች ገና አልተቆጠሩም።",
        "goods_going_on": "የዕለቱ 5 ዕቃዎች እየተቆጠሩ ነው።",
        "goods_never_counted": "{weekday} 5ቱ ዕቃዎች አልተቆጠሩም።",
        "goods_at": "{branch} · {what}",
        "goods_now_counted": "{when} ተቆጥሯል · {what}",
        "cancelled_one": "1 ሽያጭ ተሰርዟል፦ {amount}።",
        "cancelled_many": "{count} ሽያጭ ተሰርዟል፦ {amount}።",
        "lowered": "በእጅ የተቀነሰ ዕቃ፦ {goods}።",
        "below_cost_one": "{goods} አሁን ከሚገዙበት ባነሰ ዋጋ ይሸጣል።",
        "below_cost_many": "{count} ዕቃዎች አሁን ከሚገዙበት ባነሰ ዋጋ ይሸጣሉ፦ {goods}።",
        "sales_one": "1 ሽያጭ፦ {ways}",
        "sales_many": "{count} ሽያጭ፦ {ways}",
        "way": "{way} {amount}",
        "on_credit": "በዱቤ {amount}",
        "more_sold_one": "1 ተጨማሪ ሽያጭ፦ {amount}።",
        "more_sold_many": "{count} ተጨማሪ ሽያጭ፦ {amount}።",
        "debts_paid": "የተከፈለ ዱቤ፦ {amount}",
        "paid_out": "የወጣ ገንዘብ፦ {amount} ({what})",
        "expenses": "ወጪ {amount}",
        "suppliers": "ለአቅራቢ {amount}",
        "refunds": "የተመለሰ {amount}",
        "brought_back": "ደንበኞች የመለሱት ዕቃ፦ {amount}",
        "branch_sold": "{branch}፦ {amount} ({count})",
        "branch_none": "{branch}፦ የተሸጠ የለም",
        "running_out": "እያለቀ ያለ ዕቃ፦ {goods}",
        "claims_one": "1 ደንበኛ እንደከፈለ ገልጿል፦ {amount}።",
        "claims_many": "{count} ደንበኞች እንደከፈሉ ገልጸዋል፦ {amount}።",
        "orders_one": "1 የኦንላይን ትዕዛዝ እርስዎን ይጠብቃል።",
        "orders_many": "{count} የኦንላይን ትዕዛዞች እርስዎን ይጠብቃሉ።",
        "and_more": "{names} እና ሌሎች {count}",
        "more": "እና ሌሎች {count}",
        "now_counted": "{when} ተቆጥሯል፦ {what}",
    },
}

#: Each way of paying, as it stands before or after an amount.
WAYS = {
    "en": {
        PaymentMethod.CASH: "cash",
        PaymentMethod.TELEBIRR: "Telebirr",
        PaymentMethod.CBE_BIRR: "CBE Birr",
        PaymentMethod.MOBILE_MONEY: "mobile money",
        PaymentMethod.BANK_TRANSFER: "bank transfer",
        PaymentMethod.CARD: "card",
        PaymentMethod.CHEQUE: "cheque",
        PaymentMethod.OTHER: "another way",
    },
    "am": {
        PaymentMethod.CASH: "በጥሬ ገንዘብ",
        PaymentMethod.TELEBIRR: "በቴሌብር",
        PaymentMethod.CBE_BIRR: "በሲቢኢ ብር",
        PaymentMethod.MOBILE_MONEY: "በሞባይል ገንዘብ",
        PaymentMethod.BANK_TRANSFER: "በባንክ",
        PaymentMethod.CARD: "በካርድ",
        PaymentMethod.CHEQUE: "በቼክ",
        PaymentMethod.OTHER: "በሌላ መንገድ",
    },
}

#: The units goods are counted in when nobody says another.
_PIECES = frozenset({"", "pcs", "pc", "piece", "pieces"})


@dataclass(slots=True)
class Voice:
    """Says things in one language, in one shop's money."""

    language: str
    currency: str
    timezone: str
    today: date

    def say(self, sentence: str, /, **fill) -> str:
        return SAID[self.language][sentence].format(**fill)

    def some(self, sentence: str, count: int, /, **fill) -> str:
        """The sentence for one, or for several."""
        if count == 1:
            return self.say(f"{sentence}_one", **fill)
        return self.say(f"{sentence}_many", count=f"{count:,}", **fill)

    def at(self, branch_name: str | None, what: str) -> str:
        """What is said of one branch, with its name in front when it needs one."""
        if branch_name is None:
            return what
        return self.say("at_branch", branch=branch_name, what=self.running_on(what))

    def running_on(self, sentence: str) -> str:
        """A sentence that no longer comes first."""
        if self.language != "en" or not sentence[0].isalpha():
            return sentence
        return sentence[0].lower() + sentence[1:]

    def money(self, amount: Decimal) -> str:
        return say_amount(amount, self.currency, self.language)

    def way(self, method: PaymentMethod | str) -> str:
        return WAYS[self.language][PaymentMethod(method)]

    def listed(self, names: Sequence[str]) -> str:
        return ("፣ " if self.language == "am" else ", ").join(names)

    def named(self, names: Sequence[str], count: int | None = None) -> str:
        """The first few names, and how many more there are."""
        count = len(names) if count is None else count
        said = self.listed(names[:MOST_NAMED])
        more = count - min(len(names), MOST_NAMED)
        return self.say("and_more", names=said, count=more) if more > 0 else said

    def when(self, moment: datetime) -> str:
        """``20:15``, or ``28 December, 20:15`` on another day."""
        there = moment.astimezone(tzinfo_for(self.timezone))
        at = say_time(there.hour * 60 + there.minute, self.language)
        if there.date() == self.today:
            return at
        day = say_day(there.date(), self.language, today=self.today)
        return self.listed([day, at])


def short(name: str) -> str:
    name = " ".join(name.split())
    return name if len(name) <= LONGEST_NAME else name[: LONGEST_NAME - 1].rstrip() + "…"


# --------------------------------------------------------------------------- #
# What happened
# --------------------------------------------------------------------------- #


@dataclass(slots=True)
class Sum:
    count: int = 0
    total: Decimal = ZERO

    def add(self, amount: Decimal | str) -> None:
        self.count += 1
        self.total += Decimal(amount)


@dataclass(slots=True)
class _Drawer:
    branch_name: str
    #: What should be in it: cash in, less cash out, on what it began with.
    expected: Decimal
    counted: Decimal | None
    difference: Decimal | None
    has_note: bool
    counted_at: datetime | None
    #: When it is mostly counted, in minutes after the day's own midnight.
    #: None for one that nobody counts.
    usual: int | None

    def is_late(self, minutes: int) -> bool:
        """Whether it should have been counted by then, and was not."""
        return self.counted is None and self.usual is not None and self.usual <= minutes


@dataclass(slots=True)
class _Transfers:
    """Payments that are not cash, by what is known of their money."""

    came_in: Sum = field(default_factory=Sum)
    #: Nobody saw it, though somebody was looking.
    no_money: Sum = field(default_factory=Sum)
    #: Money that came in and belongs to no sale.
    no_sale: Sum = field(default_factory=Sum)
    #: Nobody was looking, by way of paying.
    unchecked: dict[str, Decimal] = field(default_factory=dict)
    #: The reading phone fell silent, when, and what was paid after that.
    quiet_since: datetime | None = None
    blind: Sum = field(default_factory=Sum)


@dataclass(slots=True)
class Goods:
    """One of the goods that did not fit, as it is told."""

    name: str
    #: How many are missing, or too many.
    quantity: Decimal
    counted: Decimal
    should_be: Decimal
    worth: Decimal | None
    is_counted_once: bool


@dataclass(slots=True)
class Shelf:
    """The day's few goods at one branch, counted or not (services/spot_check)."""

    branch_name: str
    #: None where nobody began.
    check: SpotCheck | None = None
    right: int = 0
    missing: list[Goods] = field(default_factory=list)
    more: list[Goods] = field(default_factory=list)
    #: They fit only since whoever counted was told the number: which one was
    #: counted before that, and which after.
    since_told: list[tuple[str, Decimal, Decimal]] = field(default_factory=list)
    #: Begun, and these were left out.
    left: list[str] = field(default_factory=list)
    has_note: bool = False
    is_going_on: bool = False
    #: Whoever reads this began it, or counted last.
    is_theirs: bool = False
    #: On how many days of the week before it was counted, and mostly when, in
    #: minutes after the day's own midnight.
    days: int = 0
    usual: int | None = None

    @property
    def is_right(self) -> bool:
        return self.right > 0 and self.right == self.all

    @property
    def all(self) -> int:
        return len(self.check.items) if self.check is not None else 0

    @property
    def is_untouched(self) -> bool:
        return self.check is None or self.check.counted_at is None

    @property
    def is_habit(self) -> bool:
        return self.days >= MOST_DAYS


@dataclass(slots=True)
class _Changes:
    """What was undone or put right, by somebody other than who is reading."""

    cancelled: Sum = field(default_factory=Sum)
    #: The most first: name, how many, unit.
    lowered: list[tuple[str, Decimal, str]] = field(default_factory=list)


def _branches(db: Session, ctx: AuthContext) -> list[Branch]:
    ids = ctx.visible_branch_ids(db)
    if not ids:
        return []
    return list(
        db.execute(
            tenant_query(Branch, ctx.tenant_id)
            .where(Branch.id.in_(ids))
            .order_by(Branch.is_default.desc(), Branch.name, Branch.id)
        ).scalars()
    )


def _usual_counts(
    db: Session, ctx: AuthContext, day: date, branch_ids: Sequence[uuid.UUID]
) -> dict[uuid.UUID, int]:
    """When each drawer was mostly counted lately, in minutes after midnight.

    A shop that closes at nine counts then, and its owner may read this at
    eight: nobody has forgotten anything yet.
    """
    if not branch_ids:
        return {}
    rows = db.execute(
        select(CashCount.branch_id, CashCount.day, CashCount.counted_at)
        .where(
            CashCount.tenant_id == ctx.tenant_id,
            CashCount.branch_id.in_(branch_ids),
            CashCount.day < day,
            CashCount.day >= day - USUALLY,
        )
        .order_by(CashCount.day.desc())
    )
    minutes: dict[uuid.UUID, list[int]] = {}
    for branch_id, counted_day, counted_at in rows:
        lately = minutes.setdefault(branch_id, [])
        if len(lately) < LAST_COUNTS:
            lately.append(minutes_into(counted_day, counted_at, ctx.tenant.timezone))
    return {branch_id: int(median(lately)) for branch_id, lately in minutes.items()}


def minutes_into(day: date, moment: datetime, tz_name: str) -> int:
    """How many minutes after ``day`` began ``moment`` was, by the shop's clock."""
    return int((moment - day_start(day, tz_name)).total_seconds() // 60)


def _drawers(
    db: Session, ctx: AuthContext, day: date, branches: Sequence[Branch], money: dict | None
) -> list[_Drawer]:
    """The drawers cash went through that day, or that were counted."""
    usual = _usual_counts(db, ctx, day, [branch.id for branch in branches])
    drawers = []
    for branch in branches:
        one = (
            money
            if money is not None and money["branch_id"] == str(branch.id)
            else cash.day_money(db, ctx, day, branch.id)
        )
        cash_in, cash_out = Decimal(one["cash_in"]), Decimal(one["cash_out"])
        count = one["count"]
        if count is None and not cash_in and not cash_out:
            continue
        drawers.append(
            _Drawer(
                branch_name=short(branch.name),
                expected=Decimal(count["expected"])
                if count
                else Decimal(one["usual_float"]) + cash_in - cash_out,
                counted=Decimal(count["counted"]) if count else None,
                difference=Decimal(count["difference"]) if count else None,
                has_note=bool(count and count["note"]),
                counted_at=datetime.fromisoformat(count["counted_at"]) if count else None,
                usual=usual.get(branch.id),
            )
        )
    return drawers


def _usual_checks(
    db: Session, ctx: AuthContext, day: date, branch_ids: Sequence[uuid.UUID]
) -> dict[uuid.UUID, tuple[int, int]]:
    """Where goods were counted in the week before: on how many days, and mostly when."""
    if not branch_ids:
        return {}
    rows = db.execute(
        select(SpotCheck.branch_id, SpotCheck.day, SpotCheck.counted_at)
        .where(
            SpotCheck.tenant_id == ctx.tenant_id,
            SpotCheck.branch_id.in_(branch_ids),
            SpotCheck.day < day,
            SpotCheck.day >= day - A_WEEK,
            SpotCheck.counted_at.is_not(None),
        )
        .order_by(SpotCheck.day)
    )
    minutes: dict[uuid.UUID, list[int]] = {}
    for branch_id, counted_day, counted_at in rows:
        minutes.setdefault(branch_id, []).append(
            minutes_into(counted_day, counted_at, ctx.tenant.timezone)
        )
    return {branch_id: (len(week), int(median(week))) for branch_id, week in minutes.items()}


def shelves(
    db: Session,
    ctx: AuthContext,
    day: date,
    branches: Sequence[Branch],
    *,
    language: str,
    now: datetime,
    #: Where something was sold that day: only there is a missing count missed.
    sold: Collection[uuid.UUID] = (),
) -> list[Shelf]:
    """What the day's few goods came to, at each branch where they are counted."""
    if not ctx.has(Permission.STOCK_VIEW):
        return []
    ids = [branch.id for branch in branches]
    checks = spot_check.checks_of(db, ctx, day, ids)
    habits = _usual_checks(db, ctx, day, ids)
    items = [item for check in checks.values() for item in check.items]
    readings = spot_check.read(db, items)
    names = _names_and_prices(db, {item.variant_id for item in items}, language)

    found = []
    for branch in branches:
        check = checks.get(branch.id)
        days, usual = habits.get(branch.id, (0, None))
        shelf = Shelf(branch_name=short(branch.name), check=check, days=days, usual=usual)
        if check is None:
            if days and branch.id in sold:
                found.append(shelf)
            continue
        found.append(shelf)
        shelf.is_going_on = check.rests_at > now
        shelf.is_theirs = ctx.user_id in (check.created_by_id, check.counted_by_id)
        for item in check.items:
            name, price = names[item.variant_id]
            reading = readings[item.id]
            if not item.tries:
                shelf.left.append(name)
            elif reading.is_wrong:
                quantity = abs(reading.difference)
                missing = reading.difference < 0
                (shelf.missing if missing else shelf.more).append(
                    Goods(
                        name=name,
                        quantity=quantity,
                        counted=Decimal(item.counted),
                        should_be=reading.should_be,
                        worth=quantity * price if missing and price else None,
                        is_counted_once=item.tries == 1,
                    )
                )
                shelf.has_note = shelf.has_note or bool(item.note)
            elif reading.fits_since_told:
                shelf.since_told.append(
                    (name, Decimal(item.told_counted), Decimal(item.counted))
                )
            else:
                shelf.right += 1
        for goods in (shelf.missing, shelf.more):
            goods.sort(key=lambda one: (-(one.worth or ZERO), -one.quantity, one.name))
    return found


def _names_and_prices(
    db: Session, variant_ids: set[uuid.UUID], language: str
) -> dict[uuid.UUID, tuple[str, Decimal | None]]:
    if not variant_ids:
        return {}
    rows = db.execute(
        select(
            ProductVariant.id,
            Product.name,
            Product.local_name,
            ProductVariant.name,
            ProductVariant.selling_price,
        )
        .join(Product, Product.id == ProductVariant.product_id)
        .where(ProductVariant.id.in_(variant_ids))
    )
    return {
        variant_id: (goods_name(name, local_name, variant, language), price)
        for variant_id, name, local_name, variant, price in rows
    }


def _transfers(
    db: Session,
    ctx: AuthContext,
    day: date,
    branch_ids: Sequence[uuid.UUID],
    *,
    since: datetime | None = None,
) -> _Transfers:
    """The day's transfers, or those of them from a moment on."""
    found = _Transfers()
    match = payment_check.day_match(db, ctx, day=day)

    phones = match["phones"]
    if phones and all(phone["is_quiet"] for phone in phones):
        # With every phone silent, money after the last word from one of them
        # may well have come in.
        spoke = [phone["last_seen_at"] for phone in phones if phone["last_seen_at"]]
        last = max((datetime.fromisoformat(at) for at in spoke), default=None)
        if last is not None and last <= day_end(day, ctx.tenant.timezone):
            found.quiet_since = last

    watched: set[str] = set()
    for one in match["payments"]:
        watched.add(one["payment_id"])
        at = datetime.fromisoformat(one["at"])
        if one["is_new"] or (since is not None and at < since):
            continue
        missing = Decimal(one["amount"]) - Decimal(one["came_in"] or 0)
        if found.quiet_since is not None and at > found.quiet_since:
            found.blind.add(missing)
        else:
            found.no_money.add(missing)
    for one in match["arrivals"]:
        came = datetime.fromisoformat(one["arrived_at"])
        if one["state"] == "alone" and (since is None or came >= since):
            found.no_sale.add(one["amount"])
    if since is not None or not branch_ids:
        return found

    tz_name = ctx.tenant.timezone
    rows = db.execute(
        select(Payment)
        .outerjoin(Sale, Sale.id == Payment.sale_id)
        .where(
            Payment.tenant_id == ctx.tenant_id,
            Payment.direction == PaymentDirection.IN,
            Payment.method.notin_((PaymentMethod.CASH, PaymentMethod.CREDIT_NOTE)),
            Payment.paid_at >= day_start(day, tz_name),
            Payment.paid_at <= day_end(day, tz_name),
            Payment.branch_id.in_(branch_ids),
            payment_check.standing(),
        )
        .order_by(Payment.paid_at, Payment.created_at, Payment.id)
    ).scalars()
    # One handing over of money may be split over several debts: it is one.
    whole: dict[uuid.UUID, list[Payment]] = {}
    for payment in rows:
        whole.setdefault(payment.handover_id or payment.id, []).append(payment)
    for parts in whole.values():
        amount = payment_check.total_of(parts)
        if parts[0].money_seen_at is not None:
            found.came_in.add(amount)
        elif not any(str(part.id) in watched for part in parts):
            method = str(parts[0].method)
            found.unchecked[method] = found.unchecked.get(method, ZERO) + amount
    return found


def _by_another(column, ctx: AuthContext):
    """Done by somebody else: people know what they did themselves."""
    return or_(column.is_(None), column != ctx.user_id)


def _changes(
    db: Session,
    ctx: AuthContext,
    branch_ids: Sequence[uuid.UUID],
    start: datetime,
    end: datetime,
    language: str,
) -> _Changes:
    """Sales cancelled and stock taken off by hand, after ``start`` up to ``end``."""
    found = _Changes()
    if not branch_ids:
        return found
    count, total = db.execute(
        select(func.count(), func.sum(Sale.total_amount)).where(
            Sale.tenant_id == ctx.tenant_id,
            Sale.status == SaleStatus.VOIDED,
            Sale.voided_at >= start,
            Sale.voided_at <= end,
            Sale.branch_id.in_(branch_ids),
            _by_another(Sale.voided_by_id, ctx),
        )
    ).one()
    found.cancelled = Sum(int(count), Decimal(total or 0))

    # Put on and taken off again, a slip of the finger comes to nothing.
    moved = func.sum(StockMovement.quantity)
    rows = db.execute(
        select(
            Product.name,
            Product.local_name,
            ProductVariant.name,
            Product.unit_of_measure,
            moved,
        )
        .join(ProductVariant, ProductVariant.id == StockMovement.variant_id)
        .join(Product, Product.id == StockMovement.product_id)
        .where(
            StockMovement.tenant_id == ctx.tenant_id,
            changed_by_hand(),
            # What a count found missing is told with the count.
            or_(
                StockMovement.source_type.is_(None), StockMovement.source_type != "spot_check"
            ),
            StockMovement.occurred_at >= start,
            StockMovement.occurred_at <= end,
            StockMovement.branch_id.in_(branch_ids),
            _by_another(StockMovement.created_by_id, ctx),
        )
        .group_by(
            StockMovement.variant_id,
            Product.name,
            Product.local_name,
            ProductVariant.name,
            Product.unit_of_measure,
        )
        .having(moved < 0)
        .order_by(moved, Product.name, StockMovement.variant_id)
    )
    found.lowered = [
        (goods_name(name, local_name, variant, language), -Decimal(quantity), unit)
        for name, local_name, variant, unit, quantity in rows
    ]
    return found


def goods_name(name: str, local_name: str | None, variant: str | None, language: str) -> str:
    said = say_goods(name, local_name, language)
    return short(f"{said} — {variant}" if variant else said)


def _running_out(
    db: Session, ctx: AuthContext, period: reports.DateRange, branch_ids, language: str
) -> list[str]:
    """Of the goods sold that day, those that are nearly gone.

    Only of that day's: what ran out last week was said last week.
    """
    if not ctx.has(Permission.STOCK_VIEW) or not branch_ids:
        return []
    sold = (
        select(SaleLine.variant_id, func.max(Sale.sold_at))
        .join(Sale, Sale.id == SaleLine.sale_id)
        .where(
            Sale.tenant_id == ctx.tenant_id,
            Sale.status == SaleStatus.COMPLETED,
            Sale.sold_at >= period.start_dt,
            Sale.sold_at <= period.end_dt,
            Sale.branch_id.in_(branch_ids),
        )
        .group_by(SaleLine.variant_id)
    )
    sold_today = {variant_id for variant_id, _ in db.execute(sold)}
    if not sold_today:
        return []
    low: dict[uuid.UUID, None] = {
        item.variant_id: None
        for item in low_stock_items(db, ctx.tenant_id, list(branch_ids))
        if item.variant_id in sold_today
    }
    if not low:
        return []
    names = {
        variant_id: goods_name(name, local_name, variant, language)
        for variant_id, name, local_name, variant in db.execute(
            select(ProductVariant.id, Product.name, Product.local_name, ProductVariant.name)
            .join(Product, Product.id == ProductVariant.product_id)
            .where(ProductVariant.id.in_(low))
        )
    }
    return [names[variant_id] for variant_id in low]


def _claims(db: Session, ctx: AuthContext) -> Sum:
    """What customers say on their pages that they paid, and nobody looked into."""
    waiting = Sum()
    if ctx.has(Permission.CREDIT_VIEW):
        claims: list[PaymentClaim] = [one for one, _ in debt_closing.waiting_claims(db, ctx)]
        for claim in claims:
            waiting.add(claim.amount)
    return waiting


# --------------------------------------------------------------------------- #
# The answer
# --------------------------------------------------------------------------- #


def drawer_line(
    voice: Voice,
    *,
    branch_name: str | None,
    counted: Decimal,
    expected: Decimal,
    difference: Decimal,
    has_note: bool,
) -> Line:
    """A drawer that was counted: right, or by how much it is not."""
    if difference == 0:
        said = [voice.say("drawer_right")]
    else:
        amount = voice.money(abs(difference))
        said = [voice.say("drawer_short" if difference < 0 else "drawer_over", amount=amount)]
        said.append(
            voice.say(
                "counted_against", counted=plain_money(counted), expected=plain_money(expected)
            )
        )
        if difference > 0:
            said.append(voice.say("over_why"))
        if has_note:
            said.append(voice.say("has_note"))
    return Line(
        Kind.GOOD if difference == 0 else Kind.LOOK,
        voice.at(branch_name, " ".join(said)),
        Place.CASH,
    )


def _say_drawers(
    voice: Voice, drawers: Sequence[_Drawer], *, several: bool, is_over: bool, minutes: int
) -> list[Line]:
    lines, right = [], []
    for drawer in drawers:
        where = drawer.branch_name if several else None
        if drawer.counted is not None and drawer.difference is not None:
            line = drawer_line(
                voice,
                branch_name=where,
                counted=drawer.counted,
                expected=drawer.expected,
                difference=drawer.difference,
                has_note=drawer.has_note,
            )
            if line.kind == Kind.GOOD:
                right.append(drawer.branch_name)
            else:
                lines.append(line)
        elif is_over:
            if drawer.is_late(minutes):
                kind = Kind.LOOK
                said = [
                    voice.say("drawer_not_counted"),
                    voice.say("should_be", amount=voice.money(drawer.expected)),
                ]
            else:
                kind = Kind.UNCHECKED
                said = [voice.say("drawer_not_counted" if drawer.usual is None else "drawer_not_yet")]
                if not several and drawer.usual is None:
                    said.append(voice.say("how_to_count"))
            lines.append(Line(kind, voice.at(where, " ".join(said)), Place.CASH))
    if right:
        said = (
            voice.say("drawers_right", branches=voice.named(right))
            if several
            else voice.say("drawer_right")
        )
        lines.append(Line(Kind.GOOD, said, Place.CASH))
    return lines


def _say_transfers(voice: Voice, found: _Transfers) -> list[Line]:
    lines = []
    if found.no_money.count:
        said = voice.some(
            "no_money", found.no_money.count, amount=voice.money(found.no_money.total)
        )
        lines.append(Line(Kind.LOOK, said, Place.MONEY_IN))
    if found.quiet_since is not None:
        said = voice.say("phone_quiet", when=voice.when(found.quiet_since))
        if found.blind.count:
            said += " " + voice.some(
                "blind", found.blind.count, amount=voice.money(found.blind.total)
            )
        lines.append(Line(Kind.LOOK, said, Place.MONEY_IN))
    if found.no_sale.count:
        said = voice.say("no_sale", amount=voice.money(found.no_sale.total))
        lines.append(Line(Kind.LOOK, said, Place.MONEY_IN))
    if found.came_in.count:
        said = voice.some("came_in", found.came_in.count, amount=voice.money(found.came_in.total))
        lines.append(Line(Kind.GOOD, said, Place.MONEY_IN))
    if found.unchecked:
        ways = [
            voice.say("by_way", way=voice.way(way), amount=voice.money(amount))
            for way, amount in found.unchecked.items()
        ]
        lines.append(
            Line(Kind.UNCHECKED, voice.say("not_checked", ways=voice.listed(ways)), Place.MONEY_IN)
        )
    return lines


def shelf_lines(voice: Voice, shelf: Shelf, *, branch_name: str | None) -> list[Line]:
    """What the count at one branch came to: a line for each thing there is to say."""
    lines = []

    def tell(kind: Kind, *said: str) -> None:
        # A line begins with a name here, so the branch is not run into it.
        what = " ".join(said)
        if branch_name is not None:
            what = voice.say("goods_at", branch=branch_name, what=what)
        lines.append(Line(kind, what, Place.SHELF))

    if shelf.missing:
        said = [_say_goods(voice, "goods_missing", shelf.missing)]
        worth = sum((one.worth or ZERO for one in shelf.missing), ZERO)
        if len(shelf.missing) > 1 and worth:
            said.append(voice.say("goods_worth", amount=voice.money(worth)))
        if shelf.has_note:
            said.append(voice.say("has_note"))
        tell(Kind.LOOK, *said)
    if shelf.more:
        tell(
            Kind.LOOK,
            _say_goods(voice, "goods_more", shelf.more),
            voice.say("goods_more_why"),
            *([voice.say("has_note")] if shelf.has_note and not shelf.missing else []),
        )
    if shelf.left:
        names = voice.named(shelf.left)
        said = (
            # Begun, and nobody counted: which they were says nothing.
            voice.say("goods_not_counted")
            if len(shelf.left) == shelf.all
            else voice.some("goods_left", len(shelf.left), all=shelf.all, goods=names)
        )
        tell(Kind.UNCHECKED if shelf.is_theirs else Kind.LOOK, said)
    if shelf.is_right:
        tell(Kind.GOOD, voice.some("goods_right", shelf.right))
    elif shelf.right:
        tell(Kind.GOOD, voice.some("goods_right_of", shelf.right, all=shelf.all))
    for name, first, then in shelf.since_told:
        first, then = plain_quantity(first), plain_quantity(then)
        said = voice.say("goods_since_told", name=name, first=first, counted=then)
        tell(Kind.UNCHECKED, said)
    return lines


def _say_goods(voice: Voice, sentence: str, goods: Sequence[Goods]) -> str:
    """One of the goods with all there is to say of it, or a list of several."""
    if len(goods) > 1:
        names = [f"{one.name} {plain_quantity(one.quantity)}" for one in goods]
        return voice.say(f"{sentence}_list", goods=voice.named(names))
    [one] = goods
    fill = {"name": one.name, "count": plain_quantity(one.quantity)}
    if one.worth:
        fill["amount"] = voice.money(one.worth)
    elif sentence == "goods_missing":
        sentence = "goods_missing_plain"
    said = [voice.say(sentence, **fill)]
    said.append(
        voice.say(
            "counted_against" if one.should_be >= 0 else "goods_against_below",
            counted=plain_quantity(one.counted),
            expected=plain_quantity(one.should_be),
        )
    )
    if one.is_counted_once:
        said.append(voice.say("goods_once"))
    return " ".join(said)


def _say_shelves(
    voice: Voice, found: Sequence[Shelf], *, several: bool, is_over: bool, minutes: int
) -> list[Line]:
    lines, right = [], []
    for shelf in found:
        where = shelf.branch_name if several else None
        if shelf.check is None:
            if not is_over:
                continue
            is_late = shelf.usual is not None and shelf.usual <= minutes
            said = voice.say("goods_not_counted" if is_late else "goods_not_yet")
            kind = Kind.LOOK if is_late and shelf.is_habit else Kind.UNCHECKED
            lines.append(Line(kind, voice.at(where, said), Place.SHELF))
        elif shelf.is_going_on:
            if is_over:
                said = voice.at(where, voice.say("goods_going_on"))
                lines.append(Line(Kind.UNCHECKED, said, Place.SHELF))
        elif shelf.is_right and several:
            right.append(shelf.branch_name)
        else:
            lines += [
                line
                for line in shelf_lines(voice, shelf, branch_name=where)
                # How many of them are right is said of the only branch, or of all.
                if not several or line.kind != Kind.GOOD
            ]
    if right:
        said = voice.say("goods_right_at", branches=voice.named(right))
        lines.append(Line(Kind.GOOD, said, Place.SHELF))
    return lines


def _say_changes(voice: Voice, found: _Changes) -> list[Line]:
    lines = []
    if found.cancelled.count:
        said = voice.some(
            "cancelled", found.cancelled.count, amount=voice.money(found.cancelled.total)
        )
        lines.append(Line(Kind.LOOK, said, Place.CANCELLED))
    if found.lowered:
        goods = [
            f"{name} {plain_quantity(quantity)}"
            + ("" if unit in _PIECES else f" {say_unit(unit, voice.language)}")
            for name, quantity, unit in found.lowered
        ]
        lines.append(Line(Kind.LOOK, voice.say("lowered", goods=voice.named(goods)), Place.STOCK))
    return lines


def _say_prices(
    db: Session,
    ctx: AuthContext,
    voice: Voice,
    branch_ids: Sequence[uuid.UUID],
    day: date,
    told_at: datetime | None,
) -> list[Line]:
    """Goods bought that day that still sell for less than they cost.

    With what was bought after the last message, on whichever day.  What they
    cost is not said: it is read where the shop does not see who reads.
    """
    start = day_start(day, voice.timezone)
    if told_at is not None and told_at < start:
        start = told_at
    dear = price_warning.bought_above_price(
        db, ctx, branch_ids, start, day_end(day, voice.timezone)
    )
    # A piece and its carton are one thing to look at.
    names = {
        one.variant_id: goods_name(one.name, one.local_name, one.variant_name, voice.language)
        for one in dear
    }
    if not names:
        return []
    said = voice.some("below_cost", len(names), goods=voice.named(list(names.values())))
    return [Line(Kind.LOOK, said, Place.PRICES)]


def _since_last_time(
    db: Session,
    ctx: AuthContext,
    voice: Voice,
    branches: Sequence[Branch],
    branch_ids: Sequence[uuid.UUID],
    day: date,
    told_at: datetime,
) -> list[Line]:
    """What happened on earlier days after the last message had gone.

    A shop that is still open at eight sells on, and a sale can be cancelled
    once the owner has read that all is good.  Neither goes by unsaid.
    """
    tz_name = ctx.tenant.timezone
    before = day_start(day, tz_name)
    if told_at >= before or not branch_ids:
        return []
    told_day = local_date(told_at, tz_name)
    lines: list[Line] = []

    count, total = db.execute(
        select(func.count(), func.sum(Sale.total_amount)).where(
            Sale.tenant_id == ctx.tenant_id,
            Sale.status == SaleStatus.COMPLETED,
            # By when it was written down: one a phone kept with no
            # connection was sold earlier, and nobody knew of it here.
            Sale.created_at > told_at,
            Sale.sold_at < before,
            Sale.branch_id.in_(branch_ids),
        )
    ).one()
    if count:
        said = voice.some("more_sold", int(count), amount=voice.money(Decimal(total)))
        lines.append(Line(Kind.FIGURE, said, Place.SALES))

    # Money is waited for a quarter of an hour, so the last sales before the
    # message were not said to be without any.
    since = told_at - payment_check.SETTLE_AFTER
    behind = _Transfers()
    for back in range(min((day - told_day).days, 3), 0, -1):
        found = _transfers(db, ctx, day - timedelta(days=back), branch_ids, since=since)
        for mine, theirs in ((behind.no_money, found.no_money), (behind.no_sale, found.no_sale)):
            mine.count += theirs.count
            mine.total += theirs.total
    lines += _say_transfers(voice, behind)
    lines += _say_changes(
        voice,
        _changes(
            db,
            ctx,
            branch_ids,
            told_at + timedelta(microseconds=1),
            before - timedelta(microseconds=1),
            voice.language,
        ),
    )

    late = "late" if told_day == day - timedelta(days=1) else "later"
    told = [
        Line(line.kind, voice.say(late, what=voice.running_on(line.text)), line.place)
        for line in lines
    ]

    # Drawers that were still to be counted then, and never were.
    for back in range(min((day - told_day).days, 3), 0, -1):
        then = day - timedelta(days=back)
        said_at = minutes_into(then, told_at, tz_name) if then == told_day else -1
        for drawer in _drawers(db, ctx, then, branches, None):
            if drawer.counted is None and drawer.usual is not None and drawer.usual > said_at:
                said = voice.say(
                    "drawer_never_counted", weekday=say_weekday(then, voice.language)
                )
                where = drawer.branch_name if len(branches) > 1 else None
                told.append(Line(Kind.LOOK, voice.at(where, said), Place.CASH))
        told += _never_counted(db, ctx, voice, branches, then, said_at, told_at)
    return told


def _never_counted(
    db: Session,
    ctx: AuthContext,
    voice: Voice,
    branches: Sequence[Branch],
    then: date,
    said_at: int,
    told_at: datetime,
) -> list[Line]:
    """Goods that were still to be counted when the last message went, and never were."""
    period = reports.DateRange(then, then, voice.timezone)
    lines = []
    for shelf in shelves(
        db,
        ctx,
        then,
        branches,
        language=voice.language,
        now=utcnow(),
        sold=reports.sales_per_branch(db, ctx, period),
    ):
        if not shelf.is_untouched:
            continue
        if shelf.check is None:
            is_news = shelf.is_habit and shelf.usual is not None and shelf.usual > said_at
        else:
            is_news = shelf.check.rests_at > told_at
        if is_news:
            said = voice.say("goods_never_counted", weekday=say_weekday(then, voice.language))
            where = shelf.branch_name if len(branches) > 1 else None
            lines.append(Line(Kind.LOOK, voice.at(where, said), Place.SHELF))
    return lines


def _paid_at_the_till(
    db: Session, ctx: AuthContext, period: reports.DateRange, branch_ids: Sequence[uuid.UUID]
) -> dict[PaymentMethod, Decimal]:
    """What the day's sales were paid with, by way of paying.

    With the sale itself: a debt that was paid back the same evening is told
    as that, and not here as well.
    """
    rows = db.execute(
        select(Payment.method, func.sum(Payment.amount))
        .join(Sale, Sale.id == Payment.sale_id)
        .where(
            Sale.tenant_id == ctx.tenant_id,
            Sale.status == SaleStatus.COMPLETED,
            Sale.sold_at >= period.start_dt,
            Sale.sold_at <= period.end_dt,
            Sale.branch_id.in_(branch_ids),
            Payment.direction == PaymentDirection.IN,
            Payment.is_reversed.is_(False),
            Payment.method != PaymentMethod.CREDIT_NOTE,
            or_(Payment.credit_transaction_id.is_(None), Payment.paid_at == Sale.sold_at),
        )
        .group_by(Payment.method)
    )
    return {PaymentMethod(method): Decimal(amount) for method, amount in rows if amount}


def _say_figures(
    db: Session,
    ctx: AuthContext,
    voice: Voice,
    period: reports.DateRange,
    branches: Sequence[Branch],
    sold: dict[uuid.UUID, tuple[int, Decimal]],
    money: dict,
) -> list[Line]:
    lines = []
    count = sum(one for one, _ in sold.values())
    total = sum((amount for _, amount in sold.values()), ZERO)
    if count:
        paid = _paid_at_the_till(db, ctx, period, [branch.id for branch in branches])
        ways = [
            voice.say("way", way=voice.way(method), amount=plain_money(amount))
            for method, amount in sorted(
                paid.items(), key=lambda one: (one[0] != PaymentMethod.CASH, -one[1], one[0])
            )
        ]
        owed = total - sum(paid.values(), ZERO)
        if owed > 0:
            ways.append(voice.say("on_credit", amount=plain_money(owed)))
        lines.append(
            Line(Kind.FIGURE, voice.some("sales", count, ways=" · ".join(ways)), Place.SALES)
        )

    totals = money["totals"]
    if Decimal(totals["debts"]):
        said = voice.say("debts_paid", amount=voice.money(Decimal(totals["debts"])))
        lines.append(Line(Kind.FIGURE, said, Place.CASH))
    if Decimal(totals["money_out"]):
        what = [
            voice.say(part, amount=plain_money(Decimal(totals[part])))
            for part in ("expenses", "suppliers", "refunds")
            if Decimal(totals[part])
        ]
        said = voice.say(
            "paid_out", amount=voice.money(Decimal(totals["money_out"])), what=voice.listed(what)
        )
        lines.append(Line(Kind.FIGURE, said, Place.CASH))
    _, returned = reports.returned_in(db, ctx, period)
    if returned:
        said = voice.say("brought_back", amount=voice.money(returned))
        lines.append(Line(Kind.FIGURE, said, Place.SALES))

    if len(branches) > 1 and count:
        busiest = sorted(branches, key=lambda one: (-sold.get(one.id, (0, ZERO))[1], one.name))
        for branch in busiest[:MOST_LISTED]:
            made, amount = sold.get(branch.id, (0, ZERO))
            said = (
                voice.say(
                    "branch_sold",
                    branch=short(branch.name),
                    amount=voice.money(amount),
                    count=f"{made:,}",
                )
                if made
                else voice.say("branch_none", branch=short(branch.name))
            )
            lines.append(Line(Kind.FIGURE, said, Place.SALES))
        if len(branches) > MOST_LISTED:
            lines.append(
                Line(Kind.FIGURE, voice.say("more", count=len(branches) - MOST_LISTED), Place.SALES)
            )
    return lines


def answer_for(
    db: Session,
    ctx: AuthContext,
    day: date,
    *,
    language: str,
    is_over: bool = True,
    told_at: datetime | None = None,
    now: datetime | None = None,
) -> Answer:
    """The one answer to how ``day`` went, for this person and what they may see.

    ``is_over`` is whether the day is being closed.  While it is not, a drawer
    nobody counted yet is nothing to say anything of.  ``told_at`` is when
    this person last had the evening's message: what happened on earlier days
    after it is in this one.
    """
    ctx.require(Permission.REPORT_SALES)
    now = now or utcnow()
    tenant = ctx.tenant
    today = local_today(tenant.timezone)
    voice = Voice(language, tenant.currency, tenant.timezone, today)
    period = reports.DateRange(day, day, tenant.timezone)

    sold = reports.sales_per_branch(db, ctx, period)
    in_sight = _branches(db, ctx)
    branch_ids = [one.id for one in in_sight]
    # One that is closed for good is named only on a day it still sold.
    branches = [one for one in in_sight if one.is_active or one.id in sold] or in_sight
    several = len(branches) > 1
    count = sum(one for one, _ in sold.values())
    total = sum((amount for _, amount in sold.values()), ZERO)
    money = cash.day_money(db, ctx, day, None)

    drawers = _drawers(db, ctx, day, branches, money)
    checks = _say_drawers(
        voice,
        drawers,
        several=several,
        is_over=is_over,
        minutes=minutes_into(day, now, tenant.timezone),
    )
    transfers = _transfers(db, ctx, day, branch_ids)
    checks += _say_transfers(voice, transfers)
    on_shelves = shelves(db, ctx, day, branches, language=language, now=now, sold=sold)
    checks += _say_shelves(
        voice,
        on_shelves,
        several=several,
        is_over=is_over,
        minutes=minutes_into(day, now, tenant.timezone),
    )
    checks += _say_changes(
        voice,
        _changes(
            db,
            ctx,
            branch_ids,
            day_start(day, tenant.timezone),
            day_end(day, tenant.timezone),
            language,
        ),
    )
    checks += _say_prices(db, ctx, voice, branch_ids, day, told_at)
    late = (
        _since_last_time(db, ctx, voice, branches, branch_ids, day, told_at)
        if told_at is not None
        else []
    )
    checks += [line for line in late if line.kind != Kind.FIGURE]

    figures = _say_figures(db, ctx, voice, period, branches, sold, money)
    figures += [line for line in late if line.kind == Kind.FIGURE]
    is_empty = not checks and not figures

    waiting = []
    if day == today:
        goods = _running_out(db, ctx, period, branch_ids, language)
        if goods:
            figures.append(
                Line(
                    Kind.FIGURE,
                    voice.say("running_out", goods=voice.named(goods)),
                    Place.RESTOCK,
                )
            )
        claims = _claims(db, ctx)
        if claims.count:
            said = voice.some("claims", claims.count, amount=voice.money(claims.total))
            waiting.append(Line(Kind.WAITING, said, Place.DEBTS))
        if ctx.has(Permission.SHOP_VIEW):
            orders = commerce.orders_waiting(db, ctx.tenant_id)
            if orders:
                waiting.append(Line(Kind.WAITING, voice.some("orders", orders), Place.ORDERS))

    looks = [line for line in checks if line.kind == Kind.LOOK]
    good = [line for line in checks if line.kind == Kind.GOOD]
    unchecked = [line for line in checks if line.kind == Kind.UNCHECKED]
    if looks:
        state = State.LOOK
    elif not is_over:
        state = State.PLAIN if count else State.EMPTY
    elif good:
        state = State.FINE if unchecked else State.GOOD
    else:
        state = State.PLAIN if count else State.EMPTY

    if len(looks) > MOST_LISTED:
        more = len(looks) - MOST_LISTED
        listed = [*looks[:MOST_LISTED], Line(Kind.NOTE, voice.say("more", count=more))]
    else:
        listed = looks
    return Answer(
        day=day,
        state=state,
        is_over=is_over,
        lines=[
            Line(Kind.ANSWER, _headline(voice, state, len(looks), count, total, day, is_over)),
            Line(
                Kind.SHOP,
                voice.say(
                    "shop",
                    shop=short(tenant.name),
                    weekday=say_weekday(day, language),
                    day=say_day(day, language, today=today),
                ),
            ),
            *listed,
            *good,
            *unchecked,
            *figures,
            *waiting,
        ],
        is_empty=is_empty,
        counted_to=max((one.counted_at for one in drawers if one.counted_at), default=None),
        goods_to=max(
            (
                one.check.rests_at
                for one in on_shelves
                if one.check is not None and one.check.counted_at and not one.is_going_on
            ),
            default=None,
        ),
    )


def _headline(
    voice: Voice, state: State, looks: int, count: int, total: Decimal, day: date, is_over: bool
) -> str:
    said = []
    if state == State.LOOK:
        said.append(voice.some("look", looks))
    elif state in (State.GOOD, State.FINE):
        said.append(voice.say(str(state)))
    when = "so_far" if not is_over else "today" if day == voice.today else "then"
    if count:
        said.append(voice.say(f"sold_{when}", amount=voice.money(total)))
    else:
        said.append(voice.say(f"none_{when}"))
    return " ".join(said)


# --------------------------------------------------------------------------- #
# As Telegram shows it
# --------------------------------------------------------------------------- #

_MARKS = {
    State.LOOK: "⚠️",
    State.GOOD: "✅",
    State.FINE: "✅",
    State.PLAIN: "🌙",
    State.EMPTY: "🌙",
}
#: What stands together, with a gap between.
_BLOCKS = (
    (Kind.ANSWER, Kind.SHOP),
    (Kind.LOOK, Kind.NOTE),
    (Kind.GOOD, Kind.UNCHECKED),
    (Kind.FIGURE,),
    (Kind.WAITING,),
)


def as_html(answer: Answer) -> str:
    """The message in Telegram's own few tags."""
    blocks = []
    number = 0
    for kinds in _BLOCKS:
        block = []
        for line in answer.lines:
            if line.kind not in kinds:
                continue
            said = escape(line.text, quote=False)
            if line.kind == Kind.ANSWER:
                mark = _MARKS[answer.state] if answer.is_over or answer.looks else "🕒"
                said = f"<b>{mark} {said}</b>"
            elif line.kind == Kind.LOOK:
                number += 1
                said = f"{number}. {said}"
            elif line.kind == Kind.GOOD:
                said = f"✔️ {said}"
            elif line.kind == Kind.UNCHECKED:
                said = f"– {said}"
            elif line.kind == Kind.WAITING:
                said = f"⏳ {said}"
            block.append(said)
        if block:
            blocks.append("\n".join(block))
    return "\n\n".join(blocks)
