#!/usr/bin/env python3
"""On an Android emulator, with a real server beside it: does a bank's message
reach the till, and a customer who owes get their reminder written?
(.github/workflows/app.yml)

    owners-app.py EVERY-SHOPS.apk OWNERS.apk SCREENSHOT-FOLDER

The server is the one in backend/, on this computer's port 8000, with the demo
shop in it, and both apps are signed for it as a server signs them.  The one
every shop has opens the phone's own messages app for a reminder.  The owner's
is put over it, turned on, and closed.  Then text messages come in the way a
network brings them, in the banks' own words from
backend/tests/data/bank_message_examples.json.
"""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import time
import urllib.request
from pathlib import Path
from xml.etree import ElementTree

APP = "et.suqe.app"
API = "http://127.0.0.1:8000/api/v1"
DATABASE = os.environ["DATABASE_URL"].replace("+psycopg", "")
EXAMPLES = Path(__file__).parents[2] / "backend/tests/data/bank_message_examples.json"
MESSAGES = {one["name"]: one for one in json.loads(EXAMPLES.read_text())["messages"]}
TELEBIRR = "127"
#: Boxes that Android lays over an app, and the button that takes each away.
#: Both are the emulator's own trouble: its home screen can be too slow to
#: wake, and its messages app is older than the Android it is on.
BOXES = {"isn't responding": "Close app", "built for an older version of Android": "OK"}

every_shops, owners, pictures = sys.argv[1], sys.argv[2], Path(sys.argv[3])
began = time.monotonic()


class Wrong(Exception):
    """What should have happened did not."""


def say(what: str) -> None:
    print(f"{time.monotonic() - began:4.0f} s  {what}", flush=True)


def until(what: str, seconds: float, look, pause: float = 0.5):
    """What `look` finds, as soon as it finds anything."""
    end = time.monotonic() + seconds
    while True:
        found = look()
        if found:
            return found
        if time.monotonic() > end:
            raise Wrong(f"{what}: not in {seconds:.0f} seconds.")
        time.sleep(pause)


# --------------------------------------------------------------------------- #
# The phone
# --------------------------------------------------------------------------- #


def adb(*words: str, check: bool = True) -> str:
    done = subprocess.run(["adb", *words], capture_output=True, timeout=120)
    said = done.stdout.decode(errors="replace")
    if check and done.returncode:
        raise Wrong(f"adb {' '.join(words)}: {said}{done.stderr.decode(errors='replace')}")
    return said


def shell(command: str, check: bool = True) -> str:
    return adb("shell", command, check=check)


