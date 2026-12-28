"""Background job runner for reminders, alerts and trial expiry (PRD 18).

Run it as a separate process:

    python -m app.workers.scheduler            # run the daily jobs once
    python -m app.workers.scheduler --loop     # keep running, once per interval

The jobs are idempotent for a given day — a delivered reminder is marked sent,
an expired trial is marked expired, and the daily digests check whether a
person was already told today — so a missed run catches up on the next one
and an hourly loop does not repeat anything.  "Today" is worked out per
business, in its own timezone.
"""

from __future__ import annotations

import argparse
import logging
import time
from dataclasses import asdict, dataclass
from datetime import date

from app.core.db import SessionLocal
from app.services.account_deletion import erase_due_shops
from app.services.billing import expire_lapsed_subscriptions, run_billing_cycle
from app.services.notifications import (
    run_due_reminders,
    run_low_stock_alerts,
    run_unanswered_request_nudges,
)
from app.services.payment_check import forget_payers, settle_every_shop
from app.services.subscription import expire_lapsed_trials, warn_expiring_trials

logging.basicConfig(
    level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s %(message)s"
)
logger = logging.getLogger("estock.worker")

DEFAULT_INTERVAL_SECONDS = 3600


@dataclass(slots=True)
class DailyRunResult:
    run_date: str
    reminders_delivered: int = 0
    reminders_skipped: int = 0
    reminders_failed: int = 0
    low_stock_alerts: int = 0
    requests_nudged: int = 0
    trials_expired: int = 0
    trials_warned: int = 0
    subscriptions_lapsed: int = 0
    invoices_raised: int = 0
    shops_erased: int = 0
    money_matched: int = 0
    payers_forgotten: int = 0


def run_daily_jobs(*, on: date | None = None) -> DailyRunResult:
    """One pass of the scheduled work, in its own transaction."""
    on = on or date.today()
    result = DailyRunResult(run_date=on.isoformat())

    with SessionLocal() as db:
        try:
            reminders = run_due_reminders(db, on=on)
            result.reminders_delivered = reminders.delivered
            result.reminders_skipped = reminders.skipped_settled
            result.reminders_failed = reminders.failed

            result.low_stock_alerts = run_low_stock_alerts(db).alerts_created
            result.requests_nudged = run_unanswered_request_nudges(db).nudges_created
            result.trials_expired = len(expire_lapsed_trials(db, today=on))
            result.trials_warned = warn_expiring_trials(db, today=on)

            # Bill before lapsing, so a shop is always asked for the next
            # period while it still has service rather than after it is cut
            # off.  Lapsing then acts on the period that really has run out.
            result.invoices_raised = len(run_billing_cycle(db, today=on).raised)
            result.subscriptions_lapsed = len(
                expire_lapsed_subscriptions(db, today=on)
            )

            result.payers_forgotten = forget_payers(db)
            db.commit()

            # Each shop in its own transaction, so that none waits at its
            # till for the others.
            result.money_matched = settle_every_shop(db)

            # Last, each in its own transaction: shops whose only owner
            # deleted their account, once the wait is over.
            result.shops_erased = erase_due_shops(db, today=on)
        except Exception:
            db.rollback()
            logger.exception("daily_jobs_failed run_date=%s", result.run_date)
            raise

    logger.info("daily_jobs_completed %s", asdict(result))
    return result


def main() -> None:
    parser = argparse.ArgumentParser(description="Suqe background job runner")
    parser.add_argument(
        "--loop", action="store_true", help="keep running instead of exiting after one pass"
    )
    parser.add_argument(
        "--interval",
        type=int,
        default=DEFAULT_INTERVAL_SECONDS,
        help=f"seconds between passes when looping (default {DEFAULT_INTERVAL_SECONDS})",
    )
    args = parser.parse_args()

    if not args.loop:
        run_daily_jobs()
        return

    logger.info("worker_started interval=%ss", args.interval)
    while True:
        try:
            run_daily_jobs()
        except Exception:  # noqa: BLE001 - a failed pass must not kill the worker
            logger.exception("pass_failed; retrying next interval")
        time.sleep(args.interval)


if __name__ == "__main__":
    main()
