"""Talking to Telegram, through the one bot this server was given the key of.

(docs/evening-message.md)

Suqe asks Telegram what people wrote to the bot, rather than have Telegram
call: nothing has to be opened to the internet for it, and a new address for
the server changes nothing.  The worker does all of it
(``app/workers/scheduler``); the API only reads what the worker found out.

The bot's key is in the address of every request, so no address is ever
logged, or said in an error.
"""

from __future__ import annotations

import logging
import re
import threading
from datetime import timedelta

import httpx
from sqlalchemy.orm import Session

from app.core.config import settings
from app.core.db import utcnow
from app.models.evening import TelegramBot

logger = logging.getLogger("estock.telegram")
# As in services/sms: httpx writes the addresses it asks for into the log.
logging.getLogger("httpx").setLevel(logging.WARNING)

#: What @BotFather gives: the bot's own number, a colon, and the secret.
KEY = re.compile(r"([0-9]{5,20}):[A-Za-z0-9_-]{30,}")
#: How long Telegram may take to answer something that is not a wait.
PATIENCE = 15.0
#: Telegram answers the worker at least once a minute.  Not heard from for
#: this long, the bot is not working, whatever was last said of it.
SILENT_AFTER = timedelta(minutes=10)
#: What Telegram takes in one message.
LONGEST = 4096


class TelegramError(Exception):
    """Telegram refused, or could not be reached: then the code is 0."""

    def __init__(self, code: int, said: str, *, retry_after: int | None = None):
        super().__init__(f"{said} ({code})" if code else said)
        self.code = code
        self.said = said
        self.retry_after = retry_after

    @property
    def is_gone(self) -> bool:
        """They blocked the bot, or their account or the chat is no more."""
        return self.code == 403 or (self.code == 400 and "chat not found" in self.said.lower())

    @property
    def is_wrong_key(self) -> bool:
        return self.code in (401, 404)

    @property
    def may_pass(self) -> bool:
        """Worth another try: not reached, too much at once, or their trouble."""
        return self.code in (0, 429) or self.code >= 500


class Telegram:
    """The bot, by its key."""

    def __init__(self, key: str, url: str | None = None):
        found = KEY.fullmatch(key.strip())
        if found is None:
            raise ValueError("That is not a whole key of a Telegram bot.")
        self.id = int(found.group(1))
        self._address = f"{(url or settings.telegram_api_url).rstrip('/')}/bot{key.strip()}"
        self._client: httpx.Client | None = None

    def call(self, method: str, *, patience: float = PATIENCE, **fields):
        """Ask Telegram to do something, and return what it answers."""
        if self._client is None:
            self._client = httpx.Client()
        try:
            answer = self._client.post(
                f"{self._address}/{method}",
                json={name: value for name, value in fields.items() if value is not None},
                timeout=httpx.Timeout(patience, connect=10.0),
            )
        except httpx.HTTPError as exc:
            # Only the kind of trouble: the words may carry the address.
            raise TelegramError(
                0, f"Telegram could not be reached: {type(exc).__name__}"
            ) from None
        try:
            body = answer.json()
        except ValueError:
            body = None
        if not isinstance(body, dict) or "ok" not in body:
            raise TelegramError(
                answer.status_code if answer.status_code >= 400 else 502,
                "Something other than Telegram answered",
            )
        if body["ok"]:
            return body.get("result")
        raise TelegramError(
            int(body.get("error_code") or answer.status_code),
            str(body.get("description") or "Telegram gave no reason")[:300],
            retry_after=(body.get("parameters") or {}).get("retry_after"),
        )

    def send(
        self, chat_id: int, text: str, *, quietly: bool = False, keys: dict | None = None
    ) -> None:
        """One message to one chat, in Telegram's HTML."""
        self.call(
            "sendMessage",
            chat_id=chat_id,
            text=text[:LONGEST],
            parse_mode="HTML",
            link_preview_options={"is_disabled": True},
            disable_notification=quietly or None,
            reply_markup=keys,
        )


_override: Telegram | None = None
_kept: Telegram | None = None
_kept_key: str | None = None
_lock = threading.Lock()


def set_telegram(telegram: Telegram | None) -> None:
    """Use ``telegram`` from now on, or the configured one again with None (tests)."""
    global _override
    _override = telegram


def get_telegram() -> Telegram | None:
    """The bot this server speaks through, or None when it was given no key."""
    global _kept, _kept_key
    if _override is not None:
        return _override
    key = (settings.telegram_bot_token or "").strip()
    if not key:
        return None
    with _lock:
        if _kept_key != key:
            _kept_key = key
            try:
                _kept = Telegram(key)
            except ValueError as exc:
                logger.error("telegram.no_bot %s", exc)
                _kept = None
        return _kept


# --------------------------------------------------------------------------- #
# What the API and the console know of it
# --------------------------------------------------------------------------- #


def keep_bot(db: Session, me: dict) -> TelegramBot:
    """Telegram said who the bot is: it works."""
    row = db.get(TelegramBot, int(me["id"]))
    if row is None:
        row = TelegramBot(id=int(me["id"]), username="")
        db.add(row)
    row.username = str(me.get("username") or "")
    row.name = (me.get("first_name") or "")[:120] or None
    row.heard_at = utcnow()
    row.trouble = None
    row.trouble_since = None
    db.flush()
    return row


def heard(db: Session, bot_id: int) -> None:
    """Telegram answered."""
    row = db.get(TelegramBot, bot_id)
    if row is not None:
        row.heard_at = utcnow()
        row.trouble = None
        row.trouble_since = None
        db.flush()


def keep_trouble(db: Session, bot_id: int, said: str) -> None:
    row = db.get(TelegramBot, bot_id)
    if row is not None:
        if row.trouble is None:
            row.trouble_since = utcnow()
        row.trouble = said[:300]
        db.flush()


def current_bot(db: Session) -> TelegramBot | None:
    """The bot people can be connected to, once the worker has met it."""
    telegram = get_telegram()
    if telegram is None:
        return None
    row = db.get(TelegramBot, telegram.id)
    return row if row is not None and row.username else None


def is_working(bot: TelegramBot | None) -> bool:
    return (
        bot is not None
        and bot.trouble is None
        and bot.heard_at is not None
        and utcnow() - bot.heard_at < SILENT_AFTER
    )
