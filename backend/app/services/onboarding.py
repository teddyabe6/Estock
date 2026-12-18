"""Registration and first-run setup (PRD 6).

Registering creates the tenant, its role bundles, the owner membership, a
default branch with a stock location, a storefront record and a trial
subscription — so the first product or sale needs no further configuration.
"""

from __future__ import annotations

import hmac
import logging
import re
import secrets
import uuid
from dataclasses import dataclass
from datetime import timedelta

from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.audit import AuditAction, record_audit
from app.core.clock import local_today
from app.core.config import settings
from app.core.db import utcnow
from app.core.errors import ConflictError, NotFoundError, PermissionDenied, ValidationError
from app.core.permissions import (
    DEFAULT_ROLE_PERMISSIONS,
    ROLE_DESCRIPTIONS,
    Permission,
    RoleName,
)
from app.core.phone import normalise_et_phone
from app.core.security import generate_share_token, hash_password, verify_password
from app.core.tenancy import AuthContext, build_auth_context, tenant_query
from app.models.access import (
    BranchAssignment,
    MembershipStatus,
    Role,
    RolePermission,
    TenantMembership,
    User,
)
from app.models.catalogue import Category, Product
from app.models.commerce import OnlineStore
from app.models.contacts import Customer
from app.models.organisation import Branch, LocationKind, StockLocation
from app.models.platform import (
    Subscription,
    SubscriptionStatus,
    Tenant,
    TenantStatus,
)
from app.services.subscription import check_limit

DEFAULT_BRANCH_NAME = "Main Branch"
#: The first branch of a business that registered in Amharic.
DEFAULT_BRANCH_NAMES = {"am": "ዋና ቅርንጫፍ"}
DEFAULT_TIMEZONE = "Africa/Addis_Ababa"

#: The product groups every new shop starts with, in the language it signed
#: up in, so the first product has somewhere to go.  A start, not a rule:
#: each can be renamed or removed, and more added.  No "Other": a product in
#: no group is that already.
STARTER_CATEGORIES = {
    "en": (
        "Food and grains",
        "Drinks",
        "Cleaning and hygiene",
        "Household goods",
        "Clothes and shoes",
        "Electronics",
        "Stationery",
        "Building materials",
    ),
    "am": (
        "ምግብና እህል",
        "መጠጦች",
        "የንጽሕና ዕቃዎች",
        "የቤት ዕቃዎች",
        "ልብስና ጫማ",
        "ኤሌክትሮኒክስ",
        "የጽሕፈት መሣሪያ",
        "የግንባታ ዕቃዎች",
    ),
}
#: The customer every new shop starts with: somebody who buys and goes.
#: Also an example of a customer, so the list is not empty on day one.
WALK_IN_CUSTOMER_NAMES = {"en": "Walk-in customer", "am": "አላፊ ደንበኛ"}
SLUG_RE = re.compile(r"[^a-z0-9]+")

logger = logging.getLogger(__name__)


def slugify(value: str) -> str:
    slug = SLUG_RE.sub("-", value.strip().lower()).strip("-")
    return slug or "shop"


def unique_slug(db: Session, model: type, column, base: str) -> str:
    slug = base
    suffix = 1
    while db.execute(select(model).where(column == slug)).first() is not None:
        suffix += 1
        slug = f"{base}-{suffix}"
        if suffix > 50:
            slug = f"{base}-{generate_share_token(4)}"
            break
    return slug


@dataclass(slots=True)
class RegistrationResult:
    tenant: Tenant
    user: User
    membership: TenantMembership
    branch: Branch
    location: StockLocation


def seed_roles(db: Session, tenant_id: uuid.UUID) -> dict[RoleName, Role]:
    """Create the four default role bundles for a new business (PRD 5.1)."""
    roles: dict[RoleName, Role] = {}
    for role_name, permissions in DEFAULT_ROLE_PERMISSIONS.items():
        role = Role(
            tenant_id=tenant_id,
            name=role_name.value,
            label=role_name.value.replace("_", " ").title(),
            description=ROLE_DESCRIPTIONS[role_name],
            is_system=True,
        )
        db.add(role)
        db.flush()
        for permission in sorted(permissions, key=str):
            db.add(RolePermission(role_id=role.id, permission=permission))
        roles[role_name] = role
    db.flush()
    return roles


