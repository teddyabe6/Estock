"""Talking to Telegram itself: asking, listening, and what goes wrong.

(services/telegram, services/telegram_bot, workers/scheduler)
"""

from __future__ import annotations

import json
import logging
import threading
from contextlib import nullcontext
from datetime import timedelta

import httpx
import pytest

from app.core.config import settings
from app.models.evening import TelegramBot
from app.services import telegram, telegram_bot
from app.services.telegram import Telegram, TelegramError
from app.services.telegram_bot import Listener, dress
from app.workers import scheduler
from tests.evenings import KEY, PretendTelegram


def _bot(answer) -> tuple[Telegram, list[httpx.Request]]:
    """A bot whose questions are answered by ``answer``, a function or a response."""
    asked: list[httpx.Request] = []

    def _handle(request: httpx.Request) -> httpx.Response:
        asked.append(request)
        return answer(request) if callable(answer) else answer

    bot = Telegram(KEY, "https://telegram.test/")
    bot._client = httpx.Client(transport=httpx.MockTransport(_handle))
    return bot, asked


def _refusal(code: int, said: str, **parameters) -> httpx.Response:
    body = {"ok": False, "error_code": code, "description": said}
    if parameters:
        body["parameters"] = parameters
    return httpx.Response(code, json=body)


# --------------------------------------------------------------------------- #
# Asking
# --------------------------------------------------------------------------- #


def test_a_message_is_asked_for_as_telegram_wants_it():
    bot, asked = _bot(httpx.Response(200, json={"ok": True, "result": {"message_id": 1}}))
    bot.send(777, "<b>Good</b>", quietly=True, keys={"inline_keyboard": []})
    assert str(asked[0].url) == f"https://telegram.test/bot{KEY}/sendMessage"
    assert json.loads(asked[0].content) == {
        "chat_id": 777,
        "text": "<b>Good</b>",
        "parse_mode": "HTML",
        "link_preview_options": {"is_disabled": True},
        "disable_notification": True,
        "reply_markup": {"inline_keyboard": []},
    }
    # What was not asked for is left out, rather than said to be nothing.
    bot.send(777, "x")
    assert "reply_markup" not in json.loads(asked[1].content)


@pytest.mark.parametrize(
    ("answer", "code", "is_gone", "may_pass", "is_wrong_key"),
    [
        (_refusal(403, "Forbidden: bot was blocked by the user"), 403, True, False, False),
        (_refusal(400, "Bad Request: chat not found"), 400, True, False, False),
        (_refusal(400, "Bad Request: can't parse entities"), 400, False, False, False),
        (_refusal(401, "Unauthorized"), 401, False, False, True),
        (_refusal(429, "Too Many Requests: retry after 7", retry_after=7), 429, False, True, False),
        (_refusal(500, "Internal Server Error"), 500, False, True, False),
        (httpx.Response(502, text="<html>Bad gateway</html>"), 502, False, True, False),
        (httpx.Response(200, text="<html>Welcome to the hotel</html>"), 502, False, True, False),
        (httpx.Response(200, json=["not", "telegram"]), 502, False, True, False),
    ],
)
def test_what_telegram_answers_is_told_apart(answer, code, is_gone, may_pass, is_wrong_key):
    bot, _ = _bot(answer)
    with pytest.raises(TelegramError) as caught:
        bot.call("sendMessage", chat_id=1, text="x")
    trouble = caught.value
    assert (trouble.code, trouble.is_gone) == (code, is_gone)
    assert (trouble.may_pass, trouble.is_wrong_key) == (may_pass, is_wrong_key)
    assert trouble.retry_after == (7 if code == 429 else None)


def test_the_key_is_never_in_an_error_or_in_the_log(caplog):
    def _lost(request):
        raise httpx.ConnectError(f"no route to {request.url}", request=request)

    bot, _ = _bot(_lost)
    with caplog.at_level(logging.DEBUG), pytest.raises(TelegramError) as caught:
        bot.call("getMe")
    assert (caught.value.code, caught.value.may_pass) == (0, True)
    assert str(caught.value) == "Telegram could not be reached: ConnectError"
    # Nor in what Python prints of where it came from.
    assert caught.value.__cause__ is None and caught.value.__suppress_context__
    secret = KEY.split(":")[1]
    assert secret not in caplog.text
    fine, _ = _bot(httpx.Response(200, json={"ok": True, "result": True}))
    with caplog.at_level(logging.INFO):
        fine.call("getMe")
    assert secret not in caplog.text


