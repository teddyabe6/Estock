"""A shop in the evening, and a Telegram that keeps what is said there."""

from __future__ import annotations

import re
from collections.abc import Iterator
from contextlib import contextmanager, nullcontext
from datetime import UTC, date, datetime, time, timedelta
from decimal import Decimal

from sqlalchemy import select

from app.core.permissions import RoleName
from app.models.cash import CashCount
from app.models.evening import EveningReader
from app.models.sales import PaymentMethod
from app.services import (
    cash,
    day_answer,
    evening_message,
    expenses,
    inventory,
    spot_check,
    telegram,
    telegram_bot,
)
from app.services.sales import PaymentInput, SaleInput, SaleLineInput, create_sale, void_sale
from app.services.telegram import Telegram, TelegramError
from tests.debts import Shop, one_clock
from tests.test_payment_check import ADDIS, Clock

EVENING = "/api/v1/evening-message"
KEY = "7300000001:" + "stand-in_for_a_key_nobody_was_given"


@contextmanager
def evening_clock(monkeypatch) -> Iterator[Clock]:
    """One clock for the shop, the drawer, the stock and the message.

    It begins on a Tuesday noon, some days ago: long enough for the days
    after it to have been as well.
    """
    with one_clock(
        monkeypatch,
        cash,
        day_answer,
        evening_message,
        expenses,
        inventory,
        spot_check,
        telegram,
        telegram_bot,
    ) as clock:
        noon = clock.now.astimezone(ADDIS)
        clock.now -= timedelta(days=(noon.weekday() - 1) % 7)
        yield clock


class PretendTelegram(Telegram):
    """Telegram, as far as the bot can tell."""

    def __init__(self) -> None:
        super().__init__(KEY, "https://telegram.test")
        #: Every message, oldest first, as it was asked for.
        self.said: list[dict] = []
        self.calls: list[tuple[str, dict]] = []
        #: What the next calls end in, one after the other.
        self.troubles: list[TelegramError | None] = []
        self.blocked_by: set[int] = set()
        #: Answers to other questions, by their name.
        self.answers: dict[str, object] = {
            "getMe": {"id": self.id, "username": "suqe_test_bot", "first_name": "ሱቄ"}
        }

    def call(self, method, *, patience=15.0, **fields):
        fields = {name: value for name, value in fields.items() if value is not None}
        self.calls.append((method, fields))
        if self.troubles and (trouble := self.troubles.pop(0)) is not None:
            raise trouble
        if method == "sendMessage":
            if fields["chat_id"] in self.blocked_by:
                raise TelegramError(403, "Forbidden: bot was blocked by the user")
            self.said.append(fields)
            return {"message_id": len(self.said)}
        return self.answers.get(method)

    def to(self, chat_id: int) -> list[str]:
        return [one["text"] for one in self.said if one["chat_id"] == chat_id]


class Person:
    """Somebody with Telegram on their phone."""

    def __init__(self, bot: telegram_bot.Bot, chat_id: int, name: str, kind="private") -> None:
        self.bot, self.id, self.name, self.kind = bot, chat_id, name, kind

    def _sends(self, update: dict) -> None:
        # What the shop did until now is there to be read, as it really is.
        with self.bot.sessions() as db:
            db.commit()
        self.bot.take({"update_id": 1, **update})

    def writes(self, text: str) -> list[str]:
        """Write to the bot, and read what it answers."""
        before = len(self.reads)
        self._sends(
            {
                "message": {
                    "chat": {"id": self.id, "type": self.kind, "first_name": self.name},
                    "text": text,
                },
            }
        )
        return self.reads[before:]

    def blocks(self) -> None:
        self._sends(
            {
                "my_chat_member": {
                    "chat": {"id": self.id, "type": "private"},
                    "new_chat_member": {"status": "kicked"},
                },
            }
        )

    @property
    def reads(self) -> list[str]:
        return self.bot.telegram.to(self.id)


