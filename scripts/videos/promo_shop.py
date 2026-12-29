"""A busy Amharic shop to film the promotional videos in.

    cd backend && ../.venv/bin/python ../scripts/videos/promo_shop.py [--slip receipt.png] [--language en]

Creates, through the backend's own services and so by the same rules as
the app, a wholesale-and-retail shop two weeks into using Suqe: two
branches, three workers, Amharic products with their English names,
suppliers and a delivery taken on credit, sales by different workers on
every day, credit (one overdue), a return, a branch asking another for
stock, items running low, two weeks of expenses (rent, wages, power,
transport, tea), the owner's own picks of what goes with teff flour, a
logo, and an online shop with price requests waiting, a proforma sent and
one the customer has paid for.

With --language en it is the same shop with English names and notes
(english_shop.json), for the pictures in the English guide.  With
--payment-check the owner's phone has read the bank's messages for ten
days, and today one transfer has no sale and one sale has no money.

Each run makes a new shop with made-up phone numbers and prints how to
sign in as its owner, as JSON.  For a demo database only.
"""

from __future__ import annotations

import argparse
import json
import os
import random
import secrets
import sys
from datetime import date, timedelta
from decimal import Decimal
from pathlib import Path

BACKEND = Path(__file__).resolve().parents[2] / "backend"
os.chdir(BACKEND)
sys.path.insert(0, str(BACKEND))

from sqlalchemy import select  # noqa: E402

from app.core.db import SessionLocal, utcnow  # noqa: E402
from app.core.permissions import RoleName  # noqa: E402
from app.core.security import hash_password  # noqa: E402
from app.core.tenancy import build_auth_context  # noqa: E402
from app.models.access import (  # noqa: E402
    BranchAssignment,
    MembershipStatus,
    Role,
    TenantMembership,
    User,
)
from app.models.commerce import OnlineStore  # noqa: E402
from app.models.contacts import Customer, Supplier  # noqa: E402
from app.models.expenses import ExpenseCategory  # noqa: E402
from app.models.organisation import Branch, LocationKind, StockLocation  # noqa: E402
from app.models.platform import AppVersionPolicy, Tenant  # noqa: E402
from app.models.sales import PaymentMethod  # noqa: E402
from app.services import debt_page, payment_check  # noqa: E402
from app.services.branding import set_logo  # noqa: E402
from app.services.catalogue import ProductInput, create_product  # noqa: E402
from app.services.commerce import (  # noqa: E402
    BasketItem,
    PaymentSlipInput,
    QuotationInput,
    QuotationLineInput,
    attach_payment_slip,
    create_quotation,
    request_quotation,
    respond_to_quotation,
    send_quotation,
)
from app.services.expenses import ExpenseInput, record_expense  # noqa: E402
from app.services.inventory import request_transfer  # noqa: E402
from app.services.onboarding import register_business  # noqa: E402
from app.services.purchasing import (  # noqa: E402
    PurchaseInput,
    PurchaseLineInput,
    receive_purchase,
)
from app.services.related import set_picks  # noqa: E402
from app.services.sales import (  # noqa: E402
    PaymentInput,
    ReturnLineInput,
    SaleInput,
    SaleLineInput,
    SaleReturnInput,
    create_sale,
    create_sale_return,
)

PASSWORD = "promo-pass-1"
SHOP_NAME = "አበባ ጅምላና ችርቻሮ"
#: The same shop in English, for the English guide's pictures.
ENGLISH = json.loads(Path(__file__).with_name("english_shop.json").read_text(encoding="utf-8"))
# The online shop's link.  An Amharic name gives a link like shop-41, which
# means nothing to a customer reading it.
SLUGS = {"am": "abeba", "en": "abeba-shop"}

