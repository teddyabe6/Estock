"""The server says its messages in Amharic when the phone app asks (PRD 16)."""

from __future__ import annotations

import ast
import pathlib
import re

from app.core.amharic import MESSAGES, UNITS
from app.core.clock import local_today
from app.core.language import language_of, say, say_parts
from app.core.wording import say_unit

APP = pathlib.Path(__file__).resolve().parents[1] / "app"
AMHARIC = {"Accept-Language": "am"}

#: What only the platform's own staff read, in the operator console, which
#: stays in English: the platform's admin and settings, and billing between
#: the platform and a shop.  So does what the server says to whoever starts
#: it when its settings are not safe to run on, or its Telegram key is not
#: one; no shop ever sees that.
#: Everything else is read in Amharic too — in the phone app, and in the web
#: app, its public shop and the marketplace.
WEB_ONLY = (
    "services/billing.py",
    "routers/platform_admin.py",
    "services/platform_settings.py",
    "core/second_step.py",
    "core/config.py",
    "services/telegram.py",
    "manage.py",
)
_ERROR_CLASS = re.compile(r"(Error|Denied|Stock|Inactive|Reached|Closed|Limited|AccessCode)$")


def _template(node: ast.AST) -> str | None:
    """A string or f-string as the sentence it makes, holes named."""
    if isinstance(node, ast.Constant) and isinstance(node.value, str):
        return node.value
    if isinstance(node, ast.JoinedStr):
        used: set[str] = set()
        out = []
        for part in node.values:
            if isinstance(part, ast.Constant):
                out.append(part.value)
                continue
            words = re.findall(r"[A-Za-z_]+", ast.unparse(part.value)) or ["value"]
            name, n = words[-1].lower(), 2
            while name in used:
                name, n = f"{words[-1].lower()}{n}", n + 1
            used.add(name)
            out.append("{" + name + "}")
        return "".join(out)
    if isinstance(node, ast.BinOp) and isinstance(node.op, ast.Add):
        left, right = _template(node.left), _template(node.right)
        return left + right if left is not None and right is not None else None
    return None


def _errors_the_phone_can_meet() -> dict[str, str]:
    found: dict[str, str] = {}
    for path in APP.rglob("*.py"):
        where = str(path.relative_to(APP))
        if any(where.endswith(skip) for skip in WEB_ONLY):
            continue
        for node in ast.walk(ast.parse(path.read_text())):
            if not isinstance(node, ast.Call) or not node.args:
                continue
            func = node.func
            name = func.id if isinstance(func, ast.Name) else getattr(func, "attr", "")
            if not _ERROR_CLASS.search(name):
                continue
            first = node.args[0]
            for arg in (first.body, first.orelse) if isinstance(first, ast.IfExp) else (first,):
                text = _template(arg)
                if text and re.search(r"[A-Za-z]{2,}", text):
                    found[text] = f"{where}:{node.lineno}"
    return found


def _holes(text: str) -> set[str]:
    return set(re.findall(r"\{(\w+)\}", text))


def _matches(english: str) -> bool:
    """Whether some catalogue sentence has the same fixed words.

    Hole names come from the code's variable names and may differ between
    this scan and the catalogue; the words around them are what matter.
    """
    shape = re.sub(r"\{\w+\}", "{}", english)
    return any(re.sub(r"\{\w+\}", "{}", key) == shape for key in MESSAGES)


def test_every_error_the_phone_app_can_meet_has_amharic():
    missing = [f"{where}: {text}" for text, where in _errors_the_phone_can_meet().items() if not _matches(text)]
    assert not missing, "No Amharic for:\n" + "\n".join(sorted(missing))


def test_the_amharic_fills_only_holes_the_english_has():
    for english, amharic in MESSAGES.items():
        assert _holes(amharic) <= _holes(english), english
        assert amharic.strip(), english


def test_a_client_asks_for_amharic_by_its_first_language():
    assert language_of("am") == "am"
    assert language_of("am-ET,am;q=0.9,en;q=0.8") == "am"
    assert language_of("en-US,en;q=0.9,am;q=0.5") == "en"
    assert language_of(None) == "en"


def test_counts_statuses_and_birr_inside_a_message_are_said_too():
    assert say("Too many attempts. Please wait 5 minutes and try again.", "am") == (
        "ብዙ ጊዜ ተሞክሯል። 5 ደቂቃ ቆይተው እንደገና ይሞክሩ።"
    )
    assert "የተጠየቀ" in say(
        "Only an approved request can be accepted; this one is requested", "am"
    )
    assert say("2 items", "am") == "2 ዕቃ"
    assert say("29350.00 ETB", "am") == "29350.00 ብር"


def test_what_is_not_known_is_left_as_it_is():
    assert say("Please deliver on Saturday", "am") == "Please deliver on Saturday"
    assert say("Email or password is incorrect", "en") == "Email or password is incorrect"


def test_a_wrong_password_is_said_in_amharic_when_asked(client, business):
    body = {"email": business.owner.email, "password": "not-the-password"}
    english = client.post("/api/v1/auth/login", json=body)
    amharic = client.post("/api/v1/auth/login", json=body, headers=AMHARIC)
    assert english.json()["message"] == "Email or password is incorrect"
    assert amharic.json()["message"] == "ኢሜይሉ ወይም የይለፍ ቃሉ ትክክል አይደለም።"
    assert amharic.json()["code"] == english.json()["code"], "codes stay English for the app"


