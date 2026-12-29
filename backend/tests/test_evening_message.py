"""Who gets the evening message, connecting their Telegram, and sending it.

(services/evening_message, services/telegram_bot, docs/evening-message.md)
"""

from __future__ import annotations

import re
import string
from collections.abc import Iterator
from datetime import timedelta
from decimal import Decimal

import pytest
from sqlalchemy import func, select

from app.core.config import settings
from app.core.db import utcnow
from app.core.permissions import Permission
from app.models.access import MembershipStatus
from app.models.evening import EveningReader, TelegramBot
from app.models.platform import AuditEvent, TenantStatus
from app.models.system import NotificationKind
from app.services import account_deletion, evening_message, telegram, telegram_bot
from app.services.telegram import TelegramError
from tests.evenings import EVENING, Evening, PretendTelegram, evening_clock, plain
from tests.test_payment_check import ADDIS, Clock
from tests.test_platform_settings import admin_headers  # noqa: F401  (fixture)

AMHARIC = {"Accept-Language": "am"}


@pytest.fixture
def clock(monkeypatch) -> Iterator[Clock]:
    with evening_clock(monkeypatch) as clock:
        yield clock


@pytest.fixture
def shop(client, business, clock) -> Evening:
    return Evening(client, business, clock)


def _first_words(messages: list[str]) -> list[str]:
    return [plain(one).splitlines()[0] for one in messages]


# --------------------------------------------------------------------------- #
# Connecting
# --------------------------------------------------------------------------- #


def test_the_owner_connects_and_reads_how_today_is_going(shop):
    shop.sale(("cash", 13750))
    shop.db.commit()
    session = shop.client.get("/api/v1/auth/session", headers=shop.owner).json()
    assert session["evening_message"] == {"is_ready": True, "is_on": False}
    before = shop.state()
    assert before["bot"] == {"username": "suqe_test_bot", "name": "ሱቄ", "is_working": True}
    assert before["mine"]["is_connected"] is before["mine"]["is_on"] is False
    assert before["mine"]["send_at"] == 20 * 60
    assert before["times"][0] == 17 * 60 and before["times"][-1] == 23 * 60

    answer = shop.client.post(f"{EVENING}/code", headers={**shop.owner, **AMHARIC}).json()
    assert re.fullmatch(r"\d{8}", answer["code"])
    assert answer["link"] == f"https://t.me/suqe_test_bot?start={answer['code']}"
    assert answer["minutes"] == 15
    # Kept as something nobody can type.
    assert answer["code"] not in str(vars(shop.reader()))

    person = shop.person(name="Abebe")
    connected, example = person.writes(f"/start {answer['code']}")
    assert connected.startswith("<b>ተገናኝቷል።</b>")
    assert "ማታ 2:00" in connected and shop.business.tenant.name in connected
    assert plain(example).splitlines()[0] == "🕒 የዛሬ ሽያጭ እስካሁን፦ 13,750 ብር።"
    # The one question stays under the box people write in.
    assert shop.telegram.said[0]["reply_markup"]["keyboard"] == [[{"text": "ዛሬ እንዴት ነው?"}]]

    state = shop.state()["mine"]
    assert state["is_on"] is True
    assert (state["chat_name"], state["language"]) == ("Abebe", "am")
    session = shop.client.get("/api/v1/auth/session", headers=shop.owner).json()
    assert session["evening_message"] == {"is_ready": True, "is_on": True}
    # Said in the app too: somebody else may have held the phone.
    notice = shop.notices(NotificationKind.EVENING_MESSAGE)
    assert [(one.user_id, one.body) for one in notice] == [
        (shop.business.owner.id, "It goes to Abebe. If that is not you, disconnect it.")
    ]
    actions = shop.db.execute(select(AuditEvent.action)).scalars()
    assert "evening_message.on" in set(actions)


def test_the_scan_code_is_the_link(shop):
    answer = shop.client.post(f"{EVENING}/code", headers=shop.owner).json()
    rows = answer["scan"]
    assert len(rows) >= 21 and {len(row) for row in rows} == {len(rows)}
    assert set("".join(rows)) == {"0", "1"}
    # The three big squares in the corners, by which a camera finds it.
    corner = ["1111111", "1000001", "1011101", "1011101", "1011101", "1000001", "1111111"]
    assert [row[:7] for row in rows[:7]] == corner
    assert [row[-7:] for row in rows[:7]] == corner
    assert [row[:7] for row in rows[-7:]] == corner
    assert rows == evening_message.scan_rows(answer["link"])


def test_the_number_may_be_typed_with_a_gap(shop):
    code = shop.code()
    person = shop.person()
    assert len(person.writes(f"{code[:4]} {code[4:]}")) == 2
    assert shop.reader().is_on


def test_a_number_works_once_and_for_a_quarter_of_an_hour(shop):
    code = shop.code()
    shop.clock.on(minutes=15, seconds=1)
    assert _first_words(shop.person().writes(f"/start {code}")) == [
        "ይህ ቁጥር አይሰራም። አዲስ ቁጥር ከሱቄ ይውሰዱ፦ ተጨማሪ › የማታ መልዕክት።"
    ]
    assert not shop.reader().is_on

    # A new one makes the one before it useless.
    old, new = shop.code(), shop.code()
    assert "That number does not work." in shop.person().writes(f"/start {old}")[0]
    shop.person(name="Abebe").writes(f"/start {new}")
    assert shop.reader().chat_id == 777
    # Used, it is nobody else's: the link was seen over a shoulder.
    assert "That number does not work." in shop.person(888, "Thief").writes(f"/start {new}")[0]
    assert shop.reader().chat_id == 777


