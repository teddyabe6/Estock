"""Five goods a day that the app picks, counted against the books.

(models/spot_check, docs/five-items.md)

Somebody at the shop presses "Count five items", and only then are they
picked: nobody knows beforehand which shelf will be looked at.  Each is
counted without being told what the books say.  A number that does not fit is
asked for once more, without a hint of how far off it is.  The second number
is kept, and what should have been there is said.

A count changes no stock.  Whoever may correct it can put the books right
afterwards, once, and the evening's answer (services/day_answer) tells the
owner what was missing either way.
"""

from __future__ import annotations

import random
import uuid
from collections import defaultdict
from dataclasses import dataclass
from datetime import date, datetime, timedelta
from decimal import Decimal

from sqlalchemy import and_, exists, func, or_, select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session, joinedload

from app.core.audit import AuditAction, record_audit
from app.core.clock import local_today
from app.core.db import utcnow
from app.core.errors import (
    ConflictError,
    InsufficientStock,
    PermissionDenied,
    ValidationError,
)
from app.core.permissions import Permission
from app.core.tenancy import AuthContext, get_tenant_object, tenant_query
from app.core.wording import plain_quantity
from app.models.access import User
from app.models.catalogue import Product, ProductPack, ProductVariant
from app.models.inventory import MovementReason, StockBalance, StockMovement
from app.models.organisation import Branch, StockLocation
from app.models.spot_check import SpotCheck, SpotCheckItem
from app.services.inventory import StockPosting, changed_by_hand, get_balance, post_movement
from app.services.pricing import quantize_money
from app.services.storage import public_file_url

ZERO = Decimal("0")

#: So many take about two minutes.
HOW_MANY = 5
#: Of goods that did not fit at their last count, at most so many in one day.
WRONG_BEFORE = 3
#: More than so many things to count is not a matter of two minutes.
MOST_TO_COUNT = 100
#: What was sold lately is what goes missing.
SOLD_LATELY = timedelta(days=30)
#: Counted so lately, it can wait: other goods have their turn first.
COUNTED_LATELY = timedelta(days=14)
#: How far back earlier counts are looked at.
REMEMBERED = timedelta(days=180)
#: Whoever counted lately is reminded on the phone's first page.
USED_LATELY = timedelta(days=14)
#: Whoever counts and stops for so long has stopped.  Nothing is told of a count
#: before that: a first number that does not fit is often only a sale that was
#: rung up in the meantime.
COUNT_RESTS = timedelta(minutes=15)
#: The longest note about why something may be missing.
LONGEST_NOTE = 300

#: Weighed or measured: 24.300 kg of sugar is not counted in two minutes, and
#: never fits to the gram.  The apps have the same list (core/units.dart,
#: lib/units.ts); some more are here that a shop may have typed for itself.
MEASURED = frozenset(
    {
        "kg", "kgs", "kilo", "kilos", "kilogram", "g", "gr", "gram", "grams",
        "l", "lt", "litre", "litres", "liter", "liters", "ml",
        "m", "metre", "metres", "meter", "meters", "cm", "quintal",
        "ኪሎ", "ኪ.ግ", "ኪግ", "ግራም", "ሊትር", "ሚ.ሊ", "ሜትር", "ሴ.ሜ", "ኩንታል",
    }
)  # fmt: skip

#: Nobody can work out what comes next.
chance = random.SystemRandom()


class State:
    """What one of the goods came to."""

    TO_COUNT = "to_count"
    #: The first number does not fit: count it once more.
    AGAIN = "again"
    RIGHT = "right"
    MISSING = "missing"
    MORE = "more"


@dataclass(slots=True, frozen=True)
class Reading:
    """One count, held against the books."""

    state: str
    #: Counted, less what should have been there: ``-2`` is two missing.
    difference: Decimal = ZERO
    #: What should have been there.
    should_be: Decimal = ZERO
    #: How much of it a sale explains that came in after the count, though it
    #: was made before: sold on a phone without a connection.
    explained: Decimal = ZERO
    #: It fits, but only once whoever counted had been told what should be there.
    fits_since_told: bool = False

    @property
    def is_wrong(self) -> bool:
        return self.difference != ZERO


# --------------------------------------------------------------------------- #
# Who may
# --------------------------------------------------------------------------- #