def register_business(
    db: Session,
    *,
    business_name: str,
    full_name: str,
    email: str | None,
    password: str,
    phone: str | None = None,
    branch_name: str | None = None,
    locale: str = "en",
    trial_days: int | None = None,
    starter_categories: bool = True,
    phone_verified: bool = False,
) -> RegistrationResult:
    """Register with an email, a phone number, or both: either signs in.

    The shop starts with a few product groups and a walk-in customer, in
    the language it signed up in (``starter_categories=False`` leaves the
    groups out, for a shop that brings its own).
    """
    email = email.strip().lower() if email else None
    phone = normalise_et_phone(phone)
    if not business_name.strip():
        raise ValidationError("Business name is required")
    if not email and not phone:
        raise ValidationError("Give a phone number or an email to sign in with")
    if email and db.execute(select(User).where(User.email == email)).scalar_one_or_none():
        raise ConflictError("An account with this email already exists")
    if phone and db.execute(select(User).where(User.phone == phone)).scalar_one_or_none():
        raise ConflictError("An account with this phone number already exists")

    tenant = Tenant(
        name=business_name.strip(),
        slug=unique_slug(db, Tenant, Tenant.slug, slugify(business_name)),
        status=TenantStatus.TRIAL,
        phone=phone,
        email=email,
        currency=settings.default_currency,
        locale=locale,
        timezone=DEFAULT_TIMEZONE,
    )
    db.add(tenant)
    db.flush()

    roles = seed_roles(db, tenant.id)

    user = User(
        email=email,
        full_name=full_name.strip(),
        phone=phone,
        password_hash=hash_password(password),
        locale=locale,
        is_active=True,
        phone_verified_at=utcnow() if phone and phone_verified else None,
    )
    db.add(user)
    db.flush()

    membership = TenantMembership(
        tenant_id=tenant.id,
        user_id=user.id,
        role_id=roles[RoleName.OWNER].id,
        status=MembershipStatus.ACTIVE,
        has_all_branches=True,
        accepted_at=utcnow(),
    )
    db.add(membership)

    branch = Branch(
        tenant_id=tenant.id,
        name=(branch_name or DEFAULT_BRANCH_NAMES.get(locale, DEFAULT_BRANCH_NAME)).strip(),
        is_default=True,
        is_active=True,
        phone=phone,
    )
    db.add(branch)
    db.flush()

    location = StockLocation(
        tenant_id=tenant.id,
        branch_id=branch.id,
        name=branch.name,
        kind=LocationKind.SHOP,
        is_default=True,
    )
    db.add(location)

    db.add(
        OnlineStore(
            tenant_id=tenant.id,
            slug=unique_slug(db, OnlineStore, OnlineStore.slug, tenant.slug),
            display_name=tenant.name,
            contact_phone=phone,
            contact_email=email,
            # Open from the start: customers can find the shop online as soon
            # as it has something to show, with no switch to find first.
            is_published=True,
        )
    )

    language = locale if locale in STARTER_CATEGORIES else "en"
    if starter_categories:
        for name in STARTER_CATEGORIES[language]:
            db.add(Category(tenant_id=tenant.id, name=name))
    db.add(
        Customer(
            tenant_id=tenant.id,
            name=WALK_IN_CUSTOMER_NAMES[language],
            is_walk_in=True,
        )
    )

    days = trial_days if trial_days is not None else settings.default_trial_days
    today = local_today(tenant.timezone)
    db.add(
        Subscription(
            tenant_id=tenant.id,
            status=SubscriptionStatus.TRIALING,
            trial_started_on=today,
            trial_ends_on=today + timedelta(days=days),
            current_period_ends_on=today + timedelta(days=days),
        )
    )

    record_audit(
        db,
        action=AuditAction.TENANT_REGISTERED,
        tenant_id=tenant.id,
        actor_user_id=user.id,
        actor_label=user.email or user.phone,
        entity_type="tenant",
        entity_id=tenant.id,
        summary=f"Registered {tenant.name} with a {days}-day trial",
    )
    db.flush()
    return RegistrationResult(
        tenant=tenant, user=user, membership=membership, branch=branch, location=location
    )


