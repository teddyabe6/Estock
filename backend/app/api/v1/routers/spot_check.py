"""Five goods a day that the app picks, counted against the books.

(services/spot_check, docs/five-items.md)

What the books say is never in an answer before the goods were counted twice,
or fit the first time: a phone cannot show, by mistake or by a trick, what its
server never sent.
"""

from __future__ import annotations

import uuid
from datetime import date
from decimal import Decimal
from typing import Annotated

from fastapi import APIRouter, Query
from pydantic import BaseModel, Field

from app.core.deps import Ctx, DbSession, WritableCtx
from app.services import spot_check as service

router = APIRouter(prefix="/stock/spot-check", tags=["stock"])


class StartIn(BaseModel):
    branch_id: uuid.UUID


class CountIn(BaseModel):
    counted: Decimal = Field(ge=0, max_digits=11, decimal_places=3)
    #: How often it had been counted when whoever counts looked at it.
    tries: int = Field(ge=0)


class NoteIn(BaseModel):
    note: str | None = None


@router.get("")
def spot_checks(
    ctx: Ctx,
    db: DbSession,
    day: Annotated[date | None, Query()] = None,
    branch_id: uuid.UUID | None = None,
) -> dict:
    """One day's counts, today's unless told otherwise, at one branch or all in sight."""
    return service.for_day(db, ctx, day, branch_id)


@router.post("")
def start(payload: StartIn, ctx: WritableCtx, db: DbSession) -> dict:
    """Pick today's goods for one branch, or say which were picked already."""
    return service.branch_out(db, ctx, service.start(db, ctx, payload.branch_id))


@router.put("/items/{item_id}")
def count(item_id: uuid.UUID, payload: CountIn, ctx: WritableCtx, db: DbSession) -> dict:
    """Keep what was counted of one of them."""
    check = service.count(db, ctx, item_id, counted=payload.counted, tries=payload.tries)
    return service.branch_out(db, ctx, check)


@router.put("/items/{item_id}/note")
def explain(item_id: uuid.UUID, payload: NoteIn, ctx: WritableCtx, db: DbSession) -> dict:
    """Say why it may be; an empty note takes it away again."""
    return service.branch_out(db, ctx, service.explain(db, ctx, item_id, payload.note))


@router.post("/items/{item_id}/put-right")
def put_right(item_id: uuid.UUID, ctx: WritableCtx, db: DbSession) -> dict:
    """Change the stock in the books by what was missing, or too many."""
    return service.branch_out(db, ctx, service.put_right(db, ctx, item_id))