# (name, English name, kind, unit, cost, price, opening stock, warn at, online)
CATALOGUE = [
    ("ጤፍ ዱቄት 25 ኪሎ", "Teff flour 25kg", "ምግብና እህል", "bag", "2400", "2800", "60", "8", True),
    ("ስኳር 50 ኪሎ", "Sugar 50kg", "ምግብና እህል", "bag", "4100", "4750", "30", "4", True),
    ("የሱፍ ዘይት 5 ሊትር", "Sunflower oil 5L", "ምግብና እህል", "pcs", "780", "950", "5", "6", True),
    ("በርበሬ 1 ኪሎ", "Berbere 1kg", "ምግብና እህል", "kg", "320", "450", "70", "10", True),
    ("ሽሮ 1 ኪሎ", "Shiro powder 1kg", "ምግብና እህል", "kg", "230", "320", "45", "10", True),
    ("ሩዝ 5 ኪሎ", "Rice 5kg", "ምግብና እህል", "bag", "600", "750", "40", "8", True),
    ("ፓስታ 500 ግራም", "Pasta 500g", "ምግብና እህል", "pcs", "55", "75", "200", "30", True),
    ("ውሃ 1 ሊትር", "Water 1L", "መጠጦች", "pcs", "12", "20", "400", "48", True),
    ("ለስላሳ 330 ሚሊ", "Soft drink 330ml", "መጠጦች", "pcs", "18", "30", "2", "24", True),
    ("ቡና 1 ኪሎ", "Coffee beans 1kg", "መጠጦች", "kg", "520", "720", "40", "8", True),
    ("የልብስ ሳሙና 1 ኪሎ", "Laundry soap 1kg", "የንጽሕና ዕቃዎች", "pcs", "140", "180", "80", "12", False),
    ("የገላ ሳሙና", "Bath soap", "የንጽሕና ዕቃዎች", "pcs", "25", "40", "0", "20", False),
    ("ሲሚንቶ 50 ኪሎ", "Cement 50kg", "የግንባታ ዕቃዎች", "bag", "980", "1200", "300", "40", True),
    ("ፌሮ ብረት 12 ሚሜ", "Steel bar 12mm", "የግንባታ ዕቃዎች", "pcs", "640", "820", "160", "20", True),
    ("ደብተር A4", "Exercise book A4", "የጽሕፈት መሣሪያ", "pcs", "28", "45", "400", "40", False),
    ("እስክሪብቶ", "Pen", "የጽሕፈት መሣሪያ", "pcs", "8", "15", "600", "60", False),
]

#: Left out of the everyday sales, so they stay as short as the video needs.
KEEP_SHORT = {"የሱፍ ዘይት 5 ሊትር", "ለስላሳ 330 ሚሊ", "የገላ ሳሙና"}

# What the paid proforma will sell from the main branch on camera; two weeks
# of sales leave it there, so turning it into a sale never runs short.
PAID_ORDER = [("ሩዝ 5 ኪሎ", "6"), ("ፓስታ 500 ግራም", "40")]
SET_ASIDE = {(name, "main"): Decimal(quantity) for name, quantity in PAID_ORDER}

CUSTOMERS = [
    # name, company, credit limit
    ("ሀና ተስፋዬ", None, "20000"),
    ("ዮናስ አለሙ", None, "15000"),
    ("ሰላም ኮንስትራክሽን", "ሰላም ኮንስትራክሽን ኃ.የተ.የግ.ማ", "300000"),
    ("መሠረት ታደሰ", None, None),
    ("ቤተልሔም ካሳ", None, None),
]

# What the owner chose to show with teff flour, first at the till and online.
TEFF_GOES_WITH = ["የሱፍ ዘይት 5 ሊትር", "በርበሬ 1 ኪሎ", "ሽሮ 1 ኪሎ"]