@dataclass(slots=True)
class SetupStep:
    key: str
    label: str
    done: bool
    action_url: str | None = None

    def as_dict(self) -> dict:
        """The step for a client, with why it is worth doing (SETUP_WHY)."""
        return {
            "key": self.key,
            "label": self.label,
            "why": SETUP_WHY.get(self.key, ""),
            "done": self.done,
            "action_url": self.action_url,
        }


#: Why each first step matters, said the way a shopkeeper would say it.
SETUP_WHY = {
    "business_profile": "Your phone and address go on your receipts, so customers can find you.",
    "first_product": "Suqe needs to know what you sell before it can sell it or count it.",
    "first_customer": "Save the people who buy on credit, so you know who owes you.",
    "pricing_rule": "Say how much you add to the cost, and prices are worked out for you.",
    "first_sale": "Each sale takes goods off your stock and counts the money.",
    "invite_staff": "Each worker signs in as themselves, so you see who sold what.",
    "add_branch": "Another shop or store? Each branch keeps its own stock.",
    "publish_online": "Customers can see your goods online and ask you for a price.",
}


def setup_progress(db: Session, ctx: AuthContext) -> list[SetupStep]:
    """The home-screen checklist of next recommended actions (PRD 6)."""
    product_count = db.execute(
        select(func.count()).select_from(Product).where(Product.tenant_id == ctx.tenant_id)
    ).scalar_one()
    branch_count = db.execute(
        select(func.count()).select_from(Branch).where(Branch.tenant_id == ctx.tenant_id)
    ).scalar_one()
    staff_count = db.execute(
        select(func.count())
        .select_from(TenantMembership)
        .where(TenantMembership.tenant_id == ctx.tenant_id)
    ).scalar_one()
    from app.models.sales import Sale

    sale_count = db.execute(
        select(func.count()).select_from(Sale).where(Sale.tenant_id == ctx.tenant_id)
    ).scalar_one()
    # The walk-in customer came with the shop; it is not one the owner added.
    customer_count = db.execute(
        select(func.count())
        .select_from(Customer)
        .where(Customer.tenant_id == ctx.tenant_id, Customer.is_walk_in.is_(False))
    ).scalar_one()
    store = db.execute(tenant_query(OnlineStore, ctx.tenant_id)).scalars().first()
    published_count = db.execute(
        select(func.count())
        .select_from(Product)
        .where(Product.tenant_id == ctx.tenant_id, Product.is_published.is_(True))
    ).scalar_one()

    # Links are routes in the web app; keep them in step with web/src/app.
    return [
        SetupStep(
            "business_profile",
            "Complete your business details",
            bool(ctx.tenant.phone and ctx.tenant.address),
            "/settings#business",
        ),
        SetupStep("first_product", "Add or import your products", product_count > 0, "/products?add=1"),
        SetupStep("first_customer", "Add your customers", customer_count > 0, "/contacts?add=1"),
        SetupStep("pricing_rule", "Set a default pricing rule", _has_pricing_rule(db, ctx), "/settings#pricing"),
        SetupStep("first_sale", "Record your first sale", sale_count > 0, "/sales/new"),
        SetupStep("invite_staff", "Invite your team", staff_count > 1, "/settings#team"),
        SetupStep("add_branch", "Add another branch", branch_count > 1, "/settings#branches"),
        SetupStep(
            "publish_online",
            "Publish a product to your online shop",
            bool(store and store.is_published and published_count > 0),
            "/shop",
        ),
    ]


def _has_pricing_rule(db: Session, ctx: AuthContext) -> bool:
    from app.models.catalogue import PricingRule

    return (
        db.execute(
            select(func.count())
            .select_from(PricingRule)
            .where(PricingRule.tenant_id == ctx.tenant_id, PricingRule.is_active.is_(True))
        ).scalar_one()
        > 0
    )


