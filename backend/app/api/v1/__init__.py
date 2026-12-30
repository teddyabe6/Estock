"""API v1 router aggregation."""

from fastapi import APIRouter, Depends

from app.api.v1.routers import (
    app_release,
    auth,
    business,
    contacts,
    credit,
    debt_pages,
    evening_message,
    expenses,
    imports,
    market,
    notifications,
    payment_check,
    platform_admin,
    prices,
    products,
    public,
    purchases,
    reports,
    sales,
    shop,
    spot_check,
    stock,
)
from app.core.app_version import require_supported_app

api_router = APIRouter()
# The one place every version of the phone app may ask, so that an app told
# to update can still learn where from.
api_router.include_router(app_release.router)

# Everything else refuses a phone app the platform console says must update.
_checked = [Depends(require_supported_app)]
for module in (
    auth,
    business,
    products,
    prices,
    stock,
    spot_check,
    sales,
    purchases,
    expenses,
    contacts,
    credit,
    debt_pages,
    payment_check,
    evening_message,
    shop,
    reports,
    imports,
    notifications,
    public,
    market,
    platform_admin,
):
    api_router.include_router(module.router, dependencies=_checked)

__all__ = ["api_router"]