# Two weeks of what the money went on: (days ago, what, birr, branch, paid by, to whom).
EXPENSES = [
    (13, ExpenseCategory.RENT, "15000", "main", PaymentMethod.BANK_TRANSFER, "የቤቱ ባለቤት"),
    (13, ExpenseCategory.TRANSPORT, "450", "main", PaymentMethod.CASH, "ጫኝ"),
    (11, ExpenseCategory.TEA_FOOD, "120", "main", PaymentMethod.CASH, None),
    (10, ExpenseCategory.PHONE_INTERNET, "500", "main", PaymentMethod.TELEBIRR, "ኢትዮ ቴሌኮም"),
    (9, ExpenseCategory.TRANSPORT, "250", "bole", PaymentMethod.CASH, "ጫኝ"),
    (8, ExpenseCategory.TEA_FOOD, "140", "main", PaymentMethod.CASH, None),
    (6, ExpenseCategory.UTILITIES, "1250", "main", PaymentMethod.TELEBIRR, "መብራት ኃይል"),
    (5, ExpenseCategory.SUPPLIES, "380", "main", PaymentMethod.CASH, None),
    (4, ExpenseCategory.TRANSPORT, "300", "main", PaymentMethod.CASH, "ጫኝ"),
    (3, ExpenseCategory.TEA_FOOD, "110", "bole", PaymentMethod.CASH, None),
    (2, ExpenseCategory.SALARIES, "9000", "main", PaymentMethod.BANK_TRANSFER, "ሄለን ግርማ"),
    (1, ExpenseCategory.TEA_FOOD, "130", "main", PaymentMethod.CASH, None),
]

STAFF = [
    # name, role, where
    ("ዳዊት ኃይሌ", RoleName.MANAGER, "bole"),
    ("ሄለን ግርማ", RoleName.SALESPERSON, "main"),
    ("አበበ ከበደ", RoleName.STOCK_USER, "main"),
]


#: What this shop says in place of its Amharic; empty for an Amharic shop.
_english: dict[str, str] = {}


def say(amharic: str | None) -> str | None:
    """[amharic] in the language this shop is kept in."""
    if amharic is None or not _english:
        return amharic
    return _english[amharic]


def take_slug(db, store: OnlineStore) -> None:
    """Give the online shop its readable link, taken back from an older copy.

    Only from an earlier promo shop: if anybody else's shop has it, this one
    keeps the link it was given.
    """
    slug = SLUGS[tenant_language()]
    holder = db.execute(select(OnlineStore).where(OnlineStore.slug == slug)).scalar_one_or_none()
    if holder is not None and holder.id != store.id:
        if db.get(Tenant, holder.tenant_id).name not in (SHOP_NAME, ENGLISH[SHOP_NAME]):
            return
        holder.slug = f"{slug}-{secrets.token_hex(3)}"
        db.flush()
    store.slug = slug


def phone(db) -> str:
    """A number for somebody to sign in with that nobody takes for a real one:
    pictures and films of this shop are for everybody to see.

    Never from the seeded generator: the same shop twice still needs new numbers.
    """
    while True:
        number = f"+25190000{secrets.randbelow(10_000):04d}"
        if db.execute(select(User.id).where(User.phone == number)).first() is None:
            return number


def tenant_language() -> str:
    return "en" if _english else "am"


def add_branch(db, ctx, name: str, address: str) -> tuple[Branch, StockLocation]:
    name, address = say(name), say(address)
    branch = Branch(tenant_id=ctx.tenant_id, name=name, address=address, is_active=True)
    db.add(branch)
    db.flush()
    location = StockLocation(
        tenant_id=ctx.tenant_id, branch_id=branch.id, name=name,
        kind=LocationKind.SHOP, is_default=True,
    )
    db.add(location)
    db.flush()
    return branch, location


