"""Text messages to Ethiopian mobile numbers (PRD 18).

Behind one small interface, so the provider is a setting and nothing else
changes.  ``log`` writes the message to the server log and sends nothing,
which is right for development and tests.  ``afromessage`` sends through
AfroMessage, an Ethiopian gateway that reaches Ethio Telecom and Safaricom.
"""

from __future__ import annotations

import logging

import httpx

from app.core.config import settings

logger = logging.getLogger("estock.sms")


class SmsSender:
    name = "base"

    def send(self, to: str, message: str) -> bool:
        """Send ``message`` to ``to`` (``+251...``); True when the provider took it."""
        raise NotImplementedError


class LogSmsSender(SmsSender):
    """Writes the message to the log and keeps the last ones: no SMS leaves."""

    name = "log"
    #: The messages "sent", newest last, for tests and for a developer.
    sent: list[tuple[str, str]] = []

    def send(self, to: str, message: str) -> bool:
        logger.warning("SMS not sent (no SMS provider is set up): to=%s text=%s", to, message)
        LogSmsSender.sent.append((to, message))
        del LogSmsSender.sent[:-50]
        return True


class AfroMessageSender(SmsSender):
    """AfroMessage's send API: one message to one number."""

    name = "afromessage"

    def send(self, to: str, message: str) -> bool:
        if not settings.afromessage_token:
            logger.error("SMS not sent: AFROMESSAGE_TOKEN is not set")
            return False
        params = {"to": to, "message": message}
        if settings.afromessage_identifier_id:
            params["from"] = settings.afromessage_identifier_id
        if settings.afromessage_sender_name:
            params["sender"] = settings.afromessage_sender_name
        try:
            response = httpx.get(
                settings.afromessage_url,
                params=params,
                headers={"Authorization": f"Bearer {settings.afromessage_token}"},
                timeout=15,
            )
            body = response.json() if response.content else {}
        except (httpx.HTTPError, ValueError) as exc:
            logger.error("SMS to %s failed: %s", to, exc)
            return False
        if response.status_code == 200 and body.get("acknowledge") == "success":
            return True
        logger.error("SMS to %s refused: %s %s", to, response.status_code, body)
        return False


_SENDERS: dict[str, type[SmsSender]] = {"log": LogSmsSender, "afromessage": AfroMessageSender}
_override: SmsSender | None = None


def get_sms_sender() -> SmsSender:
    if _override is not None:
        return _override
    return _SENDERS.get(settings.sms_provider, LogSmsSender)()


def set_sms_sender(sender: SmsSender | None) -> None:
    """Use ``sender`` from now on, or the configured one again with None (tests)."""
    global _override
    _override = sender


def provider_configured() -> bool:
    """Whether SMS actually leaves the server: a known provider, with its key.

    A misspelt provider falls back to the log, and AfroMessage without a
    token sends nothing; either way no code would reach anybody.
    """
    if settings.sms_provider == "afromessage":
        return bool(settings.afromessage_token)
    return False


def codes_reach_people() -> bool:
    """Whether a code sent by SMS reaches anybody.

    A real provider sends it; on a developer's machine the log sender
    writes it where the developer can read it.  On a live server without a
    provider it would reach nobody, so nothing should offer to send one.
    """
    return provider_configured() or settings.is_development
