"""Deleting an account, in the app and on the web (Google Play; Proclamation 1321/2024).

Somebody who works in a shop is erased at once; their name stays on the
records they made, as the shop's own.  A shop's only owner has the shop
erased after a wait they can change their mind in, and then everything it
kept goes, while every other shop stays exactly as it was.
"""

from __future__ import annotations

import uuid
from datetime import timedelta
from decimal import Decimal

import pytest
from sqlalchemy import func, select

from app import seed
from app.core.clock import local_today
from app.core.config import settings
from app.core.db import Base
from app.core.permissions import RoleName
from app.core.security import create_access_token, hash_password
from app.models.access import MembershipStatus, Role, TenantMembership, User
from app.models.commerce import MarketplaceRequest, OnlineStore
from app.models.organisation import StockLocation
from app.models.platform import AuditEvent, Tenant
from app.models.sales import PaymentMethod, Sale
from app.models.system import FileAsset
from app.services import account_deletion
from app.services.commerce import MarketplaceBasketItem, submit_marketplace_request
from app.services.expenses import ExpenseInput, record_expense
from app.services.inventory import create_transfer, start_count
from app.services.sales import PaymentInput, SaleInput, SaleLineInput, create_sale
from app.services.storage import get_storage

LOGIN = "/api/v1/auth/login"
DELETE = "/api/v1/auth/account/delete"
PREVIEW = "/api/v1/auth/account/deletion"
KEEP = "/api/v1/auth/account/deletion/cancel"
SESSION = "/api/v1/auth/session"
OWNER_PASSWORD = "test-password-123"


def _signed_in(client, phone, password=OWNER_PASSWORD) -> dict:
    answer = client.post(LOGIN, json={"phone": phone, "password": password})
    assert answer.status_code == 200, answer.json()
    return {"Authorization": f"Bearer {answer.json()['access_token']}"}


def _staff_with_password(business, phone="0912 00 11 22", role=RoleName.SALESPERSON):
    user, ctx = business.add_user(role)
    user.phone = "+251" + phone.replace(" ", "")[1:]
    user.password_hash = hash_password("staff-password-1")
    business.db.flush()
    return user, ctx


def _make_owner(business, user):
    db = business.db
    role = db.execute(
        select(Role).where(Role.tenant_id == business.tenant.id, Role.name == RoleName.OWNER)
    ).scalar_one()
    membership = db.execute(
        select(TenantMembership).where(
            TenantMembership.tenant_id == business.tenant.id, TenantMembership.user_id == user.id
        )
    ).scalar_one_or_none()
    if membership is None:
        membership = TenantMembership(
            tenant_id=business.tenant.id,
            user_id=user.id,
            role_id=role.id,
            status=MembershipStatus.ACTIVE,
            has_all_branches=True,
        )
        db.add(membership)
    membership.role_id = role.id
    membership.status = MembershipStatus.ACTIVE
    db.flush()
    db.expire(membership)


# --------------------------------------------------------------------------- #
# Somebody who works in a shop
# --------------------------------------------------------------------------- #


def test_a_staff_account_is_erased_at_once_and_its_sales_keep_the_name(client, business, db):
    product = business.add_product("Sugar 1kg", selling_price="120", opening_stock="10")
    staff, ctx = _staff_with_password(business)
    sale = create_sale(
        db,
        ctx,
        SaleInput(
            lines=[SaleLineInput(variant_id=product.default_variant.id, quantity=Decimal("1"))],
            payments=[PaymentInput(method=PaymentMethod.CASH, amount=Decimal("120"))],
        ),
    ).sale
    headers = _signed_in(client, "0912 00 11 22", "staff-password-1")

    answer = client.post(DELETE, json={"password": "staff-password-1"}, headers=headers)
    assert answer.status_code == 200, answer.json()
    assert answer.json() == {"erased_now": True, "shops": []}

    assert client.get(SESSION, headers=headers).status_code == 401
    again = client.post(LOGIN, json={"phone": "0912 00 11 22", "password": "staff-password-1"})
    assert again.status_code == 401
    db.expire_all()
    gone = db.get(User, staff.id)
    assert (gone.phone, gone.email, gone.password_hash, gone.is_active) == (None, None, None, False)
    assert gone.full_name, "the shop's records still say who made them"
    assert all(m.status == MembershipStatus.DISABLED for m in gone.memberships)
    assert db.get(Sale, sale.id).created_by_id == staff.id
    trail = db.execute(
        select(AuditEvent.action).where(AuditEvent.tenant_id == business.tenant.id)
    ).scalars().all()
    assert "user.account_deleted" in trail
    # The shop itself carries on.
    assert db.get(Tenant, business.tenant.id).deletion_due_on is None


