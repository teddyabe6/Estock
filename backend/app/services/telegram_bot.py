"""What the bot on Telegram answers, and listening to what people write to it.

(docs/evening-message.md)

Only in a chat between one person and the bot, and only to somebody the app
gave a number to.  Whoever else finds the bot is told what it is for.
"""

from __future__ import annotations

import logging
import re
import threading
import time
from collections.abc import Callable
from dataclasses import dataclass
from html import escape

from sqlalchemy.orm import Session

from app.core.db import SessionLocal, utcnow
from app.core.ratelimit import RateLimited, RateLimiter
from app.models.evening import EveningReader
from app.models.platform import Tenant
from app.services import day_answer, evening_message, telegram
from app.services.evening_message import Chat, Ready
from app.services.telegram import Telegram, TelegramError

logger = logging.getLogger("estock.telegram")

#: How long Telegram keeps a question open when nobody writes.
OPEN_FOR = 50
#: Telegram answering is written down no more often than this, in seconds.
HEARD_EVERY = 120
#: The longest rest after trouble, in seconds.
LONGEST_REST = 60

#: Numbers that were wrong, by chat: a hundred million numbers, five tries.
wrong_code_limiter = RateLimiter("telegram-code", limit=5, window_seconds=3600)
#: What one chat may have answered: every answer is worked out afresh.
chat_limiter = RateLimiter("telegram-chat", limit=20, window_seconds=300)

_COMMAND = re.compile(r"/([A-Za-z_]+)(?:@[A-Za-z0-9_]+)?(?:\s+(.*))?", re.DOTALL)

SAID = {
    "en": {
        "hello": (
            "This is Suqe's bot. Every evening it tells you how the day went at your shop: "
            "all is good, or where to look.\n\n"
            "To begin, open Suqe: More › Evening message, and press Connect Telegram. "
            "Or write here the number you see there."
        ),
        "wrong_code": (
            "That number does not work. Take a new one in Suqe: More › Evening message."
        ),
        "too_many": "Too many wrong numbers. Try again in an hour.",
        "only_alone": (
            "I only write to one person at a time, because this is your shop's business. "
            "Open a chat with me alone, and take a new number in Suqe."
        ),
        "connected": (
            "<b>Connected.</b> Every evening at {time} you read here how the day went "
            "at {shop}. To ask before that, press the button below."
        ),
        "is_on": "You get the evening message of {shop} every evening at {time}.",
        "back_on": "The evening message of {shop} comes again, every evening at {time}.",
        "stopped": (
            "Stopped. The evening message does not come any more. "
            "To have it again, press /start."
        ),
        "moved": "The evening message of {shop} now goes to another Telegram.",
        "help": (
            "Every evening I tell you how the day went at your shop. "
            "To ask before that, press the button below, or write anything.\n\n"
            "To stop: /stop\nTo change the time or the language, open Suqe: "
            "More › Evening message."
        ),
        "no_shop": (
            "There is no shop to tell you about any more. "
            "Ask the owner, or connect again in Suqe."
        ),
        "trouble": "That did not work just now. Try again in a few minutes.",
        "ask": "How is today going?",
    },
    "am": {
        "hello": (
            "ይህ የሱቄ ቦት ነው። የሱቅዎን ውሎ በየማታው ይነግርዎታል፦ ሁሉም ልክ ነው፣ ወይም የት እንደሚመለከቱ።\n\n"
            "ለመጀመር ሱቄን ይክፈቱ፦ ተጨማሪ › የማታ መልዕክት፣ ከዚያ «ቴሌግራም ያገናኙ» የሚለውን ይንኩ። "
            "ወይም እዚያ ያለውን ቁጥር እዚህ ይጻፉ።"
        ),
        "wrong_code": "ይህ ቁጥር አይሰራም። አዲስ ቁጥር ከሱቄ ይውሰዱ፦ ተጨማሪ › የማታ መልዕክት።",
        "too_many": "ብዙ የተሳሳቱ ቁጥሮች ገብተዋል። ከአንድ ሰዓት በኋላ ይሞክሩ።",
        "only_alone": (
            "የምጽፈው ለአንድ ሰው ብቻ ነው፤ የሱቅዎ ጉዳይ የእርስዎ ብቻ ነውና። "
            "ከእኔ ጋር ብቻዎን ይክፈቱ፤ ከሱቄም አዲስ ቁጥር ይውሰዱ።"
        ),
        "connected": (
            "<b>ተገናኝቷል።</b> የ{shop} ውሎ በየቀኑ {time} ላይ እዚህ ይነገርዎታል። "
            "ከዚያ በፊት ለማወቅ ከታች ያለውን ቁልፍ ይንኩ።"
        ),
        "is_on": "የ{shop} የማታ መልዕክት በየቀኑ {time} ላይ ይመጣልዎታል።",
        "back_on": "የ{shop} የማታ መልዕክት እንደገና በየቀኑ {time} ላይ ይመጣል።",
        "stopped": "ቆሟል። ከእንግዲህ የማታ መልዕክት አይመጣም። እንደገና ከፈለጉ /start ይንኩ።",
        "moved": "የ{shop} የማታ መልዕክት ከአሁን በኋላ ወደ ሌላ ቴሌግራም ይሄዳል።",
        "help": (
            "የሱቅዎን ውሎ በየማታው እነግርዎታለሁ። ከዚያ በፊት ለማወቅ ከታች ያለውን ቁልፍ ይንኩ፣ "
            "ወይም ማንኛውንም ነገር ይጻፉ።\n\n"
            "ለማቆም፦ /stop\nሰዓቱን ወይም ቋንቋውን ለመቀየር በሱቄ፦ ተጨማሪ › የማታ መልዕክት።"
        ),
        "no_shop": "ከእንግዲህ የምነግርዎት ሱቅ የለም። ባለቤቱን ይጠይቁ፣ ወይም በሱቄ እንደገና ያገናኙ።",
        "trouble": "አሁን አልተሳካም። ከደቂቃዎች በኋላ እንደገና ይሞክሩ።",
        "ask": "ዛሬ እንዴት ነው?",
    },
}