class Evening(Shop):
    """A shop with a till, a drawer, a phone that passes money on, and a bot."""

    def __init__(self, client, business, clock, *, banks=None) -> None:
        super().__init__(client, business, clock, banks=banks)
        self.db = business.db
        self.telegram = PretendTelegram()
        telegram.set_telegram(self.telegram)
        telegram.keep_bot(self.db, self.telegram.answers["getMe"])
        self.bot = telegram_bot.Bot(self.telegram, sessions=lambda: nullcontext(self.db))
        self.sender = evening_message.Sender(clock=lambda: clock.now.timestamp())
        self.db.commit()

    # ---------------------------------------------------------------- the day

    def at(self, hour: int, minute: int = 0, *, days: int = 0) -> datetime:
        """Go to a time of day by the shop's clock, today or some days on."""
        day = self.clock.day + timedelta(days=days)
        self.clock.now = datetime.combine(day, time(hour, minute), tzinfo=ADDIS).astimezone(UTC)
        return self.clock.now

    def sale(self, *paid, amount=None, product=None, ctx=None, branch=None, customer=None):
        """A sale paid with ``("cash", 100), ("telebirr", 50)``, the rest on credit."""
        total = Decimal(amount if amount is not None else sum(one[1] for one in paid))
        product = product or self.product
        price = product.default_variant.selling_price
        self.clock.on(seconds=1)
        return create_sale(
            self.db,
            ctx or self.business.ctx,
            SaleInput(
                lines=[
                    SaleLineInput(
                        variant_id=product.default_variant.id, quantity=total / Decimal(price)
                    )
                ],
                payments=[
                    PaymentInput(method=PaymentMethod(method), amount=Decimal(money))
                    for method, money in paid
                ],
                customer_id=customer.id if customer else None,
                branch_id=branch.id if branch else None,
            ),
        ).sale

    def cancels(self, sale, ctx=None) -> None:
        void_sale(self.db, ctx or self.business.ctx, sale.id, reason="Rung up by mistake")

    def counts(self, counted, *, ctx=None, day: date | None = None, branch=None, **more) -> None:
        cash.count_drawer(
            self.db,
            ctx or self.business.ctx,
            day=day or self.clock.day,
            branch_id=(branch or self.business.branch).id,
            opening_float=Decimal(more.pop("opening", 0)),
            counted=Decimal(counted),
            **more,
        )
        self.db.commit()

    def used_to_count_at(self, hour: int, minute: int = 0, *, days: int = 5, branch=None) -> None:
        """The drawer was counted at that time on each of the last days."""
        for back in range(1, days + 1):
            day = self.clock.day - timedelta(days=back)
            self.db.add(
                CashCount(
                    tenant_id=self.business.tenant.id,
                    branch_id=(branch or self.business.branch).id,
                    day=day,
                    opening_float=0,
                    cash_in=0,
                    cash_out=0,
                    expected=0,
                    counted=0,
                    difference=0,
                    counted_at=datetime.combine(day, time(hour, minute), tzinfo=ADDIS),
                )
            )
        self.db.commit()

    # ------------------------------------------------------------- the answer

    def answer(self, language="en", *, ctx=None, day=None, **more) -> day_answer.Answer:
        answer = day_answer.answer_for(
            self.db, ctx or self.business.ctx, day or self.clock.day, language=language, **more
        )
        self.db.commit()
        return answer

    def says(self, language="en", **more) -> list[str]:
        """Every line of the answer after the shop and the day."""
        return [line.text for line in self.answer(language, **more).lines[2:]]

    # ------------------------------------------------------------ on Telegram

    def person(self, chat_id=777, name="Abebe", kind="private") -> Person:
        return Person(self.bot, chat_id, name, kind)

    def code(self, headers=None, language="en") -> str:
        answer = self.client.post(
            f"{EVENING}/code", headers={**(headers or self.owner), "Accept-Language": language}
        )
        assert answer.status_code == 200, answer.text
        return answer.json()["code"]

    def connects(self, headers=None, *, chat_id=777, name="Abebe", language="en") -> Person:
        person = self.person(chat_id, name)
        assert person.writes(f"/start {self.code(headers, language)}")
        return person

    def passes(self) -> int:
        """The worker looks whether anything is due."""
        self.db.commit()
        return self.sender.run(self.db, self.telegram)

    def state(self, headers=None, **more) -> dict:
        answer = self.client.get(EVENING, headers={**(headers or self.owner), **more})
        assert answer.status_code == 200, answer.text
        return answer.json()

    def reader(self) -> EveningReader | None:
        self.db.expire_all()
        return self.db.execute(
            select(EveningReader).where(EveningReader.tenant_id == self.business.tenant.id)
        ).scalar_one_or_none()

    def manager(self, **more):
        """Somebody else who may see the sales: the session and what they may do."""
        user, ctx = self.business.add_user(RoleName.MANAGER, **(more or {"all_branches": True}))
        return self.business.headers(user), ctx


def plain(html: str) -> str:
    """A message without its tags."""
    return re.sub(r"</?(b|i)>", "", html).replace("&lt;", "<").replace("&gt;", ">").replace("&amp;", "&")