def test_a_form_rule_of_ours_is_the_message_not_the_general_one(client):
    form = {"business_name": "No Way In", "full_name": "Someone", "password": "long-enough-1"}
    english = client.post("/api/v1/auth/register", json=form)
    amharic = client.post("/api/v1/auth/register", json=form, headers=AMHARIC)
    assert english.status_code == 422
    assert english.json()["message"] == "Give a phone number or an email to sign in with"
    assert amharic.json()["message"] == "ለመግባት ስልክ ቁጥር ወይም ኢሜይል ይስጡ።"


def test_not_enough_stock_is_said_in_amharic(client, business):
    product = business.add_product("Sugar 50kg", selling_price="4750", opening_stock="2")
    response = client.post(
        "/api/v1/sales",
        json={
            "lines": [{"variant_id": str(product.default_variant.id), "quantity": "5"}],
            "payments": [{"method": "cash", "amount": "23750.00"}],
        },
        headers={**business.headers(), **AMHARIC},
    )
    assert response.status_code == 409
    assert response.json()["message"].startswith("Sugar 50kg በቂ የለም")


def test_notifications_are_said_in_amharic_and_a_customers_words_are_kept(client, business):
    from app.models.system import Notification, NotificationKind

    business.db.add(
        Notification(
            tenant_id=business.tenant.id,
            user_id=business.owner.id,
            kind=NotificationKind.PROFORMA_REQUEST,
            title="Proforma request PF-2026-000002 from Meseret Tadesse",
            body="2 items · 29350.00 ETB · Please deliver on Saturday morning",
        )
    )
    business.db.flush()
    english = client.get("/api/v1/notifications", headers=business.headers()).json()
    amharic = client.get(
        "/api/v1/notifications", headers={**business.headers(), **AMHARIC}
    ).json()
    assert english["items"][0]["title"] == "Proforma request PF-2026-000002 from Meseret Tadesse"
    assert amharic["items"][0]["title"] == "ከMeseret Tadesse አዲስ ትዕዛዝ PF-2026-000002"
    assert amharic["items"][0]["body"] == (
        "2 ዕቃ · 29350.00 ብር · Please deliver on Saturday morning"
    )


def test_a_body_is_said_piece_by_piece():
    assert say_parts("Request TR-1 · 3 items · bring it today", "am") == (
        "ጥያቄ TR-1 · 3 ዕቃ · bring it today"
    )


def test_how_long_the_trial_has_left_is_said_in_amharic(client, business):
    from datetime import timedelta

    from app.models.platform import Subscription

    subscription = (
        business.db.query(Subscription).filter_by(tenant_id=business.tenant.id).one()
    )
    subscription.trial_ends_on = local_today(None) + timedelta(days=3)
    business.db.flush()

    english = client.get("/api/v1/subscription", headers=business.headers()).json()
    amharic = client.get(
        "/api/v1/subscription", headers={**business.headers(), **AMHARIC}
    ).json()
    session = client.get(
        "/api/v1/auth/session", headers={**business.headers(), **AMHARIC}
    ).json()
    assert english["message"] == "Your trial ends in 3 days."
    assert amharic["message"] == "የሙከራ ጊዜዎ በ3 ቀን ውስጥ ያልቃል።"
    assert session["subscription"]["message"] == amharic["message"]


def _sentences(text: str) -> list[str]:
    plain = re.sub(r"\{\w+\}", "X", text)
    return [part.strip() for part in re.split(r"[።?!]", plain) if part.strip()]


def test_every_amharic_sentence_is_short_and_plain():
    """Read at a counter by someone with grade-10 schooling (PRD 16).

    One short sentence at a time — at most twelve words — that says what to
    do, not how the system works inside: no server, no ledger, no audit.
    And the everyday word where a formal one exists: ሊንክ, not ማስፈንጠሪያ;
    ዓይነት, not ምድብ.
    """
    long = [
        amharic
        for amharic in MESSAGES.values()
        if any(len(sentence.split()) > 12 for sentence in _sentences(amharic))
    ]
    jargon = [
        amharic
        for amharic in MESSAGES.values()
        if re.search("ሰርቨር|ኦዲት|በመዝገቡ ላይ|ማስፈንጠሪያ|ማጣቀሻ|ምድብ|ያዘምኑ", amharic)
    ]
    assert not long, "Too long:\n" + "\n".join(long)
    assert not jargon, "Says how it works, not what to do:\n" + "\n".join(jargon)


def test_units_are_called_what_the_apps_call_them():
    apps = APP.parents[1]
    for words in ("web/src/lib/am.ts", "mobile/lib/l10n/am.dart"):
        text = (apps / words).read_text(encoding="utf-8")
        assert dict(re.findall(r"""["'](\w+)\|unit["']:\s*["'](.+?)["']""", text)) == UNITS, words
    assert say_unit("Pack", "am") == "ፓኬት"
    assert say_unit("Pack", "en") == "Pack"
    assert say_unit("ቁምጣ", "am") == "ቁምጣ"


def test_a_shop_that_has_paid_is_not_told_its_trial_is_ending(client, business):
    from datetime import timedelta

    from app.models.platform import Subscription, TenantStatus

    subscription = (
        business.db.query(Subscription).filter_by(tenant_id=business.tenant.id).one()
    )
    subscription.trial_ends_on = local_today(None) + timedelta(days=3)
    business.tenant.status = TenantStatus.ACTIVE
    business.db.flush()

    answer = client.get("/api/v1/subscription", headers=business.headers()).json()
    assert answer["tenant_status"] == "active"
    assert answer["message"] is None