#: The menu beside the box people write in, and what stands under the bot's name.
COMMANDS = {
    "en": (
        ("today", "How is today going?"),
        ("stop", "Stop the evening message"),
        ("help", "What this bot does"),
    ),
    "am": (
        ("today", "ዛሬ እንዴት ነው?"),
        ("stop", "የማታ መልዕክቱን ያቁሙ"),
        ("help", "ይህ ቦት ምን ያደርጋል?"),
    ),
}
ABOUT = {
    "en": "How the day went at your shop, every evening. For shops that use Suqe.",
    "am": "የሱቅዎ ውሎ በየማታው። ሱቄን ለሚጠቀሙ ሱቆች።",
}
#: What somebody reads before they have pressed Start.
BEFORE_START = {
    "en": (
        "Every evening Suqe tells you how the day went at your shop: all is good, or where "
        "to look.\n\nTo begin, open Suqe: More › Evening message, and press Connect Telegram."
    ),
    "am": (
        "የሱቅዎን ውሎ ሱቄ በየማታው ይነግርዎታል፦ ሁሉም ልክ ነው፣ ወይም የት እንደሚመለከቱ።\n\n"
        "ለመጀመር ሱቄን ይክፈቱ፦ ተጨማሪ › የማታ መልዕክት፣ ከዚያ «ቴሌግራም ያገናኙ» የሚለውን ይንኩ።"
    ),
}


def _both(sentence: str) -> str:
    """For somebody whose language nobody knows yet."""
    return f"{SAID['am'][sentence]}\n\n{SAID['en'][sentence]}"


