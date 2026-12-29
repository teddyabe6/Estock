"""Jobs for whoever runs the server, done from its command line.

    python -m app.manage create-admin --email you@example.et --name "Your Name"
    python -m app.manage set-admin-password --email you@example.et
    python -m app.manage disable-admin --email someone@example.et
    python -m app.manage list-admins
    python -m app.manage erase-shop --slug abebe-mini-market --reason "owner asked by phone"
    python -m app.manage announce-app --version 0.4.0+20 --link https://suqe.et/suqe.apk
    python -m app.manage test-sms --to 0911223344
    python -m app.manage check-telegram

A live server has no demo data, so this is how its first platform
administrator — the one who signs in to /admin — comes to exist.  The
password is asked for twice and never shown; a script can pipe it in with
``--password-stdin`` instead.  Each change is kept in the audit trail.

Inside the production stack, run it in the api container:

    docker compose exec api python -m app.manage create-admin --email ... --name ...
"""

from __future__ import annotations

import argparse
import getpass
import logging
import sys
from collections.abc import Callable, Sequence
from contextlib import AbstractContextManager
from datetime import UTC, datetime

from email_validator import EmailNotValidError, validate_email
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core import app_version
from app.core.audit import AuditAction, record_audit
from app.core.config import settings
from app.core.db import SessionLocal
from app.core.phone import ethiopian_mobile
from app.core.security import hash_password
from app.models.platform import AppVersionPolicy, PlatformAdmin, Tenant
from app.services.account_deletion import erase_shop
from app.services.phone_codes import code_message
from app.services.sms import get_sms_sender, provider_configured
from app.services.storage import get_storage
from app.services.telegram import Telegram, TelegramError, current_bot

#: Longer than a shop account's eight: this account reaches every shop.
MIN_ADMIN_PASSWORD = 12
#: What the console's sign-in form and bcrypt take.
MAX_ADMIN_PASSWORD = 72
_ACTOR = "server command"
#: The code in a test message.  It opens nothing.
TEST_CODE = "123456"
#: What deploy/app.sh calls the apps it puts on the server.
APP_FILE = "/suqe.apk"
OWNER_APP_FILE = "/suqe-owner.apk"


class CommandFailed(Exception):
    """Something the person at the command line has to put right."""


def _email(raw: str) -> str:
    try:
        return validate_email(raw.strip(), check_deliverability=False).normalized.lower()
    except EmailNotValidError as exc:
        raise CommandFailed(f"That is not an email address: {raw!r}") from exc


def _check_password(password: str) -> str:
    if len(password) < MIN_ADMIN_PASSWORD:
        raise CommandFailed(
            f"Use at least {MIN_ADMIN_PASSWORD} characters for an administrator's password."
        )
    if len(password) > MAX_ADMIN_PASSWORD:
        raise CommandFailed(f"Use at most {MAX_ADMIN_PASSWORD} characters.")
    return password


def _find(db: Session, email: str) -> PlatformAdmin:
    admin = db.execute(
        select(PlatformAdmin).where(PlatformAdmin.email == _email(email))
    ).scalar_one_or_none()
    if admin is None:
        raise CommandFailed(f"No platform administrator has the email {email!r}.")
    return admin


def create_admin(db: Session, *, email: str, full_name: str, password: str) -> PlatformAdmin:
    email = _email(email)
    full_name = full_name.strip()
    if not full_name:
        raise CommandFailed("Give the administrator's full name with --name.")
    if db.execute(select(PlatformAdmin).where(PlatformAdmin.email == email)).first():
        raise CommandFailed(
            f"{email} is already a platform administrator. "
            "Use set-admin-password to give it a new password."
        )
    admin = PlatformAdmin(
        email=email, full_name=full_name, password_hash=hash_password(_check_password(password))
    )
    db.add(admin)
    db.flush()
    record_audit(
        db,
        action=AuditAction.PLATFORM_ADMIN_CREATED,
        actor_label=_ACTOR,
        entity_type="platform_admin",
        entity_id=admin.id,
        summary=f"Platform administrator {email} created",
    )
    return admin


