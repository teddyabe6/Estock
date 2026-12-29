"""The evening message: whose it is, connecting their Telegram, and sending it.

(docs/evening-message.md)

What it says is worked out in ``services/day_answer``.  What people write to
the bot is answered in ``services/telegram_bot``.  Both of those and the
sending here happen in the worker; the app and the website only change who
gets it and when.
"""

from __future__ import annotations

import hashlib
import hmac
import logging
import secrets
import time as time_module
import uuid
from collections.abc import Sequence
from dataclasses import dataclass, field
from datetime import UTC, date, datetime, time, timedelta
from html import escape

import segno
from sqlalchemy import and_, delete, func, or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.audit import AuditAction, record_audit
from app.core.clock import day_start, local_date, tzinfo_for
from app.core.config import settings
from app.core.db import supports_row_locks, utcnow
from app.core.errors import ConflictError, NotFoundError, PermissionDenied, ValidationError
from app.core.ethiopian import say_day, say_time, say_weekday
from app.core.permissions import Permission
from app.core.tenancy import AuthContext, tenant_query
from app.models.access import User
from app.models.cash import CashCount
from app.models.evening import DEFAULT_SEND_AT, EveningReader
from app.models.organisation import Branch
from app.models.platform import Tenant
from app.models.system import Notification, NotificationKind
from app.services import day_answer, telegram
from app.services.notifications import notify, recipients_for
from app.services.onboarding import load_auth_context
from app.services.telegram import Telegram, TelegramError

logger = logging.getLogger("estock.evening")

#: What the shop's history and its notices call one of these.
ENTITY = "evening_reader"

#: When it may come: every half hour from five in the afternoon to eleven.
TIMES = tuple(range(17 * 60, 23 * 60 + 1, 30))
LANGUAGES = ("am", "en")

#: The number that connects a chat: typed by people too, so digits only.
CODE_DIGITS = 8
CODE_LIFETIME = timedelta(minutes=15)

#: Nobody else sends what one pass is sending.  Were it to stop half way,
#: this is how long until another tries.
LEASE = timedelta(minutes=10)
#: The longest between two tries at one that Telegram did not take.
LONGEST_WAIT = timedelta(hours=1)
#: So late, it no longer rings: whoever asked for it at eight may be asleep.
TOO_LATE_TO_RING = 120
#: After this many evenings with nothing at all, it rests.
EMPTY_EVENINGS = 3

#: A drawer counted after the message: told once whoever counts has had a
#: moment to put a slip right, and while it is still news.
COUNT_SETTLES = timedelta(minutes=2)
COUNT_IS_NEWS = timedelta(hours=18)

SAID = {
    "en": {
        "look_in": "Look in Suqe",
        "rests": "This message rests now, until something is sold again.",
        "unpaid": (
            "Suqe is not paid for at {shop}, so the evening message rests. "
            "It comes again when it is paid. In Suqe: More › Subscription."
        ),
    },
    "am": {
        "look_in": "በሱቄ ይመልከቱ",
        "rests": "ሽያጭ እስኪኖር ድረስ ይህ መልዕክት አይመጣም።",
        "unpaid": (
            "የ{shop} የሱቄ ክፍያ ስላልተከፈለ የማታ መልዕክቱ ቆሟል። "
            "ሲከፈል ተመልሶ ይመጣል። በሱቄ፦ ተጨማሪ › የሱቄ ክፍያ።"
        ),
    },
}


# --------------------------------------------------------------------------- #
# Whose it is
# --------------------------------------------------------------------------- #


def _find(db: Session, ctx: AuthContext, *, for_update: bool = False) -> EveningReader | None:
    query = tenant_query(EveningReader, ctx.tenant_id).where(EveningReader.user_id == ctx.user_id)
    if for_update and supports_row_locks(db):
        query = query.with_for_update()
    return db.execute(query.execution_options(populate_existing=for_update)).scalar_one_or_none()


def _find_or_add(db: Session, ctx: AuthContext, language: str) -> EveningReader:
    """This person's own, locked; a new one the first time they touch it."""
    reader = _find(db, ctx, for_update=True)
    if reader is not None:
        return reader
    try:
        with db.begin_nested():
            db.add(
                EveningReader(tenant_id=ctx.tenant_id, user_id=ctx.user_id, language=language)
            )
            db.flush()
    except IntegrityError:
        pass  # Pressed twice: the other one is there now.
    return _find(db, ctx, for_update=True)


