"""Whether two names may be one person's, whichever alphabet each is in.

A bank writes ``KEBEDE ALEMU BEKELE`` where the shop wrote ከበደ, or "Ato
Kebbede (Merkato)".  There is no one way to spell an Ethiopian name in Latin
letters, and it is mostly the vowels that differ, so names are compared by
their consonants: both of those are K-B-D.

That is enough to say two names *may* be the same, and never enough by itself
to say they are: አለሙ and ለማ come out alike.  Whoever asks has something else
to go by too, such as the end of a phone number (``services/debt_closing``).
"""

from __future__ import annotations

import re
import unicodedata

#: The consonant of each row of the Ethiopic block, eight letters to a row
#: from U+1200.  Sounds that Latin spellings mix up share a letter: ቀ and ከ,
#: ሰ and ጸ, ተ and ጠ, በ and ቨ, ነ and ኘ.  Vowels, ወ and የ have none.
_ROWS = "HLHMSRSXKKKKBBTCHHNN" "-KKKK--ZZ-DDJGGGTCPSSFP"
_FIRST = 0x1200

#: Two Latin letters that write one sound.
_PAIRS = {"sh": "X", "ch": "C", "ts": "S", "tz": "S", "gn": "N", "ny": "N", "zh": "Z", "ph": "F"}
_LETTERS = {
    **{letter: letter.upper() for letter in "bdfghjklmnprstz"},
    "q": "K",
    "v": "B",
}

#: Titles, and the words of a company's name that say nothing of which one.
_SKIPPED = frozenset(
    """
    ato weyzero woizero wro weyzerit wrt mr mrs ms miss dr doctor eng engineer prof
    haji hajji sheikh sheik shek kes abba memhir gashe etete
    plc sc pvt ltd bank trading general import export company group share business
    enterprise shop store suk suq customer
    አቶ ወይዘሮ ወይዘሪት ዶክተር ኢንጅነር ኢንጂነር ፕሮፌሰር ሐጂ ሀጂ ሼህ ሼክ ቄስ አባ መምህር ጋሼ እቴቴ እትዬ
    ባንክ ንግድ ድርጅት ሱቅ መደብር ደንበኛ
    """.split()
)

_WORD = re.compile(r"[^\W\d_]+")


def _ethiopic(word: str) -> str:
    kept = []
    for letter in word:
        row = (ord(letter) - _FIRST) // 8
        if 0 <= row < len(_ROWS) and _ROWS[row] != "-":
            kept.append(_ROWS[row])
    return "".join(kept)


def _latin(word: str) -> str:
    kept: list[str] = []
    at = 0
    while at < len(word):
        pair = word[at : at + 2]
        if pair in _PAIRS:
            kept.append(_PAIRS[pair])
            at += 2
            continue
        letter = word[at]
        # A letter written twice is one sound: Mekonnen, Tadesse, Kebbede.
        if at and word[at - 1] == letter and letter not in "aeiou":
            at += 1
            continue
        if letter == "x":
            # ጠ where Afaan Oromo begins a name with it, and "ks" elsewhere.
            kept.append("T" if at == 0 else "KS")
        elif letter == "c":
            # ጨ where Afaan Oromo begins a name with it, and "k" elsewhere.
            kept.append("C" if at == 0 else "K")
        else:
            kept.append(_LETTERS.get(letter, ""))
        at += 1
    return "".join(kept)


def words_of(name: str | None) -> list[str]:
    """The words of a name by their consonants, in order.

    Without titles, and without words of fewer than two consonants, which are
    alike too often to go by.
    """
    plain = unicodedata.normalize("NFD", (name or "").lower())
    plain = "".join(letter for letter in plain if not unicodedata.combining(letter))
    found = []
    for word in _WORD.findall(plain):
        if word in _SKIPPED:
            continue
        ethiopic = 0x1200 <= ord(word[0]) <= 0x137F
        consonants = _ethiopic(word) if ethiopic else _latin(word)
        if len(consonants) >= 2:
            found.append(consonants)
    return found


def _same_word(one: str, other: str) -> bool:
    if one == other:
        return True
    # H comes and goes: Haile and Aile, Tewodros and Theodros, Medhin.
    one, other = one.replace("H", ""), other.replace("H", "")
    return len(one) >= 2 and one == other


def words_in_common(one: str | None, other: str | None) -> int:
    """How many words two names share, in the same order.

    The order is part of a name: Dawit Tesfaye is the child of a Tesfaye, and
    Tesfaye Dawit somebody else.
    """
    first, second = words_of(one), words_of(other)
    row = [0] * (len(second) + 1)
    for word in first:
        before = row[:]
        for index, wanted in enumerate(second):
            row[index + 1] = (
                before[index] + 1 if _same_word(word, wanted) else max(before[index + 1], row[index])
            )
    return row[-1]