def load_auth_context(
    db: Session, user: User, tenant_id: uuid.UUID, *, support: bool = False
) -> AuthContext:
    """Build the request's authorisation context, or refuse if not a member."""
    from app.core.errors import PermissionDenied

    membership = db.execute(
        select(TenantMembership).where(
            TenantMembership.tenant_id == tenant_id,
            TenantMembership.user_id == user.id,
            TenantMembership.status == MembershipStatus.ACTIVE,
        )
    ).scalar_one_or_none()
    if membership is None:
        raise PermissionDenied("You do not have access to this business")
    tenant = db.get(Tenant, tenant_id)
    if tenant is None:
        raise PermissionDenied("You do not have access to this business")
    return build_auth_context(user, tenant, membership, support=support)


def invite_user(
    db: Session,
    ctx: AuthContext,
    *,
    email: str | None = None,
    phone: str | None = None,
    full_name: str,
    role_name: str,
    branch_ids: list[uuid.UUID] | None = None,
    all_branches: bool = False,
) -> TenantMembership:
    """Invite a staff member to this business (PRD 6).

    By email, phone number, or both.  Either way the invitation carries a
    short code for the inviter to hand over in person: somebody with no
    email joins in the app with their phone number and that code.
    """
    ctx.require(Permission.USER_MANAGE)
    # Checked before the invitation is written, because an outstanding
    # invitation holds a seat on the plan.
    check_limit(db, ctx.tenant_id, "users")
    email = email.strip().lower() if email else None
    phone = normalise_et_phone(phone)
    if not email and not phone:
        raise ValidationError("Give their phone number or email")
    role = db.execute(
        tenant_query(Role, ctx.tenant_id).where(Role.name == role_name)
    ).scalar_one_or_none()
    if role is None:
        raise ValidationError(f"Unknown role '{role_name}'")

    by_email = (
        db.execute(select(User).where(User.email == email)).scalar_one_or_none()
        if email
        else None
    )
    by_phone = (
        db.execute(select(User).where(User.phone == phone)).scalar_one_or_none()
        if phone
        else None
    )
    if by_email and by_phone and by_email.id != by_phone.id:
        raise ConflictError("That phone number and that email belong to two different people")
    user = by_email or by_phone
    if user is None:
        user = User(email=email, phone=phone, full_name=full_name.strip(), is_active=True)
        db.add(user)
        db.flush()
    elif phone and not user.phone and user.password_hash is None:
        # Only while nobody has claimed the account.  An account somebody
        # already signs in to keeps its own details: a number added here
        # would be one its owner never gave, and support finds an owner by
        # the number on the account.
        user.phone = phone

    existing = db.execute(
        tenant_query(TenantMembership, ctx.tenant_id).where(
            TenantMembership.user_id == user.id
        )
    ).scalar_one_or_none()
    if existing is not None:
        raise ConflictError("This person is already part of the business")

    membership = TenantMembership(
        tenant_id=ctx.tenant_id,
        user_id=user.id,
        role_id=role.id,
        status=MembershipStatus.INVITED,
        has_all_branches=all_branches,
        invited_at=utcnow(),
        invitation_token=generate_share_token(),
        invited_name=full_name.strip(),
        invited_email=email,
        invited_phone=phone,
    )
    _issue_code(membership, CODE_TO_JOIN)
    db.add(membership)
    db.flush()

    for branch_id in branch_ids or []:
        branch = db.execute(
            tenant_query(Branch, ctx.tenant_id).where(Branch.id == branch_id)
        ).scalar_one_or_none()
        if branch is None:
            raise ValidationError("Branch not found")
        db.add(BranchAssignment(membership_id=membership.id, branch_id=branch.id))

    record_audit(
        db,
        action=AuditAction.USER_INVITED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="tenant_membership",
        entity_id=membership.id,
        summary=f"Invited {email or phone} as {role_name}",
    )
    db.flush()

    if email:
        from app.services.notifications import send_email

        send_email(
            to=email,
            subject=f"You have been invited to {ctx.tenant.name} on Suqe",
            body=(
                f"Hello {full_name.strip()},\n\n{ctx.user.full_name} has invited you to work in "
                f"{ctx.tenant.name} as {role.label}. Open this link to accept:\n\n"
                f"{invitation_link(membership)}\n"
            ),
        )
    return membership