def test_the_same_link_pressed_twice_is_no_trouble(shop):
    code = shop.code()
    person = shop.person()
    person.writes(f"/start {code}")
    again = person.writes(f"/start {code}")
    assert len(again) == 1
    assert again[0].startswith("<b>Connected.</b>")
    assert len(shop.notices(NotificationKind.EVENING_MESSAGE)) == 1


def test_numbers_cannot_be_tried_one_after_the_other(shop):
    code = shop.code()
    stranger = shop.person(888, "Thief")
    for guess in range(5):
        assert "That number does not work." in stranger.writes(f"{guess:08d}")[0]
    assert "Too many wrong numbers." in stranger.writes("00000009")[0]
    # The owner's own Telegram is another chat, and is not kept waiting.
    assert shop.person(777, "Abebe").writes(code)[0].startswith("<b>Connected.</b>")


def test_another_telegram_takes_its_place_and_the_first_is_told(shop):
    first = shop.connects(chat_id=777, name="Abebe")
    before = len(first.reads)
    second = shop.connects(chat_id=888, name="Abebe's new phone")
    assert first.reads[before:] == [
        f"The evening message of {shop.business.tenant.name} now goes to another Telegram."
    ]
    assert len(second.reads) == 2
    reader = shop.reader()
    assert (reader.chat_id, reader.chat_name) == (888, "Abebe's new phone")
    assert _first_words(first.writes("hello"))[0].startswith("ይህ የሱቄ ቦት ነው።")


def test_a_group_never_reads_a_shops_business(shop):
    code = shop.code()
    group = shop.person(-100500, "Family", kind="supergroup")
    assert "I only write to one person at a time" in group.writes(f"/start@suqe_test_bot {code}")[0]
    # Everybody there has read the number: it is good for nothing now.
    assert "That number does not work." in shop.person().writes(code)[0]
    assert group.writes("just talking") == []


def test_a_stranger_is_told_what_the_bot_is_for(shop):
    hello = shop.person(5, "Somebody").writes("/start")
    assert len(hello) == 1
    assert "ተጨማሪ › የማታ መልዕክት" in hello[0] and "More › Evening message" in hello[0]
    assert shop.business.tenant.name not in hello[0]
    # And cannot have it say more than that, however often they ask.
    person = shop.person(5, "Somebody")
    answers = [len(person.writes("hi")) for _ in range(30)]
    assert sum(answers) <= 20 and answers[-1] == 0


def test_a_name_on_telegram_is_only_a_name(shop):
    shop.connects(name="<b>Abebe</b> & sons " * 10)
    assert len(shop.reader().chat_name) == 120
    assert shop.state()["mine"]["chat_name"].startswith("<b>Abebe</b> & sons")


# --------------------------------------------------------------------------- #
# When it comes
# --------------------------------------------------------------------------- #


def test_it_comes_once_every_evening_at_its_time(shop):
    person = shop.connects()
    shop.sale(("cash", 13750))
    before = len(person.reads)
    shop.at(19, 59)
    assert shop.passes() == 0
    shop.at(20)
    assert shop.passes() == 1
    assert shop.passes() == 0
    assert _first_words(person.reads[before:]) == ["🌙 Sold today: 13,750 birr."]
    sent = shop.telegram.said[-1]
    assert sent["parse_mode"] == "HTML"
    assert "disable_notification" not in sent
    shop.at(23, 59)
    assert shop.passes() == 0
    shop.at(20, days=1)
    shop.sale(("cash", 5))
    assert shop.passes() == 1
    assert _first_words(person.reads)[-1] == "🌙 Sold today: 5 birr."
    mine = shop.state()["mine"]
    assert mine["told_day"] == shop.clock.day.isoformat()
    assert mine["next_day"] == (shop.clock.now + timedelta(days=1)).date().isoformat()


def test_connected_after_its_time_the_example_is_tonights_message(shop):
    shop.sale(("cash", 100))
    shop.at(21)
    person = shop.connects()
    assert _first_words(person.reads)[1] == "🌙 Sold today: 100 birr."
    assert shop.passes() == 0
    # What is sold after it is in tomorrow's.
    shop.sale(("cash", 40))
    shop.at(20, days=1)
    shop.sale(("cash", 5))
    assert shop.passes() == 1
    assert "After yesterday's message, 1 more sale: 40 birr." in person.reads[-1]


