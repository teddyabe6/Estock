"""A second step for signing in to the operator console.

The console reaches every shop, so a password is not enough on its own.
After it, the operator types the six-digit code an authenticator app shows
(Google Authenticator, Microsoft Authenticator, Aegis and the like): the
time-based one-time codes of RFC 6238, thirty seconds each.  Text messages
are not used: they are not working yet, and a SIM can be taken over.

The app's secret is kept sealed with the server's own key, so a copy of the
database alone does not give it away.  Eight recovery codes, each good once,
open the console when the phone is lost; ``python -m app.manage
reset-second-step`` clears it all for a fresh start.
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import secrets
import struct
import time
from urllib.parse import quote

from app.core.config import settings

ISSUER = "Suqe"
STEP_SECONDS = 30
DIGITS = 6
#: A code from the step before or after is still taken: phone clocks drift.
WINDOW = 1
#: Recovery codes: no letters that read as numbers, nor numbers as letters.
_RECOVERY_ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"


def new_secret() -> str:
    """A fresh secret for an authenticator app: 160 bits, in base32."""
    return base64.b32encode(secrets.token_bytes(20)).decode("ascii").rstrip("=")


def _key_bytes(secret: str) -> bytes:
    cleaned = secret.strip().replace(" ", "").upper()
    return base64.b32decode(cleaned + "=" * (-len(cleaned) % 8))


def code_at(secret: str, step: int) -> str:
    """The code an authenticator app shows during [step] (RFC 4226 / 6238)."""
    digest = hmac.new(_key_bytes(secret), struct.pack(">Q", step), hashlib.sha1).digest()
    offset = digest[-1] & 0x0F
    value = struct.unpack(">I", digest[offset : offset + 4])[0] & 0x7FFFFFFF
    return str(value % 10**DIGITS).zfill(DIGITS)


def current_step(now: float | None = None) -> int:
    return int((time.time() if now is None else now) // STEP_SECONDS)


def matching_step(secret: str, code: str, *, now: float | None = None) -> int | None:
    """The step [code] belongs to, near now; ``None`` when it is not a good code."""
    code = code.strip().replace(" ", "")
    if len(code) != DIGITS or not code.isdigit():
        return None
    here = current_step(now)
    for step in range(here - WINDOW, here + WINDOW + 1):
        if hmac.compare_digest(code_at(secret, step), code):
            return step
    return None


def provisioning_uri(secret: str, account: str) -> str:
    """What the app scans: ``otpauth://totp/...`` with the secret and who it is for."""
    label = quote(f"{ISSUER}:{account}")
    return (
        f"otpauth://totp/{label}?secret={secret}&issuer={quote(ISSUER)}"
        f"&algorithm=SHA1&digits={DIGITS}&period={STEP_SECONDS}"
    )


def qr_svg(uri: str) -> str:
    """The scannable square for [uri], as an image the browser shows as it is."""
    import segno

    return segno.make(uri, error="m").svg_data_uri(scale=5, border=2)


# --------------------------------------------------------------------------- #
# The secret at rest
# --------------------------------------------------------------------------- #


def _derived(purpose: str) -> bytes:
    return hmac.new(
        settings.secret_key.encode("utf-8"), f"second-step:{purpose}".encode(), hashlib.sha256
    ).digest()


def _stream(nonce: bytes, length: int) -> bytes:
    key = _derived("seal")
    out = b""
    counter = 0
    while len(out) < length:
        out += hmac.new(key, nonce + struct.pack(">I", counter), hashlib.sha256).digest()
        counter += 1
    return out[:length]


def seal(secret: str) -> str:
    """[secret] sealed with the server's key: unreadable, and tamper-evident."""
    nonce = secrets.token_bytes(16)
    plain = secret.encode("ascii")
    body = bytes(a ^ b for a, b in zip(plain, _stream(nonce, len(plain)), strict=True))
    tag = hmac.new(_derived("tag"), nonce + body, hashlib.sha256).digest()
    return base64.urlsafe_b64encode(nonce + body + tag).decode("ascii")


def unseal(sealed: str) -> str:
    """The secret back; ``ValueError`` when it was changed or sealed with another key."""
    raw = base64.urlsafe_b64decode(sealed.encode("ascii"))
    nonce, body, tag = raw[:16], raw[16:-32], raw[-32:]
    expected = hmac.new(_derived("tag"), nonce + body, hashlib.sha256).digest()
    if len(raw) < 48 or not hmac.compare_digest(tag, expected):
        raise ValueError("The second step's secret does not open with this server's key")
    return bytes(a ^ b for a, b in zip(body, _stream(nonce, len(body)), strict=True)).decode(
        "ascii"
    )


def session_mark(sealed: str | None) -> str | None:
    """What a console session carries of the second step it was opened with.

    Compared on every request: clearing the second step, or setting up a new
    one, ends the sessions opened before.
    """
    if not sealed:
        return None
    return hmac.new(_derived("mark"), sealed.encode("ascii"), hashlib.sha256).hexdigest()[:16]


# --------------------------------------------------------------------------- #
# Recovery codes
# --------------------------------------------------------------------------- #


def new_recovery_codes(count: int = 8) -> list[str]:
    """Codes for when the phone is lost, each good once: ``ABCDE-23456``."""
    codes = []
    for _ in range(count):
        text = "".join(secrets.choice(_RECOVERY_ALPHABET) for _ in range(10))
        codes.append(f"{text[:5]}-{text[5:]}")
    return codes


def recovery_digest(code: str) -> str:
    """What is kept of a recovery code: enough to check one, not to know it."""
    cleaned = code.strip().upper().replace("-", "").replace(" ", "")
    return hmac.new(_derived("recovery"), cleaned.encode("utf-8"), hashlib.sha256).hexdigest()