def set_admin_password(db: Session, *, email: str, password: str) -> PlatformAdmin:
    """A new password; every session opened with the old one ends."""
    admin = _find(db, email)
    admin.password_hash = hash_password(_check_password(password))
    admin.is_active = True
    db.flush()
    record_audit(
        db,
        action=AuditAction.PLATFORM_ADMIN_PASSWORD_SET,
        actor_label=_ACTOR,
        entity_type="platform_admin",
        entity_id=admin.id,
        summary=f"New password for platform administrator {admin.email}",
    )
    return admin


def disable_admin(db: Session, *, email: str) -> PlatformAdmin:
    """Out at once: the console refuses this account's open sessions too."""
    admin = _find(db, email)
    admin.is_active = False
    db.flush()
    record_audit(
        db,
        action=AuditAction.PLATFORM_ADMIN_DISABLED,
        actor_label=_ACTOR,
        entity_type="platform_admin",
        entity_id=admin.id,
        summary=f"Platform administrator {admin.email} disabled",
    )
    return admin


def reset_second_step(db: Session, *, email: str) -> PlatformAdmin:
    """For a lost phone with no recovery code left: the next sign-in sets it up anew.

    Every session open now ends with it: they were opened with the old one.
    """
    admin = _find(db, email)
    admin.second_step_secret = None
    admin.second_step_since = None
    admin.second_step_last = None
    admin.recovery_codes = None
    db.flush()
    record_audit(
        db,
        action=AuditAction.PLATFORM_ADMIN_SECOND_STEP_RESET,
        actor_label=_ACTOR,
        entity_type="platform_admin",
        entity_id=admin.id,
        summary=f"Second step cleared for platform administrator {admin.email}",
    )
    return admin


def list_admins(db: Session) -> list[PlatformAdmin]:
    return list(db.execute(select(PlatformAdmin).order_by(PlatformAdmin.email)).scalars())


def erase_shop_now(db: Session, *, slug: str, reason: str) -> tuple[str, list[str]]:
    """Erase a shop at once: one whose owner asked support, or one an old
    backup brought back.  Returns its name and the stored files to delete."""
    if not reason.strip():
        raise CommandFailed("Say why, with --reason. It is kept in the activity log.")
    tenant = db.execute(
        select(Tenant).where(Tenant.slug == slug.strip().lower())
    ).scalar_one_or_none()
    if tenant is None:
        raise CommandFailed(f"No shop has the link name {slug}. Nothing was erased.")
    name = tenant.name
    files = erase_shop(db, tenant, actor_label=_ACTOR, reason=reason.strip())
    return name, files


def announce_app(
    db: Session, *, version: str, link: str, owner_link: str | None = None
) -> list[str]:
    """Tell phones which app is the newest, and where it is.  Returns what changed.

    Said by deploy/app.sh each time it puts an app on the server.  It never
    takes back what somebody chose in the console: a newer version stays, and
    so does a link to somewhere else, such as the Play Store.  A link to this
    server's own app is brought along when the server's address changes.
    """
    new = app_version.parse_version(version)
    if new is None:
        raise CommandFailed(f"That is not a version like 1.2.0+30: {version!r}")
    if not all(one.startswith("https://") for one in (link, owner_link or link)):
        raise CommandFailed("The link has to start with https://")
    row = db.execute(
        select(AppVersionPolicy).order_by(AppVersionPolicy.created_at).limit(1)
    ).scalar_one_or_none()
    if row is None:
        row = AppVersionPolicy()
        db.add(row)
    said = []
    newest = app_version.parse_version(row.latest_version)
    if newest is None or (*newest[:3], newest[3] or 0) < (*new[:3], new[3] or 0):
        said.append(f"latest {row.latest_version or 'none'} → {version}")
        row.latest_version = version
    if row.download_url != link and (row.download_url or APP_FILE).endswith(APP_FILE):
        said.append(f"link {row.download_url or 'none'} → {link}")
        row.download_url = link
    owners = row.owner_download_url
    if owner_link and owners != owner_link and (owners or OWNER_APP_FILE).endswith(OWNER_APP_FILE):
        said.append(f"owner's link {owners or 'none'} → {owner_link}")
        row.owner_download_url = owner_link
    db.flush()
    if said:
        record_audit(
            db,
            action=AuditAction.PLATFORM_SETTING_CHANGED,
            actor_label=_ACTOR,
            entity_type="app_version_policy",
            entity_id=row.id,
            summary="Phone app: " + "; ".join(said),
        )
        app_version.forget_policy()
    return said