@pytest.mark.parametrize("key", ["", "abc", "7300000001", "7300000001:short", KEY + " and more"])
def test_what_is_not_a_key_is_no_bot(monkeypatch, key, caplog):
    if key:
        with pytest.raises(ValueError):
            Telegram(key)
    monkeypatch.setattr(settings, "telegram_bot_token", key)
    assert telegram.get_telegram() is None
    assert "stand-in" not in caplog.text


def test_the_bot_is_the_one_whose_key_is_set(monkeypatch):
    monkeypatch.setattr(settings, "telegram_bot_token", f" {KEY}\n")
    bot = telegram.get_telegram()
    assert bot.id == 7300000001
    assert telegram.get_telegram() is bot
    other = "7300000002:" + "b" * 35
    monkeypatch.setattr(settings, "telegram_bot_token", other)
    assert telegram.get_telegram().id == 7300000002


# --------------------------------------------------------------------------- #
# Listening
# --------------------------------------------------------------------------- #


class Told(PretendTelegram):
    """A Telegram people have written to: each question gets the next answer."""

    def __init__(self, *batches) -> None:
        super().__init__()
        self.batches = list(batches)

    def call(self, method, *, patience=15.0, **fields):
        if method == "getUpdates":
            self.calls.append((method, {k: v for k, v in fields.items() if v is not None}))
            batch = self.batches.pop(0) if self.batches else []
            if isinstance(batch, Exception):
                raise batch
            return batch
        return super().call(method, patience=patience, **fields)

    def asked(self, method: str) -> list[dict]:
        return [fields for name, fields in self.calls if name == method]


def _hello(update_id: int, chat_id=5) -> dict:
    chat = {"id": chat_id, "type": "private", "first_name": "Somebody"}
    return {"update_id": update_id, "message": {"chat": chat, "text": "/start"}}


def _listener(db, bot) -> Listener:
    return Listener(bot, sessions=lambda: nullcontext(db), clock=lambda: 0.0)


def test_each_message_is_answered_once_and_not_asked_for_again(db):
    bot = Told([_hello(41), _hello(42)], [_hello(43)])
    listener = _listener(db, bot)
    assert [listener.once() for _ in range(3)] == [0.0, 0.0, 0.0]
    assert [fields.get("offset") for fields in bot.asked("getUpdates")] == [None, 43, 44]
    assert len(bot.said) == 3
    # It waits at Telegram's door, instead of knocking all the time.
    assert bot.asked("getUpdates")[0]["timeout"] == telegram_bot.OPEN_FOR
    assert bot.asked("getUpdates")[0]["allowed_updates"] == ["message", "my_chat_member"]


def test_after_a_quiet_week_telegram_counts_somewhere_else(db):
    """Its numbers go on from anywhere then, a lower one too (Bot API, ``Update``)."""
    bot = Told([_hello(900_000_000)], [], [_hello(17)], [])
    listener = _listener(db, bot)
    for _ in range(4):
        listener.once()
    # Asked once more with its number, the message is done with; then anew.
    asked = [fields.get("offset") for fields in bot.asked("getUpdates")]
    assert asked == [None, 900_000_001, None, 18]
    assert len(bot.said) == 2


def test_the_bot_is_known_to_the_apps_once_telegram_said_who_it_is(db):
    bot = Told([])
    telegram.set_telegram(bot)
    assert telegram.current_bot(db) is None
    _listener(db, bot).once()
    row = telegram.current_bot(db)
    assert (row.id, row.username, row.name) == (bot.id, "suqe_test_bot", "ሱቄ")
    assert telegram.is_working(row)
    # Not heard from for a while, it does not work, whatever was said last.
    row.heard_at -= timedelta(minutes=11)
    assert not telegram.is_working(row)