def is_connected(reader: EveningReader | None, bot_id: int | None) -> bool:
    """Whether the bot of today may write to them: another bot may not."""
    return (
        reader is not None
        and reader.chat_id is not None
        and bot_id is not None
        and reader.bot_id == bot_id
    )


def _reader_out(
    reader: EveningReader | None, bot_id: int | None, tz_name: str, language: str
) -> dict:
    if reader is None:
        reader = EveningReader(language=language, send_at=DEFAULT_SEND_AT)
    connected = is_connected(reader, bot_id)
    return {
        "is_connected": connected,
        "is_on": connected and reader.is_on,
        #: They blocked the bot on Telegram: only pressing Start there helps.
        "was_blocked": connected and bool(reader.was_blocked),
        "chat_name": reader.chat_name if connected else None,
        "linked_at": _iso(reader.linked_at) if connected else None,
        "send_at": reader.send_at,
        "language": reader.language,
        #: The day of the next one, where the shop is: an owner abroad reads
        #: its hour, ``send_at``, as the shop's too.
        "next_day": local_date(reader.next_at, tz_name).isoformat()
        if connected and reader.is_on and reader.next_at
        else None,
        "told_day": reader.told_day.isoformat() if reader.told_day else None,
        "told_at": _iso(reader.told_at),
    }


def _iso(moment: datetime | None) -> str | None:
    return moment.isoformat() if moment is not None else None


def for_session(db: Session, ctx: AuthContext) -> dict:
    """What the apps need to know before they offer it."""
    bot = telegram.current_bot(db) if ctx.has(Permission.REPORT_SALES) else None
    if bot is None:
        return {"is_ready": False, "is_on": False}
    reader = _find(db, ctx)
    return {"is_ready": True, "is_on": is_connected(reader, bot.id) and reader.is_on}


def state(db: Session, ctx: AuthContext, *, language: str) -> dict:
    """The bot, this person's own message, and for the owner everybody else's."""
    ctx.require(Permission.REPORT_SALES)
    bot = telegram.current_bot(db)
    bot_id = bot.id if bot is not None else None
    mine = _reader_out(_find(db, ctx), bot_id, ctx.tenant.timezone, language)
    if ctx.is_support:
        mine["chat_name"] = None
    return {
        "bot": {
            "username": bot.username,
            "name": bot.name,
            "is_working": telegram.is_working(bot),
        }
        if bot is not None
        else None,
        "times": list(TIMES),
        "mine": mine,
        "others": _others(db, ctx, bot_id),
    }


def for_console(db: Session) -> dict:
    """The bot, and how many read, for whoever runs Suqe.

    Only numbers: who reads, and what they read, is the shops' own.
    """
    ours = telegram.get_telegram()
    bot = telegram.current_bot(db)
    readers, shops = db.execute(
        select(
            func.count(EveningReader.id), func.count(func.distinct(EveningReader.tenant_id))
        ).where(
            EveningReader.bot_id == (ours.id if ours is not None else None),
            EveningReader.chat_id.is_not(None),
            EveningReader.stopped_at.is_(None),
        )
    ).one()
    return {
        #: False: the server has no key of a bot.  True without a bot: it has
        #: one, and Telegram has not said yet whose it is.
        "is_set_up": ours is not None,
        "bot": {
            "username": bot.username,
            "name": bot.name,
            "is_working": telegram.is_working(bot),
            "heard_at": _iso(bot.heard_at),
            "trouble": bot.trouble,
            "trouble_since": _iso(bot.trouble_since),
        }
        if bot is not None
        else None,
        "readers": readers,
        "shops": shops,
    }


def _others(db: Session, ctx: AuthContext, bot_id: int | None) -> list[dict] | None:
    """Who else reads how the shop does: the owner's to know, and to stop."""
    if not ctx.has(Permission.SETTINGS_MANAGE) or bot_id is None:
        return None
    rows = db.execute(
        select(EveningReader, User.full_name)
        .join(User, User.id == EveningReader.user_id)
        .where(
            EveningReader.tenant_id == ctx.tenant_id,
            EveningReader.user_id != ctx.user_id,
            EveningReader.chat_id.is_not(None),
            EveningReader.bot_id == bot_id,
        )
        .order_by(User.full_name, EveningReader.id)
    ).tuples()
    return [
        {
            "id": str(reader.id),
            "name": name,
            "chat_name": None if ctx.is_support else reader.chat_name,
            "is_on": reader.is_on,
            "send_at": reader.send_at,
        }
        for reader, name in rows
    ]