def test_the_time_and_the_language_are_the_readers_to_choose(shop):
    person = shop.connects()
    answer = shop.client.patch(
        EVENING, json={"send_at": 21 * 60 + 30, "language": "am"}, headers=shop.owner
    )
    assert answer.status_code == 200
    assert answer.json()["mine"]["send_at"] == 21 * 60 + 30
    shop.sale(("cash", 100))
    shop.at(20)
    assert shop.passes() == 0
    shop.at(21, 30)
    assert shop.passes() == 1
    assert _first_words(person.reads)[-1] == "🌙 የዛሬ ሽያጭ፦ 100 ብር።"

    for wrong in ({"send_at": 9 * 60}, {"send_at": 20 * 60 + 7}):
        answer = shop.client.patch(EVENING, json=wrong, headers={**shop.owner, **AMHARIC})
        assert answer.status_code == 422
        assert answer.json()["message"] == "ከዝርዝሩ ውስጥ አንድ ሰዓት ይምረጡ።"
    assert shop.client.patch(EVENING, json={"language": "fr"}, headers=shop.owner).status_code == 422


def test_a_time_moved_to_before_now_brings_todays_at_once(shop):
    shop.connects()
    shop.client.patch(EVENING, json={"send_at": 22 * 60}, headers=shop.owner)
    shop.at(19)
    shop.client.patch(EVENING, json={"send_at": 18 * 60}, headers=shop.owner)
    assert shop.passes() == 1
    # Moved again after it has come, it is tomorrow's that moves.
    shop.client.patch(EVENING, json={"send_at": 20 * 60}, headers=shop.owner)
    shop.at(20)
    assert shop.passes() == 0
    shop.at(20, days=1)
    assert shop.passes() == 1


def test_the_time_is_the_shops_own(shop):
    shop.business.tenant.timezone = "Europe/Berlin"
    shop.connects()
    shop.at(20)
    assert shop.passes() == 0
    # Berlin is two hours behind Addis Ababa in winter, and one in summer.
    there = shop.clock.now.astimezone(ADDIS)
    behind = 1 if there.astimezone(__import__("zoneinfo").ZoneInfo("Europe/Berlin")).dst() else 2
    shop.at(20 + behind)
    assert shop.passes() == 1


def test_a_server_that_was_off_last_night_tells_it_in_the_morning(shop):
    person = shop.connects()
    shop.sale(("cash", 13750))
    day = shop.clock.day
    shop.at(8, days=1)
    shop.sale(("cash", 20))
    assert shop.passes() == 1
    assert _first_words(person.reads)[-1] == "🌙 Sold: 13,750 birr."
    # Late, it does not ring.
    assert shop.telegram.said[-1]["disable_notification"] is True
    assert shop.reader().told_day == day
    # And tonight's comes as ever.
    shop.at(20)
    assert shop.passes() == 1
    assert _first_words(person.reads)[-1] == "🌙 Sold today: 20 birr."


def test_an_hour_after_midnight_is_still_the_evening_before(shop):
    person = shop.connects()
    shop.sale(("cash", 100))
    shop.telegram.troubles = [TelegramError(0, "Telegram could not be reached")]
    shop.at(20)
    assert shop.passes() == 0
    shop.at(0, 40, days=1)
    assert shop.passes() == 1
    assert _first_words(person.reads)[-1] == "🌙 Sold: 100 birr."


# --------------------------------------------------------------------------- #
# What is counted late
# --------------------------------------------------------------------------- #


def test_a_drawer_counted_after_the_message_is_told_by_itself(shop):
    _, manager = shop.manager()
    person = shop.connects()
    shop.used_to_count_at(21)
    shop.sale(("cash", 8200))
    shop.at(20)
    assert shop.passes() == 1
    shop.at(21, 15)
    shop.counts(8080, ctx=manager)
    # A moment first, for whoever counts to put a slip right.
    assert shop.passes() == 0
    shop.clock.on(minutes=1)
    shop.counts(8100, ctx=manager)
    shop.clock.on(minutes=2)
    assert shop.passes() == 1
    assert plain(person.reads[-1]).splitlines()[0] == (
        "⚠️ Counted at 21:16: the drawer is 100 birr short. "
        "Counted 8,100, and 8,200 should be there."
    )
    assert "disable_notification" not in shop.telegram.said[-1]
    assert shop.passes() == 0

    # Counted again, and right: told, and without ringing.
    shop.clock.on(minutes=5)
    shop.counts(8200, ctx=manager)
    shop.clock.on(minutes=2)
    assert shop.passes() == 1
    assert plain(person.reads[-1]).splitlines()[0] == "✅ Counted at 21:23: the drawer is right."
    assert shop.telegram.said[-1]["disable_notification"] is True


def test_a_drawer_you_counted_yourself_is_no_news_to_you(shop):
    shop.connects()
    shop.sale(("cash", 100))
    shop.at(20)
    shop.passes()
    shop.at(21)
    shop.counts(90)
    shop.clock.on(minutes=5)
    assert shop.passes() == 0


def test_a_drawer_that_was_in_the_message_is_not_told_twice(shop):
    _, manager = shop.manager()
    shop.connects()
    shop.sale(("cash", 100))
    shop.at(19, 59)
    shop.counts(90, ctx=manager)
    shop.at(20)
    assert shop.passes() == 1
    assert "short" in shop.telegram.said[-1]["text"]
    shop.clock.on(minutes=5)
    assert shop.passes() == 0


