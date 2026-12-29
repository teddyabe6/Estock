"""How the day went, and who reads it every evening on Telegram.

(services/evening_message, docs/evening-message.md)

Nothing here talks to Telegram.  The app shows a number and a link, the
person presses Start there, and the worker connects the two.
"""

from __future__ import annotations

import uuid
from datetime import date
from typing import Annotated, Literal

from fastapi import APIRouter, Depends, Query, Response, status
from pydantic import BaseModel

from app.core.deps import Ctx, DbSession, Language, WritableCtx
from app.core.errors import PermissionDenied
from app.core.ratelimit import RateLimiter
from app.core.tenancy import AuthContext
from app.services import evening_message as service

router = APIRouter(prefix="/evening-message", tags=["evening message"])

#: Each makes the one before it useless, so nobody needs many.
code_limiter = RateLimiter("evening-code", limit=10, window_seconds=600)


def _own(ctx: Ctx) -> AuthContext:
    """The person themself.  A shop that has not paid may still stop it."""
    if ctx.is_support:
        raise PermissionDenied("Support access is read-only")
    return ctx


OwnCtx = Annotated[AuthContext, Depends(_own)]


class ChangeIn(BaseModel):
    """What to change; what is left out stays as it is."""

    #: Minutes after midnight, one of ``times``.
    send_at: int | None = None
    language: Literal["am", "en"] | None = None
    is_on: bool | None = None


@router.get("")
def evening_state(ctx: Ctx, db: DbSession, language: Language) -> dict:
    """The bot, when mine comes and where to, and for the owner who else has it."""
    return service.state(db, ctx, language=language)


@router.get("/day")
def day(
    ctx: Ctx, db: DbSession, language: Language, on: Annotated[date | None, Query()] = None
) -> dict:
    """The one answer to how a day went, as the message says it.  Today, or ``on``."""
    return service.day_for_app(db, ctx, on, language=language)


@router.post("/code")
def new_code(ctx: WritableCtx, db: DbSession, language: Language) -> dict:
    """A number, a link and a scan code that connect the caller's Telegram."""
    code_limiter.check(str(ctx.user_id))
    return service.new_code(db, ctx, language=language)


@router.patch("")
def change(payload: ChangeIn, ctx: OwnCtx, db: DbSession, language: Language) -> dict:
    service.change(
        db,
        ctx,
        language=language,
        send_at=payload.send_at,
        say_in=payload.language,
        is_on=payload.is_on,
    )
    return service.state(db, ctx, language=language)


@router.delete("", status_code=status.HTTP_204_NO_CONTENT)
def disconnect(ctx: OwnCtx, db: DbSession) -> Response:
    """Forget the caller's Telegram."""
    service.disconnect(db, ctx)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.delete("/others/{reader_id}", status_code=status.HTTP_204_NO_CONTENT)
def disconnect_other(reader_id: uuid.UUID, ctx: OwnCtx, db: DbSession) -> Response:
    """The owner stops what somebody else gets."""
    service.disconnect_other(db, ctx, reader_id)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
