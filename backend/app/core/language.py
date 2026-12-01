"""The language a request is answered in, and saying a message in it (PRD 16).

The code raises errors and writes notifications in English.  A client that
asks for Amharic — the phone app sends ``Accept-Language: am`` when it is
set to Amharic — gets each of those sentences back in Amharic from the
catalogue in :mod:`app.core.amharic`.  Anything the catalogue does not know
is left in English rather than dropped, so a missing line is never a blank.
"""

from __future__ import annotations

import re
from functools import lru_cache

from app.core.amharic import MESSAGES, NOUNS, WORDS

_HOLE = re.compile(r"\{(\w+)\}")
_COUNT = re.compile(r"^(\d[\d,.]*) ([a-z]+(?: [a-z]+)?)$")


def language_of(accept_language: str | None) -> str:
    """``am`` when the first language asked for is Amharic, else ``en``."""
    first = (accept_language or "").split(",")[0].strip().lower()
    return "am" if first.startswith("am") else "en"


@lru_cache(maxsize=1)
def _patterns() -> list[tuple[re.Pattern[str], str]]:
    """Each English sentence as a pattern, the most specific first.

    A sentence with more fixed words is tried before a looser one, so
    "Proof of payment for {number}" wins over anything shaped "{a} for {b}".
    """
    compiled = []
    for english, amharic in MESSAGES.items():
        parts = _HOLE.split(english)
        pattern = "".join(
            re.escape(part) if index % 2 == 0 else f"(?P<{part}>.+?)"
            for index, part in enumerate(parts)
        )
        fixed = sum(len(part) for part in parts[::2])
        compiled.append((fixed, re.compile(f"^{pattern}$", re.DOTALL), amharic))
    compiled.sort(key=lambda row: -row[0])
    return [(pattern, amharic) for _, pattern, amharic in compiled]


def _filling(value: str) -> str:
    """A hole's English filling, said in Amharic where it is ours to say."""
    stripped = value.strip()
    if stripped in WORDS:
        return WORDS[stripped]
    count = _COUNT.match(stripped)
    if count and count.group(2) in NOUNS:
        return f"{count.group(1)} {NOUNS[count.group(2)]}"
    return re.sub(r"\bETB\b", "ብር", value)


def say(message: str | None, language: str = "en") -> str | None:
    """[message] in [language], or as it is when that is not known."""
    if not message or language != "am":
        return message
    for pattern, amharic in _patterns():
        found = pattern.match(message)
        if found:
            filled = {name: _filling(value) for name, value in found.groupdict().items()}
            return amharic.format(**filled)
    # A count or a status on its own, as a piece of a notification is.
    return _filling(message)


def say_parts(text: str | None, language: str = "en") -> str | None:
    """A notification body is pieces joined by " · ": say each one."""
    if not text:
        return text
    return " · ".join(say(part, language) or part for part in text.split(" · "))
