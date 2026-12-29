"""Whether the money came in (services/payment_check, docs/payment-check.md).

Three kinds of caller:

* A phone that passes on its bank messages.  It sends the key it was given
  in ``X-Phone-Key`` and nothing of anybody's session, because it works with
  the app closed and nobody signed in.
* The till, asking about one amount or one number.
* Whoever looks at the day in the evening, and the owner's settings.
"""

from __future__ import annotations

import uuid
from datetime import date
from decimal import Decimal
from typing import Annotated

from fastapi import APIRouter, Depends, Header, Request, Response, status
from pydantic import AwareDatetime, BaseModel, Field

from app.core.clock import local_today
from app.core.deps import Ctx, DbSession, Language, WritableCtx, client_ip
from app.core.errors import AuthenticationError
from app.core.ratelimit import RateLimiter
from app.models.payment_check import PaymentPhone
from app.models.sales import PaymentMethod
from app.services import bank_messages, debt_closing
from app.services import payment_check as service

router = APIRouter(prefix="/payment-check", tags=["payment check"])

#: A phone sends a message at a time and checks in every hour.
phone_limiter = RateLimiter("payment-phone", limit=300, window_seconds=300)
#: Keys nobody was given, per address.
wrong_key_limiter = RateLimiter("payment-phone-key", limit=30, window_seconds=300)

Amount = Annotated[Decimal, Field(gt=0, max_digits=14, decimal_places=2)]


# --------------------------------------------------------------------------- #
# The phone that passes messages on
# --------------------------------------------------------------------------- #


def calling_phone(
    request: Request, db: DbSession, x_phone_key: Annotated[str | None, Header()] = None
) -> PaymentPhone:
    try:
        phone = service.phone_of_key(db, x_phone_key)
    except AuthenticationError:
        wrong_key_limiter.check(client_ip(request))
        raise
    phone_limiter.check(str(phone.id))
    return phone


CallingPhone = Annotated[PaymentPhone, Depends(calling_phone)]


class ArrivalIn(BaseModel):
    """What one message said.  There is no field for a balance or the text."""

    bank: str = Field(max_length=32)
    amount: Amount
    payer_name: str | None = Field(None, max_length=200)
    payer_number: str | None = Field(None, max_length=32)
    reference: str | None = Field(None, max_length=120)
    #: By the phone's own clock.
    received_at: AwareDatetime
    #: By the network's.
    sent_at: AwareDatetime | None = None
    fingerprint: str = Field(min_length=16, max_length=64, pattern="^[0-9a-f]+$")


class ArrivalsIn(BaseModel):
    arrivals: list[ArrivalIn] = Field([], max_length=service.MOST_AT_ONCE)
    #: What the phone's clock says as it sends this.
    phone_clock: AwareDatetime | None = None
    app_version: str | None = Field(None, max_length=32)
    rules_version: int | None = Field(None, ge=0)


def _rules(phone: PaymentPhone) -> dict:
    return bank_messages.rules_for_phone(service.banks_since(phone))


@router.get("/phone/rules")
def phone_rules(phone: CallingPhone) -> dict:
    """How the banks this phone watches word their messages."""
    return _rules(phone)


@router.post("/phone/arrivals")
def phone_arrivals(payload: ArrivalsIn, phone: CallingPhone, db: DbSession) -> dict:
    """Money the phone's bank messages said came in.  Empty: it is still there.

    The same message may be sent again; it counts once.
    """
    new = service.take_in(
        db,
        phone,
        [
            service.ArrivalInput(
                bank=one.bank,
                amount=one.amount,
                received_at=one.received_at,
                sent_at=one.sent_at,
                payer_name=one.payer_name,
                payer_number=one.payer_number,
                reference=one.reference,
                fingerprint=one.fingerprint,
            )
            for one in payload.arrivals
        ],
        phone_clock=payload.phone_clock,
        app_version=payload.app_version,
        rules_version=payload.rules_version,
    )
    return {
        "new": new,
        "rules_version": bank_messages.rules_version(),
        "banks": list(service.banks_since(phone)),
    }


@router.delete("/phone", status_code=status.HTTP_204_NO_CONTENT)
def phone_stops(phone: CallingPhone, db: DbSession) -> Response:
    """The phone's own switch: it passes nothing on from here."""
    service.stop_itself(db, phone)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


# --------------------------------------------------------------------------- #
# The owner's settings
# --------------------------------------------------------------------------- #


class SwitchIn(BaseModel):
    at_till: bool


class PhoneIn(BaseModel):
    name: str = Field(min_length=1, max_length=120)
    banks: list[str] = Field(min_length=1, max_length=60)
    app_version: str | None = Field(None, max_length=32)


class PhoneBanksIn(BaseModel):
    banks: list[str] = Field(min_length=1, max_length=60)


@router.get("")
def settings_overview(ctx: Ctx, db: DbSession, language: Language) -> dict:
    return service.overview(db, ctx, language)


@router.patch("")
def change_switch(
    payload: SwitchIn, ctx: WritableCtx, db: DbSession, language: Language
) -> dict:
    """Look every payment that is not cash up before its sale is saved, or not."""
    service.set_at_till(db, ctx, payload.at_till)
    db.flush()
    return service.overview(db, ctx, language)


