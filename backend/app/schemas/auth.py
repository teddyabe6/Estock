"""Registration, sign-in and identity schemas."""

from __future__ import annotations

import uuid
from datetime import date, datetime
from decimal import Decimal

from pydantic import BaseModel, EmailStr, Field, field_validator, model_validator

from app.core.phone import (  # noqa: F401  (re-exported)
    ET_PHONE_RE,
    ethiopian_mobile,
    normalise_et_phone,
)
from app.schemas.common import Schema


def sign_in_phone(value: str | None) -> str | None:
    """A phone number somebody will sign in with, in the one stored form.

    It has to be an Ethio Telecom or Safaricom mobile number: one a code can
    be sent to by SMS, and that can be typed again to sign in.  A landline or
    a made-up number is refused here rather than saved.
    """
    return ethiopian_mobile(value)


class RegisterRequest(BaseModel):
    business_name: str = Field(min_length=2, max_length=120)
    full_name: str = Field(min_length=2, max_length=120)
    #: A phone number or an email, or both: a shop with no email signs up,
    #: and later signs in, with its phone.
    email: EmailStr | None = None
    password: str = Field(min_length=8, max_length=72)
    phone: str | None = None
    branch_name: str | None = Field(None, max_length=120)
    locale: str = "en"
    #: Proof the phone was confirmed with the code sent to it by SMS, from
    #: ``POST /auth/phone-code/verify``.  Needed while the platform asks
    #: new shops to confirm their number.
    phone_token: str | None = Field(None, max_length=2000)

    @field_validator("phone")
    @classmethod
    def _phone(cls, value: str | None) -> str | None:
        return sign_in_phone(value)

    @model_validator(mode="after")
    def _something_to_sign_in_with(self) -> RegisterRequest:
        if not self.email and not self.phone:
            raise ValueError("Give a phone number or an email to sign in with")
        return self


class LoginRequest(BaseModel):
    """An email, or a phone number — in its own field, or typed into the
    email box, which is where somebody used to the old form will put it."""

    email: str | None = Field(None, max_length=255)
    phone: str | None = Field(None, max_length=32)
    password: str = Field(min_length=1, max_length=72)

    @model_validator(mode="after")
    def _someone(self) -> LoginRequest:
        if not (self.email or "").strip() and not (self.phone or "").strip():
            raise ValueError("Give the phone number or email you signed up with")
        return self

    def identity(self) -> tuple[str, str]:
        """``("email", address)`` or ``("phone", "+251...")``."""
        typed = (self.phone or self.email or "").strip()
        if "@" in typed:
            return "email", typed.lower()
        return "phone", normalise_et_phone(typed) or typed


class TokenResponse(BaseModel):
    access_token: str
    token_type: str = "bearer"
    expires_in_minutes: int
    tenant_id: uuid.UUID | None = None
    user: UserOut


class UserOut(Schema):
    id: uuid.UUID
    email: str | None = None
    full_name: str
    phone: str | None = None
    locale: str = "en"


class BranchOut(Schema):
    id: uuid.UUID
    name: str
    code: str | None = None
    phone: str | None = None
    address: str | None = None
    is_default: bool = False
    is_active: bool = True


class MembershipOut(Schema):
    id: uuid.UUID
    user: UserOut
    role_name: str
    status: str
    has_all_branches: bool
    branch_ids: list[uuid.UUID] = []
    #: Present while an invitation is pending, for the inviter to pass on.
    invitation_url: str | None = None
    #: The short code to hand over in person while it is good — to join, or
    #: to choose a new password — shown only to people who manage the team.
    access_code: str | None = None
    access_code_purpose: str | None = None
    access_code_expires_at: datetime | None = None


class SessionOut(BaseModel):
    """Everything a client needs after sign-in to render the right UI."""

    user: UserOut
    tenant_id: uuid.UUID
    tenant_name: str
    currency: str
    locale: str
    role: str
    permissions: list[str]
    all_branches: bool
    branches: list[BranchOut]
    subscription: dict
    timezone: str = "Africa/Addis_Ababa"
    #: The tax a sale adds when a product has no rate of its own, as a share
    #: (0.15 is 15%), or null when the shop charges none.  A till needs it to
    #: show the total the server will work out.
    default_tax_rate: Decimal | None = None
    #: Whether the till shows what goes with a product once it is added.
    related_at_till: bool = False
    #: ``at_till``: look a payment up before its sale is saved.  ``ways``: the
    #: ways of paying whose money a phone passes on; for the others the number
    #: on the customer's phone is typed (``/payment-check``).
    payment_check: dict = {"at_till": False, "ways": []}
    #: ``is_ready``: this server has a bot on Telegram, and this person may
    #: read the shop's day there.  ``is_on``: they do (``/evening-message``).
    evening_message: dict = {"is_ready": False, "is_on": False}
    #: A read-only platform-support session (PRD 5.2).
    is_support: bool = False
    #: The day this shop is erased because its only owner deleted their
    #: account, or null.  Every screen says so until then.
    deletion_due_on: date | None = None


class InviteRequest(BaseModel):
    #: Their phone number or email: somebody with no email joins with their
    #: phone and the code the inviter hands them.
    email: EmailStr | None = None
    phone: str | None = None
    full_name: str = Field(min_length=2, max_length=120)
    role_name: str
    branch_ids: list[uuid.UUID] = []
    all_branches: bool = False

    @field_validator("phone")
    @classmethod
    def _phone(cls, value: str | None) -> str | None:
        return sign_in_phone(value)

    @model_validator(mode="after")
    def _reachable(self) -> InviteRequest:
        if not self.email and not self.phone:
            raise ValueError("Give their phone number or email")
        return self


class RedeemCodeRequest(BaseModel):
    """The code a shop owner handed over: to join, or to choose a new password."""

    phone: str = Field(min_length=6, max_length=32)
    code: str = Field(min_length=4, max_length=12)
    password: str = Field(min_length=8, max_length=72)
    full_name: str | None = Field(None, max_length=120)


class AcceptInviteRequest(BaseModel):
    token: str
    #: Needed only for an account that has never signed in; an existing account
    #: keeps its password.
    password: str | None = Field(None, min_length=8, max_length=72)
    full_name: str | None = None


class PasswordResetRequest(BaseModel):
    email: EmailStr


class PasswordResetConfirm(BaseModel):
    token: str = Field(min_length=8, max_length=128)
    password: str = Field(min_length=8, max_length=72)


TokenResponse.model_rebuild()
