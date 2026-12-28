#!/usr/bin/env python3
"""The clips the phone app says an amount with: "… ብር ገብቷል" (mobile/lib/core/voice.dart).

    python3 scripts/voice/make.py                every word, said by a computer
    python3 scripts/voice/make.py am FOLDER      the Amharic words, from recordings

The computer's voice (eSpeak NG) stands in until a person has read the words.
For that, record each word of WORDS on its own, in a quiet room, all at one
sitting, and name each file by its key: 1.wav, 100.m4a, birr.mp3, … Any kind of
sound file will do. Silence is cut and every word made as loud as the others.

Needs ffmpeg, and espeak-ng for the computer's voice.
"""

from __future__ import annotations

import math
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

CLIPS = Path(__file__).resolve().parents[2] / "mobile" / "assets" / "voice"
RATE = 16_000

#: Each word by its key: how it is written, and how eSpeak is to say it. Its own
#: reading of Amharic puts a vowel after every consonant (anid, hamisa), so the
#: sounds are given: y is ɨ, @ is ə, S is sh, t` is ጥ, n^ is ኝ and : is long.
WORDS = {
    "am": {
        "1": ("አንድ", "[['and]]"),
        "2": ("ሁለት", "[[h'ul@t:]]"),
        "3": ("ሦስት", "[[s'ost]]"),
        "4": ("አራት", "[['arat:]]"),
        "5": ("አምስት", "[['amyst]]"),
        "6": ("ስድስት", "[[s'yd:yst]]"),
        "7": ("ሰባት", "[[s'@bat:]]"),
        "8": ("ስምንት", "[[s'ym:ynt]]"),
        "9": ("ዘጠኝ", "[[z'@t`@n^]]"),
        "10": ("አስር", "[['as:yr]]"),
        "teen": ("አስራ", "[['asra]]"),
        "20": ("ሃያ", "[[h'aja]]"),
        "30": ("ሠላሳ", "[[s'@lasa]]"),
        "40": ("አርባ", "[['arba]]"),
        "50": ("ሃምሳ", "[[h'amsa]]"),
        "60": ("ስልሳ", "[[s'ylsa]]"),
        "70": ("ሰባ", "[[s'@ba]]"),
        "80": ("ሰማንያ", "[[s'@manja]]"),
        "90": ("ዘጠና", "[[z'@t`@na]]"),
        "100": ("መቶ", "[[m'@to]]"),
        "1000": ("ሺህ", "[[S'ih]]"),
        "1000000": ("ሚሊዮን", "[[m'ilijon]]"),
        "birr": ("ብር", "[[b'yr:]]"),
        "cents": ("ሳንቲም", "[[s'antim]]"),
        "received": ("ገብቷል", "[[g'@btwal]]"),
    },
    "en": {
        **{
            str(number): (word, word)
            for number, word in enumerate(
                "one two three four five six seven eight nine ten eleven twelve thirteen "
                "fourteen fifteen sixteen seventeen eighteen nineteen".split(),
                start=1,
            )
        },
        **{
            str(number * 10): (word, word)
            for number, word in enumerate(
                "twenty thirty forty fifty sixty seventy eighty ninety".split(), start=2
            )
        },
        "100": ("hundred", "hundred"),
        "1000": ("thousand", "thousand"),
        "1000000": ("million", "million"),
        "birr": ("birr", "beer"),
        "cents": ("santim", "[[s'antim]]"),
        "received": ("received", "received"),
    },
}
VOICES = {"am": "am", "en": "en-gb"}
#: What a sentence ends with, and so is said with the voice coming down.
LAST = {"am": {"received"}, "en": {"birr", "cents"}}


def samples_of(file: Path) -> list[float]:
    raw = subprocess.run(
        ["ffmpeg", "-v", "error", "-i", file, "-ac", "1", "-ar", str(RATE), "-f", "s16le", "-"],
        check=True,
        capture_output=True,
    ).stdout
    return [value / 32768 for (value,) in struct.iter_unpack("<h", raw)]


def tidied(samples: list[float]) -> list[float]:
    """No silence around it, as loud as every other word, and no click at either end."""
    peak = max(map(abs, samples))
    heard = [index for index, value in enumerate(samples) if abs(value) > peak * 0.02]
    around = RATE // 100
    samples = samples[max(0, heard[0] - around) : heard[-1] + around]
    loud = [value for value in samples if abs(value) > peak * 0.05]
    level = math.sqrt(sum(value * value for value in loud) / len(loud))
    # The loudest peaks are bent, not cut, which is hardly heard.
    samples = [math.tanh(value / level * 0.28) * 0.97 for value in samples]
    fade = RATE // 200
    for index in range(min(fade, len(samples))):
        samples[index] *= index / fade
        samples[-1 - index] *= index / fade
    return samples


def mu_law(value: float) -> int:
    """One sample in a byte, as telephones do it."""
    size = min(int(abs(value) * 32767) + 132, 32767)
    part = size.bit_length() - 8
    return ~((0x80 if value < 0 else 0) | part << 4 | (size >> (part + 3)) & 0x0F) & 0xFF


def write(file: Path, samples: list[float]) -> None:
    body = bytes(map(mu_law, samples))
    head = struct.pack("<4sI4s", b"RIFF", 50 + len(body), b"WAVE")
    head += struct.pack("<4sIHHIIHHH", b"fmt ", 18, 7, 1, RATE, RATE, 1, 8, 0)
    head += struct.pack("<4sII", b"fact", 4, len(body)) + struct.pack("<4sI", b"data", len(body))
    file.parent.mkdir(parents=True, exist_ok=True)
    file.write_bytes(head + body)


def chime() -> list[float]:
    """Two notes going up, dying away: something came."""
    out = [0.0] * int(RATE * 0.62)
    for start, pitch in ((0.0, 987.8), (0.13, 1318.5)):
        for index in range(int(start * RATE), len(out)):
            at = index / RATE - start
            tone = sum(
                math.sin(2 * math.pi * pitch * times * at) * size * math.exp(-at * fall)
                for times, size, fall in ((1, 0.5, 7), (2, 0.16, 11), (3, 0.06, 16))
            )
            out[index] += tone * min(1.0, at * 400)
    return [math.tanh(value) * min(1.0, (len(out) - index) / 800) for index, value in enumerate(out)]


def main() -> None:
    recorded = Path(sys.argv[2]) if len(sys.argv) == 3 else None
    languages = [sys.argv[1]] if recorded else list(WORDS)
    for language in languages:
        for key, (_, said) in WORDS[language].items():
            if recorded:
                source = next(recorded.glob(f"{key}.*"), None)
                if source is None:
                    sys.exit(f"There is no {key} ({WORDS[language][key][0]}) in {recorded}.")
                samples = samples_of(source)
            else:
                with tempfile.TemporaryDirectory() as folder:
                    source = Path(folder) / "word.wav"
                    end = "." if key in LAST[language] else ","
                    subprocess.run(
                        ["espeak-ng", "-v", VOICES[language], "-s", "145", "-w", source, said + end],
                        check=True,
                    )
                    samples = samples_of(source)
            write(CLIPS / language / f"{key}.wav", tidied(samples))
    write(CLIPS / "chime.wav", chime())
    made = sorted(CLIPS.rglob("*.wav"))
    print(f"{len(made)} clips, {sum(file.stat().st_size for file in made) // 1024} KB, in {CLIPS}")


if __name__ == "__main__":
    main()
