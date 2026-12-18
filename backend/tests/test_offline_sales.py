"""Sales a phone kept with no connection (PRD 10, 13).

A phone that cannot reach the server keeps each sale and sends it later.  By
then the person signed in may be somebody else on a shared phone, and the
owner may have changed a price.  The sale still says who made it, when, and
at the price the customer paid, as long as that was the shop's own price.
"""

from __future__ import annotations

import json
import uuid
from datetime import UTC, datetime, timedelta
from decimal import Decimal

from sqlalchemy import select

from app.core.audit import AuditAction
from app.core.db import utcnow
from app.core.permissions import RoleName
from app.models.access import MembershipStatus, TenantMembership
from app.models.catalogue import PriceChange
from app.models.platform import AuditEvent
from app.models.sales import Payment, Sale
from app.services.catalogue import PackInput, set_packs, update_variant
from app.services.sales import OFFLINE_DAYS, device_times


def _stamp(moment: datetime) -> str:
    return moment.astimezone(UTC).isoformat().replace("+00:00", "Z")


def _body(product, *, price="100.00", paid="100.00", pack=None, **extra):
    line = {"variant_id": str(product.default_variant.id), "quantity": "1", "unit_price": price}
    if pack is not None:
        line["pack_id"] = str(pack.id)
    body = {"lines": [line], "payments": [{"method": "cash", "amount": paid}]}
    body.update(extra)
    return body


def _post(client, business, body, user=None):
    return client.post("/api/v1/sales", json=body, headers=business.headers(user))


def _sales(business):
    return business.db.execute(
        select(Sale).where(Sale.tenant_id == business.tenant.id)
    ).scalars().all()


def _membership(business, user) -> TenantMembership:
    return business.db.execute(
        select(TenantMembership).where(
            TenantMembership.tenant_id == business.tenant.id,
            TenantMembership.user_id == user.id,
        )
    ).scalar_one()


def _reprice(business, product, price: str, *, at: datetime | None = None) -> None:
    """The owner changes the price; [at] moves the change back in time."""
    update_variant(
        business.db,
        business.ctx,
        product.default_variant.id,
        {"selling_price": Decimal(price)},
    )
    business.db.flush()
    if at is not None:
        change = business.db.execute(
            select(PriceChange)
            .where(PriceChange.variant_id == product.default_variant.id)
            .order_by(PriceChange.changed_at.desc())
        ).scalars().first()
        change.changed_at = at
        business.db.flush()


# --------------------------------------------------------------------- #
# Who made it
# --------------------------------------------------------------------- #


def test_a_colleagues_sale_keeps_its_maker(client, business):
    """The phone sends the salesperson's sale while the owner is signed in."""
    product = business.add_product("Sugar 1kg", selling_price="100")
    seller, _ = business.add_user(RoleName.SALESPERSON)

    response = _post(client, business, _body(product, salesperson_id=str(seller.id)))

    assert response.status_code == 201, response.text
    [sale] = _sales(business)
    assert sale.salesperson_id == seller.id
    # Sent by the owner's session; the money was taken by the salesperson.
    assert sale.created_by_id == business.owner.id
    payment = business.db.execute(select(Payment).where(Payment.sale_id == sale.id)).scalar_one()
    assert payment.created_by_id == seller.id
    log = business.db.execute(
        select(AuditEvent).where(
            AuditEvent.entity_id == sale.id, AuditEvent.action == AuditAction.SALE_COMPLETED
        )
    ).scalar_one()
    assert log.actor_user_id == business.owner.id
    assert json.loads(log.payload_json)["made_by"] == str(seller.id)


def test_naming_yourself_is_the_same_as_naming_nobody(client, business):
    product = business.add_product("Sugar 1kg", selling_price="100")
    seller, _ = business.add_user(RoleName.SALESPERSON)

    response = _post(client, business, _body(product, salesperson_id=str(seller.id)), seller)

    assert response.status_code == 201, response.text
    [sale] = _sales(business)
    assert sale.salesperson_id == seller.id == sale.created_by_id