def test_a_late_drawer_is_looked_at_once_where_nobody_is_to_be_told(shop):
    _, manager = shop.manager()
    headers, reading = shop.manager()
    shop.connects()
    second = shop.connects(headers, chat_id=888, name="Selam")
    shop.sale(("cash", 100))
    shop.at(20)
    assert shop.passes() == 2
    before = len(second.reads)
    shop.at(21)
    shop.counts(90, ctx=manager)
    reading.membership.status = MembershipStatus.DISABLED
    shop.business.tenant.status = TenantStatus.RESTRICTED
    shop.clock.on(minutes=3)
    assert shop.passes() == 0
    # Whoever may no longer read is gone, and the unpaid shop's is done with.
    assert second.reads[before:] == []
    assert shop.reader().counts_told_at == shop.clock.now - timedelta(minutes=3)


def test_last_nights_drawer_counted_in_the_morning_names_the_day(shop):
    _, manager = shop.manager()
    person = shop.connects(language="am")
    shop.sale(("cash", 100))
    shop.at(20)
    shop.passes()
    yesterday = shop.clock.day
    shop.at(8, days=1)
    shop.counts(100, ctx=manager, day=yesterday)
    shop.clock.on(minutes=3)
    assert shop.passes() == 1
    said = plain(person.reads[-1]).splitlines()
    assert said[0] == "✅ ጠዋት 2:00 ተቆጥሯል፦ መሳቢያው ልክ ነው።"
    assert "ማክሰኞ፣ " in said[1]
    # Older ones, put right for the books, are not evening news.
    shop.counts(10, ctx=manager, day=yesterday - timedelta(days=1))
    shop.clock.on(minutes=3)
    assert shop.passes() == 0


# --------------------------------------------------------------------------- #
# Who may read it
# --------------------------------------------------------------------------- #


def test_a_seller_is_not_offered_it(shop):
    session = shop.client.get("/api/v1/auth/session", headers=shop.seller).json()
    assert session["evening_message"] == {"is_ready": False, "is_on": False}
    for method, path in (("get", ""), ("get", "/day"), ("post", "/code"), ("delete", "")):
        assert getattr(shop.client, method)(f"{EVENING}{path}", headers=shop.seller).status_code == 403
    assert shop.client.patch(EVENING, json={"is_on": True}, headers=shop.seller).status_code == 403


def test_somebody_who_may_no_longer_see_the_sales_reads_no_more(shop):
    headers, ctx = shop.manager()
    person = shop.connects(headers, chat_id=888, name="Selam")
    before = len(person.reads)
    ctx.membership.status = MembershipStatus.DISABLED
    shop.at(20)
    assert shop.passes() == 0
    assert person.reads[before:] == []
    assert shop.reader() is None
    # Asked, the bot knows nothing of any shop.
    assert _first_words(person.writes("ዛሬ እንዴት ነው?"))[0].startswith("ይህ የሱቄ ቦት ነው።")


def test_the_right_is_looked_at_when_they_ask_as_well(shop):
    headers, ctx = shop.manager()
    person = shop.connects(headers, chat_id=888, name="Selam")
    shop.business.grant(ctx.membership, Permission.REPORT_SALES, granted=False)
    shop.db.commit()
    assert person.writes("/today") == [telegram_bot.SAID["en"]["no_shop"]]
    assert shop.reader() is None


def test_the_right_lost_before_connecting_connects_nobody(shop):
    headers, ctx = shop.manager()
    code = shop.code(headers)
    shop.business.grant(ctx.membership, Permission.REPORT_SALES, granted=False)
    shop.db.commit()
    assert "There is no shop to tell you about" in shop.person().writes(code)[0]
    assert shop.reader().chat_id is None


def test_a_manager_of_one_branch_reads_of_that_one(shop):
    bole, _ = shop.business.add_branch("Bole")
    headers, _ = shop.manager(branches=[bole])
    person = shop.connects(headers, chat_id=888, name="Selam")
    shop.sale(("cash", 999))
    shop.at(20)
    assert shop.passes() == 1
    assert _first_words(person.reads)[-1] == "🌙 Nothing was sold today."


def test_the_owner_sees_who_else_reads_it_and_stops_them(shop):
    headers, _ = shop.manager()
    shop.connects(chat_id=777, name="Abebe")
    person = shop.connects(headers, chat_id=888, name="Selam")
    others = shop.state()["others"]
    assert [(one["name"], one["chat_name"], one["is_on"]) for one in others] == [
        ("Manager User", "Selam", True)
    ]
    # The owner is told of it in the app; the manager is not shown the owner's.
    titles = [one.title for one in shop.notices(NotificationKind.EVENING_MESSAGE)]
    assert "Manager User now gets the evening message on Telegram" in titles
    assert shop.state(headers)["others"] is None
    answer = shop.client.delete(f"{EVENING}/others/{others[0]['id']}", headers=headers)
    assert answer.status_code == 403

    answer = shop.client.delete(f"{EVENING}/others/{others[0]['id']}", headers=shop.owner)
    assert answer.status_code == 204
    assert shop.state()["others"] == []
    before = len(person.reads)
    shop.at(20)
    assert shop.passes() == 1
    assert person.reads[before:] == []
    answer = shop.client.delete(f"{EVENING}/others/{others[0]['id']}", headers=shop.owner)
    assert answer.status_code == 404