def may_count(ctx: AuthContext) -> bool:
    """Whoever sells, or counts stock: the point is that it is done daily."""
    return (
        not ctx.is_support
        and not ctx.tenant.is_read_only
        and ctx.has(Permission.STOCK_VIEW)
        and ctx.has_any(Permission.STOCK_COUNT, Permission.SALE_CREATE)
    )


def may_put_right(ctx: AuthContext) -> bool:
    return (
        not ctx.is_support and not ctx.tenant.is_read_only and ctx.has(Permission.STOCK_ADJUST)
    )


def may_look_back(ctx: AuthContext) -> bool:
    """Days gone by: for whoever answers for the shop or its stock."""
    return ctx.has(Permission.STOCK_VIEW) and ctx.has_any(
        Permission.REPORT_SALES, Permission.STOCK_ADJUST
    )


def is_open(day: date, today: date) -> bool:
    """Whether its goods may still be counted: begun before midnight, finished after."""
    return today - timedelta(days=1) <= day <= today


def _require_may_count(ctx: AuthContext) -> None:
    if not may_count(ctx):
        raise PermissionDenied("You do not have permission to perform this action")


# --------------------------------------------------------------------------- #
# Picking them
# --------------------------------------------------------------------------- #


@dataclass(slots=True)
class _Choice:
    variant_id: uuid.UUID
    product_id: uuid.UUID
    in_books: Decimal
    things: Decimal
    price: Decimal
    weight: float = 1.0


def is_measured(unit: str | None) -> bool:
    return (unit or "").strip().lower() in MEASURED


def things_to_count(quantity: Decimal, pack: Decimal | None) -> Decimal:
    """How many things that is on a shelf: 5 cartons and 3 bars are 8, not 243."""
    quantity = abs(Decimal(quantity))
    if not pack:
        return quantity
    return quantity // pack + quantity % pack


def _is_whole(number: Decimal) -> bool:
    return Decimal(number) % 1 == 0


def counting_packs(
    db: Session, tenant_id: uuid.UUID, variant_ids: set[uuid.UUID] | None = None
) -> dict[uuid.UUID, ProductPack]:
    """The largest pack of each, to count whole ones by.

    Always the largest, whatever the books say: a pack that changed with what
    is there would give the number away.
    """
    query = tenant_query(ProductPack, tenant_id)
    if variant_ids is not None:
        query = query.where(ProductPack.variant_id.in_(variant_ids))
    packs: dict[uuid.UUID, ProductPack] = {}
    for pack in db.execute(query.order_by(ProductPack.units.desc(), ProductPack.id)).scalars():
        if Decimal(pack.units) > 1 and _is_whole(pack.units):
            packs.setdefault(pack.variant_id, pack)
    return packs


def _choices(db: Session, ctx: AuthContext, location: StockLocation) -> list[_Choice]:
    """What could be asked for here: there by the books, and quick to count."""
    rows = db.execute(
        select(
            StockBalance.variant_id,
            StockBalance.product_id,
            StockBalance.quantity,
            ProductVariant.selling_price,
            Product.unit_of_measure,
        )
        .join(ProductVariant, ProductVariant.id == StockBalance.variant_id)
        .join(Product, Product.id == StockBalance.product_id)
        .where(
            StockBalance.tenant_id == ctx.tenant_id,
            StockBalance.location_id == location.id,
            Product.is_active.is_(True),
            Product.track_stock.is_(True),
            ProductVariant.is_active.is_(True),
        )
        .order_by(StockBalance.variant_id)
    ).all()
    if not any(Decimal(row.quantity) != 0 for row in rows):
        raise ConflictError("No stock is written down here yet. Count your stock first.")

    packs = counting_packs(db, ctx.tenant_id)
    choices = []
    for row in rows:
        in_books = Decimal(row.quantity)
        if in_books == 0 or not _is_whole(in_books) or is_measured(row.unit_of_measure):
            continue
        pack = packs.get(row.variant_id)
        things = things_to_count(in_books, Decimal(pack.units) if pack is not None else None)
        if things > MOST_TO_COUNT:
            continue
        choices.append(
            _Choice(
                variant_id=row.variant_id,
                product_id=row.product_id,
                in_books=in_books,
                things=things,
                price=Decimal(row.selling_price or 0),
            )
        )
    if not choices:
        raise ConflictError(
            "There is nothing here to count quickly. "
            "Goods sold by weight, or more than 100 of one, are left out."
        )
    return choices