def test_somebody_from_another_shop_cannot_be_named(client, business, other_business):
    product = business.add_product("Sugar 1kg", selling_price="100")
    outsider = other_business.owner

    for named in (outsider.id, uuid.uuid4()):
        response = _post(client, business, _body(product, salesperson_id=str(named)))
        assert response.status_code == 422, response.text
        assert response.json()["code"] == "unknown_salesperson"
    assert _sales(business) == []


def test_somebody_only_invited_cannot_be_named(client, business):
    product = business.add_product("Sugar 1kg", selling_price="100")
    invited, _ = business.add_user(RoleName.SALESPERSON)
    _membership(business, invited).status = MembershipStatus.INVITED
    business.db.flush()

    response = _post(client, business, _body(product, salesperson_id=str(invited.id)))

    assert response.status_code == 422
    assert response.json()["code"] == "unknown_salesperson"


def test_somebody_who_may_not_sell_cannot_be_named(client, business):
    product = business.add_product("Sugar 1kg", selling_price="100")
    keeper, _ = business.add_user(RoleName.STOCK_USER)

    response = _post(client, business, _body(product, salesperson_id=str(keeper.id)))

    assert response.status_code == 422
    assert response.json()["code"] == "salesperson_cannot_sell"
    assert keeper.full_name in response.json()["message"]
    assert _sales(business) == []


def test_the_maker_must_sell_from_that_branch(client, business):
    product = business.add_product("Sugar 1kg", selling_price="100")
    bole, _ = business.add_branch("Bole")
    seller, _ = business.add_user(RoleName.SALESPERSON, branches=[bole])

    body = _body(product, salesperson_id=str(seller.id), branch_id=str(business.branch.id))
    response = _post(client, business, body)

    assert response.status_code == 422
    assert response.json()["code"] == "salesperson_not_in_branch"
    assert _sales(business) == []


def test_whoever_sends_it_must_still_be_allowed_to(client, business):
    """A stock worker signed in after the salesperson cannot post sales for them.

    The phone keeps such a sale for its maker rather than throwing it away.
    """
    product = business.add_product("Sugar 1kg", selling_price="100")
    seller, _ = business.add_user(RoleName.SALESPERSON)
    keeper, _ = business.add_user(RoleName.STOCK_USER)

    response = _post(client, business, _body(product, salesperson_id=str(seller.id)), keeper)

    assert response.status_code == 403
    assert _sales(business) == []


def test_a_colleague_since_disabled_still_made_their_sale(client, business):
    """Let go after a morning with no connection: their sales are still theirs."""
    product = business.add_product("Sugar 1kg", selling_price="100")
    seller, _ = business.add_user(RoleName.SALESPERSON)
    _membership(business, seller).status = MembershipStatus.DISABLED
    business.db.flush()

    response = _post(client, business, _body(product, salesperson_id=str(seller.id)))

    assert response.status_code == 201, response.text
    assert _sales(business)[0].salesperson_id == seller.id


def test_the_makers_discount_limit_holds_whoever_sends_it(client, business):
    """The owner's session does not approve a discount the salesperson could not give."""
    business.tenant.max_discount_percent = Decimal("0")
    business.db.flush()
    product = business.add_product("Sugar 1kg", selling_price="100")
    seller, _ = business.add_user(RoleName.SALESPERSON)

    body = _body(product, price="80.00", paid="80.00", salesperson_id=str(seller.id))
    response = _post(client, business, body)

    # Refused part-way; outside tests the request's writes are rolled back.
    assert response.status_code == 403


# --------------------------------------------------------------------- #
# When, and at what price
# --------------------------------------------------------------------- #


def test_an_offline_sale_is_dated_when_it_was_made(client, business):
    product = business.add_product("Sugar 1kg", selling_price="100")
    made = utcnow() - timedelta(hours=5)

    body = _body(product, sold_at=_stamp(made), prices_from=_stamp(made - timedelta(hours=1)))
    response = _post(client, business, body)

    assert response.status_code == 201, response.text
    [sale] = _sales(business)
    assert abs(sale.sold_at - made) < timedelta(seconds=5)