def test_another_shops_reader_is_not_there(shop, other_business):
    headers, _ = shop.manager()
    shop.connects(headers, chat_id=888, name="Selam")
    reader = shop.reader()
    theirs = other_business.headers()
    assert shop.client.get(EVENING, headers=theirs).json()["others"] == []
    assert (
        shop.client.delete(f"{EVENING}/others/{reader.id}", headers=theirs).status_code == 404
    )
    assert shop.reader() is not None


def _where_it_goes(shop, user) -> list[str]:
    """What this person's notices say of their Telegram."""
    return [
        one.body
        for one in shop.notices(NotificationKind.EVENING_MESSAGE)
        if one.user_id == user.id and one.body
    ]


def test_nothing_is_kept_of_a_telegram_that_is_disconnected(shop):
    headers, ctx = shop.manager()
    shop.connects(chat_id=777, name="Abebe")
    shop.connects(headers, chat_id=888, name="Selam")
    owner = shop.business.owner
    assert _where_it_goes(shop, owner) == [
        "It goes to Abebe. If that is not you, disconnect it."
    ]
    # Another Telegram instead: the notice names that one, and no more the first.
    shop.connects(chat_id=779, name="Abebe Kebede")
    assert _where_it_goes(shop, owner) == [
        "It goes to Abebe Kebede. If that is not you, disconnect it."
    ]

    assert shop.client.delete(EVENING, headers=shop.owner).status_code == 204
    assert _where_it_goes(shop, owner) == []
    # What the shop did stays told, and the manager's is the manager's.
    titles = [one.title for one in shop.notices(NotificationKind.EVENING_MESSAGE)]
    assert "Manager User now gets the evening message on Telegram" in titles
    assert len(_where_it_goes(shop, ctx.user)) == 1

    # Stopped by the owner, theirs is gone as well.
    others = shop.state()["others"]
    shop.client.delete(f"{EVENING}/others/{others[0]['id']}", headers=shop.owner)
    assert _where_it_goes(shop, ctx.user) == []


@pytest.mark.parametrize(
    ("change", "is_kept"),
    [
        ({"status": "disabled"}, False),
        ({"role_name": "salesperson"}, False),
        ({"role_name": "owner"}, True),
        ({"all_branches": False, "branch_ids": []}, True),
    ],
)
def test_whoever_may_no_longer_read_is_forgotten_at_once(shop, change, is_kept):
    headers, ctx = shop.manager()
    person = shop.connects(headers, chat_id=888, name="Selam")
    # Stopped, it would never be due, and so never found out by sending it.
    person.writes("/stop")
    answer = shop.client.patch(
        f"/api/v1/team/{ctx.membership.id}", json=change, headers=shop.owner
    )
    assert answer.status_code == 200, answer.text
    assert answer.json()["role_name"] == change.get("role_name", "manager")
    assert (shop.reader() is not None) is is_kept
    assert len(_where_it_goes(shop, ctx.user)) == is_kept


def test_somebody_who_deletes_their_account_is_forgotten(shop):
    headers, ctx = shop.manager()
    shop.connects(headers, chat_id=888, name="Selam")
    ctx.user.password_hash = shop.business.owner.password_hash
    shop.db.commit()
    account_deletion.request_account_deletion(shop.db, ctx.user, password="test-password-123")
    shop.db.commit()
    assert shop.reader() is None


# --------------------------------------------------------------------------- #
# Stopping it
# --------------------------------------------------------------------------- #


def test_stop_and_start_on_telegram(shop):
    person = shop.connects()
    assert person.writes("/stop") == [telegram_bot.SAID["en"]["stopped"]]
    mine = shop.state()["mine"]
    assert (mine["is_connected"], mine["is_on"], mine["next_day"]) == (True, False, None)
    shop.at(20)
    assert shop.passes() == 0
    assert person.writes("/start")[0].startswith("The evening message of ")
    assert shop.state()["mine"]["is_on"] is True
    # Pressed once more, it only says how things are.
    assert person.writes("/start")[0].startswith("You get the evening message of ")
    shop.at(20, days=1)
    assert shop.passes() == 1


def test_off_and_on_again_in_the_app(shop):
    shop.connects()
    for is_on in (False, True):
        answer = shop.client.patch(EVENING, json={"is_on": is_on}, headers=shop.owner)
        assert answer.json()["mine"]["is_on"] is is_on
    shop.at(20)
    assert shop.passes() == 1
    assert shop.client.delete(EVENING, headers=shop.owner).status_code == 204
    assert shop.reader() is None
    assert shop.client.delete(EVENING, headers=shop.owner).status_code == 204
    answer = shop.client.patch(EVENING, json={"is_on": True}, headers=shop.owner)
    assert answer.status_code == 409
    assert answer.json()["message"] == "Connect Telegram first."
    actions = list(
        shop.db.execute(
            select(AuditEvent.action).where(AuditEvent.action.like("evening_message.%"))
        ).scalars()
    )
    assert sorted(actions) == ["evening_message.off"] * 2 + ["evening_message.on"] * 2