def _audit(db: Session, reader: EveningReader, action: str, summary: str, actor=None) -> None:
    record_audit(
        db,
        action=action,
        tenant_id=reader.tenant_id,
        actor_user_id=actor or reader.user_id,
        entity_type=ENTITY,
        entity_id=reader.id,
        summary=summary,
    )


def change(
    db: Session,
    ctx: AuthContext,
    *,
    language: str,
    send_at: int | None = None,
    say_in: str | None = None,
    is_on: bool | None = None,
) -> None:
    """When it comes, in which language, and whether it comes at all."""
    ctx.require(Permission.REPORT_SALES)
    if send_at is not None and send_at not in TIMES:
        raise ValidationError("Choose one of the times in the list.")
    if say_in is not None and say_in not in LANGUAGES:
        raise ValidationError("Choose Amharic or English.")
    reader = _find_or_add(db, ctx, language)
    now = utcnow()
    if say_in is not None:
        reader.language = say_in
    if send_at is not None and send_at != reader.send_at:
        reader.send_at = send_at
        if reader.is_on:
            plan(reader, ctx.tenant.timezone, now, catch_up=True)
    if is_on is not None and is_on != reader.is_on:
        if is_on:
            if not is_connected(reader, _bot_id(db)):
                raise ConflictError("Connect Telegram first.")
            turn_on(db, reader, ctx.tenant.timezone, now)
        else:
            turn_off(db, reader, now)
    db.flush()


def _bot_id(db: Session) -> int | None:
    bot = telegram.current_bot(db)
    return bot.id if bot is not None else None


def turn_on(db: Session, reader: EveningReader, tz_name: str, now: datetime) -> None:
    reader.stopped_at = None
    reader.was_blocked = False
    reader.empty_days = 0
    reader.told_unpaid = False
    plan(reader, tz_name, now)
    _audit(db, reader, AuditAction.EVENING_MESSAGE_ON, "Evening message on Telegram turned on")


def turn_off(
    db: Session, reader: EveningReader, now: datetime, *, was_blocked: bool = False
) -> None:
    reader.stopped_at = now
    reader.was_blocked = was_blocked
    reader.next_at = None
    summary = "Evening message on Telegram turned off"
    if was_blocked:
        summary += ": the bot was blocked there"
    _audit(db, reader, AuditAction.EVENING_MESSAGE_OFF, summary)


def disconnect(db: Session, ctx: AuthContext) -> None:
    """Forget this person's Telegram, and with it everything kept for this."""
    ctx.require(Permission.REPORT_SALES)
    reader = _find(db, ctx, for_update=True)
    if reader is None:
        return
    if reader.chat_id is not None:
        _audit(
            db, reader, AuditAction.EVENING_MESSAGE_OFF, "Evening message: Telegram disconnected"
        )
    forget(db, reader)
    db.flush()


def disconnect_other(db: Session, ctx: AuthContext, reader_id: uuid.UUID) -> None:
    """The owner stops what somebody else gets."""
    ctx.require(Permission.SETTINGS_MANAGE)
    found = db.execute(
        select(EveningReader, User.full_name)
        .join(User, User.id == EveningReader.user_id)
        .where(EveningReader.tenant_id == ctx.tenant_id, EveningReader.id == reader_id)
    ).first()
    if found is None:
        raise NotFoundError("They no longer get the evening message.")
    reader, name = found
    _audit(
        db,
        reader,
        AuditAction.EVENING_MESSAGE_OFF,
        f"Evening message of {name} stopped",
        actor=ctx.user_id,
    )
    forget(db, reader)
    db.flush()


def forget(db: Session, reader: EveningReader) -> None:
    """Keep nothing of their Telegram.  (What the privacy page promises.)"""
    _take_back_notice(db, reader)
    db.delete(reader)


def forget_person(db: Session, user_id: uuid.UUID, tenant_id: uuid.UUID | None = None) -> None:
    """Whoever deletes their account, or leaves a shop, is written to no more."""
    for reader in _readings_of(db, user_id, tenant_id):
        forget(db, reader)
    db.flush()


def forget_unless_allowed(db: Session, user_id: uuid.UUID, tenant_id: uuid.UUID) -> None:
    """Somebody's work in a shop has changed: is this still theirs to read?"""
    for reader in _readings_of(db, user_id, tenant_id):
        if context_of(db, reader) is None:
            forget(db, reader)
    db.flush()