def _button(language: str) -> dict:
    """The one question, always under the box people write in."""
    return {
        "keyboard": [[{"text": SAID[language]["ask"]}]],
        "resize_keyboard": True,
        "is_persistent": True,
    }


@dataclass(slots=True)
class Bot:
    """Answers one message at a time."""

    telegram: Telegram
    sessions: Callable[[], Session] = SessionLocal

    # ------------------------------------------------------------- what came

    def take(self, update: dict) -> None:
        """One thing that happened on Telegram."""
        if (change := update.get("my_chat_member")) is not None:
            self._membership(change)
            return
        message = update.get("message") or {}
        text = (message.get("text") or "").strip()
        chat = message.get("chat") or {}
        if not text or "id" not in chat:
            return
        # Before anything is worked out: a chat that never stops is not
        # answered every time.
        try:
            chat_limiter.check(str(chat["id"]))
        except RateLimited:
            return
        if chat.get("type") != "private":
            self._in_company(int(chat["id"]), text)
            return
        self._message(Chat(int(chat["id"]), _name_of(chat)), text)

    def _membership(self, change: dict) -> None:
        """They blocked the bot."""
        chat_id = (change.get("chat") or {}).get("id")
        if (change.get("new_chat_member") or {}).get("status") != "kicked" or chat_id is None:
            return
        with self.sessions() as db:
            now = utcnow()
            for reader in evening_message.readers_of(db, int(chat_id), self.telegram.id):
                if reader.is_on:
                    evening_message.turn_off(db, reader, now, was_blocked=True)
            db.commit()

    def _in_company(self, chat_id: int, text: str) -> None:
        """In a group everybody would read it, and the number too."""
        command, rest = _command(text)
        if command is None:
            return
        code = _code(rest)
        if code is not None:
            with self.sessions() as db:
                evening_message.cancel_code(db, code)
                db.commit()
        self._say(chat_id, _both("only_alone"))

    def _message(self, chat: Chat, text: str) -> None:
        command, rest = _command(text)
        code = _code(rest) if command == "start" else _code(text) if command is None else None
        with self.sessions() as db:
            if code is not None:
                self._connect(db, chat, code)
                return
            readers = evening_message.readers_of(db, chat.id, self.telegram.id)
            if not readers:
                self._say(chat.id, _both("hello"))
            elif command == "start":
                self._start(db, chat, readers)
            elif command == "stop":
                self._stop(db, chat, readers)
            elif command == "help":
                language = readers[0].language
                self._say(chat.id, SAID[language]["help"], keys=_button(language))
            else:
                self._today(db, chat, readers)

    # ------------------------------------------------------- what it does then

    def _connect(self, db: Session, chat: Chat, code: str) -> None:
        connected = evening_message.connect(db, code, chat, self.telegram.id)
        if connected is None:
            db.rollback()
            self._wrong_code(db, chat)
            return
        reader = connected.reader
        ctx = evening_message.context_of(db, reader)
        if ctx is None:
            db.rollback()
            self._say(chat.id, _both("no_shop"))
            return
        db.commit()
        said = SAID[reader.language]
        shop = _shop(ctx.tenant)
        if connected.before is not None:
            self._say(connected.before, said["moved"].format(shop=shop))
        self._say(
            chat.id,
            said["connected"].format(shop=shop, time=evening_message.time_said(reader)),
            keys=_button(reader.language),
        )
        if connected.again:
            return
        # An example at once: tonight's, or how today is going.
        ready = evening_message.first_answer(db, reader, ctx, utcnow())
        db.commit()
        if self._send(chat.id, ready):
            ready.keep(reader)
            db.commit()

    def _wrong_code(self, db: Session, chat: Chat) -> None:
        readers = evening_message.readers_of(db, chat.id, self.telegram.id)
        language = readers[0].language if readers else None
        try:
            wrong_code_limiter.check(str(chat.id))
            sentence = "wrong_code"
        except RateLimited:
            sentence = "too_many"
        text = SAID[language][sentence] if language else _both(sentence)
        for reader in readers:
            if reader.is_on:
                text += "\n\n" + self._about(db, reader, "is_on")
        self._say(chat.id, text)

    def _about(self, db: Session, reader: EveningReader, sentence: str) -> str:
        shop = _shop(db.get(Tenant, reader.tenant_id))
        return SAID[reader.language][sentence].format(
            shop=shop, time=evening_message.time_said(reader)
        )

    def _start(self, db: Session, chat: Chat, readers: list[EveningReader]) -> None:
        now = utcnow()
        lines = []
        for reader in readers:
            was_on = reader.is_on
            if not was_on:
                tenant = db.get(Tenant, reader.tenant_id)
                evening_message.turn_on(db, reader, tenant.timezone, now)
            lines.append(self._about(db, reader, "is_on" if was_on else "back_on"))
        db.commit()
        self._say(chat.id, "\n".join(lines), keys=_button(readers[0].language))

    def _stop(self, db: Session, chat: Chat, readers: list[EveningReader]) -> None:
        now = utcnow()
        for reader in readers:
            if reader.is_on:
                evening_message.turn_off(db, reader, now)
        db.commit()
        self._say(chat.id, SAID[readers[0].language]["stopped"])

    def _today(self, db: Session, chat: Chat, readers: list[EveningReader]) -> None:
        """How the day goes at each shop this chat reads for."""
        language = readers[0].language
        told = 0
        for reader in readers:
            ctx = evening_message.context_of(db, reader)
            if ctx is None:
                evening_message.forget(db, reader)
                db.commit()
                continue
            try:
                ready = evening_message.so_far(db, reader, ctx, utcnow())
                db.commit()
            except Exception:
                db.rollback()
                logger.exception("telegram.not_answered reader=%s", reader.id)
                ready = Ready(SAID[language]["trouble"])
            self._send(chat.id, ready)
            told += 1
        if not told:
            self._say(chat.id, SAID[language]["no_shop"])

    # -------------------------------------------------------------- saying it

    def _say(self, chat_id: int, text: str, *, keys: dict | None = None) -> None:
        self._send(chat_id, Ready(text, keys))

    def _send(self, chat_id: int, ready: Ready) -> bool:
        """Say it, or leave it: they can always ask again."""
        try:
            evening_message.send(self.telegram, chat_id, ready)
        except TelegramError as exc:
            logger.warning("telegram.not_said %s", exc)
            return False
        return True