def send_test_sms(to: str) -> str:
    """One real message, to see the SMS account work.  Returns the number.

    The very message a new shop is sent, in Amharic, with a made-up code: an
    account that takes other words may still refuse this.
    """
    try:
        phone = ethiopian_mobile(to)
    except ValueError as exc:
        raise CommandFailed(str(exc)) from exc
    if phone is None:
        raise CommandFailed("Say which phone to send it to, with --to.")
    if not provider_configured():
        raise CommandFailed(
            "No SMS account is set up: SMS_PROVIDER=afromessage and AFROMESSAGE_TOKEN are needed."
        )
    # What went wrong is said once, below, and not by the log as well.
    logging.getLogger("estock.sms").addHandler(logging.NullHandler())
    sender = get_sms_sender()
    if not sender.send(phone, code_message(TEST_CODE, "am")):
        raise CommandFailed(f"AfroMessage did not take the message: {sender.refusal}")
    return phone


def check_telegram() -> dict:
    """Ask Telegram whose key this server was given, and return the bot."""
    key = (settings.telegram_bot_token or "").strip()
    if not key:
        raise CommandFailed("No Telegram bot is set up: TELEGRAM_BOT_TOKEN is needed.")
    try:
        return Telegram(key).call("getMe")
    except ValueError as exc:
        raise CommandFailed(str(exc)) from exc
    except TelegramError as exc:
        if exc.is_wrong_key:
            raise CommandFailed("Telegram does not know this key.") from exc
        raise CommandFailed(str(exc)) from exc


def bot_heard_after(db: Session, moment: datetime) -> str:
    """The bot's username, once the worker has heard from Telegram after ``moment``."""
    bot = current_bot(db)
    if bot is not None and bot.trouble and bot.trouble_since:
        raise CommandFailed(f"The worker cannot talk to Telegram: {bot.trouble}")
    if bot is None or bot.heard_at is None or bot.heard_at < moment:
        raise CommandFailed("The worker has not heard from Telegram yet.")
    return bot.username


def _moment(text: str) -> datetime:
    try:
        moment = datetime.fromisoformat(text)
    except ValueError as exc:
        raise argparse.ArgumentTypeError(f"not a time like 2026-12-29T17:00:00Z: {text}") from exc
    return moment if moment.tzinfo else moment.replace(tzinfo=UTC)


def _ask_password(from_stdin: bool, stdin=None) -> str:
    if from_stdin:
        return (stdin or sys.stdin).readline().rstrip("\r\n")
    first = getpass.getpass("New password: ")
    if getpass.getpass("Same again: ") != first:
        raise CommandFailed("The two passwords are not the same. Nothing was changed.")
    return first