def test_whoever_blocks_the_bot_is_written_to_no_more(shop):
    person = shop.connects()
    person.blocks()
    mine = shop.state()["mine"]
    assert (mine["is_on"], mine["was_blocked"]) == (False, True)
    # Found out by writing to them, it is the same.
    shop.client.patch(EVENING, json={"is_on": True}, headers=shop.owner)
    shop.telegram.blocked_by.add(777)
    shop.at(20)
    assert shop.passes() == 0
    mine = shop.state()["mine"]
    assert (mine["is_on"], mine["was_blocked"]) == (False, True)
    assert shop.passes() == 0


def test_help_says_how_to_stop(shop):
    person = shop.connects(language="am")
    assert "/stop" in person.writes("/help")[0]


def test_asking_tells_how_today_is_going_whatever_the_words(shop):
    person = shop.connects()
    shop.sale(("cash", 60))
    for words in ("/today", "How is today going?", "Selam!", "/something"):
        assert _first_words(person.writes(words)) == ["🕒 Sold so far today: 60 birr."]
    # It is not the evening's message, which still comes.
    shop.at(20)
    assert shop.passes() == 1


def test_one_telegram_reads_for_two_shops(shop, other_business):
    person = shop.connects()
    second = other_business.headers()
    person.writes(f"/start {shop.code(second)}")
    shop.sale(("cash", 60))
    answers = person.writes("/today")
    assert len(answers) == 2
    assert {shop.business.tenant.name, other_business.tenant.name} == {
        plain(one).splitlines()[1].split(" · ")[0] for one in answers
    }
    shop.at(20)
    assert shop.passes() == 2
    # Stopped there, both are.
    person.writes("/stop")
    shop.at(20, days=1)
    assert shop.passes() == 0


# --------------------------------------------------------------------------- #
# Evenings with nothing to tell
# --------------------------------------------------------------------------- #


def test_after_three_empty_evenings_it_rests_until_something_is_sold(shop):
    person = shop.connects()
    before = len(person.reads)
    sent = []
    shop.at(20)
    for _ in range(6):
        sent.append(shop.passes())
        shop.at(20, days=1)
    assert sent == [1, 1, 1, 0, 0, 0]
    assert _first_words(person.reads[before:]) == ["🌙 Nothing was sold today."] * 3
    assert "This message rests now" in person.reads[-1]
    assert "This message rests now" not in person.reads[-2]
    shop.sale(("cash", 5))
    assert shop.passes() == 1
    shop.at(20, days=1)
    assert shop.passes() == 1


def test_a_shop_that_has_not_paid_is_told_once(shop):
    person = shop.connects()
    shop.business.tenant.status = TenantStatus.RESTRICTED
    shop.at(20)
    assert shop.passes() == 1
    assert "Suqe is not paid for at" in person.reads[-1]
    shop.at(20, days=1)
    assert shop.passes() == 0
    # It can still be stopped, though not connected.
    assert shop.client.post(f"{EVENING}/code", headers=shop.owner).status_code == 402
    # Paid again, it comes again.
    shop.business.tenant.status = TenantStatus.ACTIVE
    shop.at(20, days=1)
    shop.sale(("cash", 5))
    assert shop.passes() == 1
    shop.business.tenant.status = TenantStatus.RESTRICTED
    shop.at(20, days=1)
    assert shop.passes() == 1
    assert "Suqe is not paid for at" in person.reads[-1]
    assert shop.client.delete(EVENING, headers=shop.owner).status_code == 204


def test_a_shop_that_is_to_be_erased_is_silent(shop):
    shop.connects()
    shop.business.tenant.deletion_requested_at = shop.clock.now
    shop.at(20)
    assert shop.passes() == 0


# --------------------------------------------------------------------------- #
# Trouble
# --------------------------------------------------------------------------- #


def test_when_telegram_cannot_be_reached_it_is_tried_again_and_nothing_is_lost(shop):
    person = shop.connects()
    shop.sale(("cash", 100))
    shop.at(20)
    shop.telegram.troubles = [TelegramError(0, "Telegram could not be reached: ConnectError")]
    assert shop.passes() == 0
    assert shop.reader().told_day is None
    # Everybody rests a minute, and this one two.
    calls = len(shop.telegram.calls)
    shop.clock.on(seconds=30)
    assert shop.passes() == 0
    assert len(shop.telegram.calls) == calls
    shop.clock.on(minutes=2)
    assert shop.passes() == 1
    assert _first_words(person.reads)[-1] == "🌙 Sold today: 100 birr."
    assert shop.reader().tries == 0


def test_each_wait_is_longer_and_none_is_longer_than_an_hour(shop):
    shop.connects()
    shop.at(20)
    waits = []
    for _ in range(8):
        shop.telegram.troubles = [TelegramError(502, "Bad Gateway")]
        assert shop.passes() == 0
        reader = shop.reader()
        waits.append((reader.next_at - shop.clock.now).total_seconds() / 60)
        shop.clock.now = reader.next_at + timedelta(minutes=1)
    assert waits == [2, 4, 8, 16, 32, 60, 60, 60]


def test_too_much_at_once_waits_as_long_as_telegram_says(shop):
    shop.connects()
    shop.at(20)
    shop.telegram.troubles = [TelegramError(429, "Too Many Requests", retry_after=400)]
    assert shop.passes() == 0
    shop.clock.on(seconds=390)
    assert shop.passes() == 0
    shop.clock.on(seconds=20)
    assert shop.passes() == 1