# --------------------------------------------------------------------------- #
# Access codes: joining, and a new password, without an email
# --------------------------------------------------------------------------- #

CODE_TO_JOIN = "join"
CODE_TO_RESET = "reset"
#: How long each kind of code stays good: a new worker may start next week,
#: but a forgotten password is sorted out the same day.
CODE_LIFETIME = {CODE_TO_JOIN: timedelta(days=7), CODE_TO_RESET: timedelta(days=1)}
#: Wrong tries before a code stops working and the owner must give a new one.
#: Six digits and five tries leave a guesser one chance in two hundred thousand.
CODE_TRIES = 5


def _issue_code(membership: TenantMembership, purpose: str) -> None:
    membership.access_code = f"{secrets.randbelow(10**6):06d}"
    membership.access_code_purpose = purpose
    membership.access_code_expires_at = utcnow() + CODE_LIFETIME[purpose]
    membership.access_code_attempts = 0


def _void_code(membership: TenantMembership) -> None:
    membership.access_code = None
    membership.access_code_purpose = None
    membership.access_code_expires_at = None
    membership.access_code_attempts = 0


def live_access_code(membership: TenantMembership) -> str | None:
    """The membership's code while it can still be used, else None."""
    expires = membership.access_code_expires_at
    if not membership.access_code or expires is None or expires <= utcnow():
        return None
    return membership.access_code


def issue_access_code(
    db: Session, ctx: AuthContext, membership: TenantMembership
) -> TenantMembership:
    """A new code for a team member, for the owner to hand over.

    For an invitation not yet taken up, a fresh code to join.  For somebody
    already working here, a code to choose a new password — the way a
    worker with no email gets back in after forgetting it.  Never for an
    owner, for oneself, or for somebody who also works in another business:
    a code from this shop must not open an account used somewhere else.
    """
    ctx.require(Permission.USER_MANAGE)
    if membership.status == MembershipStatus.DISABLED:
        raise ValidationError("Turn this person's access back on first")
    if membership.status == MembershipStatus.INVITED:
        _issue_code(membership, CODE_TO_JOIN)
    else:
        if membership.user_id == ctx.user_id:
            raise ValidationError("You cannot give yourself a code")
        if membership.role.is_owner_role:
            raise PermissionDenied("An owner's password cannot be reset with a code")
        elsewhere = db.execute(
            select(func.count())
            .select_from(TenantMembership)
            .where(
                TenantMembership.user_id == membership.user_id,
                TenantMembership.tenant_id != membership.tenant_id,
                TenantMembership.status != MembershipStatus.DISABLED,
            )
        ).scalar_one()
        if elsewhere:
            raise PermissionDenied(
                "This person also works in another business, so only they can change "
                "their password"
            )
        if not membership.user.phone:
            raise ValidationError("Add their phone number first: the code works with it")
        _issue_code(membership, CODE_TO_RESET)

    record_audit(
        db,
        action=AuditAction.ACCESS_CODE_ISSUED,
        tenant_id=ctx.tenant_id,
        actor_user_id=ctx.user_id,
        entity_type="tenant_membership",
        entity_id=membership.id,
        summary=f"Gave {membership.user.full_name} a code to {membership.access_code_purpose}",
    )
    db.flush()
    return membership


