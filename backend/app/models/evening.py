"""Who is told every evening how the day went, and the bot that tells them.

(services/evening_message, docs/evening-message.md)
"""

from __future__ import annotations

import uuid
from datetime import date, datetime

from sqlalchemy import BigInteger, Date, ForeignKey, Index, Integer, String, Text, UniqueConstraint
from sqlalchemy.orm import Mapped, mapped_column

from app.core.db import GUID, Base, UTCDateTime
from app.models.base import ShortText, TenantScoped, Timestamped, UUIDPrimaryKey

#: 20:00, when most shops have closed and most owners are not yet asleep.
DEFAULT_SEND_AT = 20 * 60


class TelegramBot(Timestamped, Base):
    """What is known of the bot whose key this server was given.

    Written by the worker, which is what talks to Telegram, for the API and
    the console to read.  The key itself is in the server's settings and
    nowhere else.
    """

    __tablename__ = "telegram_bots"

    #: Telegram's own number for it: the part of its key before the colon.
    id: Mapped[int] = mapped_column(BigInteger, primary_key=True, autoincrement=False)
    username: Mapped[str] = mapped_column(String(64), nullable=False)
    name: Mapped[str | None] = mapped_column(ShortText)
    #: When Telegram last answered.
    heard_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    #: What went wrong the last time, since when.  Empty while it works.
    trouble: Mapped[str | None] = mapped_column(Text)
    trouble_since: Mapped[datetime | None] = mapped_column(UTCDateTime)


class EveningReader(UUIDPrimaryKey, Timestamped, TenantScoped, Base):
    """Somebody who reads how the day went, every evening on Telegram.

    One person in one shop.  Whoever reads for two shops has two of these,
    and may read both in the same chat.
    """

    __tablename__ = "evening_readers"
    __table_args__ = (
        UniqueConstraint("tenant_id", "user_id", name="uq_evening_readers_tenant_user"),
        Index("ix_evening_readers_chat", "chat_id"),
        Index("ix_evening_readers_next", "next_at"),
    )

    user_id: Mapped[uuid.UUID] = mapped_column(
        GUID, ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )

    #: The number that connects a chat, shown in the app: only a keyed hash
    #: of it.  It works for a quarter of an hour, once.
    code_hash: Mapped[str | None] = mapped_column(String(64), unique=True)
    code_until: Mapped[datetime | None] = mapped_column(UTCDateTime)

    #: Telegram's number for their chat with the bot, and which bot that was:
    #: another one cannot write to them until they press Start there too.
    chat_id: Mapped[int | None] = mapped_column(BigInteger)
    bot_id: Mapped[int | None] = mapped_column(BigInteger)
    #: What they are called on Telegram, so that whoever looks at the list
    #: sees which account it goes to.
    chat_name: Mapped[str | None] = mapped_column(ShortText)
    linked_at: Mapped[datetime | None] = mapped_column(UTCDateTime)

    language: Mapped[str] = mapped_column(String(2), default="en", nullable=False)
    #: Minutes after midnight, by the shop's own clock.
    send_at: Mapped[int] = mapped_column(Integer, default=DEFAULT_SEND_AT, nullable=False)

    #: When the next message is due, or the next try at one.
    next_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    tries: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    #: They stopped it on Telegram, or blocked the bot there.
    stopped_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    was_blocked: Mapped[bool] = mapped_column(default=False, nullable=False)

    #: The last day they were told about, and when.  What happened after that
    #: moment is in the next message.
    told_day: Mapped[date | None] = mapped_column(Date)
    told_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    #: Drawers counted up to here have been told: one counted later is told
    #: by itself.
    counts_told_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    #: And the goods counted (``models/spot_check``) up to here.
    goods_told_at: Mapped[datetime | None] = mapped_column(UTCDateTime)
    #: Evenings in a row on which nothing at all had happened.
    empty_days: Mapped[int] = mapped_column(Integer, default=0, nullable=False)
    #: They were told that it rests because the shop's plan ran out.
    told_unpaid: Mapped[bool] = mapped_column(default=False, nullable=False)

    @property
    def is_on(self) -> bool:
        return self.chat_id is not None and self.stopped_at is None