def test_a_message_telegram_refuses_goes_without_its_button(shop, monkeypatch):
    monkeypatch.setattr(settings, "public_base_url", "https://suqe.example")
    person = shop.connects()
    shop.sale(("cash", 100))
    shop.at(20)
    shop.passes()
    button = shop.telegram.said[-1]["reply_markup"]["inline_keyboard"][0][0]
    assert button == {
        "text": "Look in Suqe",
        "url": f"https://suqe.example/evening?day={shop.clock.day.isoformat()}",
    }
    shop.at(20, days=1)
    shop.telegram.troubles = [TelegramError(400, "Bad Request: BUTTON_URL_INVALID")]
    assert shop.passes() == 1
    assert "reply_markup" not in shop.telegram.said[-1]
    assert len(person.reads) == 4


def test_one_shops_trouble_does_not_keep_the_others_from_theirs(shop, other_business, monkeypatch):
    shop.connects(chat_id=777)
    person = shop.connects(other_business.headers(), chat_id=888, name="Selam")
    write = evening_message.day_answer.answer_for

    def _broken(db, ctx, *args, **more):
        if ctx.tenant_id == shop.business.tenant.id:
            raise RuntimeError("something nobody thought of")
        return write(db, ctx, *args, **more)

    monkeypatch.setattr(evening_message.day_answer, "answer_for", _broken)
    before = len(person.reads)
    shop.at(20)
    assert shop.passes() == 1
    assert len(person.reads) == before + 1
    # It is tried again, less and less often, and comes when it can.
    shop.clock.on(minutes=3)
    assert shop.passes() == 0
    monkeypatch.setattr(evening_message.day_answer, "answer_for", write)
    shop.clock.on(minutes=5)
    assert shop.passes() == 1


def test_a_key_that_no_longer_works_is_kept_as_the_bots_trouble(shop):
    shop.connects()
    shop.at(20)
    shop.telegram.troubles = [TelegramError(401, "Unauthorized")]
    assert shop.passes() == 0
    assert shop.state()["bot"]["is_working"] is False
    assert "Unauthorized" in shop.db.get(TelegramBot, shop.telegram.id).trouble


def test_another_bot_may_not_write_to_the_chats_of_the_first(shop):
    shop.connects()
    reader = shop.reader()
    reader.bot_id = 999
    shop.db.commit()
    mine = shop.state()["mine"]
    assert (mine["is_connected"], mine["is_on"], mine["chat_name"]) == (False, False, None)
    shop.at(20)
    assert shop.passes() == 0
    assert shop.client.patch(EVENING, json={"is_on": False}, headers=shop.owner).status_code == 200
    shop.connects()
    assert shop.state()["mine"]["is_on"] is True


def test_what_was_changed_while_it_was_on_its_way_is_kept(shop, monkeypatch):
    shop.connects()
    shop.at(20)
    say = shop.telegram.call

    def _slowly(method, **fields):
        # Turned off in the app just as it goes.
        if method == "sendMessage":
            evening_message.turn_off(shop.db, shop.reader(), utcnow())
            shop.db.commit()
        return say(method, **fields)

    monkeypatch.setattr(shop.telegram, "call", _slowly)
    assert shop.passes() == 1
    reader = shop.reader()
    assert reader.stopped_at is not None
    monkeypatch.undo()


def test_without_a_bot_the_answer_is_read_in_the_app(shop):
    telegram.set_telegram(None)
    shop.sale(("cash", 100))
    shop.at(20)
    session = shop.client.get("/api/v1/auth/session", headers=shop.owner).json()
    assert session["evening_message"] == {"is_ready": False, "is_on": False}
    assert shop.state()["bot"] is None
    answer = shop.client.post(f"{EVENING}/code", headers=shop.owner)
    assert answer.status_code == 409
    day = shop.client.get(f"{EVENING}/day", headers=shop.owner).json()
    assert day["lines"][0] == {"kind": "answer", "text": "Sold today: 100 birr.", "place": None}


# --------------------------------------------------------------------------- #
# In the app
# --------------------------------------------------------------------------- #


def test_the_app_reads_any_day_in_its_own_language(shop):
    shop.sale(("cash", 100))
    shop.db.commit()
    day = shop.client.get(f"{EVENING}/day", headers=shop.owner).json()
    assert (day["is_over"], day["state"]) == (False, "plain")
    assert day["lines"][0]["text"] == "Sold so far today: 100 birr."
    then = shop.clock.day
    shop.at(9, days=1)
    day = shop.client.get(
        f"{EVENING}/day", params={"on": then.isoformat()}, headers={**shop.owner, **AMHARIC}
    ).json()
    assert (day["day"], day["today"]) == (then.isoformat(), shop.clock.day.isoformat())
    assert day["is_over"] is True
    assert day["lines"][0]["text"] == "ሽያጭ፦ 100 ብር።"
    answer = shop.client.get(
        f"{EVENING}/day",
        params={"on": (shop.clock.day + timedelta(days=1)).isoformat()},
        headers=shop.owner,
    )
    assert answer.status_code == 422