def _name_of(chat: dict) -> str | None:
    """What they call themselves on Telegram."""
    name = " ".join(part for part in (chat.get("first_name"), chat.get("last_name")) if part)
    if chat.get("username"):
        name = f"{name} (@{chat['username']})" if name else f"@{chat['username']}"
    return name or None


def _shop(tenant: Tenant) -> str:
    return escape(day_answer.short(tenant.name), quote=False)


def _command(text: str) -> tuple[str | None, str]:
    found = _COMMAND.fullmatch(text)
    if found is None:
        return None, text
    return found.group(1).lower(), (found.group(2) or "").strip()


def _code(text: str) -> str | None:
    """The number from the app, however it was spaced."""
    digits = re.sub(r"[\s-]", "", text)
    if len(digits) == evening_message.CODE_DIGITS and digits.isascii() and digits.isdigit():
        return digits
    return None


# --------------------------------------------------------------------------- #
# Listening
# --------------------------------------------------------------------------- #


def dress(bot: Telegram) -> None:
    """The bot's menu and what it says of itself, in both languages.

    Only what is not so already: Telegram lets a bot change these a few times
    a day.  English is what everybody gets whose Telegram is in neither.
    """
    for language, code in (("en", None), ("am", "am")):
        wanted = [{"command": name, "description": what} for name, what in COMMANDS[language]]
        if bot.call("getMyCommands", language_code=code) != wanted:
            bot.call("setMyCommands", commands=wanted, language_code=code)
        about = bot.call("getMyShortDescription", language_code=code) or {}
        if about.get("short_description") != ABOUT[language]:
            bot.call(
                "setMyShortDescription", short_description=ABOUT[language], language_code=code
            )
        about = bot.call("getMyDescription", language_code=code) or {}
        if about.get("description") != BEFORE_START[language]:
            bot.call("setMyDescription", description=BEFORE_START[language], language_code=code)


