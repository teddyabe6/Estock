"""SQLAlchemy models.

Importing this package registers every mapper, which Alembic autogeneration and
``Base.metadata.create_all`` both rely on.
"""

from app.models.access import (  # noqa: F401
    BranchAssignment,
    PhoneVerification,
    Role,
    RolePermission,
    TenantMembership,
    User,
    UserPermissionGrant,
)
from app.models.cash import CashCount  # noqa: F401
from app.models.catalogue import (  # noqa: F401
    Category,
    PriceChange,
    PriceRaise,
    PriceRaiseLine,
    PricingBasis,
    PricingRule,
    Product,
    ProductPack,
    ProductRelation,
    ProductVariant,
    RaiseScope,
)
from app.models.commerce import (  # noqa: F401
    CustomerEnquiry,
    EnquiryStatus,
    MarketplaceRequest,
    MarketplaceRequestStatus,
    OnlineStore,
    PaymentSlip,
    PaymentSlipStatus,
    Quotation,
    QuotationLine,
    QuotationStatus,
)
from app.models.contacts import Customer, Supplier  # noqa: F401
from app.models.credit import (  # noqa: F401
    CreditKind,
    CreditStatus,
    CreditTransaction,
    FollowUpActivity,
    Reminder,
    ReminderChannel,
    ReminderKind,
    ReminderStatus,
)
from app.models.evening import EveningReader, TelegramBot  # noqa: F401
from app.models.expenses import Expense, ExpenseCategory, ExpenseStatus  # noqa: F401
from app.models.inventory import (  # noqa: F401
    MovementReason,
    StockBalance,
    StockCount,
    StockCountLine,
    StockMovement,
    StockTransfer,
    StockTransferLine,
    TransferStatus,
)
from app.models.organisation import Branch, StockLocation  # noqa: F401
from app.models.payment_check import (  # noqa: F401
    ClaimState,
    MatchedHow,
    MoneyArrival,
    PaymentClaim,
    PaymentPhone,
)
from app.models.platform import (  # noqa: F401
    AppVersionPolicy,
    AuditEvent,
    BillingSettings,
    FeatureFlag,
    PlatformAdmin,
    PlatformProfile,
    Subscription,
    SubscriptionInvoice,
    SubscriptionInvoiceStatus,
    SubscriptionPayment,
    SubscriptionPlan,
    SubscriptionSlip,
    SubscriptionSlipStatus,
    SubscriptionStatus,
    Tenant,
    TenantStatus,
)
from app.models.purchasing import Purchase, PurchaseLine, PurchaseStatus  # noqa: F401
from app.models.sales import (  # noqa: F401
    Payment,
    PaymentDirection,
    PaymentMethod,
    RefundMethod,
    Sale,
    SaleLine,
    SaleReturn,
    SaleReturnLine,
    SaleStatus,
)
from app.models.sequences import DocumentSequence  # noqa: F401
from app.models.spot_check import SpotCheck, SpotCheckItem  # noqa: F401
from app.models.system import (  # noqa: F401
    FileAsset,
    ImportJob,
    ImportJobStatus,
    ImportRowError,
    Notification,
)

__all__ = [name for name in dir() if not name.startswith("_")]