def _pick(
    db: Session, ctx: AuthContext, branch: Branch, location: StockLocation, now: datetime
) -> list[_Choice]:
    """Five of them, by chance; goods that go missing more easily come up more often.

    First come some that did not fit at their last count, and one that the
    books have less than nothing of, for the books are surely wrong there.
    """
    choices = _choices(db, ctx, location)
    wrong_before, counted_lately, ever_counted = _look_back(db, ctx, branch, now)
    sold = set(
        db.execute(
            select(StockMovement.variant_id)
            .where(
                StockMovement.tenant_id == ctx.tenant_id,
                StockMovement.location_id == location.id,
                StockMovement.reason == MovementReason.SALE,
                StockMovement.occurred_at >= now - SOLD_LATELY,
            )
            .distinct()
        ).scalars()
    )
    prices = sorted(choice.price for choice in choices)
    dear = prices[len(prices) * 2 // 3]

    for choice in choices:
        if choice.variant_id in sold:
            choice.weight *= 3
        if choice.price >= dear:
            choice.weight *= 2
        if choice.variant_id not in ever_counted:
            choice.weight *= 2
        if choice.variant_id in counted_lately:
            choice.weight *= 0.2
        if choice.things > 50:
            choice.weight *= 0.25
        elif choice.things > 20:
            choice.weight *= 0.6
        if choice.in_books < 0:
            choice.weight *= 0.1

    picked = _some([one for one in choices if one.variant_id in wrong_before], WRONG_BEFORE)
    picked += _some([one for one in choices if one.in_books < 0 and one not in picked], 1)
    left = [one for one in choices if one not in picked]
    # Each draws a number, the likelier ones a higher one, and the highest win.
    left.sort(key=lambda one: chance.random() ** (1 / one.weight), reverse=True)
    picked += left[: HOW_MANY - len(picked)]
    chance.shuffle(picked)
    return picked


def _some(choices: list[_Choice], most: int) -> list[_Choice]:
    return chance.sample(choices, min(most, len(choices)))


def _look_back(
    db: Session, ctx: AuthContext, branch: Branch, now: datetime
) -> tuple[set[uuid.UUID], set[uuid.UUID], set[uuid.UUID]]:
    """What earlier counts say: wrong the last time, counted lately, ever counted."""
    earlier: dict[uuid.UUID, list[SpotCheckItem]] = defaultdict(list)
    for item in db.execute(
        select(SpotCheckItem)
        .join(SpotCheck, SpotCheck.id == SpotCheckItem.check_id)
        .where(
            SpotCheckItem.tenant_id == ctx.tenant_id,
            SpotCheck.branch_id == branch.id,
            SpotCheckItem.counted_at >= now - REMEMBERED,
        )
        .order_by(SpotCheckItem.counted_at.desc(), SpotCheckItem.id)
    ).scalars():
        if len(earlier[item.variant_id]) < 2:
            earlier[item.variant_id].append(item)

    readings = read(db, [item for items in earlier.values() for item in items])
    wrong = set()
    for variant_id, items in earlier.items():
        last = items[0]
        if not readings[last.id].is_wrong:
            continue
        if last.put_right_at is None and len(items) > 1:
            before = items[1]
            if (
                before.put_right_at is None
                and readings[before.id].difference == readings[last.id].difference
            ):
                # Told twice and left as it is: asking daily helps nobody.
                continue
        wrong.add(variant_id)
    lately = {
        variant_id
        for variant_id, items in earlier.items()
        if items[0].counted_at >= now - COUNTED_LATELY
    }
    return wrong, lately, set(earlier)


# --------------------------------------------------------------------------- #
# Beginning and counting
# --------------------------------------------------------------------------- #


def _of_day(db: Session, ctx: AuthContext, branch_id: uuid.UUID, day: date) -> SpotCheck | None:
    return db.execute(
        tenant_query(SpotCheck, ctx.tenant_id).where(
            SpotCheck.branch_id == branch_id, SpotCheck.day == day
        )
    ).scalar_one_or_none()


def start(db: Session, ctx: AuthContext, branch_id: uuid.UUID) -> SpotCheck:
    """Pick today's goods for one branch; the ones already picked, if they are."""
    _require_may_count(ctx)
    branch = get_tenant_object(db, Branch, branch_id, ctx.tenant_id, label="Branch")
    ctx.require_branch(branch.id)
    today = local_today(ctx.tenant.timezone)
    begun = _of_day(db, ctx, branch.id, today)
    if begun is not None:
        return begun
    if not branch.is_active:
        raise ConflictError("This branch is closed.")
    location = branch.default_location
    if location is None:
        raise ValidationError(f"{branch.name} has no stock location to record against")

    now = utcnow()
    picked = _pick(db, ctx, branch, location, now)
    check = SpotCheck(
        tenant_id=ctx.tenant_id,
        branch_id=branch.id,
        location_id=location.id,
        day=today,
        started_at=now,
        rests_at=now + COUNT_RESTS,
        created_by_id=ctx.user_id,
        items=[
            SpotCheckItem(
                tenant_id=ctx.tenant_id,
                product_id=choice.product_id,
                variant_id=choice.variant_id,
                position=position,
                tries=0,
            )
            for position, choice in enumerate(picked, start=1)
        ],
    )
    try:
        with db.begin_nested():
            db.add(check)
            db.flush()
    except IntegrityError:
        # Begun on another phone in the same moment: those goods it is.
        begun = _of_day(db, ctx, branch.id, today)
        if begun is None:
            raise
        return begun
    record_audit(
        db,
        action=AuditAction.SPOT_CHECK_STARTED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="spot_check",
        entity_id=check.id,
        summary=f"{len(picked)} goods to count at {branch.name}",
        payload={
            "branch_id": str(branch.id),
            "day": today.isoformat(),
            "variants": [str(choice.variant_id) for choice in picked],
        },
    )
    return check


def _item_to_count(db: Session, ctx: AuthContext, item_id: uuid.UUID) -> SpotCheckItem:
    """One of the goods, held, if this person may still count it."""
    _require_may_count(ctx)
    item = get_tenant_object(
        db, SpotCheckItem, item_id, ctx.tenant_id, label="Product", for_update=True
    )
    ctx.require_branch(item.check.branch_id)
    if not is_open(item.check.day, local_today(ctx.tenant.timezone)):
        raise ConflictError("That day is over. Count today's items.")
    return item


def count(
    db: Session, ctx: AuthContext, item_id: uuid.UUID, *, counted: Decimal, tries: int
) -> SpotCheck:
    """Keep what was counted, and what the books say in the same moment.

    ``tries`` is how often it had been counted when whoever counts looked at
    it.  A phone that lost the answer on its way sends the same count again,
    and that is not a second count.
    """
    item = _item_to_count(db, ctx, item_id)
    counted = Decimal(counted)
    if counted < 0:
        raise ValidationError("A counted quantity cannot be negative")
    if item.tries != tries:
        if (
            item.tries == tries + 1
            and item.counted == counted
            and item.counted_by_id == ctx.user_id
        ):
            return item.check
        raise ConflictError("Somebody else has just counted this. Look at it again.")
    if item.put_right_at is not None:
        raise ConflictError("The stock was put right already. It is counted for today.")

    now = utcnow()
    check = item.check
    expected = get_balance(db, ctx.tenant_id, item.variant_id, check.location_id)
    if item.first_counted is None:
        item.first_counted = counted
    item.tries += 1
    item.counted = counted
    item.expected = expected
    item.counted_at = check.counted_at = now
    item.counted_by_id = check.counted_by_id = ctx.user_id
    if item.told_counted is None and item.tries > 1 and counted != expected:
        item.told_counted, item.told_expected = counted, expected
    check.rests_at = now + COUNT_RESTS if left_to_count(check) else now
    db.flush()

    name = db.get(ProductVariant, item.variant_id).display_name
    branch = db.get(Branch, check.branch_id)
    record_audit(
        db,
        action=AuditAction.SPOT_CHECK_COUNTED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="spot_check_item",
        entity_id=item.id,
        summary=(
            f"{name} counted at {branch.name}: {plain_quantity(counted)}, "
            f"and the books said {plain_quantity(expected)}"
        ),
        payload={
            "branch_id": str(check.branch_id),
            "variant_id": str(item.variant_id),
            "day": check.day.isoformat(),
            "try": item.tries,
            "counted": str(counted),
            "expected": str(expected),
        },
    )
    return check


def explain(db: Session, ctx: AuthContext, item_id: uuid.UUID, note: str | None) -> SpotCheck:
    """Why it may be, in the words of whoever counted."""
    item = _item_to_count(db, ctx, item_id)
    note = " ".join((note or "").split())
    if len(note) > LONGEST_NOTE:
        raise ValidationError("That is too long. Say it in a few words.")
    item.note = note or None
    db.flush()
    return item.check


# --------------------------------------------------------------------------- #
# Holding a count against the books
# --------------------------------------------------------------------------- #


def read(db: Session, items: list[SpotCheckItem]) -> dict[uuid.UUID, Reading]:
    """What each count came to, sales that came in later taken into account."""
    came_later = _came_later(
        db, [item for item in items if item.tries and item.counted != item.expected]
    )
    return {item.id: _read(item, came_later.get(item.id, ZERO)) for item in items}


def _came_later(db: Session, items: list[SpotCheckItem]) -> dict[uuid.UUID, Decimal]:
    """What was written down after each count, for a time before it.

    A phone without a connection sells, and sends the sale when it has one
    again.  The goods had left the shelf when it was counted; the books did
    not know yet.
    """
    if not items:
        return {}
    in_books_by_then = db.execute(
        select(SpotCheckItem.id, func.sum(StockMovement.quantity))
        .join(SpotCheck, SpotCheck.id == SpotCheckItem.check_id)
        .join(
            StockMovement,
            and_(
                StockMovement.tenant_id == SpotCheckItem.tenant_id,
                StockMovement.variant_id == SpotCheckItem.variant_id,
                StockMovement.location_id == SpotCheck.location_id,
                StockMovement.occurred_at <= SpotCheckItem.counted_at,
            ),
        )
        .where(SpotCheckItem.id.in_([item.id for item in items]))
        .group_by(SpotCheckItem.id)
    ).all()
    expected = {item.id: Decimal(item.expected) for item in items}
    return {item_id: Decimal(total) - expected[item_id] for item_id, total in in_books_by_then}


def _read(item: SpotCheckItem, came_later: Decimal) -> Reading:
    if not item.tries:
        return Reading(State.TO_COUNT)
    counted, expected = Decimal(item.counted), Decimal(item.expected)
    difference = counted - expected
    # It can explain goods that are missing, or some that are too many, and
    # never more of them than there are.
    explained = ZERO
    if difference < 0:
        explained = max(difference, min(came_later, ZERO))
    elif difference > 0:
        explained = min(difference, max(came_later, ZERO))
    difference -= explained
    if difference == 0:
        state = State.RIGHT
    elif item.tries == 1:
        state = State.AGAIN
    else:
        state = State.MISSING if difference < 0 else State.MORE
    return Reading(
        state=state,
        difference=difference,
        should_be=counted - difference,
        explained=abs(explained),
        fits_since_told=state == State.RIGHT and _moved_to_fit(item),
    )


def _moved_to_fit(item: SpotCheckItem) -> bool:
    """It fits since the app said what should be there, and it was the count that moved.

    Goods that turn up behind a box look like this, and so does somebody who
    types what the app wants to hear.  A sale written down afterwards does
    not: then the books came down to what was counted.
    """
    if item.told_counted is None:
        return False
    was_missing = item.told_counted < item.told_expected
    return item.counted > item.told_counted if was_missing else item.counted < item.told_counted


def left_to_count(check: SpotCheck) -> list[SpotCheckItem]:
    """Not counted yet, or only once with a number that did not fit."""
    return [
        item
        for item in check.items
        if not item.tries or (item.tries == 1 and item.counted != item.expected)
    ]


# --------------------------------------------------------------------------- #
# Putting the books right
# --------------------------------------------------------------------------- #


def put_right(db: Session, ctx: AuthContext, item_id: uuid.UUID) -> SpotCheck:
    """Change the books by what was missing, or too many, at the count."""
    ctx.require(Permission.STOCK_ADJUST)
    item = get_tenant_object(
        db, SpotCheckItem, item_id, ctx.tenant_id, label="Product", for_update=True
    )
    check = item.check
    ctx.require_branch(check.branch_id)
    if item.put_right_at is not None:
        return check
    reading = read(db, [item])[item.id]
    if not reading.is_wrong:
        raise ConflictError("The count fits the books. There is nothing to put right.")
    if reading.state == State.AGAIN:
        raise ConflictError("Count it once more first.")
    changed = ConflictError("This stock was changed after the count. Count these goods again.")
    if item.id in _changed_since(db, [item]):
        raise changed
    try:
        movement = post_movement(
            db,
            ctx,
            StockPosting(
                variant_id=item.variant_id,
                location_id=check.location_id,
                quantity=reading.difference,
                reason=MovementReason.COUNT_ADJUSTMENT,
                note=(
                    f"Counted {plain_quantity(item.counted)}, "
                    f"and the books said {plain_quantity(reading.should_be)}"
                ),
                source_type="spot_check",
                source_id=item.id,
                idempotency_key=f"spot-check:{item.id}",
            ),
        )
    except InsufficientStock as refused:
        # More were sold since than were counted: the count is not true any more.
        raise changed from refused
    item.put_right_at = utcnow()
    item.put_right_by_id = ctx.user_id
    db.flush()
    record_audit(
        db,
        action=AuditAction.SPOT_CHECK_PUT_RIGHT,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="spot_check_item",
        entity_id=item.id,
        summary=(
            f"{db.get(ProductVariant, item.variant_id).display_name}: "
            f"the books were changed by {plain_quantity(reading.difference)} after a count"
        ),
        payload={
            "movement_id": str(movement.id),
            "difference": str(reading.difference),
            "counted": str(item.counted),
        },
    )
    return check


def _changed_since(db: Session, items: list[SpotCheckItem]) -> set[uuid.UUID]:
    """Which goods had their stock changed by hand after they were counted.

    Somebody has put it right already, one way or another: doing it again
    would take the same two away twice.
    """
    if not items:
        return set()
    return set(
        db.execute(
            select(SpotCheckItem.id)
            .join(SpotCheck, SpotCheck.id == SpotCheckItem.check_id)
            .where(
                SpotCheckItem.id.in_([item.id for item in items]),
                exists().where(
                    StockMovement.tenant_id == SpotCheckItem.tenant_id,
                    StockMovement.variant_id == SpotCheckItem.variant_id,
                    StockMovement.location_id == SpotCheck.location_id,
                    StockMovement.occurred_at > SpotCheckItem.counted_at,
                    or_(changed_by_hand(), StockMovement.reason == MovementReason.OPENING),
                ),
            )
        ).scalars()
    )


# --------------------------------------------------------------------------- #
# What the apps show
# --------------------------------------------------------------------------- #


def branches_in_sight(
    db: Session, ctx: AuthContext, branch_id: uuid.UUID | None = None
) -> list[Branch]:
    if branch_id is not None:
        branch = get_tenant_object(db, Branch, branch_id, ctx.tenant_id, label="Branch")
        ctx.require_branch(branch.id)
        return [branch]
    ids = ctx.visible_branch_ids(db)
    if not ids:
        return []
    return list(
        db.execute(
            tenant_query(Branch, ctx.tenant_id)
            .where(Branch.id.in_(ids))
            .order_by(Branch.is_default.desc(), Branch.name, Branch.id)
        ).scalars()
    )


def checks_of(
    db: Session, ctx: AuthContext, day: date, branch_ids: list[uuid.UUID]
) -> dict[uuid.UUID, SpotCheck]:
    """What was begun on one day, by branch."""
    if not branch_ids:
        return {}
    checks = db.execute(
        tenant_query(SpotCheck, ctx.tenant_id).where(
            SpotCheck.day == day, SpotCheck.branch_id.in_(branch_ids)
        )
    ).scalars()
    return {check.branch_id: check for check in checks}


def for_day(
    db: Session, ctx: AuthContext, day: date | None = None, branch_id: uuid.UUID | None = None
) -> dict:
    """One day's counts, at one branch or at every one in sight."""
    ctx.require(Permission.STOCK_VIEW)
    today = local_today(ctx.tenant.timezone)
    day = day or today
    if day > today:
        raise ValidationError("That day has not come yet.")
    if not is_open(day, today) and not may_look_back(ctx):
        raise PermissionDenied("You do not have permission to perform this action")
    branches = branches_in_sight(db, ctx, branch_id)
    checks = checks_of(db, ctx, day, [branch.id for branch in branches])
    return {
        "day": day.isoformat(),
        "today": today.isoformat(),
        "currency": ctx.tenant.currency,
        "how_many": HOW_MANY,
        "may_count": may_count(ctx) and is_open(day, today),
        "may_put_right": may_put_right(ctx),
        "may_look_back": may_look_back(ctx),
        "branches": _branches_out(
            db,
            ctx,
            # A closed branch is there only for what was once counted in it.
            [(one, checks.get(one.id)) for one in branches if one.is_active or one.id in checks],
            today,
        ),
    }


def branch_out(db: Session, ctx: AuthContext, check: SpotCheck) -> dict:
    """One branch's count, as it is after somebody did something to it."""
    db.flush()
    db.refresh(check)
    branch = db.get(Branch, check.branch_id)
    return _branches_out(db, ctx, [(branch, check)], local_today(ctx.tenant.timezone))[0]


def _branches_out(
    db: Session, ctx: AuthContext, found: list[tuple[Branch, SpotCheck | None]], today: date
) -> list[dict]:
    items = [item for _, check in found if check is not None for item in check.items]
    readings = read(db, items)
    variants = _variants(db, ctx, items)
    packs = counting_packs(db, ctx.tenant_id, set(variants)) if variants else {}
    names = _names(db, found, items)
    wrong = [item for item in items if readings[item.id].is_wrong]
    changed_since = _changed_since(db, [item for item in wrong if item.put_right_at is None])
    right_before = _right_before(db, ctx, found, wrong)

    out = []
    for branch, check in found:
        rows = [
            _item_out(
                ctx,
                item,
                readings[item.id],
                variants[item.variant_id],
                packs.get(item.variant_id),
                names,
                is_open=is_open(check.day, today),
                may_be_put_right=item.id not in changed_since,
                right_before=right_before.get(item.id),
            )
            for item in (check.items if check is not None else [])
        ]
        out.append(
            {
                "id": str(branch.id),
                "name": branch.name,
                "is_started": check is not None,
                "started_at": _iso(check.started_at) if check is not None else None,
                "started_by": names.get(check.created_by_id) if check is not None else None,
                "counted_at": _iso(check.counted_at) if check is not None else None,
                "counted_by": names.get(check.counted_by_id) if check is not None else None,
                "items": rows,
            }
        )
    return out


def _variants(
    db: Session, ctx: AuthContext, items: list[SpotCheckItem]
) -> dict[uuid.UUID, ProductVariant]:
    if not items:
        return {}
    rows = db.execute(
        tenant_query(ProductVariant, ctx.tenant_id)
        .where(ProductVariant.id.in_({item.variant_id for item in items}))
        .options(joinedload(ProductVariant.product))
    ).scalars()
    return {variant.id: variant for variant in rows}


def _item_out(
    ctx: AuthContext,
    item: SpotCheckItem,
    reading: Reading,
    variant: ProductVariant,
    pack: ProductPack | None,
    names: dict[uuid.UUID | None, str],
    *,
    is_open: bool,
    may_be_put_right: bool,
    right_before: dict | None,
) -> dict:
    product = variant.product
    # Nobody who is still to count it is told a number: neither what the books
    # say nor how far off the first count was.
    is_blind = (
        reading.state == State.AGAIN
        and is_open
        and (item.counted_by_id == ctx.user_id or not may_look_back(ctx))
    )
    is_told = reading.is_wrong and not is_blind
    state = reading.state
    if state == State.AGAIN and not is_open:
        state = State.MISSING if reading.difference < 0 else State.MORE
    price = variant.selling_price
    return {
        "id": str(item.id),
        "product_id": str(item.product_id),
        "variant_id": str(item.variant_id),
        "name": product.name,
        "local_name": product.local_name,
        "variant_name": variant.name,
        "unit": product.unit_of_measure,
        "image_url": public_file_url(product.image_asset_id) if product.image_asset_id else None,
        "pack": {"name": pack.name, "units": _number(pack.units)} if pack is not None else None,
        "state": state,
        "tries": item.tries,
        "counted": _number(item.counted) if not is_blind else None,
        "should_be": _number(reading.should_be) if is_told else None,
        "difference": _number(reading.difference) if is_told else None,
        "worth": str(quantize_money(abs(reading.difference) * Decimal(price)))
        if is_told and price is not None and reading.difference < 0
        else None,
        #: The first number, where the last one is another.
        "first_counted": _number(item.first_counted)
        if item.tries > 1 and item.first_counted != item.counted
        else None,
        "explained": _number(reading.explained)
        if reading.explained and not is_blind
        else None,
        "fits_since_told": reading.fits_since_told,
        "counted_at": _iso(item.counted_at),
        "counted_by": names.get(item.counted_by_id),
        "note": item.note,
        "put_right_at": _iso(item.put_right_at),
        "put_right_by": names.get(item.put_right_by_id),
        "may_put_right": (
            may_put_right(ctx)
            and is_told
            and reading.state != State.AGAIN
            and item.put_right_at is None
            and may_be_put_right
        ),
        "right_before": right_before if is_told else None,
    }


def _number(quantity: Decimal | None) -> str | None:
    """``18``, not ``18.000``: a plain number for a program to read."""
    return format(Decimal(quantity).normalize(), "f") if quantity is not None else None


def _iso(moment: datetime | None) -> str | None:
    return moment.isoformat() if moment is not None else None


def _names(
    db: Session, found: list[tuple[Branch, SpotCheck | None]], items: list[SpotCheckItem]
) -> dict[uuid.UUID | None, str]:
    people = {item.counted_by_id for item in items} | {item.put_right_by_id for item in items}
    for _, check in found:
        if check is not None:
            people |= {check.created_by_id, check.counted_by_id}
    people.discard(None)
    if not people:
        return {}
    return dict(db.execute(select(User.id, User.full_name).where(User.id.in_(people))).all())


def _right_before(
    db: Session,
    ctx: AuthContext,
    found: list[tuple[Branch, SpotCheck | None]],
    wrong: list[SpotCheckItem],
) -> dict[uuid.UUID, dict]:
    """When each of them last fitted, and who counted: it went missing since."""
    if not wrong:
        return {}
    branch_of = {check.id: branch.id for branch, check in found if check is not None}
    fitted = db.execute(
        select(
            SpotCheck.branch_id,
            SpotCheckItem.variant_id,
            SpotCheckItem.counted_at,
            SpotCheck.day,
            User.full_name,
        )
        .join(SpotCheck, SpotCheck.id == SpotCheckItem.check_id)
        .outerjoin(User, User.id == SpotCheckItem.counted_by_id)
        .where(
            SpotCheckItem.tenant_id == ctx.tenant_id,
            SpotCheckItem.variant_id.in_({item.variant_id for item in wrong}),
            SpotCheck.branch_id.in_({branch_of[item.check_id] for item in wrong}),
            SpotCheckItem.counted == SpotCheckItem.expected,
        )
        .order_by(SpotCheckItem.counted_at.desc(), SpotCheckItem.id)
    ).all()
    out = {}
    for item in wrong:
        for row in fitted:
            if (
                row.branch_id == branch_of[item.check_id]
                and row.variant_id == item.variant_id
                and row.counted_at < item.counted_at
            ):
                out[item.id] = {"day": row.day.isoformat(), "by": row.full_name}
                break
    return out


# --------------------------------------------------------------------------- #
# The phone's first page
# --------------------------------------------------------------------------- #


def waiting(db: Session, ctx: AuthContext, today: date) -> list[dict]:
    """Where today's goods are still to be counted, for whoever counts them there.

    Somebody who never did is not told every evening to begin.
    """
    if not may_count(ctx):
        return []
    in_sight = {
        branch.id: branch for branch in branches_in_sight(db, ctx) if branch.is_active
    }
    if not in_sight:
        return []
    since = today - USED_LATELY
    mine = set(
        db.execute(
            select(SpotCheck.branch_id)
            .outerjoin(SpotCheckItem, SpotCheckItem.check_id == SpotCheck.id)
            .where(
                SpotCheck.tenant_id == ctx.tenant_id,
                SpotCheck.branch_id.in_(in_sight),
                SpotCheck.day >= since,
                or_(
                    SpotCheck.created_by_id == ctx.user_id,
                    SpotCheckItem.counted_by_id == ctx.user_id,
                ),
            )
            .distinct()
        ).scalars()
    )
    checks = checks_of(db, ctx, today, list(mine))
    out = []
    for branch_id, branch in in_sight.items():
        if branch_id not in mine:
            continue
        check = checks.get(branch_id)
        left = len(left_to_count(check)) if check is not None else HOW_MANY
        if left:
            out.append(
                {
                    "branch_id": str(branch_id),
                    "branch_name": branch.name,
                    "is_started": check is not None,
                    "left": left,
                }
            )
    return out