def main(
    argv: Sequence[str] | None = None,
    *,
    session: Callable[[], AbstractContextManager[Session]] = SessionLocal,
    stdin=None,
) -> int:
    parser = argparse.ArgumentParser(prog="python -m app.manage", description=__doc__.split("\n")[0])
    commands = parser.add_subparsers(dest="command", required=True)

    create = commands.add_parser("create-admin", help="add a platform administrator")
    create.add_argument("--email", required=True)
    create.add_argument("--name", required=True, help="their full name")
    create.add_argument("--password-stdin", action="store_true", help="read the password from stdin")

    reset = commands.add_parser("set-admin-password", help="give an administrator a new password")
    reset.add_argument("--email", required=True)
    reset.add_argument("--password-stdin", action="store_true", help="read the password from stdin")

    disable = commands.add_parser("disable-admin", help="stop an administrator signing in")
    disable.add_argument("--email", required=True)

    commands.add_parser("list-admins", help="who can sign in to the console")

    second = commands.add_parser(
        "reset-second-step",
        help="clear an administrator's authenticator app, for a lost phone",
    )
    second.add_argument("--email", required=True)

    erase = commands.add_parser(
        "erase-shop", help="erase a shop and everything it kept, now (cannot be undone)"
    )
    erase.add_argument("--slug", required=True, help="the shop's link name, as in /shop/<slug>")
    erase.add_argument("--reason", required=True, help="why; kept in the activity log")
    erase.add_argument("--yes", action="store_true", help="do not ask to type the link name again")

    announce = commands.add_parser(
        "announce-app", help="tell phones which app is the newest and where to get it"
    )
    announce.add_argument("--version", required=True, help="as in pubspec.yaml: 0.4.0+20")
    announce.add_argument("--link", required=True, help="where phones download it")
    announce.add_argument(
        "--owner-link", help="where the owner's app is, which reads the bank's messages"
    )

    sms = commands.add_parser("test-sms", help="send one real text message, to see that it works")
    sms.add_argument("--to", required=True, help="a mobile number: 0911223344")

    telegram = commands.add_parser(
        "check-telegram", help="ask Telegram whose key the server has: prints the bot's username"
    )
    telegram.add_argument(
        "--worker-after",
        type=_moment,
        metavar="TIME",
        help="instead: has the worker, which sends the messages, reached Telegram since then?",
    )

    args = parser.parse_args(argv)
    if args.command == "check-telegram":
        try:
            if args.worker_after is not None:
                with session() as db:
                    print(bot_heard_after(db, args.worker_after))
            else:
                print(check_telegram()["username"])
        except CommandFailed as exc:
            print(exc, file=sys.stderr)
            return 1
        return 0
    if args.command == "test-sms":
        try:
            print(f"AfroMessage took a message for {send_test_sms(args.to)}.")
        except CommandFailed as exc:
            print(exc, file=sys.stderr)
            return 1
        return 0
    if args.command == "erase-shop" and not args.yes:
        print(f"This erases {args.slug} and everything it kept. It cannot be undone.")
        print("Type the link name again to go on: ", end="", flush=True)
        typed = (stdin or sys.stdin).readline().strip()
        if typed != args.slug:
            print("Not the same. Nothing was erased.", file=sys.stderr)
            return 1
    try:
        with session() as db:
            if args.command == "erase-shop":
                name, files = erase_shop_now(db, slug=args.slug, reason=args.reason)
                db.commit()
                storage = get_storage()
                for key in files:
                    try:
                        storage.delete(key)
                    except Exception as exc:  # noqa: BLE001 - say it, then go on
                        print(f"Could not delete the file {key}: {exc}", file=sys.stderr)
                print(f"Erased {name} and everything it kept.")
                return 0
            if args.command == "list-admins":
                for admin in list_admins(db):
                    state = "active" if admin.is_active else "disabled"
                    last = admin.last_login_at.isoformat() if admin.last_login_at else "never"
                    second = "second step on" if admin.second_step_since else "no second step yet"
                    print(
                        f"{admin.email}\t{admin.full_name}\t{state}\t{second}"
                        f"\tlast sign-in: {last}"
                    )
                return 0
            if args.command == "create-admin":
                password = _ask_password(args.password_stdin, stdin)
                admin = create_admin(
                    db, email=args.email, full_name=args.name, password=password
                )
                message = f"Created platform administrator {admin.email}. Sign in at /admin."
            elif args.command == "set-admin-password":
                admin = set_admin_password(
                    db, email=args.email, password=_ask_password(args.password_stdin, stdin)
                )
                message = f"New password set for {admin.email}; its other sessions have ended."
            elif args.command == "announce-app":
                said = announce_app(
                    db, version=args.version, link=args.link, owner_link=args.owner_link
                )
                message = "Phones are told: " + ("; ".join(said) if said else "nothing new") + "."
            elif args.command == "reset-second-step":
                admin = reset_second_step(db, email=args.email)
                message = (
                    f"Cleared the second step for {admin.email}. At the next sign-in "
                    "they set up their authenticator app again; open sessions have ended."
                )
            else:
                admin = disable_admin(db, email=args.email)
                message = f"{admin.email} can no longer sign in."
            db.commit()
    except CommandFailed as exc:
        print(exc, file=sys.stderr)
        return 1
    print(message)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