def test_one_message_that_breaks_something_does_not_stop_the_rest(db, monkeypatch):
    bot = Told([_hello(1), _hello(2, chat_id=6)])
    listener = _listener(db, bot)
    take = telegram_bot.Bot.take

    def _breaks_on_the_first(self, update):
        if update["update_id"] == 1:
            raise RuntimeError("something nobody thought of")
        return take(self, update)

    monkeypatch.setattr(telegram_bot.Bot, "take", _breaks_on_the_first)
    assert listener.once() == 0.0
    listener.once()
    assert [one["chat_id"] for one in bot.said] == [6]
    assert bot.asked("getUpdates")[1]["offset"] == 3


@pytest.mark.parametrize(
    "update",
    [
        {"update_id": 1},
        {"update_id": 1, "message": {}},
        {"update_id": 1, "message": {"chat": {"id": 5, "type": "private"}, "sticker": {}}},
        {"update_id": 1, "message": {"chat": {}, "text": "/start"}},
        {"update_id": 1, "my_chat_member": {"chat": {"id": 5}, "new_chat_member": None}},
        {"update_id": 1, "edited_message": {"text": "/start"}},
    ],
)
def test_what_is_not_words_is_left_alone(db, update):
    bot = Told([update])
    assert _listener(db, bot).once() == 0.0
    assert bot.said == []


def test_a_bot_that_called_somewhere_else_is_called_back(db):
    conflict = TelegramError(
        409, "Conflict: can't use getUpdates method while webhook is active"
    )
    bot = Told(conflict, [_hello(1)])
    listener = _listener(db, bot)
    assert listener.once() == 0.0
    assert len(bot.asked("deleteWebhook")) == 1
    listener.once()
    assert len(bot.said) == 1


def test_two_that_listen_for_one_bot_is_kept_as_its_trouble(db):
    bot = Told([], TelegramError(409, "Conflict: terminated by other getUpdates request"), [])
    telegram.set_telegram(bot)
    listener = _listener(db, bot)
    listener.once()
    assert listener.once() == 1.0
    row = telegram.current_bot(db)
    assert "terminated by other getUpdates request" in row.trouble
    since = row.trouble_since
    assert since is not None and not telegram.is_working(row)
    # Over, it works again.
    assert listener.once() == 0.0
    assert row.trouble is None and telegram.is_working(row)


def test_it_rests_longer_each_time_and_no_longer_than_a_minute(db):
    lost = [TelegramError(0, "Telegram could not be reached: ConnectTimeout")] * 9
    bot = Told([], *lost, [], TelegramError(0, "again"))
    listener = _listener(db, bot)
    listener.once()
    assert [listener.once() for _ in range(9)] == [1, 2, 4, 8, 16, 32, 60, 60, 60]
    # Heard once, it begins from the start.
    assert [listener.once() for _ in range(2)] == [0, 1]


def test_as_long_as_telegram_says_and_a_wrong_key_a_minute(db):
    bot = Told(
        [], TelegramError(429, "Too Many Requests", retry_after=33), TelegramError(401, "Unauthorized")
    )
    listener = _listener(db, bot)
    listener.once()
    assert [listener.once() for _ in range(2)] == [33, 60]
    # Who it is, is asked again: it may be another key by then.
    listener.once()
    assert len(bot.asked("getMe")) == 2


def test_trouble_with_the_database_does_not_end_it(db):
    bot = Told([], [_hello(1)])
    broken = [True]

    def _sessions():
        if broken.pop() if broken else False:
            raise RuntimeError("the database restarts")
        return nullcontext(db)

    listener = Listener(bot, sessions=_sessions, clock=lambda: 0.0)
    assert listener.once() == 1.0
    assert listener.once() == 0.0


def test_it_ends_when_it_is_told_to(db):
    stop = threading.Event()

    class _Stops(Told):
        def call(self, method, **fields):
            if method == "getUpdates" and self.asked("getUpdates"):
                stop.set()
            return super().call(method, **fields)

    listener = Listener(_Stops([]), sessions=lambda: nullcontext(db), stop=stop)
    thread = threading.Thread(target=listener.run)
    thread.start()
    thread.join(timeout=5)
    assert not thread.is_alive()


# --------------------------------------------------------------------------- #
# What the bot says of itself
# --------------------------------------------------------------------------- #