def test_a_price_raised_since_the_sale_does_not_change_it(client, business):
    """Sold at 100 offline; the owner made it 120 before the phone got through.

    Judged by today's price the sale was 20 short — on credit to the walk-in
    customer, which the shop refuses — and the phone's sale was lost.
    """
    product = business.add_product("Sugar 1kg", selling_price="100")
    made = utcnow() - timedelta(hours=2)
    _reprice(business, product, "120", at=utcnow() - timedelta(hours=1))

    body = _body(product, sold_at=_stamp(made), prices_from=_stamp(made - timedelta(hours=1)))
    response = _post(client, business, body)

    assert response.status_code == 201, response.text
    [sale] = _sales(business)
    assert sale.total_amount == Decimal("100.00")
    assert sale.discount_total == Decimal("0.00")
    below = business.db.execute(
        select(AuditEvent).where(AuditEvent.action == AuditAction.SOLD_BELOW_PRICE)
    ).scalars().all()
    assert below == []


def test_a_price_lowered_since_the_sale_is_not_an_overpayment(client, business):
    product = business.add_product("Sugar 1kg", selling_price="100")
    made = utcnow() - timedelta(hours=2)
    _reprice(business, product, "80", at=utcnow() - timedelta(hours=1))

    body = _body(product, sold_at=_stamp(made), prices_from=_stamp(made))
    response = _post(client, business, body)

    assert response.status_code == 201, response.text
    assert _sales(business)[0].total_amount == Decimal("100.00")


def test_a_phone_with_an_old_price_list_sold_at_the_shops_price(client, business):
    """The price changed after the phone last had a connection, before the sale."""
    product = business.add_product("Sugar 1kg", selling_price="100")
    fetched = utcnow() - timedelta(hours=6)
    _reprice(business, product, "120", at=utcnow() - timedelta(hours=4))
    made = utcnow() - timedelta(hours=2)

    body = _body(product, sold_at=_stamp(made), prices_from=_stamp(fetched))
    response = _post(client, business, body)

    assert response.status_code == 201, response.text
    assert _sales(business)[0].total_amount == Decimal("100.00")


def test_a_price_the_shop_never_asked_is_still_a_discount(client, business):
    business.tenant.max_discount_percent = Decimal("0")
    business.db.flush()
    product = business.add_product("Sugar 1kg", selling_price="100")
    seller, _ = business.add_user(RoleName.SALESPERSON)
    made = utcnow() - timedelta(hours=2)
    _reprice(business, product, "120", at=utcnow() - timedelta(hours=1))

    body = _body(product, price="90.00", paid="90.00", sold_at=_stamp(made), prices_from=_stamp(made))
    response = _post(client, business, body, seller)

    assert response.status_code == 403


def test_a_packs_own_price_then_is_its_price(client, business):
    product = business.add_product(
        "Soap",
        selling_price="25",
        opening_stock="48",
        packs=[PackInput(name="Carton", units=Decimal("24"), selling_price=Decimal("550"))],
    )
    variant = product.default_variant
    carton = variant.packs[0]
    made = utcnow() - timedelta(hours=2)
    set_packs(
        business.db,
        business.ctx,
        variant,
        [PackInput(id=carton.id, name="Carton", units=Decimal("24"), selling_price=Decimal("600"))],
    )
    business.db.flush()
    change = business.db.execute(
        select(PriceChange).where(PriceChange.pack_id == carton.id)
    ).scalar_one()
    assert (change.old_price, change.new_price) == (Decimal("550.00"), Decimal("600.00"))
    change.changed_at = utcnow() - timedelta(hours=1)
    business.db.flush()

    body = _body(
        product, price="550.00", paid="550.00", pack=carton,
        sold_at=_stamp(made), prices_from=_stamp(made),
    )
    response = _post(client, business, body)

    assert response.status_code == 201, response.text
    assert _sales(business)[0].total_amount == Decimal("550.00")