def test_a_wrong_password_deletes_nothing_and_signs_nobody_out(client, business):
    headers = _signed_in(client, "0911223344")
    answer = client.post(DELETE, json={"password": "not-my-password"}, headers=headers)
    assert answer.status_code == 422
    assert answer.json()["code"] == "wrong_password"
    assert client.get(SESSION, headers=headers).status_code == 200


def test_support_looking_in_cannot_delete_the_account(client, business):
    token = create_access_token(
        subject=business.owner.id,
        tenant_id=business.tenant.id,
        extra_claims={"support": True},
    )
    headers = {"Authorization": f"Bearer {token}"}
    assert client.post(DELETE, json={"password": OWNER_PASSWORD}, headers=headers).status_code == 403
    assert client.post(KEEP, headers=headers).status_code == 403


def test_a_co_owner_leaves_and_the_shop_stays(client, business, db):
    partner, _ = _staff_with_password(business, phone="0913 00 11 22", role=RoleName.MANAGER)
    _make_owner(business, partner)
    headers = _signed_in(client, "0913 00 11 22", "staff-password-1")
    answer = client.post(DELETE, json={"password": "staff-password-1"}, headers=headers)
    assert answer.json()["erased_now"] is True
    assert db.get(Tenant, business.tenant.id).deletion_due_on is None


# --------------------------------------------------------------------------- #
# A shop's only owner
# --------------------------------------------------------------------------- #


def test_the_form_says_which_shops_would_go(client, business):
    headers = _signed_in(client, "0911223344")
    preview = client.get(PREVIEW, headers=headers).json()
    assert preview["grace_days"] == account_deletion.GRACE_DAYS
    assert [s["name"] for s in preview["shops"]] == [business.tenant.name]


def test_the_only_owner_schedules_the_shop_and_can_still_sign_in(client, business, db):
    headers = _signed_in(client, "0911223344")
    answer = client.post(DELETE, json={"password": OWNER_PASSWORD}, headers=headers)
    assert answer.status_code == 200, answer.json()
    body = answer.json()
    due = local_today(business.tenant.timezone) + timedelta(days=account_deletion.GRACE_DAYS)
    assert body["erased_now"] is False
    assert body["shops"] == [
        {"id": str(business.tenant.id), "name": business.tenant.name, "erase_on": due.isoformat()}
    ]
    session = client.get(SESSION, headers=headers)
    assert session.status_code == 200
    assert session.json()["deletion_due_on"] == due.isoformat()
    store = db.execute(
        select(OnlineStore).where(OnlineStore.tenant_id == business.tenant.id)
    ).scalar_one()
    assert store.is_published is False


def test_the_owner_keeps_the_shop_and_staff_cannot(client, business, db):
    _staff_with_password(business, phone="0912 00 11 22", role=RoleName.MANAGER)
    owner = _signed_in(client, "0911223344")
    client.post(DELETE, json={"password": OWNER_PASSWORD}, headers=owner)

    staff = _signed_in(client, "0912 00 11 22", "staff-password-1")
    assert client.post(KEEP, headers=staff).status_code == 403
    kept = client.post(KEEP, headers=owner)
    assert kept.status_code == 200
    db.expire_all()
    assert db.get(Tenant, business.tenant.id).deletion_due_on is None
    assert client.get(SESSION, headers=owner).json()["deletion_due_on"] is None


# --------------------------------------------------------------------------- #
# The day comes
# --------------------------------------------------------------------------- #