def _readings_of(
    db: Session, user_id: uuid.UUID, tenant_id: uuid.UUID | None
) -> list[EveningReader]:
    query = select(EveningReader).where(EveningReader.user_id == user_id)
    if tenant_id is not None:
        query = query.where(EveningReader.tenant_id == tenant_id)
    return list(db.execute(query).scalars())


# --------------------------------------------------------------------------- #
# Connecting a chat
# --------------------------------------------------------------------------- #


def _hash(code: str) -> str:
    key = settings.secret_key.encode()
    return hmac.new(key, f"evening:{code}".encode(), hashlib.sha256).hexdigest()


def new_code(db: Session, ctx: AuthContext, *, language: str) -> dict:
    """A number that connects this person's Telegram, once and for a quarter hour."""
    ctx.require(Permission.REPORT_SALES)
    bot = telegram.current_bot(db)
    if bot is None:
        raise ConflictError("The evening message on Telegram is not ready yet.")
    reader = _find_or_add(db, ctx, language)
    if not is_connected(reader, bot.id):
        # Whoever connects for the first time reads it as they read the app.
        reader.language = language
    code = hashed = ""
    taken = True
    while taken:
        code = f"{secrets.randbelow(10**CODE_DIGITS):0{CODE_DIGITS}d}"
        hashed = _hash(code)
        taken = (
            db.execute(select(EveningReader.id).where(EveningReader.code_hash == hashed)).first()
            is not None
        )
    reader.code_hash = hashed
    reader.code_until = utcnow() + CODE_LIFETIME
    db.flush()
    link = f"https://t.me/{bot.username}?start={code}"
    return {
        "code": code,
        "until": _iso(reader.code_until),
        "minutes": int(CODE_LIFETIME.total_seconds() // 60),
        "link": link,
        "username": bot.username,
        "scan": scan_rows(link),
    }


def scan_rows(link: str) -> list[str]:
    """A scan code, a row of ones and zeros at a time, for the apps to draw."""
    return [
        "".join("1" if dark else "0" for dark in row) for row in segno.make_qr(link, error="m").matrix
    ]


@dataclass(frozen=True, slots=True)
class Chat:
    """Where somebody writes to the bot from."""

    id: int
    name: str | None = None


@dataclass(frozen=True, slots=True)
class Connected:
    reader: EveningReader
    #: The chat it went to until now.
    before: int | None
    #: The same link pressed again: it is connected, and was.
    again: bool = False


def connect(db: Session, code: str, chat: Chat, bot_id: int) -> Connected | None:
    """Give the chat to whoever was shown this number.  None: it works no more."""
    query = select(EveningReader).where(EveningReader.code_hash == _hash(code))
    if supports_row_locks(db):
        query = query.with_for_update().execution_options(populate_existing=True)
    reader = db.execute(query).scalar_one_or_none()
    if reader is None:
        return None
    if reader.code_until is None:
        # Used already.  From the same chat, somebody pressed the link twice.
        same = reader.chat_id == chat.id and reader.bot_id == bot_id
        return Connected(reader, before=None, again=True) if same else None
    now = utcnow()
    if reader.code_until < now:
        return None
    before = reader.chat_id if reader.is_on and reader.bot_id == bot_id else None
    reader.code_until = None
    reader.chat_id = chat.id
    reader.bot_id = bot_id
    reader.chat_name = (chat.name or "")[:120] or None
    reader.linked_at = now
    reader.told_day = reader.told_at = reader.counts_told_at = None
    tenant = db.get(Tenant, reader.tenant_id)
    turn_on(db, reader, tenant.timezone, now)
    _tell_in_app(db, reader)
    db.flush()
    return Connected(reader, before=before if before != chat.id else None)


def _tell_in_app(db: Session, reader: EveningReader) -> None:
    """A shop's figures leave for a Telegram: the person it is said to be, and
    the owners, read so in the app.  Somebody else may have held the phone.
    """
    chat = reader.chat_name or "Telegram"
    # It went to another Telegram before: that is no longer so.
    _take_back_notice(db, reader)
    notify(
        db,
        tenant_id=reader.tenant_id,
        user_id=reader.user_id,
        kind=NotificationKind.EVENING_MESSAGE,
        title="Your evening message now comes on Telegram",
        body=f"It goes to {chat}. If that is not you, disconnect it.",
        link="/evening",
        entity_type=ENTITY,
        entity_id=reader.id,
    )
    who = db.get(User, reader.user_id)
    for membership in recipients_for(db, reader.tenant_id, Permission.SETTINGS_MANAGE):
        if membership.user_id != reader.user_id:
            notify(
                db,
                tenant_id=reader.tenant_id,
                user_id=membership.user_id,
                kind=NotificationKind.EVENING_MESSAGE,
                title=f"{who.full_name} now gets the evening message on Telegram",
                link="/evening",
            )


def _take_back_notice(db: Session, reader: EveningReader) -> None:
    """The notice in the app that names their Telegram."""
    db.execute(
        delete(Notification)
        .where(
            Notification.tenant_id == reader.tenant_id,
            Notification.user_id == reader.user_id,
            Notification.entity_type == ENTITY,
            Notification.entity_id == reader.id,
        )
        .execution_options(synchronize_session=False)
    )


def cancel_code(db: Session, code: str) -> None:
    """Written where others could read it: nobody uses it now."""
    reader = db.execute(
        select(EveningReader).where(EveningReader.code_hash == _hash(code))
    ).scalar_one_or_none()
    if reader is not None and reader.code_until is not None:
        reader.code_hash = reader.code_until = None
        db.flush()


def readers_of(db: Session, chat_id: int, bot_id: int) -> list[EveningReader]:
    """Everything this chat gets: one shop's, or several."""
    return list(
        db.execute(
            select(EveningReader)
            .join(Tenant, Tenant.id == EveningReader.tenant_id)
            .where(EveningReader.chat_id == chat_id, EveningReader.bot_id == bot_id)
            .order_by(Tenant.name, EveningReader.id)
        ).scalars()
    )


def context_of(db: Session, reader: EveningReader) -> AuthContext | None:
    """What this person may see today, or None when it is nothing.

    Asked before every message: somebody who left the shop, or no longer sees
    its sales, must not go on reading them on Telegram.
    """
    user = db.get(User, reader.user_id)
    if user is None or not user.is_active:
        return None
    try:
        ctx = load_auth_context(db, user, reader.tenant_id)
    except PermissionDenied:
        return None
    return ctx if ctx.has(Permission.REPORT_SALES) else None


# --------------------------------------------------------------------------- #
# When
# --------------------------------------------------------------------------- #


def moment_of(day: date, minutes: int, tz_name: str) -> datetime:
    """A time of day on a day, by the shop's clock, as an instant."""
    there = time(minutes // 60, minutes % 60)
    return datetime.combine(day, there, tzinfo=tzinfo_for(tz_name)).astimezone(UTC)


def minute_of_day(now: datetime, tz_name: str) -> int:
    there = now.astimezone(tzinfo_for(tz_name))
    return there.hour * 60 + there.minute


def plan(
    reader: EveningReader, tz_name: str, now: datetime, *, catch_up: bool = False
) -> None:
    """When the next one is due: tonight, or tomorrow if tonight's has been.

    ``catch_up``: the time was moved to one that has passed today, and today's
    never came.  Then it is due at once, rather than not at all.
    """
    today = local_date(now, tz_name)
    told_today = reader.told_day is not None and reader.told_day >= today
    at = moment_of(today, reader.send_at, tz_name)
    if told_today or at <= now:
        at = (
            now
            if catch_up and not told_today
            else moment_of(today + timedelta(days=1), reader.send_at, tz_name)
        )
    reader.next_at = at
    reader.tries = 0


def is_evening(reader: EveningReader, tz_name: str, now: datetime) -> bool:
    """Whether this day is over for the reader: their hour has come."""
    return minute_of_day(now, tz_name) >= reader.send_at


# --------------------------------------------------------------------------- #
# What the apps show
# --------------------------------------------------------------------------- #


def day_for_app(db: Session, ctx: AuthContext, day: date | None, *, language: str) -> dict:
    """The same answer, for whoever would rather read it in the app."""
    ctx.require(Permission.REPORT_SALES)
    now = utcnow()
    today = local_date(now, ctx.tenant.timezone)
    day = day or today
    if day > today:
        raise ValidationError("That day has not come yet.")
    reader = _find(db, ctx) or EveningReader(send_at=DEFAULT_SEND_AT)
    is_over = day < today or is_evening(reader, ctx.tenant.timezone, now)
    answer = day_answer.answer_for(db, ctx, day, language=language, is_over=is_over, now=now)
    return {**answer.as_dict(), "today": today.isoformat()}


# --------------------------------------------------------------------------- #
# Sending
# --------------------------------------------------------------------------- #


def keys_for(day: date, language: str) -> dict | None:
    """The button under a message: the same day on the website."""
    site = settings.public_base_url.rstrip("/")
    if not site.startswith("https://"):
        # Telegram refuses a whole message over a link it cannot open.
        return None
    return {
        "inline_keyboard": [
            [
                {
                    "text": SAID[language]["look_in"],
                    "url": f"{site}/evening?day={day.isoformat()}",
                }
            ]
        ]
    }


@dataclass(slots=True)
class Ready:
    """What there is to say, and what to remember once it has been said."""

    #: None: nothing, this time.
    text: str | None
    keys: dict | None = None
    quietly: bool = False
    told: dict = field(default_factory=dict)

    def keep(self, reader: EveningReader) -> None:
        for name, value in self.told.items():
            setattr(reader, name, value)


def so_far(db: Session, reader: EveningReader, ctx: AuthContext, now: datetime) -> Ready:
    """How today is going, for whoever asks the bot.

    Asked past their hour it is the evening's own answer.
    """
    tz_name = ctx.tenant.timezone
    day = local_date(now, tz_name)
    answer = day_answer.answer_for(
        db,
        ctx,
        day,
        language=reader.language,
        is_over=is_evening(reader, tz_name, now),
        told_at=reader.told_at,
        now=now,
    )
    return Ready(day_answer.as_html(answer), keys_for(day, reader.language))


def first_answer(db: Session, reader: EveningReader, ctx: AuthContext, now: datetime) -> Ready:
    """What somebody reads the moment they have connected.

    Past their hour it stands for tonight's message, so that whatever happens
    after it is in tomorrow's.
    """
    tz_name = ctx.tenant.timezone
    if not is_evening(reader, tz_name, now):
        return so_far(db, reader, ctx, now)
    return _write(db, reader, ctx, local_date(now, tz_name), now)


def _write(
    db: Session, reader: EveningReader, ctx: AuthContext, day: date, now: datetime
) -> Ready:
    """The evening's message for one day."""
    answer = day_answer.answer_for(
        db, ctx, day, language=reader.language, told_at=reader.told_at, now=now
    )
    empty_days = reader.empty_days + 1 if answer.is_empty else 0
    text = day_answer.as_html(answer)
    if empty_days == EMPTY_EVENINGS:
        text += f"\n\n<i>{SAID[reader.language]['rests']}</i>"
    return Ready(
        text if empty_days <= EMPTY_EVENINGS else None,
        keys_for(day, reader.language),
        told={
            "told_day": day,
            "told_at": now,
            "counts_told_at": answer.counted_to or day_start(day, ctx.tenant.timezone),
            "empty_days": empty_days,
            "told_unpaid": False,
        },
    )


def _tonight(db: Session, reader: EveningReader, ctx: AuthContext, now: datetime) -> Ready:
    """The message that is due."""
    tenant = ctx.tenant
    tz_name = tenant.timezone
    today = local_date(now, tz_name)
    minutes = minute_of_day(now, tz_name)
    # Before their hour it can only be last night's, late.
    day = today if minutes >= reader.send_at else today - timedelta(days=1)
    if reader.told_day is not None and reader.told_day >= day:
        return Ready(None)
    if tenant.deletion_requested_at is not None:
        return Ready(None)
    if tenant.is_read_only:
        if reader.told_unpaid:
            return Ready(None)
        shop = escape(day_answer.short(tenant.name), quote=False)
        return Ready(
            SAID[reader.language]["unpaid"].format(shop=shop), told={"told_unpaid": True}
        )
    ready = _write(db, reader, ctx, day, now)
    ready.quietly = (minutes - reader.send_at) % (24 * 60) > TOO_LATE_TO_RING
    return ready


def send(bot: Telegram, chat_id: int, ready: Ready) -> None:
    """Send it, without its button if that is all Telegram minds."""
    try:
        bot.send(chat_id, ready.text, quietly=ready.quietly, keys=ready.keys)
    except TelegramError as exc:
        if exc.code != 400 or exc.is_gone or ready.keys is None:
            raise
        logger.warning("evening.sent_without_button %s", exc)
        bot.send(chat_id, ready.text, quietly=ready.quietly)


class Sender:
    """Sends what is due, one pass at a time.

    When Telegram cannot be reached or has had enough, it rests a while
    instead of asking again for the next person.
    """

    def __init__(self, *, clock=time_module.monotonic) -> None:
        self._clock = clock
        self._rests_until = 0.0

    def run(self, db: Session, bot: Telegram) -> int:
        """Everybody whose time has come.  Commits.  Returns how many were sent."""
        if self._clock() < self._rests_until:
            return 0
        sent = 0
        try:
            while (reader_id := self._claim(db, bot)) is not None:
                sent += self._send_one(db, bot, reader_id)
            sent += self._late_counts(db, bot)
        except _Pause as pause:
            db.rollback()
            self._rests_until = self._clock() + pause.seconds
        return sent

    def _claim(self, db: Session, bot: Telegram) -> uuid.UUID | None:
        """The next one due, put out of everybody else's reach for a while."""
        now = utcnow()
        query = (
            select(EveningReader)
            .where(
                EveningReader.next_at <= now,
                EveningReader.stopped_at.is_(None),
                EveningReader.chat_id.is_not(None),
                EveningReader.bot_id == bot.id,
            )
            .order_by(EveningReader.next_at, EveningReader.id)
            .limit(1)
        )
        if supports_row_locks(db):
            query = query.with_for_update(skip_locked=True)
        reader = db.execute(query.execution_options(populate_existing=True)).scalar_one_or_none()
        if reader is None:
            db.rollback()
            return None
        reader.next_at = now + LEASE
        db.commit()
        return reader.id

    def _send_one(self, db: Session, bot: Telegram, reader_id: uuid.UUID) -> int:
        reader = db.get(EveningReader, reader_id, populate_existing=True)
        if reader is None or not reader.is_on:
            db.rollback()
            return 0
        now = utcnow()
        chat_id = reader.chat_id
        try:
            ctx = context_of(db, reader)
            if ctx is None:
                # No longer theirs to read, and nobody's to be told why.
                forget(db, reader)
                db.commit()
                return 0
            tz_name = ctx.tenant.timezone
            ready = _tonight(db, reader, ctx, now)
            # Before it goes: writing it settled money too, and a till may be
            # waiting for that.
            db.commit()
        except Exception:
            # One shop's trouble is not to keep the others from theirs.
            db.rollback()
            logger.exception("evening.not_written reader=%s", reader_id)
            self._put_off(db, reader_id, chat_id, now)
            return 0
        if ready.text is not None:
            try:
                send(bot, chat_id, ready)
            except TelegramError as exc:
                self._refused(db, bot, reader_id, chat_id, exc, now)
                return 0
        reader = _again(db, reader_id, chat_id)
        if reader is not None:
            ready.keep(reader)
            plan(reader, tz_name, now)
        db.commit()
        return 1 if ready.text is not None else 0

    def _refused(
        self,
        db: Session,
        bot: Telegram,
        reader_id: uuid.UUID,
        chat_id: int,
        exc: TelegramError,
        now: datetime,
    ) -> None:
        if exc.is_gone:
            logger.info("evening.gone reader=%s", reader_id)
            reader = _again(db, reader_id, chat_id)
            if reader is not None:
                turn_off(db, reader, now, was_blocked=True)
            db.commit()
            return
        logger.warning("evening.not_sent reader=%s %s", reader_id, exc)
        if exc.is_wrong_key:
            telegram.keep_trouble(db, bot.id, str(exc))
        self._put_off(db, reader_id, chat_id, now, after=exc.retry_after)
        if exc.may_pass or exc.is_wrong_key:
            raise _Pause(exc.retry_after or 60)

    def _put_off(
        self,
        db: Session,
        reader_id: uuid.UUID,
        chat_id: int,
        now: datetime,
        *,
        after: int | None = None,
    ) -> None:
        """It did not go: once more in a while, and each time a longer one."""
        reader = _again(db, reader_id, chat_id)
        if reader is not None:
            reader.tries += 1
            wait = min(timedelta(minutes=2 ** min(reader.tries, 10)), LONGEST_WAIT)
            reader.next_at = now + max(wait, timedelta(seconds=after or 0))
        db.commit()

    # ---------------------------------------------------------------- counts

    def _late_counts(self, db: Session, bot: Telegram) -> int:
        """Drawers counted after the evening's message had gone."""
        now = utcnow()
        rows = db.execute(
            select(EveningReader.id, CashCount.id)
            .join(
                CashCount,
                and_(
                    CashCount.tenant_id == EveningReader.tenant_id,
                    CashCount.day == EveningReader.told_day,
                ),
            )
            .where(
                EveningReader.stopped_at.is_(None),
                EveningReader.chat_id.is_not(None),
                EveningReader.bot_id == bot.id,
                CashCount.counted_at > EveningReader.counts_told_at,
                CashCount.counted_at > now - COUNT_IS_NEWS,
                CashCount.counted_at <= now - COUNT_SETTLES,
                # Whoever counted it knows.
                or_(
                    CashCount.created_by_id.is_(None),
                    CashCount.created_by_id != EveningReader.user_id,
                ),
            )
            .order_by(EveningReader.id, CashCount.counted_at, CashCount.id)
        ).all()
        by_reader: dict[uuid.UUID, list[uuid.UUID]] = {}
        for reader_id, count_id in rows:
            by_reader.setdefault(reader_id, []).append(count_id)
        db.rollback()
        return sum(
            self._tell_counts(db, bot, reader_id, count_ids)
            for reader_id, count_ids in by_reader.items()
        )

    def _tell_counts(
        self, db: Session, bot: Telegram, reader_id: uuid.UUID, count_ids: list[uuid.UUID]
    ) -> int:
        reader = db.get(EveningReader, reader_id, populate_existing=True)
        counts = [db.get(CashCount, count_id, populate_existing=True) for count_id in count_ids]
        counts = [one for one in counts if one is not None]
        if reader is None or not reader.is_on or not counts:
            db.rollback()
            return 0
        ctx = context_of(db, reader)
        if ctx is None:
            forget(db, reader)
            db.commit()
            return 0
        now = utcnow()
        chat_id = reader.chat_id
        ready = _count_told(db, reader, ctx, counts)
        db.commit()
        if ready.text is not None:
            try:
                send(bot, chat_id, ready)
            except TelegramError as exc:
                if exc.is_gone:
                    self._refused(db, bot, reader_id, chat_id, exc, now)
                    return 0
                if exc.may_pass or exc.is_wrong_key:
                    # Still to be told, and it will be the next time round.
                    raise _Pause(exc.retry_after or 60) from None
                logger.warning("evening.count_not_sent reader=%s %s", reader_id, exc)
        reader = _again(db, reader_id, chat_id)
        if reader is not None:
            ready.keep(reader)
        db.commit()
        return 1 if ready.text is not None else 0


class _Pause(Exception):
    """Telegram wants no more just now."""

    def __init__(self, seconds: float) -> None:
        super().__init__(seconds)
        self.seconds = seconds


def _again(db: Session, reader_id: uuid.UUID, chat_id: int) -> EveningReader | None:
    """The reader as they are now, locked, if it is still the same chat."""
    query = select(EveningReader).where(
        EveningReader.id == reader_id, EveningReader.chat_id == chat_id
    )
    if supports_row_locks(db):
        query = query.with_for_update()
    return db.execute(query.execution_options(populate_existing=True)).scalar_one_or_none()


def _count_told(
    db: Session, reader: EveningReader, ctx: AuthContext, counts: Sequence[CashCount]
) -> Ready:
    """What a drawer came to that was counted after the message."""
    tenant = ctx.tenant
    in_sight = ctx.visible_branch_ids(db)
    names = {
        branch_id: day_answer.short(name)
        for branch_id, name in db.execute(
            tenant_query(Branch, ctx.tenant_id)
            .where(Branch.id.in_(in_sight))
            .with_only_columns(Branch.id, Branch.name)
        )
    }
    now = utcnow()
    today = local_date(now, tenant.timezone)
    voice = day_answer.Voice(reader.language, tenant.currency, tenant.timezone, today)
    lines, day, is_right = [], None, True
    for count in counts:
        if count.branch_id not in names:
            continue
        line = day_answer.drawer_line(
            voice,
            branch_name=names[count.branch_id] if len(names) > 1 else None,
            counted=count.counted,
            expected=count.expected,
            difference=count.difference,
            has_note=bool(count.note),
        )
        day = count.day
        is_right = is_right and line.kind == day_answer.Kind.GOOD
        mark = "✅" if line.kind == day_answer.Kind.GOOD else "⚠️"
        said = voice.say(
            "now_counted", when=voice.when(count.counted_at), what=voice.running_on(line.text)
        )
        lines.append(f"<b>{mark} {escape(said, quote=False)}</b>")
    told = {"counts_told_at": max(count.counted_at for count in counts)}
    if day is None or tenant.is_read_only or tenant.deletion_requested_at is not None:
        return Ready(None, told=told)
    lines.append(
        escape(
            voice.say(
                "shop",
                shop=day_answer.short(tenant.name),
                weekday=say_weekday(day, reader.language),
                day=say_day(day, reader.language, today=today),
            ),
            quote=False,
        )
    )
    return Ready("\n".join(lines), keys_for(day, reader.language), quietly=is_right, told=told)


def time_said(reader: EveningReader) -> str:
    return say_time(reader.send_at, reader.language)