def test_the_bot_is_dressed_once_and_in_both_languages(db):
    bot = Told([])
    _listener(db, bot).once()
    assert [one.get("language_code") for one in bot.asked("setMyCommands")] == [None, "am"]
    commands = bot.asked("setMyCommands")[1]["commands"]
    assert commands[0] == {"command": "today", "description": "ዛሬ እንዴት ነው?"}
    assert len(bot.asked("setMyDescription")) == len(bot.asked("setMyShortDescription")) == 2

    # Telegram lets it be changed only so often: what is right is left.
    class _Dressed(Told):
        def call(self, method, **fields):
            language = "am" if fields.get("language_code") == "am" else "en"
            answers = {
                "getMyCommands": [
                    {"command": name, "description": what}
                    for name, what in telegram_bot.COMMANDS[language]
                ],
                "getMyShortDescription": {"short_description": telegram_bot.ABOUT[language]},
                "getMyDescription": {"description": telegram_bot.BEFORE_START[language]},
            }
            answer = super().call(method, **fields)
            return answers.get(method, answer)

    bot = _Dressed()
    dress(bot)
    assert [name for name, _ in bot.calls if name.startswith("set")] == []


def test_a_bot_that_cannot_be_dressed_still_listens(db):
    class _Refuses(Told):
        def call(self, method, **fields):
            if method == "setMyCommands":
                raise TelegramError(429, "Too Many Requests", retry_after=3600)
            return super().call(method, **fields)

    bot = _Refuses([_hello(1)])
    assert _listener(db, bot).once() == 0.0
    assert len(bot.said) == 1


# --------------------------------------------------------------------------- #
# The worker
# --------------------------------------------------------------------------- #


class _Turns(threading.Event):
    """Lets the worker go round a few times, and keeps how long it rested."""

    def __init__(self, turns: int) -> None:
        super().__init__()
        self.turns, self.rests = turns, []

    def wait(self, timeout=None):
        self.rests.append(timeout)
        if len(self.rests) >= self.turns:
            self.set()
        return self.is_set()


@pytest.fixture
def worker(monkeypatch):
    done = {"jobs": 0, "evenings": 0, "listening": 0}
    monkeypatch.setattr(
        scheduler, "run_daily_jobs", lambda: done.__setitem__("jobs", done["jobs"] + 1)
    )
    monkeypatch.setattr(
        scheduler,
        "send_evening_messages",
        lambda sender, bot: done.__setitem__("evenings", done["evenings"] + 1),
    )
    monkeypatch.setattr(
        scheduler.Listener, "run", lambda self: done.__setitem__("listening", done["listening"] + 1)
    )
    return done


def test_the_worker_looks_every_little_while_and_does_its_jobs_every_hour(worker):
    telegram.set_telegram(PretendTelegram())
    turns = _Turns(5)
    scheduler.run_forever(3600, stop=turns)
    assert worker == {"jobs": 1, "evenings": 5, "listening": 1}
    assert set(turns.rests) == {scheduler.EVENING_SECONDS}


def test_without_a_bot_the_worker_does_as_it_always_did(worker):
    turns = _Turns(1)
    scheduler.run_forever(3600, stop=turns)
    assert worker == {"jobs": 1, "evenings": 0, "listening": 0}
    assert 3590 < turns.rests[0] <= 3600


def test_docker_asks_the_worker_to_stop_and_it_does(monkeypatch):
    import os
    import signal

    asked = {}

    def _runs(interval, *, stop):
        asked["interval"] = interval
        os.kill(os.getpid(), signal.SIGTERM)
        asked["stopped"] = stop.wait(5)

    monkeypatch.setattr(scheduler, "run_forever", _runs)
    monkeypatch.setattr("sys.argv", ["scheduler", "--loop", "--interval", "60"])
    before = signal.getsignal(signal.SIGTERM)
    try:
        scheduler.main()
    finally:
        signal.signal(signal.SIGTERM, before)
    assert asked == {"interval": 60, "stopped": True}


def test_an_evening_that_fails_does_not_end_the_worker(monkeypatch, db):
    monkeypatch.setattr(scheduler, "SessionLocal", lambda: nullcontext(db))

    class _Fails:
        def run(self, db, bot):
            raise RuntimeError("something nobody thought of")

    assert scheduler.send_evening_messages(_Fails(), PretendTelegram()) == 0


def test_the_bots_row_is_not_a_shops(db):
    """Nothing of a shop is in it, and erasing a shop leaves it."""
    assert "tenant_id" not in TelegramBot.__table__.c