class Thing:
    """Something on the screen, as a screen reader is told of it."""

    def __init__(self, node: ElementTree.Element) -> None:
        self.words = node.get("text") or node.get("content-desc") or ""
        self.lines = [line.strip() for line in self.words.split("\n")]
        self.is_field = node.get("class", "").endswith("EditText")
        self.name = node.get("resource-id", "").rpartition("/")[2]
        box = [int(one) for one in re.findall(r"-?\d+", node.get("bounds", "[0,0][0,0]"))]
        self.at = ((box[0] + box[2]) // 2, (box[1] + box[3]) // 2)


def screen() -> list[Thing]:
    text = adb(
        "exec-out",
        "rm -f /sdcard/s.xml; uiautomator dump /sdcard/s.xml > /dev/null 2>&1; cat /sdcard/s.xml",
        check=False,
    )
    try:
        things = [Thing(node) for node in ElementTree.fromstring(text).iter("node")]
    except ElementTree.ParseError:
        # Something was still moving.
        return []
    said = " ".join(one.words for one in things)
    button = next((button for words, button in BOXES.items() if words in said), None)
    if button is None:
        return things
    if "Suqe" in said:
        raise Wrong(f"Android says this of the app: {said}")
    say(f"Closing a box that is not the app's: {said}")
    for one in things:
        if one.words == button:
            press(one)
    return []


def press(thing: Thing) -> None:
    shell(f"input tap {thing.at[0]} {thing.at[1]}")
    time.sleep(0.7)


def on_screen(words: str, things: list[Thing]) -> Thing | None:
    """The lowest thing with a line that is, or begins with, these words."""
    said = [one for one in things if any(line.startswith(words) for line in one.lines)]
    exact = [one for one in said if words in one.lines]
    return max(exact or said, key=lambda one: one.at[1], default=None)


def see(words: str, seconds: float = 40, scroll: bool = False) -> Thing:
    """Wait for `words`; with `scroll`, look for them further down the page too."""
    before = None

    def look() -> Thing | None:
        nonlocal before
        things = screen()
        found = on_screen(words, things)
        if not scroll or not things:
            return found
        # Behind the bar at the bottom it cannot be pressed, so a little further
        # then: unless it stays where it is, being at the bottom for good.
        if found and (found.at[1] < HEIGHT * 0.84 or found.at == before):
            return found
        before = found and found.at
        x, y, by = WIDTH // 2, int(HEIGHT * 0.7), int(HEIGHT * (0.12 if found else 0.45))
        shell(f"input swipe {x} {y} {x} {y - by} 600")
        return None

    return until(f"“{words}” on the screen", seconds, look)


def tap(words: str, scroll: bool = False) -> None:
    press(see(words, scroll=scroll))


def fields(count: int) -> list[Thing]:
    """The boxes to type in, once there are so many."""

    def look() -> list[Thing] | None:
        found = [one for one in screen() if one.is_field]
        return found if len(found) >= count else None

    return until(f"{count} boxes to type in", 90, look)


def enter(text: str) -> None:
    shell(f"input text '{text}'")
    time.sleep(0.5)


def picture(name: str) -> None:
    pictures.mkdir(parents=True, exist_ok=True)
    image = subprocess.run(["adb", "exec-out", "screencap", "-p"], capture_output=True).stdout
    (pictures / f"{name}.png").write_bytes(image)


def process() -> str:
    return shell(f"pidof {APP}", check=False).strip()


def in_front() -> str:
    """Whose window is looked at; nothing while one takes another's place."""
    said = shell("dumpsys window | grep mCurrentFocus", check=False)
    found = re.search(r"mCurrentFocus=Window\{\S+ \S+ ([\w.]+)/", said)
    return found[1] if found else ""


def start() -> None:
    shell(f"monkey -p {APP} -c android.intent.category.LAUNCHER 1 > /dev/null 2>&1", check=False)


def close() -> None:
    """As a phone does by itself with an app nobody has looked at for a while."""

    def look() -> bool:
        shell(f"am kill {APP}")
        return not process()

    shell("input keyevent KEYCODE_HOME")
    until("The app closed", 40, look, pause=1)


def message(sender: str, text: str) -> None:
    """A text message, through the emulator's modem: a long one comes in parts."""
    escaped = "".join(
        "\\n" if one == "\n" else one if " " <= one <= "~" else f"\\u{ord(one):04x}" for one in text
    )
    said = adb("emu", "sms", "send", sender, escaped)
    if "KO" in said:
        raise Wrong(f"The emulator took no message: {said}")


def connection(is_on: bool) -> None:
    for one in ("wifi", "data"):
        shell(f"svc {one} {'enable' if is_on else 'disable'}")


# --------------------------------------------------------------------------- #
# The server
# --------------------------------------------------------------------------- #


class Person:
    """Somebody of the demo shop, signed in on another phone."""

    def __init__(self, email: str) -> None:
        self.token = None
        given = {"email": email, "password": "demo-password-123"}
        self.token = self.ask("/auth/login", "POST", given)["access_token"]

    def ask(self, path: str, method: str = "GET", given: dict | None = None):
        request = urllib.request.Request(API + path, method=method)
        request.add_header("Content-Type", "application/json")
        if self.token:
            request.add_header("Authorization", f"Bearer {self.token}")
        body = None if given is None else json.dumps(given).encode()
        with urllib.request.urlopen(request, body, timeout=20) as answer:
            return json.loads(answer.read() or b"null")


def money(amount: str, seconds: float = 45) -> dict:
    """The one piece of money of this amount, once the till is told of it."""

    def look() -> list[dict]:
        return till.ask(f"/payment-check/find?method=telebirr&amount={amount}")["arrivals"]

    found = until(f"{amount} birr at the till", seconds, look)
    if len(found) != 1:
        raise Wrong(f"{amount} birr came {len(found)} times: {found}")
    return found[0]


def kept(query: str) -> list[str]:
    return subprocess.run(
        ["psql", DATABASE, "-qAtc", query], capture_output=True, text=True, check=True
    ).stdout.split("\n")[:-1]


def same(what: str, found, wanted) -> None:
    if found != wanted:
        raise Wrong(f"{what}: {found!r}, not {wanted!r}.")


def is_as_sent(found: dict, name: str) -> None:
    sent = MESSAGES[name]
    for ours, theirs in (("payer_name", "payer"), ("payer_number",) * 2, ("reference",) * 2):
        same(f"{ours} of {name}", found[ours], sent[theirs])


# --------------------------------------------------------------------------- #
# What an owner does, and what comes in
# --------------------------------------------------------------------------- #


def the_usual_app() -> None:
    adb("uninstall", APP, check=False)
    adb("install", every_shops)
    start()
    press(fields(2)[0])
    enter("owner@merkato-demo.et")
    press(fields(2)[1])
    enter("demo-password-123")
    shell("input keyevent KEYCODE_ENTER")
    tap("More")
    tap("Payment check", scroll=True)
    see("Get the owner’s app", scroll=True)
    picture("payment-check-usual-app")
    say("The app every shop has says where the owner's app is.")


def a_reminder() -> None:
    """To a customer who owes, in the phone's own messages app: ours sends none,
    and never asked Android for anything."""
    [owes] = owner.ask("/customers?q=Almaz")["items"]
    link = owner.ask(f"/customers/{owes['id']}/page", "POST")["link"]
    close()
    start()
    tap("More")
    tap("Customers", scroll=True)
    press(fields(1)[0])
    enter("Almaz")
    tap(owes["name"])
    tap("Send a reminder", scroll=True)
    see("Write to Almaz")
    picture("reminder")
    tap("SMS")

    def written() -> Thing | None:
        there = [one for one in screen() if one.is_field and link in one.words]
        return there[0] if there and in_front() not in ("", APP) else None

    words = until("The reminder in the phone's own messages", 60, written).words
    messages = in_front()
    picture("reminder-in-messages")
    if not words.startswith("Hello Almaz Tadesse, you have 2,400 birr left to pay at"):
        raise Wrong(f"It says something else there: {words}")

    def back() -> bool:
        front = in_front()
        if front == messages:
            shell("input keyevent KEYCODE_BACK")
            time.sleep(1.5)
        elif front and front != APP:
            # That app opens apart from ours, so what is behind it is the home
            # screen: a person presses our picture there.
            start()
            time.sleep(1.5)
        return front == APP

    until("Back in the app", 40, back)
    see("Written down: a message today.")
    page = owner.ask(f"/customers/{owes['id']}/history")["debt_page"]
    same("A message written down", bool(page["last_message_at"]), True)
    say("A reminder is written in the phone's own messages, for a person to send.")


def the_owners_app() -> None:
    adb("install", "-r", owners)
    start()
    # Still signed in: it took the other's place, and everything in it stayed.
    tap("More")
    tap("Payment check", scroll=True)
    tap("telebirr", scroll=True)
    tap("Turn it on", scroll=True)
    tap("I agree")

    def allow() -> Thing | None:
        return next((one for one in screen() if one.name == "permission_allow_button"), None)

    press(until("Android's own question", 30, allow))
    see("It reads messages from telebirr", scroll=True)
    say("The owner's app took its place, and was turned on.")


def while_closed() -> None:
    close()
    name = "telebirr, English, from a person"
    message(TELEBIRR, MESSAGES[name]["text"])
    sent = time.monotonic()
    is_as_sent(money("1250.00"), name)
    say(
        f"With the app closed: at the till {time.monotonic() - sent:.1f} seconds after the message."
    )

    # The same words from a stranger's phone, and money that went out: neither is
    # told to anybody. What did reach the server is looked at further down.
    words = (
        MESSAGES[name]["text"].replace("1,250.00", "7,777.00").replace("DAB1C2D3E4", "DAB1C2D3F7")
    )
    message("+251900000099", words)
    message(TELEBIRR, MESSAGES["telebirr, sent to somebody"]["text"])


def without_a_connection() -> None:
    close()
    connection(False)
    time.sleep(3)
    name = "telebirr, Amharic, from a person"
    message(TELEBIRR, MESSAGES[name]["text"])
    until("The message taken in", 30, process)
    time.sleep(4)
    same("Told without a connection", kept("select amount from money_arrivals"), ["1250.00"])
    connection(True)
    back = time.monotonic()
    is_as_sent(money("80.00", 120), name)
    say(f"Without a connection it waited, and came {time.monotonic() - back:.0f} seconds after.")


def after_the_phone_stopped_it() -> None:
    """Some makes of phone stop an app for good: then its owner opens it."""
    shell("input keyevent KEYCODE_HOME")
    shell(f"am force-stop {APP}")
    name = "telebirr, Afaan Oromo, from a person"
    message(TELEBIRR, MESSAGES[name]["text"])
    time.sleep(6)
    same("A stopped app", process(), "")
    start()
    is_as_sent(money("120.00", 60), name)
    say("Stopped by the phone, it found the message in the inbox once it was opened.")


def each_message_once() -> None:
    message(TELEBIRR, MESSAGES["telebirr, English, with nothing but the amount"]["text"])
    money("500.00")
    # The hourly look finds all of them in the inbox once more.
    before = kept("select max(last_seen_at) from payment_phones")
    shell(f"cmd jobscheduler run -f {APP} 71202")
    until(
        "The hourly look",
        40,
        lambda: kept("select max(last_seen_at) from payment_phones") != before,
    )
    time.sleep(2)
    same(
        "What reached the server",
        sorted(kept("select amount from money_arrivals"), key=float),
        ["80.00", "120.00", "500.00", "1250.00"],
    )
    everything = subprocess.run(
        ["pg_dump", "--data-only", DATABASE], capture_output=True, text=True, check=True
    ).stdout
    # The balances after those four, and the customers' numbers.
    for never in ("11,318.40", "11318.4", "940.55", "260.40", "500.44", "2519**"):
        if never in everything:
            raise Wrong(f"The server was told {never!r}.")
    say("Each message once, nothing of a stranger's, and no balance anywhere.")


def at_the_till() -> None:
    tap("Sales")
    press(fields(1)[0])
    enter("Shiro")
    tap("Shiro powder 1kg")
    tap("Cash", scroll=True)
    tap("Telebirr")
    tap("Complete sale", scroll=True)
    see("Waiting for the money")
    picture("payment-check-waiting")
    here = process()

    # It is on the screen for two seconds, while the phone says it.
    def speaks() -> bool:
        # Android 9 has " -- " between the parts, and later ones a space.
        ours = rf"u/pid:\d+/{here}(?: --)? state:started.*CONTENT_TYPE_SPEECH"
        return re.search(ours, shell("dumpsys audio")) is not None

    if speaks():
        raise Wrong("The phone speaks before any money came in.")
    words = MESSAGES["telebirr, English, from a person"]["text"]
    message(TELEBIRR, words.replace("1,250.00", "320.00").replace("DAB1C2D3E4", "DAB1C2D4G5"))
    came = time.monotonic()
    until("The phone saying it aloud", 30, speaks, pause=0.1)
    after = time.monotonic() - came
    # An emulator draws the screen a little after it begins to speak.
    time.sleep(0.7)
    picture("payment-check-came-in")

    def sold() -> dict | None:
        last = owner.ask("/sales?limit=1")["items"][0]
        paid = owner.ask(f"/sales/{last['id']}")["payments"]
        return next((one for one in paid if one["reference"] == "DAB1C2D4G5"), None)

    paid = until("The sale", 30, sold)
    same("The sale's payment", (paid["amount"], bool(paid["money_seen_at"])), ("320.00", True))
    say(f"At the till: said aloud {after:.1f} seconds after the message, and the sale saved.")


def stopped_from_the_account() -> None:
    # The till's keyboard, back for the next sale, lies over what is at the bottom.
    close()
    start()
    tap("More")
    tap("Payment check", scroll=True)
    see("It reads messages from telebirr", scroll=True)
    picture("payment-check")
    [phone] = owner.ask("/payment-check")["phones"]
    say(f"In the owner's account it is called {phone['name']}.")
    owner.ask(f"/payment-check/phones/{phone['id']}", "DELETE")
    close()
    message(TELEBIRR, MESSAGES["telebirr, English, from a bank"]["text"])
    until("The message taken in", 30, process)
    time.sleep(4)
    start()
    tap("More")
    tap("Payment check", scroll=True)
    see("This phone was stopped", scroll=True)
    same("Told by a stopped phone", kept("select 1 from money_arrivals where amount = 2000"), [])
    say("Stopped from the account, it tells nobody anything, and says so.")


WIDTH, HEIGHT = (int(one) for one in re.findall(r"(\d+)x(\d+)", shell("wm size"))[-1])
till, owner = Person("cashier@merkato-demo.et"), Person("owner@merkato-demo.et")
try:
    the_usual_app()
    a_reminder()
    the_owners_app()
    while_closed()
    without_a_connection()
    after_the_phone_stopped_it()
    each_message_once()
    at_the_till()
    stopped_from_the_account()
except Exception as problem:
    say(f"WRONG  {problem}")
    picture("wrong")
    print("\nOn the screen:")
    for one in screen():
        if one.words or one.is_field:
            print(" ", "box:" if one.is_field else "", repr(one.words), one.at)
    print(
        "\nOn the server:", *kept("select bank, amount, reference from money_arrivals"), sep="\n  "
    )
    print("\nWhat plays sound:", shell("dumpsys audio | grep u/pid", check=False), sep="\n")
    print("\nThe phone's own log:")
    print(shell("logcat -d -t 1500", check=False)[-60_000:])
    raise
say("A bank's message reaches the till, and a reminder the phone's own messages.")