@pytest.fixture()
def busy_shop(db, business, other_business, tmp_path, monkeypatch):
    """The demo shop's whole life story, told for ``business``."""
    monkeypatch.setattr(settings, "storage_local_root", str(tmp_path))
    seed._seed_platform(db)
    ctx = business.ctx
    second = seed._add_branch(db, ctx, "Bole Branch")
    seed._add_staff(db, business.tenant.id, business.branch.id, second.id)
    products = seed._add_products(db, ctx)
    supplier = seed._add_supplier(db, business.tenant.id)
    seed._receive_stock(db, ctx, products[0], supplier)
    customers = seed._add_customers(db, business.tenant.id)
    seed._record_sales(db, ctx, products, customers)
    seed._publish_store(db, business.tenant.id, products)
    seed._add_proforma(db, ctx, products)
    seed._add_storefront_request(db, business.tenant, products)
    seed._add_billing_history(db, business.tenant)

    record_expense(db, ctx, ExpenseInput(category="rent", amount=Decimal("5000"),
                                         payment_method=PaymentMethod.CASH))
    second_location = db.execute(
        select(StockLocation).where(StockLocation.branch_id == second.id)
    ).scalar_one()
    create_transfer(db, ctx, from_location_id=business.location.id,
                    to_location_id=second_location.id,
                    lines=[(products[0].default_variant.id, Decimal("1"))])
    start_count(db, ctx, location_id=business.location.id)

    # A buyer asks two shops at once, and this shop alone.
    other_product = other_business.add_product("Rice 5kg", selling_price="600",
                                               opening_stock="10")
    for shop, product in ((business, products[0]), (other_business, other_product)):
        store = db.execute(
            select(OnlineStore).where(OnlineStore.tenant_id == shop.tenant.id)
        ).scalar_one_or_none() or OnlineStore(
            tenant_id=shop.tenant.id, slug=f"shop-{uuid.uuid4().hex[:6]}", display_name="Shop"
        )
        store.is_published = True
        store.list_on_marketplace = True
        db.add(store)
        product.is_published = True
        product.on_marketplace = True
    db.flush()
    shared = submit_marketplace_request(
        db,
        items=[
            MarketplaceBasketItem(products[0].default_variant.id, Decimal("1")),
            MarketplaceBasketItem(other_product.default_variant.id, Decimal("1")),
        ],
        contact_name="Abebe Bekele",
        contact_phone="0911000000",
    ).request
    alone = submit_marketplace_request(
        db,
        items=[MarketplaceBasketItem(products[0].default_variant.id, Decimal("2"))],
        contact_name="Hana Girma",
        contact_phone="0911000001",
    ).request

    # A stored file: the shop's logo.
    key = get_storage().save(business.tenant.id, "logo.png", b"\x89PNG logo")
    logo = FileAsset(tenant_id=business.tenant.id, filename="logo.png",
                     content_type="image/png", size_bytes=9, storage_key=key, is_public=True)
    db.add(logo)
    db.flush()
    business.tenant.logo_asset_id = logo.id

    # Somebody who works in both shops, and keeps the other one.
    both, _ = business.add_user(RoleName.SALESPERSON, email="both@example.com")
    role = db.execute(
        select(Role).where(Role.tenant_id == other_business.tenant.id,
                           Role.name == RoleName.SALESPERSON)
    ).scalar_one()
    db.add(TenantMembership(tenant_id=other_business.tenant.id, user_id=both.id,
                            role_id=role.id, status=MembershipStatus.ACTIVE))
    db.flush()
    return {
        "shared_request": shared.id,
        "alone_request": alone.id,
        "logo_path": tmp_path / key,
        "both": both.id,
    }


def _owned_ids(db, tenant_id) -> dict[str, set]:
    """Every row id each shop table holds for this shop."""
    found = {}
    for table in Base.metadata.sorted_tables:
        if "tenant_id" in table.c and "id" in table.c:
            found[table.name] = set(
                db.execute(select(table.c.id).where(table.c.tenant_id == tenant_id)).scalars()
            )
    return found