def add_worker(db, tenant, name: str, role_name: RoleName, branch: Branch):
    role = db.execute(
        select(Role).where(Role.tenant_id == tenant.id, Role.name == role_name.value)
    ).scalar_one()
    user = User(
        full_name=say(name), phone=phone(db),
        password_hash=hash_password(PASSWORD), locale=tenant_language(), is_active=True,
    )
    db.add(user)
    db.flush()
    membership = TenantMembership(
        tenant_id=tenant.id, user_id=user.id, role_id=role.id,
        status=MembershipStatus.ACTIVE, has_all_branches=False, accepted_at=utcnow(),
    )
    db.add(membership)
    db.flush()
    db.add(BranchAssignment(membership_id=membership.id, branch_id=branch.id))
    db.flush()
    db.refresh(membership)
    return build_auth_context(user, tenant, membership)


def slip_bytes(path: str | None) -> tuple[str, str, bytes]:
    if path:
        return Path(path).name, "image/png", Path(path).read_bytes()
    # A one-pixel picture, when no receipt picture was given.
    return "slip.png", "image/png", bytes.fromhex(
        "89504e470d0a1a0a0000000d4948445200000001000000010806000000"
        "1f15c4890000000d49444154789c6360f8cfc0f01f0005fe02fea7d6a4"
        "e00000000049454e44ae426082"
    )


#: Today's transfers with the payment check on: (minutes ago, what was sold and
#: how many, birr, how it was paid, who paid, the bank).  No goods: money that
#: came in for something else.  Nobody who paid: money that never came.
TRANSFERS = [
    (171, ("ስኳር 50 ኪሎ", 1), "4750", PaymentMethod.TELEBIRR, ("HANA TESFAYE", "4521"), "telebirr"),
    (128, None, "1500", None, ("SAMUEL GIRMA", "9034"), "telebirr"),
    (94, ("በርበሬ 1 ኪሎ", 2), "900", PaymentMethod.BANK_TRANSFER, ("DAWIT HAILE", None), "cbe"),
    (47, ("ሽሮ 1 ኪሎ", 2), "640", PaymentMethod.TELEBIRR, None, None),
]