def support_reset_code(
    db: Session,
    *,
    tenant_id: uuid.UUID,
    phone: str,
    reason: str,
    admin_id: uuid.UUID,
    admin_label: str,
) -> TenantMembership:
    """A code for an owner who forgot their password and has no email.

    Nobody inside a business may reset an owner, and there is no text
    message to send, so this is the owner's way back in: they call Suqe
    support, who check it is them and read them the code.  Only for an
    active owner of this business, found by the phone number they sign in
    with; the reason is kept in the business's audit log, and the code
    works for one day.
    """
    number = normalise_et_phone(phone)
    user = (
        db.execute(select(User).where(User.phone == number)).scalar_one_or_none()
        if number
        else None
    )
    membership = (
        db.execute(
            select(TenantMembership).where(
                TenantMembership.tenant_id == tenant_id,
                TenantMembership.user_id == user.id,
                TenantMembership.status == MembershipStatus.ACTIVE,
            )
        ).scalar_one_or_none()
        if user is not None
        else None
    )
    if membership is None or not membership.role.is_owner_role:
        raise NotFoundError("No owner of this business signs in with that phone number")
    _issue_code(membership, CODE_TO_RESET)
    record_audit(
        db,
        action=AuditAction.ACCESS_CODE_ISSUED,
        tenant_id=tenant_id,
        actor_platform_admin_id=admin_id,
        actor_label=admin_label,
        entity_type="tenant_membership",
        entity_id=membership.id,
        summary=f"Suqe support gave {membership.user.full_name} a code to reset their password",
        payload={"reason": reason},
    )
    db.flush()
    return membership


class WrongAccessCode(ValidationError):
    """Raised after the wrong try has been counted; the caller keeps the count."""

    code = "access_code_invalid"


def redeem_access_code(
    db: Session,
    *,
    phone: str,
    code: str,
    password: str,
    full_name: str | None = None,
) -> TenantMembership:
    """Join a business, or choose a new password, with a code from its owner.

    The same answer for an unknown number as for a wrong code, so the form
    never says which numbers have accounts.  A wrong try counts against
    every live code on that number, and the caller must keep that count
    even though this raises.
    """
    wrong = WrongAccessCode(
        "That code is not right, or it has run out. Ask the shop owner for a new one."
    )
    number = normalise_et_phone(phone)
    user = (
        db.execute(select(User).where(User.phone == number)).scalar_one_or_none()
        if number
        else None
    )
    if user is None or not user.is_active:
        raise wrong

    live = [
        m
        for m in user.memberships
        if live_access_code(m) and m.status != MembershipStatus.DISABLED
    ]
    typed = code.strip()
    match = next((m for m in live if hmac.compare_digest(m.access_code, typed)), None)
    if match is None:
        for membership in live:
            membership.access_code_attempts += 1
            if membership.access_code_attempts >= CODE_TRIES:
                _void_code(membership)
        db.flush()
        raise wrong

    now = utcnow()
    if match.access_code_purpose == CODE_TO_JOIN:
        if user.password_hash is None:
            user.password_hash = hash_password(password)
            if full_name and full_name.strip():
                user.full_name = full_name.strip()
        elif not verify_password(password, user.password_hash):
            # Joining a second business is not a way to replace a password.
            raise ValidationError(
                "This phone number already has a password. Type that password to join."
            )
        match.status = MembershipStatus.ACTIVE
        match.accepted_at = now
        match.invitation_token = None
    else:
        user.password_hash = hash_password(password)
        user.password_reset_token = None
        user.password_reset_expires_at = None
    _void_code(match)
    user.last_login_at = now
    db.flush()
    return match


def invitation_link(membership: TenantMembership) -> str | None:
    """The accept link for a pending invitation, or None once it has been used.

    Shown to the inviter as well as emailed, because a shop without an email
    provider configured still needs a way to hand the link over (PRD 6).
    """
    if membership.status != MembershipStatus.INVITED or not membership.invitation_token:
        return None
    return f"{settings.public_base_url}/accept-invitation?token={membership.invitation_token}"


class AccountPasswordNeeded(ValidationError):
    """The invitation is for somebody who already has a password, and it was not typed."""

    code = "account_password_needed"


def _pending_invitation(db: Session, token: str) -> TenantMembership | None:
    membership = db.execute(
        select(TenantMembership).where(TenantMembership.invitation_token == token)
    ).scalar_one_or_none()
    if membership is None or membership.status != MembershipStatus.INVITED:
        return None
    return membership


def invited_account_id(db: Session, token: str) -> uuid.UUID | None:
    """Whose account a pending invitation is for; None once the link is dead.

    For counting tries per account: many invitations to one person must not
    be many chances at that person's password.
    """
    membership = _pending_invitation(db, token)
    return membership.user_id if membership else None


