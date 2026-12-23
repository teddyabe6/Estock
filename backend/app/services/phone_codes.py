"""Proving a phone number belongs to whoever typed it, with a code sent by SMS.

A six-digit code goes to the number; typing it back proves the phone is in
the person's hand.  Only a keyed hash of the code is stored.  A code works
for ten minutes, takes five wrong tries before it stops working, and is
used once.  A number can be sent a code once a minute and five times a day,
which keeps somebody from running up the shop's SMS bill or pestering a
stranger's phone.

Typing the right code returns a short-lived signed token naming the number,
and that token is what sign-up asks for: it proves the check was passed
without keeping the code around.
"""

from __future__ import annotations

import hashlib
import hmac
import secrets
from dataclasses import dataclass
from datetime import timedelta
from enum import StrEnum

import jwt
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.audit import AuditAction, record_audit
from app.core.config import settings
from app.core.db import utcnow
from app.core.errors import DomainError
from app.core.language import say
from app.core.phone import masked, mobile_operator
from app.core.ratelimit import RateLimited
from app.models.access import PhoneVerification
from app.services.sms import get_sms_sender

CODE_LIFETIME = timedelta(minutes=10)
RESEND_AFTER = timedelta(seconds=60)
DAILY_CODES = 5
WRONG_TRIES = 5
TOKEN_LIFETIME = timedelta(minutes=30)

SMS_TEXT = "Suqe: your code is {code}. It works for 10 minutes. Do not share it with anyone."


def code_message(code: str, language: str) -> str:
    """What the SMS says."""
    return say(SMS_TEXT.format(code=code), language)


class CodeNotSent(DomainError):
    status_code = 503
    code = "sms_not_sent"


class Checked(StrEnum):
    OK = "ok"
    WRONG = "wrong"
    EXPIRED = "expired"
    LOCKED = "locked"
    NONE = "none"


@dataclass(frozen=True, slots=True)
class Sent:
    phone: str

    def as_dict(self) -> dict:
        return {
            "required": True,
            "sent_to": masked(self.phone),
            "operator": mobile_operator(self.phone),
            "expires_in_seconds": int(CODE_LIFETIME.total_seconds()),
            "resend_in_seconds": int(RESEND_AFTER.total_seconds()),
        }


def _hash(phone: str, code: str) -> str:
    key = settings.secret_key.encode()
    return hmac.new(key, f"{phone}:{code}".encode(), hashlib.sha256).hexdigest()


def send_code(
    db: Session, *, phone: str, purpose: str, language: str, ip: str | None = None
) -> Sent:
    """Send a fresh code to ``phone``, within the once-a-minute, five-a-day limits."""
    now = utcnow()
    latest = db.execute(
        select(PhoneVerification.created_at)
        .where(PhoneVerification.phone == phone, PhoneVerification.purpose == purpose)
        .order_by(PhoneVerification.created_at.desc())
        .limit(1)
    ).scalar_one_or_none()
    if latest is not None and now - latest < RESEND_AFTER:
        raise RateLimited("Wait a minute before asking for another code")
    today = db.execute(
        select(func.count())
        .select_from(PhoneVerification)
        .where(
            PhoneVerification.phone == phone,
            PhoneVerification.created_at > now - timedelta(days=1),
        )
    ).scalar_one()
    if today >= DAILY_CODES:
        raise RateLimited("Too many codes for this number today. Try again tomorrow.")

    code = f"{secrets.randbelow(1_000_000):06d}"
    kept = PhoneVerification(
        phone=phone,
        purpose=purpose,
        code_hash=_hash(phone, code),
        expires_at=now + CODE_LIFETIME,
        attempts=0,
        ip_address=ip,
    )
    db.add(kept)
    db.flush()
    sender = get_sms_sender()
    if not sender.send(phone, code_message(code, language)):
        # A code nobody got counts for nothing: they may ask again at once.
        db.delete(kept)
        # The person cannot put it right and is only told to try later.  Whoever
        # runs Suqe can, and reads the reason in the console's Activity.
        reason = (sender.refusal or "no reason was given")[:300]
        record_audit(
            db,
            action=AuditAction.PLATFORM_SMS_NOT_SENT,
            actor_label="text messages",
            entity_type="sms",
            summary=f"The code for {masked(phone)} was not sent: {reason}",
        )
        # Kept, whatever the refusal does to the rest.
        db.commit()
        raise CodeNotSent("The code could not be sent. Try again in a few minutes.")
    return Sent(phone)


def check_code(db: Session, *, phone: str, purpose: str, code: str) -> Checked:
    """Whether ``code`` is the one last sent to ``phone``, counting a wrong try.

    The caller commits even when the answer is no, so a wrong try counts
    whatever happens to the rest of the request.
    """
    entry = db.execute(
        select(PhoneVerification)
        .where(
            PhoneVerification.phone == phone,
            PhoneVerification.purpose == purpose,
            PhoneVerification.verified_at.is_(None),
        )
        .order_by(PhoneVerification.created_at.desc())
        .limit(1)
    ).scalar_one_or_none()
    if entry is None:
        return Checked.NONE
    if entry.attempts >= WRONG_TRIES:
        return Checked.LOCKED
    if entry.expires_at < utcnow():
        return Checked.EXPIRED
    if not hmac.compare_digest(entry.code_hash, _hash(phone, code.strip())):
        entry.attempts += 1
        db.flush()
        return Checked.LOCKED if entry.attempts >= WRONG_TRIES else Checked.WRONG
    entry.verified_at = utcnow()
    db.flush()
    return Checked.OK


#: What each refusal says, for :func:`check_code`'s answers other than OK.
REFUSALS = {
    Checked.WRONG: "That code is not right. Check the SMS and try again.",
    Checked.EXPIRED: "That code has expired. Ask for a new one.",
    Checked.LOCKED: "Too many wrong tries. Ask for a new code.",
    Checked.NONE: "Ask for a code first",
}


def issue_token(phone: str, purpose: str) -> str:
    now = utcnow()
    return jwt.encode(
        {
            "typ": "phone",
            "sub": phone,
            "purpose": purpose,
            "iat": int(now.timestamp()),
            "exp": int((now + TOKEN_LIFETIME).timestamp()),
        },
        settings.secret_key,
        algorithm="HS256",
    )


def phone_from_token(token: str | None, purpose: str) -> str | None:
    """The number a token proves, or None for a missing, wrong or old one."""
    if not token:
        return None
    try:
        claims = jwt.decode(token, settings.secret_key, algorithms=["HS256"])
    except jwt.PyJWTError:
        return None
    if claims.get("typ") != "phone" or claims.get("purpose") != purpose:
        return None
    return claims.get("sub")
