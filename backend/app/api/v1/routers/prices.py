"""What sells too cheaply since it was last bought, and raising prices.

(services/price_warning, docs/price-warning.md)

All of it needs to see what goods cost, and changing needs to manage the
goods as well: the owner and managers, unless the owner said otherwise.
"""

from __future__ import annotations

import uuid
from decimal import Decimal
from typing import Annotated

from fastapi import APIRouter, Query
from pydantic import BaseModel, Field

from app.core.deps import Ctx, DbSession, WritableCtx
from app.models.catalogue import RaiseScope
from app.services import price_warning as service

router = APIRouter(prefix="/prices", tags=["prices"])

Amount = Annotated[Decimal, Field(gt=0, max_digits=14, decimal_places=2)]
#: 0.05 is 5%.
Rate = Annotated[Decimal, Field(gt=0, le=service.MOST_RAISED, max_digits=5, decimal_places=4)]


class NewPriceIn(BaseModel):
    variant_id: uuid.UUID
    #: Its pack's own price; empty for the price of one.
    pack_id: uuid.UUID | None = None
    #: What it was on the screen, so that a price somebody else has changed
    #: since then is not changed over their head.
    price: Amount
    to: Amount


class RaiseIn(BaseModel):
    #: At most so many: the service says so, in words that help.
    lines: list[NewPriceIn]
    scope: RaiseScope = RaiseScope.PICKED
    category_id: uuid.UUID | None = None
    rate: Rate | None = None
    idempotency_key: str | None = Field(None, max_length=80)


class LeaveIn(BaseModel):
    variant_id: uuid.UUID
    pack_id: uuid.UUID | None = None
    #: What it costs on the screen of whoever decides; empty looks at it again.
    cost: Amount | None = None


class CostIn(BaseModel):
    variant_id: uuid.UUID
    pack_id: uuid.UUID | None = None
    #: Of one, or of one whole pack, with its share of the transport.
    cost: Amount


@router.get("")
def prices_to_look_at(ctx: Ctx, db: DbSession) -> dict:
    """What sells too cheaply, with a price for each, and the last raises."""
    return service.to_look_at(db, ctx)


@router.get("/kinds")
def kinds(ctx: Ctx, db: DbSession) -> list[dict]:
    """The kinds of goods whose prices can be raised together."""
    return service.kinds(db, ctx)


@router.get("/list")
def price_list(
    ctx: Ctx,
    db: DbSession,
    scope: RaiseScope = RaiseScope.ALL,
    category_id: uuid.UUID | None = None,
    rate: Annotated[Rate | None, Query()] = None,
) -> dict:
    """The prices of one kind, or all, as they are and so much higher."""
    return service.price_list(db, ctx, scope=scope, category_id=category_id, rate=rate)


@router.post("/raise")
def raise_prices(payload: RaiseIn, ctx: WritableCtx, db: DbSession) -> dict:
    """Change these prices, all of them at once."""
    return service.raise_prices(
        db,
        ctx,
        [
            service.NewPrice(
                variant_id=line.variant_id, pack_id=line.pack_id, old=line.price, new=line.to
            )
            for line in payload.lines
        ],
        scope=payload.scope,
        category_id=payload.category_id,
        rate=payload.rate,
        idempotency_key=payload.idempotency_key,
    )


@router.post("/raises/{raise_id}/put-back")
def put_back(raise_id: uuid.UUID, ctx: WritableCtx, db: DbSession) -> dict:
    """Give everything in one raise its old price again."""
    return service.put_back(db, ctx, raise_id)


@router.post("/leave")
def leave(payload: LeaveIn, ctx: WritableCtx, db: DbSession) -> dict:
    """Leave a price as it is, until its goods cost more again."""
    return service.leave(
        db, ctx, variant_id=payload.variant_id, pack_id=payload.pack_id, cost=payload.cost
    )


@router.post("/cost")
def correct_cost(payload: CostIn, ctx: WritableCtx, db: DbSession) -> dict:
    """What one really cost, where the purchase had a slip of the finger."""
    return service.correct_cost(
        db, ctx, variant_id=payload.variant_id, pack_id=payload.pack_id, cost=payload.cost
    )