def watch_the_money(db, owner_ctx, seller, branch, products) -> str:
    """Have the owner's phone read the bank's messages; returns the phone's key."""
    # The button that gets the owner's app is only there where a server has one.
    policy = db.execute(select(AppVersionPolicy).limit(1)).scalar_one_or_none()
    if policy is None:
        policy = AppVersionPolicy()
        db.add(policy)
    policy.owner_download_url = policy.owner_download_url or "https://suqe.example/suqe-owner.apk"

    now = utcnow()
    since = now - timedelta(days=10)
    reader, key = payment_check.start_phone(
        db, owner_ctx, name="Tecno Spark 10", banks=["telebirr", "cbe"]
    )
    reader.created_at = since
    payment_check._keep_spans(reader, {bank: [(since, None)] for bank in ("telebirr", "cbe")})
    came_in = []
    for minutes, goods, birr, method, payer, bank in TRANSFERS:
        at = now - timedelta(minutes=minutes)
        if goods is not None:
            name, quantity = goods
            create_sale(
                db,
                seller,
                SaleInput(
                    lines=[SaleLineInput(variant_id=products[name].default_variant.id,
                                         quantity=Decimal(quantity))],
                    payments=[PaymentInput(method=method, amount=Decimal(birr))],
                    branch_id=branch.id,
                    sold_at=at,
                ),
            )
        if payer is not None:
            came_in.append(payment_check.ArrivalInput(
                bank=bank,
                amount=Decimal(birr),
                received_at=at,
                fingerprint=secrets.token_hex(16),
                payer_name=payer[0],
                payer_number=payer[1],
                reference=f"DL{random.randint(10, 99)}K{random.randint(1, 9)}P"
                          f"{random.randint(1, 9)}QX",
            ))
    db.flush()
    payment_check.take_in(db, reader, came_in)
    return key


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--slip", help="a picture of a payment receipt, for the paid proforma")
    parser.add_argument("--logo", help="a picture to be the shop's logo")
    parser.add_argument("--seed", type=int, default=None, help="the same shop every time")
    parser.add_argument("--language", choices=("am", "en"), default="am",
                        help="the language its names and notes are in")
    parser.add_argument("--payment-check", action="store_true",
                        help="the owner's phone reads the bank's messages")
    args = parser.parse_args()
    random.seed(args.seed)
    if args.language == "en":
        _english.update(ENGLISH)

    with SessionLocal() as db:
        result = register_business(
            db,
            business_name=say(SHOP_NAME),
            full_name=say("አበባ ተክሌ"),
            email=None,
            password=PASSWORD,
            phone=phone(db),
            branch_name=say("መርካቶ ዋና ቅርንጫፍ"),
            locale=tenant_language(),
        )
        db.flush()
        tenant, owner = result.tenant, result.user
        owner_ctx = build_auth_context(owner, tenant, result.membership)
        tenant.address = say("መርካቶ፣ አዲስ አበባ")
        tenant.tin = "0045127788"
        tenant.business_type = say("ጅምላና ችርቻሮ")
        main_branch = result.branch
        main_branch.address = say("መርካቶ፣ አዲስ አበባ")
        bole, bole_location = add_branch(db, owner_ctx, "ቦሌ ቅርንጫፍ", "ቦሌ፣ አዲስ አበባ")

        workers = {}
        for name, role, where in STAFF:
            workers[name] = add_worker(db, tenant, name, role, bole if where == "bole" else main_branch)
        manager = workers["ዳዊት ኃይሌ"]
        cashier = workers["ሄለን ግርማ"]

        # The goods, at the main branch.
        products = {}
        for name, english, kind, unit, cost, price, stock, warn, online in CATALOGUE:
            products[name] = create_product(
                db,
                owner_ctx,
                ProductInput(
                    name=english if _english else name,
                    local_name=name if _english else english,
                    category_name=say(kind),
                    unit_of_measure=unit,
                    purchase_price=Decimal(cost),
                    selling_price=Decimal(price),
                    opening_stock=Decimal(stock),
                    min_stock=Decimal(warn),
                    reorder_level=Decimal(warn) * 2,
                    is_published=online,
                ),
            )
        db.flush()
        on_hand = {(row[0], "main"): Decimal(row[6]) for row in CATALOGUE}

        grain = Supplier(
            tenant_id=tenant.id, name=say("ሀይላንድ እህል አቅራቢ"), phone="+251900000011",
            contact_person=say("ሙሉጌታ አሰፋ"), address=say("አዳማ"),
        )
        cement = Supplier(
            tenant_id=tenant.id, name=say("አዲስ ሲሚንቶ ማከፋፈያ"), phone="+251900000012",
            contact_person=say("ተስፋዬ ደምሴ"), address=say("ቃሊቲ፣ አዲስ አበባ"),
        )
        db.add_all([grain, cement])
        db.flush()

        # Deliveries: one to Bole, one to the main branch taken on credit.
        received_at = utcnow() - timedelta(days=13)
        bole_goods = {"ጤፍ ዱቄት 25 ኪሎ": "15", "ስኳር 50 ኪሎ": "3", "ውሃ 1 ሊትር": "120",
                      "ፓስታ 500 ግራም": "60", "የልብስ ሳሙና 1 ኪሎ": "30"}
        receive_purchase(
            db,
            owner_ctx,
            PurchaseInput(
                lines=[
                    PurchaseLineInput(
                        variant_id=products[name].default_variant.id,
                        quantity=Decimal(quantity),
                        unit_cost=Decimal(next(r[4] for r in CATALOGUE if r[0] == name)),
                    )
                    for name, quantity in bole_goods.items()
                ],
                supplier_id=grain.id,
                branch_id=bole.id,
                amount_paid=Decimal("0"),
                payment_method=PaymentMethod.CASH,
                received_at=received_at,
                note=say("ለቦሌ ቅርንጫፍ"),
            ),
        )
        for name, quantity in bole_goods.items():
            on_hand[(name, "bole")] = Decimal(quantity)
        receive_purchase(
            db,
            owner_ctx,
            PurchaseInput(
                lines=[
                    PurchaseLineInput(
                        variant_id=products["ጤፍ ዱቄት 25 ኪሎ"].default_variant.id,
                        quantity=Decimal("20"),
                        unit_cost=Decimal("2400"),
                    )
                ],
                supplier_id=grain.id,
                transport_cost=Decimal("2000"),
                amount_paid=Decimal("20000"),
                payment_method=PaymentMethod.BANK_TRANSFER,
                due_date_preset="30_days",
                supplier_invoice_ref="INV-4471",
                received_at=utcnow() - timedelta(days=4),
            ),
        )
        on_hand[("ጤፍ ዱቄት 25 ኪሎ", "main")] += Decimal("20")

        customers = []
        for nth, (name, company, limit) in enumerate(CUSTOMERS, start=1):
            customer = Customer(
                tenant_id=tenant.id, name=say(name), company=say(company),
                phone=f"+2519000000{nth:02d}",
                credit_limit=Decimal(limit) if limit else None,
                credit_limit_behaviour="warn" if limit else None,
            )
            db.add(customer)
            customers.append(customer)
        db.flush()
        hana, yonas, selam, meseret, _ = customers

        # Two weeks of sales, by whoever was at the counter.
        now = utcnow()
        sellers = [(owner_ctx, "main"), (cashier, "main"), (cashier, "main"), (manager, "bole")]
        everyday = [row[0] for row in CATALOGUE if row[0] not in KEEP_SHORT]
        methods = [PaymentMethod.CASH] * 6 + [PaymentMethod.TELEBIRR] * 3 + [
            PaymentMethod.CBE_BIRR, PaymentMethod.BANK_TRANSFER]
        first_sales = []
        for days_ago in range(13, -1, -1):
            count = random.randint(5, 9) if days_ago else 8
            for i in range(count):
                ctx, where = random.choice(sellers)
                branch = bole if where == "bole" else main_branch
                lines = []
                for name in random.sample(everyday, random.randint(1, 3)):
                    big = name in {"ውሃ 1 ሊትር", "ፓስታ 500 ግራም", "ደብተር A4", "እስክሪብቶ"}
                    quantity = Decimal(random.randint(3, 24) if big else random.randint(1, 4))
                    floor = Decimal(10) + SET_ASIDE.get((name, where), Decimal(0))
                    if on_hand.get((name, where), Decimal(0)) - quantity < floor:
                        continue
                    on_hand[(name, where)] -= quantity
                    lines.append((products[name], quantity))
                if not lines:
                    continue
                total = sum(Decimal(p.default_variant.selling_price) * q for p, q in lines)
                method = random.choice(methods)
                if not days_ago and i != 3:
                    # Today's counter takes cash, mostly, so the drawer has
                    # something to count; drawn all the same, so the rest of
                    # the shop is what it always was.
                    method = PaymentMethod.CASH
                if days_ago:
                    sold_at = now - timedelta(days=days_ago, hours=random.randint(0, 9),
                                              minutes=random.randint(0, 59))
                else:
                    sold_at = now - timedelta(minutes=12 + 23 * i)
                sale = create_sale(
                    db,
                    ctx,
                    SaleInput(
                        lines=[SaleLineInput(variant_id=p.default_variant.id, quantity=q)
                               for p, q in lines],
                        payments=[PaymentInput(method=method, amount=total)],
                        branch_id=branch.id,
                        sold_at=sold_at,
                    ),
                ).sale
                if days_ago > 8 and where == "main":
                    first_sales.append(sale)
        db.flush()

        # Credit: due later, due today, and one a week overdue.
        def on_credit(customer, name, quantity, paid, due, days_ago, note):
            product = products[name]
            on_hand[(name, "main")] -= Decimal(quantity)
            create_sale(
                db,
                owner_ctx,
                SaleInput(
                    lines=[SaleLineInput(variant_id=product.default_variant.id,
                                         quantity=Decimal(quantity))],
                    payments=[PaymentInput(method=PaymentMethod.CASH, amount=Decimal(paid))]
                    if paid else [],
                    customer_id=customer.id,
                    branch_id=main_branch.id,
                    due_date=due,
                    credit_note=say(note),
                    sold_at=now - timedelta(days=days_ago, hours=2),
                ),
            )

        today = date.today()
        on_credit(selam, "ሲሚንቶ 50 ኪሎ", "30", "10000", today + timedelta(days=21), 3,
                  "ለአያት ሳይት፤ በ21 ቀን ይከፍላሉ።")
        on_credit(yonas, "ፌሮ ብረት 12 ሚሜ", "10", None, today - timedelta(days=6), 20,
                  "ባለፈው ሳምንት መክፈል ነበረባቸው።")
        on_credit(hana, "ጤፍ ዱቄት 25 ኪሎ", "2", "2000", today + timedelta(days=7), 1,
                  "ቀሪውን በሚቀጥለው ሳምንት።")
        on_credit(meseret, "ስኳር 50 ኪሎ", "1", None, today, 5, "ዛሬ ይከፍላሉ።")
        db.flush()
        # Where they pay, on the page of each.  All zeros: people trust what
        # they see in a picture.
        debt_page.set_accounts(db, owner_ctx, [{
            "bank": "telebirr", "account_name": say("አበባ ተክሌ"), "account_number": "0900 00 00 00",
        }])
        db.flush()

        # Two bags that split on the way back from a customer.
        if first_sales:
            sale = first_sales[0]
            line = sale.lines[0]
            create_sale_return(
                db,
                owner_ctx,
                sale.id,
                SaleReturnInput(
                    lines=[ReturnLineInput(sale_line_id=line.id,
                                           quantity=min(Decimal(1), Decimal(line.quantity)),
                                           restock=False)],
                    reason=say("ተቀድዶ ተመለሰ"),
                ),
            )
            db.flush()

        # What the money went on, at each branch.
        for days_ago, category, amount, where, method, paid_to in EXPENSES:
            record_expense(
                db,
                owner_ctx,
                ExpenseInput(
                    category=category,
                    amount=Decimal(amount),
                    spent_on=today - timedelta(days=days_ago),
                    branch_id=(bole if where == "bole" else main_branch).id,
                    payment_method=method,
                    paid_to=say(paid_to),
                ),
            )
        db.flush()

        # What goes with teff flour, as its owner would have it.
        set_picks(
            db, owner_ctx, products["ጤፍ ዱቄት 25 ኪሎ"].id,
            [products[name].id for name in TEFF_GOES_WITH],
        )
        if args.logo:
            set_logo(db, owner_ctx, filename=Path(args.logo).name, content=Path(args.logo).read_bytes())
        db.flush()

        # Bole is short of sugar and asks the main branch.
        main_location = db.execute(
            select(StockLocation).where(StockLocation.branch_id == main_branch.id)
        ).scalar_one()
        request_transfer(
            db,
            manager,
            from_location_id=main_location.id,
            to_location_id=bole_location.id,
            lines=[(products["ስኳር 50 ኪሎ"].default_variant.id, Decimal("5"))],
            note=say("ቦሌ ውስጥ ስኳር አልቋል።"),
        )
        db.flush()

        # The online shop, with customers' price requests.
        store = db.execute(
            select(OnlineStore).where(OnlineStore.tenant_id == tenant.id)
        ).scalar_one()
        store.is_published = True
        store.list_on_marketplace = True
        store.tagline = say("እህል፣ ቅመማ ቅመምና የግንባታ ዕቃዎች በጅምላና በችርቻሮ")
        store.about = say("ከ2001 ዓ.ም ጀምሮ በመርካቶ። በአዲስ አበባ ውስጥ እናደርሳለን።")
        store.telegram_username = "abebashop"
        store.default_terms = say("ዋጋው ለ14 ቀን ያገለግላል። ክፍያ ሲደርስ እናደርሳለን።")
        take_slug(db, store)
        for product in products.values():
            if product.is_published:
                product.on_marketplace = True
        db.flush()

        def ask(name, phone_number, items, place, message):
            return request_quotation(
                db, store, tenant,
                items=[BasketItem(variant_id=products[p].default_variant.id,
                                  quantity=Decimal(q)) for p, q in items],
                contact_name=say(name), contact_phone=phone_number,
                delivery_location=say(place), message=say(message),
            )

        # Paid for: asked, priced, accepted, and a slip sent.
        paid = ask("ቤተልሔም ካሳ", "0900000005", PAID_ORDER,
                   "ሲኤምሲ፣ ሚካኤል አጠገብ", "ነገ ከሰዓት ቢደርስ።")
        send_quotation(db, owner_ctx, paid.id)
        respond_to_quotation(db, paid.share_token, accept=True)
        filename, content_type, content = slip_bytes(args.slip)
        attach_payment_slip(
            db,
            paid.share_token,
            PaymentSlipInput(
                filename=filename, content_type=content_type, content=content,
                amount_claimed=Decimal(paid.total_amount), method="telebirr",
                reference="DL93K2P7QX", paid_on=today, sender_name=say("ቤተልሔም ካሳ"),
                sender_phone="0900000005", note=say("ከፍያለሁ፤ እባክዎ ያድርሱልኝ።"),
            ),
        )
        db.flush()

        # Sent and waiting for the customer.
        offer = create_quotation(
            db,
            owner_ctx,
            QuotationInput(
                customer_name=say("ሰላም ኮንስትራክሽን"),
                customer_phone="+251900000003",
                customer_company=say("ሰላም ኮንስትራክሽን ኃ.የተ.የግ.ማ"),
                delivery_location=say("አያት፣ አዲስ አበባ"),
                lines=[
                    QuotationLineInput(variant_id=products["ሲሚንቶ 50 ኪሎ"].default_variant.id,
                                       quantity=Decimal("200")),
                    QuotationLineInput(variant_id=products["ፌሮ ብረት 12 ሚሜ"].default_variant.id,
                                       quantity=Decimal("50")),
                ],
                delivery_charge=Decimal("3500"),
                terms=say("ዋጋው ለ14 ቀን ያገለግላል። 50% ቅድሚያ ክፍያ።"),
            ),
        )
        send_quotation(db, owner_ctx, offer.id)

        # New this morning: two baskets waiting for a price.
        ask("ዳና ሆቴል", "0900000006",
            [("ውሃ 1 ሊትር", "120"), ("ቡና 1 ኪሎ", "5"), ("ፓስታ 500 ግራም", "30")],
            "ቦሌ መድኃኔዓለም", "ለሆቴላችን በየሳምንቱ እንገዛለን።")
        ask("መሠረት ታደሰ", "0900000004",
            [("ጤፍ ዱቄት 25 ኪሎ", "4"), ("በርበሬ 1 ኪሎ", "5"), ("የሱፍ ዘይት 5 ሊትር", "2")],
            "ቦሌ፣ ኤድና ሞል አጠገብ", "ቅዳሜ ጠዋት ቢደርስ ደስ ይለኛል።")
        db.flush()

        phone_key = None
        if args.payment_check:
            phone_key = watch_the_money(db, owner_ctx, cashier, main_branch, products)

        db.commit()
        print(json.dumps({
            "shop": tenant.name,
            "phone": owner.phone,
            "password": PASSWORD,
            **({"phone_key": phone_key} if phone_key else {}),
        }, ensure_ascii=False))


if __name__ == "__main__":
    main()