def test_support_looks_and_changes_nothing(shop):
    from app.core.security import create_access_token

    shop.connects(name="Abebe")
    token = create_access_token(
        subject=shop.business.owner.id,
        tenant_id=shop.business.tenant.id,
        extra_claims={"support": True},
    )
    support = {"Authorization": f"Bearer {token}"}
    state = shop.client.get(EVENING, headers=support)
    assert state.status_code == 200
    assert state.json()["mine"]["chat_name"] is None
    assert shop.client.post(f"{EVENING}/code", headers=support).status_code == 403
    assert shop.client.delete(EVENING, headers=support).status_code == 403
    assert shop.client.patch(EVENING, json={"is_on": False}, headers=support).status_code == 403
    assert shop.reader().is_on


def test_the_console_sees_the_bot_and_how_many_read_but_not_who(
    shop, db, admin_headers  # noqa: F811
):
    def _seen() -> dict:
        answer = shop.client.get("/api/v1/platform/evening-message", headers=admin_headers)
        assert answer.status_code == 200, answer.text
        return answer.json()

    shop.connects(name="Abebe")
    headers, _ = shop.manager()
    shop.connects(headers, chat_id=888, name="Selam")
    seen = _seen()
    assert (seen["is_set_up"], seen["readers"], seen["shops"]) == (True, 2, 1)
    assert (seen["bot"]["username"], seen["bot"]["is_working"]) == ("suqe_test_bot", True)
    assert "Abebe" not in str(seen) and shop.business.tenant.name not in str(seen)

    shop.client.patch(EVENING, json={"is_on": False}, headers=shop.owner)
    telegram.keep_trouble(db, shop.telegram.id, "Unauthorized (401)")
    seen = _seen()
    assert seen["readers"] == 1
    assert (seen["bot"]["is_working"], seen["bot"]["trouble"]) == (False, "Unauthorized (401)")
    assert seen["bot"]["trouble_since"] is not None

    # A bot whose key Telegram has not answered for yet, and no bot at all.
    other = PretendTelegram()
    other.id = 4242424242
    telegram.set_telegram(other)
    assert _seen() == {"is_set_up": True, "bot": None, "readers": 0, "shops": 0}
    telegram.set_telegram(None)
    assert _seen() == {"is_set_up": False, "bot": None, "readers": 0, "shops": 0}
    assert shop.client.get("/api/v1/platform/evening-message", headers=shop.owner).status_code in (
        401,
        403,
    )


def test_asking_for_many_numbers_is_stopped(shop):
    codes = [shop.client.post(f"{EVENING}/code", headers=shop.owner) for _ in range(11)]
    assert [one.status_code for one in codes] == [200] * 10 + [429]


def test_every_sentence_of_the_bot_is_there_in_both_languages():
    def gaps(text: str) -> set[str]:
        return {name for _, name, _, _ in string.Formatter().parse(text) if name}

    for said in (telegram_bot.SAID, evening_message.SAID):
        assert said["en"].keys() == said["am"].keys()
        for key in said["en"]:
            assert gaps(said["en"][key]) == gaps(said["am"][key]), key
    for language in ("en", "am"):
        assert len(telegram_bot.ABOUT[language]) <= 120
        assert len(telegram_bot.BEFORE_START[language]) <= 512
        assert all(len(what) <= 256 for _, what in telegram_bot.COMMANDS[language])
    assert [name for name, _ in telegram_bot.COMMANDS["en"]] == [
        name for name, _ in telegram_bot.COMMANDS["am"]
    ]


def test_the_bots_amharic_is_short_and_plain():
    texts = [
        *telegram_bot.SAID["am"].values(),
        *evening_message.SAID["am"].values(),
        *(what for _, what in telegram_bot.COMMANDS["am"]),
        telegram_bot.ABOUT["am"],
        telegram_bot.BEFORE_START["am"],
    ]
    for text in texts:
        for sentence in re.split(r"[።?\n፦]", text):
            assert len(sentence.split()) <= 12, sentence
        assert not re.search(r"ሰርቨር|ማስፈንጠሪያ|ማጣቀሻ", text)


def test_the_menu_names_in_the_messages_are_those_of_the_apps():
    """More › Evening message, as the phone and the website call it."""
    for language, menu in (("en", "More › Evening message"), ("am", "ተጨማሪ › የማታ መልዕክት")):
        said = telegram_bot.SAID[language]
        for key in ("hello", "wrong_code", "help"):
            assert menu in said[key], key


def test_the_readers_are_counted_once_each(shop):
    shop.connects()
    shop.connects()
    assert shop.db.execute(select(func.count()).select_from(EveningReader)).scalar_one() == 1


def test_money_is_not_worked_out_twice_for_two_readers_at_the_same_minute(shop):
    """Two who read for one shop each get their own, whole."""
    headers, _ = shop.manager()
    owner = shop.connects(chat_id=777)
    manager = shop.connects(headers, chat_id=888, name="Selam")
    shop.sale(("cash", Decimal("99.50")))
    shop.at(20)
    assert shop.passes() == 2
    assert _first_words(owner.reads)[-1] == _first_words(manager.reads)[-1]
    assert _first_words(owner.reads)[-1] == "🌙 Sold today: 99.50 birr."