def _rows_pointing_at(db, ids_by_table: dict[str, set]) -> dict[str, int]:
    """Rows anywhere that still point at one of these ids."""
    left = {}
    for table in Base.metadata.sorted_tables:
        for fk in table.foreign_keys:
            ids = ids_by_table.get(fk.column.table.name)
            if not ids:
                continue
            count = db.execute(
                select(func.count()).select_from(table).where(fk.parent.in_(ids))
            ).scalar_one()
            if count:
                left[f"{table.name}.{fk.parent.name}"] = count
    return left


def test_on_the_day_everything_the_shop_kept_is_erased(client, db, business, other_business,
                                                      busy_shop):
    tenant_id, owner_id = business.tenant.id, business.owner.id
    staff_ids = set(
        db.execute(
            select(TenantMembership.user_id).where(TenantMembership.tenant_id == tenant_id)
        ).scalars()
    ) - {owner_id, busy_shop["both"]}
    before = _owned_ids(db, tenant_id)
    busy = {name for name, ids in before.items() if ids}
    for table in ("sales", "purchases", "quotations", "stock_movements", "customers",
                  "expenses", "file_assets", "subscription_invoices", "stock_transfers",
                  "stock_counts", "audit_events", "tenant_memberships", "products"):
        assert table in busy, f"the busy shop should have {table}"
    other_before = {k: len(v) for k, v in _owned_ids(db, other_business.tenant.id).items()}

    headers = _signed_in(client, "0911223344")
    assert client.post(DELETE, json={"password": OWNER_PASSWORD}, headers=headers).status_code == 200
    db.expire_all()
    due = db.get(Tenant, tenant_id).deletion_due_on

    assert account_deletion.erase_due_shops(db, today=due - timedelta(days=1)) == 0
    assert db.get(Tenant, tenant_id) is not None

    assert account_deletion.erase_due_shops(db, today=due) == 1
    db.expire_all()

    assert db.get(Tenant, tenant_id) is None
    assert {k: v for k, v in _owned_ids(db, tenant_id).items() if v} == {}
    assert _rows_pointing_at(db, before) == {}
    # Every other shop is exactly as it was.
    assert {k: len(v) for k, v in _owned_ids(db, other_business.tenant.id).items()} == other_before

    # The buyer's request to this shop alone is gone; the shared one stays.
    assert db.get(MarketplaceRequest, busy_shop["alone_request"]) is None
    assert db.get(MarketplaceRequest, busy_shop["shared_request"]) is not None
    assert not busy_shop["logo_path"].exists()

    # The owner and the staff who worked nowhere else are gone; the one who
    # also works in the other shop keeps their account.
    assert db.get(User, owner_id) is None
    assert all(db.get(User, uid) is None for uid in staff_ids)
    both = db.get(User, busy_shop["both"])
    assert both is not None and both.is_active and both.email == "both@example.com"

    record = db.execute(
        select(AuditEvent).where(AuditEvent.action == "tenant.erased")
    ).scalar_one()
    assert record.tenant_id is None and record.entity_id == tenant_id
    assert "subscription_invoices" in record.payload_json
    assert client.get(SESSION, headers=headers).status_code == 401


def test_an_owner_who_kept_another_shop_keeps_their_account(client, db, business, other_business):
    # The second shop's own owner has left it: this person alone owns both.
    other_business.membership.status = MembershipStatus.DISABLED
    _make_owner(other_business, business.owner)
    headers = _signed_in(client, "0911223344")
    answer = client.post(DELETE, json={"password": OWNER_PASSWORD}, headers=headers).json()
    assert {s["id"] for s in answer["shops"]} == {str(business.tenant.id), str(other_business.tenant.id)}
    # Keep the second shop; the first goes on its day.
    other = db.get(Tenant, other_business.tenant.id)
    account_deletion.cancel_shop_deletion(db, tenant=other, user=business.owner, is_owner=True)
    due = db.get(Tenant, business.tenant.id).deletion_due_on
    owner_id = business.owner.id
    assert account_deletion.erase_due_shops(db, today=due) == 1
    db.expire_all()
    owner = db.get(User, owner_id)
    assert owner is not None and owner.is_active and owner.password_hash
    assert db.get(Tenant, other_business.tenant.id) is not None
