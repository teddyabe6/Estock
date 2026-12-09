"""A shop's own logo, on the proformas it sends (PRD 14).

The logo is public: a customer opens a proforma from a link, with no account,
so the picture is served the way product photos are — by an unguessable id,
and only because it is flagged public.

What kind of picture it is comes from the file itself, not from what the
uploader said: a phone often sends no type at all, and a file that only
claims to be a picture must not be served as one.
"""

from __future__ import annotations

import uuid

from sqlalchemy.orm import Session

from app.core.config import settings
from app.core.errors import ValidationError
from app.core.permissions import Permission
from app.core.tenancy import AuthContext
from app.models.platform import Tenant
from app.models.system import FileAsset
from app.services.storage import (
    ALLOWED_IMAGE_TYPES,
    get_storage,
    public_file_url,
    safe_filename,
    validate_upload,
)

#: Small enough to open quickly on a phone on mobile data.  Both apps shrink
#: a picture before sending it, so a shop rarely meets this.
MAX_LOGO_BYTES = 2 * 1024 * 1024


def picture_type(content: bytes) -> str | None:
    """PNG, JPEG or WebP, by the first bytes of the file; None for anything else."""
    if content.startswith(b"\x89PNG\r\n\x1a\n"):
        return "image/png"
    if content.startswith(b"\xff\xd8\xff"):
        return "image/jpeg"
    if content[:4] == b"RIFF" and content[8:12] == b"WEBP":
        return "image/webp"
    return None


def logo_url(tenant: Tenant | None) -> str | None:
    if tenant is None or tenant.logo_asset_id is None:
        return None
    return public_file_url(tenant.logo_asset_id)


def set_logo(
    db: Session, ctx: AuthContext, *, filename: str, content: bytes
) -> Tenant:
    """Make ``content`` the shop's logo, in place of any it had."""
    ctx.require(Permission.BUSINESS_MANAGE)
    if len(content) > MAX_LOGO_BYTES:
        raise ValidationError("The logo must be smaller than 2MB. Use a smaller picture.")
    content_type = picture_type(content)
    if content_type is None:
        if not content:
            raise ValidationError("The uploaded file is empty")
        raise ValidationError("That file is not a picture. Use a PNG, JPEG or WebP picture.")
    checksum = validate_upload(
        filename=filename,
        content_type=content_type,
        content=content,
        allowed_types=ALLOWED_IMAGE_TYPES,
    )
    key = get_storage().save(ctx.tenant_id, filename, content)
    asset = FileAsset(
        tenant_id=ctx.tenant_id,
        filename=safe_filename(filename),
        content_type=content_type,
        size_bytes=len(content),
        storage_backend=settings.storage_backend,
        storage_key=key,
        checksum_sha256=checksum,
        uploaded_by_id=ctx.user_id,
        is_public=True,
    )
    db.add(asset)
    db.flush()

    tenant = ctx.tenant
    previous = tenant.logo_asset_id
    tenant.logo_asset_id = asset.id
    db.flush()
    if previous is not None:
        _discard(db, ctx.tenant_id, previous)
    return tenant


def remove_logo(db: Session, ctx: AuthContext) -> Tenant:
    ctx.require(Permission.BUSINESS_MANAGE)
    tenant = ctx.tenant
    previous = tenant.logo_asset_id
    tenant.logo_asset_id = None
    db.flush()
    if previous is not None:
        _discard(db, ctx.tenant_id, previous)
    return tenant


def _discard(db: Session, tenant_id: uuid.UUID, asset_id: uuid.UUID) -> None:
    """The old picture goes with the link to it: nothing keeps serving it."""
    asset = db.get(FileAsset, asset_id)
    if asset is None or asset.tenant_id != tenant_id:
        return
    get_storage().delete(asset.storage_key)
    db.delete(asset)
    db.flush()