class Listener:
    """Asks Telegram, over and over, what people wrote."""

    def __init__(
        self,
        bot: Telegram,
        *,
        sessions: Callable[[], Session] = SessionLocal,
        stop: threading.Event | None = None,
        clock: Callable[[], float] = time.monotonic,
    ) -> None:
        self.bot = bot
        self.sessions = sessions
        self.stop = stop or threading.Event()
        self._clock = clock
        self._answers = Bot(bot, sessions)
        self._offset: int | None = None
        self._met = False
        self._wrote_heard = float("-inf")
        self._rest = 1.0

    def run(self) -> None:
        while not self.stop.is_set():
            rest = self.once()
            if rest:
                self.stop.wait(rest)

    def once(self) -> float:
        """One question to Telegram.  Returns how long to rest before the next."""
        try:
            if not self._met:
                self._meet()
            updates = self.bot.call(
                "getUpdates",
                patience=OPEN_FOR + 15,
                offset=self._offset,
                timeout=OPEN_FOR,
                allowed_updates=["message", "my_chat_member"],
            )
            self._heard()
        except TelegramError as exc:
            return self._trouble(exc)
        except Exception:  # The database, for one: it comes back.
            logger.exception("telegram.listener_failed")
            return self._longer()
        self._rest = 1.0
        if not updates:
            # Everything before this is done with, and its number too: after a
            # quiet week Telegram begins to count somewhere else, perhaps
            # lower, and whoever writes then must not be taken for old.
            self._offset = None
        for update in updates or []:
            # Whatever comes of it, it is not asked for again.
            self._offset = update["update_id"] + 1
            try:
                self._answers.take(update)
            except Exception:
                logger.exception("telegram.update_failed id=%s", update["update_id"])
        return 0.0

    def _meet(self) -> None:
        """Who the bot is, for the apps to show and people to find."""
        me = self.bot.call("getMe")
        with self.sessions() as db:
            telegram.keep_bot(db, me)
            db.commit()
        self._met = True
        logger.info("telegram.listening bot=@%s", me.get("username"))
        try:
            dress(self.bot)
        except TelegramError as exc:
            # It works without.
            logger.warning("telegram.not_dressed %s", exc)

    def _heard(self) -> None:
        now = self._clock()
        if now - self._wrote_heard >= HEARD_EVERY:
            with self.sessions() as db:
                telegram.heard(db, self.bot.id)
                db.commit()
            self._wrote_heard = now

    def _trouble(self, exc: TelegramError) -> float:
        logger.warning("telegram.trouble %s", exc)
        if exc.code == 409 and "webhook" in exc.said.lower():
            # Somebody had the bot call elsewhere.  It answers here now.
            try:
                self.bot.call("deleteWebhook")
                return 0.0
            except TelegramError as again:
                exc = again
        self._wrote_heard = float("-inf")
        try:
            with self.sessions() as db:
                telegram.keep_trouble(db, self.bot.id, str(exc))
                db.commit()
        except Exception:
            logger.exception("telegram.trouble_not_kept")
        if exc.is_wrong_key:
            # Nothing but a new key helps, and with it comes a new start.
            self._met = False
            return LONGEST_REST
        return max(self._longer(), float(exc.retry_after or 0))

    def _longer(self) -> float:
        rest, self._rest = self._rest, min(self._rest * 2, LONGEST_REST)
        return rest