def accept_invitation(
    db: Session, *, token: str, password: str | None = None, full_name: str | None = None
) -> TenantMembership:
    """Activate an invited membership.

    An account that has never signed in takes its password from the
    invitation.  An account that already has one must type it: the link is
    seen by whoever sent the invitation, and anybody can invite any email or
    phone number, so the link alone must never open an account that is
    already somebody's.  Nor is it a way to replace a password.
    """
    membership = _pending_invitation(db, token)
    if membership is None:
        raise ValidationError("This invitation is no longer valid")

    user = membership.user
    if user.password_hash is None:
        if not password:
            raise ValidationError("Choose a password to finish setting up your account")
        user.password_hash = hash_password(password)
        if full_name:
            user.full_name = full_name.strip()
        user.email_verified_at = user.email_verified_at or utcnow()
    elif not password or not verify_password(password, user.password_hash):
        raise AccountPasswordNeeded(
            "This account already has a password. Type that password to join."
        )
    membership.status = MembershipStatus.ACTIVE
    membership.accepted_at = utcnow()
    membership.invitation_token = None
    _void_code(membership)
    db.flush()
    return membership


# --------------------------------------------------------------------------- #
# Account recovery (PRD 20)
# --------------------------------------------------------------------------- #


def request_password_reset(db: Session, *, email: str) -> User | None:
    """Issue a single-use reset token and hand it to the email transport.

    Returns the user when one exists; the API answers the same way either way
    so the endpoint never confirms whether an address is registered.
    """
    from app.services.notifications import send_email

    email = email.strip().lower()
    user = db.execute(select(User).where(User.email == email)).scalar_one_or_none()
    if user is None or not user.is_active:
        return None

    user.password_reset_token = generate_share_token(32)
    user.password_reset_expires_at = utcnow() + timedelta(
        minutes=settings.password_reset_ttl_minutes
    )
    db.flush()

    link = f"{settings.public_base_url}/reset-password?token={user.password_reset_token}"
    send_email(
        to=user.email,
        subject="Reset your Suqe password",
        body=(
            f"Hello {user.full_name},\n\nUse this link to choose a new password. It works "
            f"once and expires in {settings.password_reset_ttl_minutes} minutes.\n\n{link}\n\n"
            "If you did not ask for this, you can ignore it; your password is unchanged."
        ),
    )
    return user


def reset_password(db: Session, *, token: str, password: str) -> User:
    user = db.execute(
        select(User).where(User.password_reset_token == token)
    ).scalar_one_or_none()
    if (
        user is None
        or user.password_reset_expires_at is None
        or user.password_reset_expires_at < utcnow()
    ):
        raise ValidationError("This reset link is no longer valid. Request a new one.")

    user.password_hash = hash_password(password)
    user.password_reset_token = None
    user.password_reset_expires_at = None
    user.email_verified_at = user.email_verified_at or utcnow()
    db.flush()
    logger.info("password_reset user_id=%s", user.id)
    return user


def can_reset_by_phone(user: User | None) -> bool:
    """Whether a code sent to this account's phone may choose its new password.

    Only an account somebody can sign in to: active, with a password.
    Somebody invited who has not joined yet joins with the owner's code.
    """
    return user is not None and user.is_active and bool(user.password_hash)


def reset_password_by_phone(db: Session, *, phone: str, password: str) -> User:
    """Set a new password for the account on ``phone``, its SMS code checked.

    Every session the account had ends with the old password, since each
    carries a fingerprint of it (``api.v1.routers.auth.session_token``).
    """
    user = db.execute(select(User).where(User.phone == phone)).scalar_one_or_none()
    if user is not None and not user.is_active:
        raise ValidationError("This account has been disabled")
    if not can_reset_by_phone(user):
        raise ValidationError("This phone number has no account to reset")
    user.password_hash = hash_password(password)
    user.password_reset_token = None
    user.password_reset_expires_at = None
    # Typing the code back proved the phone is in their hand.
    user.phone_verified_at = user.phone_verified_at or utcnow()
    db.flush()
    logger.info("password_reset_by_sms user_id=%s", user.id)
    return user