@router.post("/phones", status_code=status.HTTP_201_CREATED)
def start_phone(payload: PhoneIn, ctx: WritableCtx, db: DbSession, language: Language) -> dict:
    """Have this phone pass on its bank messages.  Its key is told only here."""
    phone, key = service.start_phone(
        db, ctx, name=payload.name, banks=payload.banks, app_version=payload.app_version
    )
    return {
        "id": str(phone.id),
        "key": key,
        "rules": _rules(phone),
        "settings": service.overview(db, ctx, language),
    }


@router.patch("/phones/{phone_id}")
def change_phone(
    phone_id: uuid.UUID,
    payload: PhoneBanksIn,
    ctx: WritableCtx,
    db: DbSession,
    language: Language,
) -> dict:
    phone = service.change_phone(db, ctx, phone_id, banks=payload.banks)
    return {"rules": _rules(phone), "settings": service.overview(db, ctx, language)}


@router.delete("/phones/{phone_id}")
def stop_phone(phone_id: uuid.UUID, ctx: Ctx, db: DbSession, language: Language) -> dict:
    """Stop a phone.  An unpaid subscription does not stand in the way of it."""
    service.stop_phone(db, ctx, phone_id)
    return service.overview(db, ctx, language)


# --------------------------------------------------------------------------- #
# The till
# --------------------------------------------------------------------------- #


@router.get("/find")
def find_money(
    ctx: Ctx, db: DbSession, language: Language, amount: Amount, method: PaymentMethod
) -> dict:
    """Whether this amount has come in.  A till asks every few seconds."""
    return service.look_for(db, ctx, amount=amount, method=method, language=language)


class NumberIn(BaseModel):
    number: str = Field(min_length=1, max_length=1000)
    amount: Amount
    method: PaymentMethod


@router.post("/number")
def find_number(payload: NumberIn, ctx: Ctx, db: DbSession, language: Language) -> dict:
    """What is known of the payment number on a customer's phone."""
    return service.look_up_number(
        db,
        ctx,
        number=payload.number,
        amount=payload.amount,
        method=payload.method,
        language=language,
    )


# --------------------------------------------------------------------------- #
# The evening
# --------------------------------------------------------------------------- #


@router.get("/day")
def money_of_the_day(
    ctx: Ctx,
    db: DbSession,
    language: Language,
    day: date | None = None,
    branch_id: uuid.UUID | None = None,
) -> dict:
    """The day's money that came in against its sales: what has no other half."""
    return service.day_match(
        db,
        ctx,
        day=day or local_today(ctx.tenant.timezone),
        branch_id=branch_id,
        language=language,
    )


_DONE = status.HTTP_204_NO_CONTENT


class ForADebtIn(BaseModel):
    customer_id: uuid.UUID


@router.put("/arrivals/{arrival_id}/payment/{payment_id}", status_code=_DONE)
def tie(arrival_id: uuid.UUID, payment_id: uuid.UUID, ctx: WritableCtx, db: DbSession) -> Response:
    """This money was for that sale."""
    service.tie_by_hand(db, ctx, arrival_id, payment_id)
    return Response(status_code=_DONE)


@router.delete("/arrivals/{arrival_id}/payment/{payment_id}", status_code=_DONE)
def untie(
    arrival_id: uuid.UUID, payment_id: uuid.UUID, ctx: WritableCtx, db: DbSession
) -> Response:
    """It was not for that sale."""
    service.untie_by_hand(db, ctx, arrival_id, payment_id)
    return Response(status_code=_DONE)


@router.get("/arrivals/{arrival_id}/customers")
def who_it_may_be_from(arrival_id: uuid.UUID, ctx: Ctx, db: DbSession) -> list[dict]:
    """The customers who owe, the likeliest to have sent this money first."""
    return debt_closing.customers_for(db, ctx, arrival_id)


@router.post("/arrivals/{arrival_id}/debt", status_code=_DONE)
def for_a_debt(
    arrival_id: uuid.UUID, payload: ForADebtIn, ctx: WritableCtx, db: DbSession
) -> Response:
    """This money is from that customer, for what they owe."""
    debt_closing.pay_by_hand(db, ctx, arrival_id, payload.customer_id)
    return Response(status_code=_DONE)


@router.put("/arrivals/{arrival_id}/aside", status_code=_DONE)
def put_aside(arrival_id: uuid.UUID, ctx: WritableCtx, db: DbSession) -> Response:
    """The owner says this is not the shop's money."""
    service.set_aside(db, ctx, arrival_id, on=True)
    return Response(status_code=_DONE)


@router.delete("/arrivals/{arrival_id}/aside", status_code=_DONE)
def take_back(arrival_id: uuid.UUID, ctx: WritableCtx, db: DbSession) -> Response:
    """It is the shop's money after all."""
    service.set_aside(db, ctx, arrival_id, on=False)
    return Response(status_code=_DONE)


@router.put("/payments/{payment_id}/seen", status_code=_DONE)
def saw_it(payment_id: uuid.UUID, ctx: WritableCtx, db: DbSession) -> Response:
    """The owner looked in the account, and this payment is there."""
    service.say_seen(db, ctx, payment_id, on=True)
    return Response(status_code=_DONE)


@router.delete("/payments/{payment_id}/seen", status_code=_DONE)
def did_not_see_it(payment_id: uuid.UUID, ctx: WritableCtx, db: DbSession) -> Response:
    service.say_seen(db, ctx, payment_id, on=False)
    return Response(status_code=_DONE)