def test_a_pack_priced_by_the_unit_follows_the_units_old_price(client, business):
    product = business.add_product(
        "Soap",
        selling_price="25",
        opening_stock="48",
        packs=[PackInput(name="Carton", units=Decimal("24"))],
    )
    carton = product.default_variant.packs[0]
    made = utcnow() - timedelta(hours=2)
    _reprice(business, product, "30", at=utcnow() - timedelta(hours=1))

    body = _body(
        product, price="600.00", paid="600.00", pack=carton,
        sold_at=_stamp(made), prices_from=_stamp(made),
    )
    response = _post(client, business, body)

    assert response.status_code == 201, response.text
    assert _sales(business)[0].total_amount == Decimal("600.00")


def test_without_a_time_a_sale_is_judged_by_todays_price(client, business):
    """The web till, and phones before this: as it always was."""
    business.tenant.max_discount_percent = Decimal("0")
    business.db.flush()
    product = business.add_product("Sugar 1kg", selling_price="100")
    seller, _ = business.add_user(RoleName.SALESPERSON)
    _reprice(business, product, "120", at=utcnow() - timedelta(hours=1))

    response = _post(client, business, _body(product), seller)

    assert response.status_code == 403


# --------------------------------------------------------------------- #
# Price history
# --------------------------------------------------------------------- #


def test_every_price_change_is_kept_and_only_changes(business):
    product = business.add_product("Sugar 1kg", selling_price="100")
    variant_id = product.default_variant.id

    for price in ("100", "110", "110", "95"):
        update_variant(business.db, business.ctx, variant_id, {"selling_price": Decimal(price)})
        business.db.flush()

    changes = business.db.execute(
        select(PriceChange)
        .where(PriceChange.variant_id == variant_id)
        .order_by(PriceChange.changed_at, PriceChange.id)
    ).scalars().all()
    assert sorted((c.old_price, c.new_price) for c in changes) == sorted(
        [(Decimal("100.00"), Decimal("110.00")), (Decimal("110.00"), Decimal("95.00"))]
    )
    assert {c.tenant_id for c in changes} == {business.tenant.id}
    assert all(c.pack_id is None for c in changes)


# --------------------------------------------------------------------- #
# A phone's clock
# --------------------------------------------------------------------- #

NOW = datetime(2026, 12, 18, 12, 0, tzinfo=UTC)


def test_a_right_clock_is_taken_at_its_word():
    made, fetched = device_times(
        NOW - timedelta(hours=3), NOW - timedelta(hours=5), NOW, now=NOW
    )
    assert (made, fetched) == (NOW - timedelta(hours=3), NOW - timedelta(hours=5))


def test_a_wrong_clock_is_corrected_by_the_difference():
    """A phone a year and an hour behind: the gap is the same at both ends."""
    behind = timedelta(days=365, hours=1)
    made, fetched = device_times(
        NOW - timedelta(hours=3) - behind,
        NOW - timedelta(hours=5) - behind,
        NOW - behind,
        now=NOW,
    )
    assert (made, fetched) == (NOW - timedelta(hours=3), NOW - timedelta(hours=5))


def test_nothing_is_later_than_now():
    made, fetched = device_times(NOW + timedelta(hours=2), NOW + timedelta(hours=3), None, now=NOW)
    assert (made, fetched) == (NOW, NOW)


def test_a_price_list_is_never_newer_than_the_sale():
    made, fetched = device_times(NOW - timedelta(hours=3), NOW - timedelta(hours=1), NOW, now=NOW)
    assert fetched == made == NOW - timedelta(hours=3)


def test_older_than_a_week_is_not_believed():
    old = NOW - timedelta(days=OFFLINE_DAYS, minutes=1)
    assert device_times(old, old, NOW, now=NOW) == (None, None)


def test_an_old_price_list_counts_from_a_week_back():
    made, fetched = device_times(
        NOW - timedelta(days=1), NOW - timedelta(days=30), NOW, now=NOW
    )
    assert made == NOW - timedelta(days=1)
    assert fetched == NOW - timedelta(days=OFFLINE_DAYS)


def test_a_time_without_a_zone_is_utc():
    naive = (NOW - timedelta(hours=3)).replace(tzinfo=None)
    made, _ = device_times(naive, None, None, now=NOW)
    assert made == NOW - timedelta(hours=3)


def test_no_time_is_no_time():
    assert device_times(None, NOW, NOW, now=NOW) == (None, None)
