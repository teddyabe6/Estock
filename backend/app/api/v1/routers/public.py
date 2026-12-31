"""Unauthenticated storefront and proforma share links (PRD 13, 14).

Nothing here reads across tenants: every lookup starts from a published store
slug, an unguessable share token, or the unguessable id of a public file.
"""

from __future__ import annotations

import uuid
from datetime import date
from decimal import Decimal

from fastapi import (
    APIRouter,
    Depends,
    File,
    Form,
    Query,
    Request,
    Response,
    UploadFile,
    status,
)
from fastapi.responses import RedirectResponse

from app.core.clock import local_today
from app.core.db import utcnow
from app.core.deps import DbSession, Language, client_ip, limit_public_requests
from app.core.errors import NotFoundError, ValidationError
from app.core.language import say
from app.core.phone import telegram_or_none
from app.models.commerce import PaymentSlipStatus, QuotationStatus
from app.models.platform import Tenant
from app.models.system import FileAsset
from app.schemas.operations import EnquiryIn, EnquiryOut, ProformaRequestIn, SaidPaidIn
from app.services import debt_page
from app.services.branding import logo_url
from app.services.commerce import (
    SORT_ORDERS,
    BasketItem,
    PaymentSlipInput,
    attach_payment_slip,
    get_public_product,
    get_public_store,
    get_quotation_by_token,
    list_public_products,
    payment_slip_as_dict,
    public_categories,
    public_price_range,
    public_related,
    quotation_status_for,
    request_quotation,
    respond_to_quotation,
    share_links,
    store_for_tenant,
    submit_enquiry,
)
from app.services.platform_profile import tax_notice
from app.services.storage import get_storage, read_upload

router = APIRouter(prefix="/public", tags=["public storefront"])


@router.get("/shops/{slug}")
def shop(slug: str, db: DbSession) -> dict:
    store, tenant = get_public_store(db, slug)
    price_range = public_price_range(db, store, tenant)
    return {
        "slug": store.slug,
        "display_name": store.display_name,
        "logo_url": logo_url(tenant),
        "tagline": store.tagline,
        "about": store.about,
        "contact_phone": store.contact_phone,
        "contact_email": store.contact_email,
        "telegram_username": telegram_or_none(store.telegram_username),
        "address": store.address,
        "currency": tenant.currency,
        "show_prices": store.show_prices,
        "checkout_note": store.checkout_note,
        "categories": public_categories(db, store),
        # Real bounds for the price filter, so the shop screen can offer the
        # range this shop actually sells in rather than an arbitrary one. Both
        # null means there is nothing to filter on and no filter is shown.
        "price_range": [str(low) if low is not None else None for low in price_range],
    }


@router.get("/shops/{slug}/products")
def shop_products(
    slug: str,
    db: DbSession,
    q: str | None = None,
    category: str | None = None,
    min_price: Decimal | None = Query(None, ge=0),
    max_price: Decimal | None = Query(None, ge=0),
    sort: str | None = Query(None, description="name, price_low, price_high"),
    limit: int = Query(24, ge=1, le=100),
    offset: int = Query(0, ge=0),
) -> dict:
    """Published products with live availability from the shared stock source."""
    store, tenant = get_public_store(db, slug)
    if sort is not None and sort not in SORT_ORDERS:
        raise ValidationError(
            f"'{sort}' is not a way to sort these", details={"allowed": list(SORT_ORDERS)}
        )
    products, total = list_public_products(
        db,
        store,
        tenant,
        query=q,
        category=category,
        min_price=min_price,
        max_price=max_price,
        sort=sort,
        limit=limit,
        offset=offset,
    )
    return {
        "total": total,
        "limit": limit,
        "offset": offset,
        "currency": tenant.currency,
        "items": [product.as_dict() for product in products],
    }


@router.get("/shops/{slug}/products/{product_id}")
def shop_product(slug: str, product_id: uuid.UUID, db: DbSession) -> dict:
    """One product, for its own page and shareable link (PRD 13)."""
    store, tenant = get_public_store(db, slug)
    payload = get_public_product(db, store, tenant, product_id).as_dict()
    payload["currency"] = tenant.currency
    return payload


@router.get("/shops/{slug}/products/{product_id}/related")
def shop_related_products(slug: str, product_id: uuid.UUID, db: DbSession) -> dict:
    """What else to look at beside one product: only what the shop shows online."""
    store, tenant = get_public_store(db, slug)
    return {
        "currency": tenant.currency,
        "items": [item.as_dict() for item in public_related(db, store, tenant, product_id)],
    }


@router.post(
    "/shops/{slug}/enquiries",
    response_model=EnquiryOut,
    status_code=status.HTTP_201_CREATED,
    dependencies=[Depends(limit_public_requests)],
)
def enquire(slug: str, payload: EnquiryIn, db: DbSession, request: Request) -> EnquiryOut:
    """Ask a question.  No stock is reserved (PRD 13)."""
    store, _ = get_public_store(db, slug)
    enquiry = submit_enquiry(
        db,
        store,
        contact_name=payload.contact_name,
        contact_phone=payload.contact_phone,
        contact_email=payload.contact_email,
        company=payload.company,
        delivery_location=payload.delivery_location,
        message=payload.message,
        items=[item.model_dump(mode="json") for item in payload.items],
        wants_proforma=payload.wants_proforma,
        source_ip=client_ip(request),
    )
    return EnquiryOut.model_validate(enquiry)


@router.post(
    "/shops/{slug}/proforma-requests",
    status_code=status.HTTP_201_CREATED,
    dependencies=[Depends(limit_public_requests)],
)
def request_proforma(
    slug: str, payload: ProformaRequestIn, db: DbSession, language: Language
) -> dict:
    """Turn a visitor's basket into a numbered proforma request (PRD 13, 14).

    The seller reviews and sends it; nothing is reserved or deducted.
    """
    store, tenant = get_public_store(db, slug)
    quotation = request_quotation(
        db,
        store,
        tenant,
        items=[BasketItem(item.variant_id, item.quantity) for item in payload.items],
        contact_name=payload.contact_name,
        contact_phone=payload.contact_phone,
        contact_email=payload.contact_email,
        company=payload.company,
        delivery_location=payload.delivery_location,
        message=payload.message,
    )
    return {
        "number": quotation.number,
        "status": str(quotation.status),
        "token": quotation.share_token,
        "url": share_links(quotation)["url"],
        "item_count": len(quotation.lines),
        "total_amount": str(quotation.total_amount) if store.show_prices else None,
        "currency": quotation.currency,
        "message": say(
            f"Thank you. {store.display_name} will confirm prices and delivery, and your "
            f"proforma {quotation.number} will appear at your link.",
            language,
        ),
    }


_NEXT_STEP = {
    QuotationStatus.REQUESTED: (
        "The seller is reviewing your request and will send the priced proforma here."
    ),
    QuotationStatus.DRAFT: "Accept below to confirm your order.",
    QuotationStatus.SENT: (
        "Accept below to confirm your order. Nothing is reserved until the seller confirms."
    ),
    QuotationStatus.ACCEPTED: (
        "You accepted this proforma. The seller will contact you about delivery and payment."
    ),
    QuotationStatus.DECLINED: "You declined this proforma.",
    QuotationStatus.EXPIRED: "This proforma has expired. Ask the seller for a new one.",
    QuotationStatus.CONVERTED: "This order has been completed by the seller.",
}


def _payment_progress(quotation, status_now) -> dict:
    """What has happened to the money the customer says they sent.

    Their link is where they come back to find out, so it says it in their
    terms: being checked, found, or not found and why.  Only what they sent
    themselves, plus the seller's answer — never the seller's books.
    """
    slips = sorted(quotation.payment_slips, key=lambda slip: slip.created_at or utcnow())
    found = sum(
        (Decimal(slip.amount_claimed or 0) for slip in slips if slip.status == PaymentSlipStatus.ACCEPTED),
        Decimal("0"),
    )
    total = Decimal(quotation.total_amount or 0)
    checking = any(slip.status == PaymentSlipStatus.SUBMITTED for slip in slips)
    accepted = any(slip.status == PaymentSlipStatus.ACCEPTED for slip in slips)

    state: str | None = None
    next_step: str | None = None
    currency = quotation.currency
    if status_now in (QuotationStatus.CONVERTED, QuotationStatus.CANCELLED):
        state = "paid" if accepted else None
    elif accepted and (total <= 0 or found >= total):
        state = "paid"
        next_step = (
            "The seller found your payment. They will be in touch about collection "
            "or delivery."
        )
    elif accepted:
        state = "part_paid"
        next_step = (
            f"The seller found {found} {currency} of the {total} {currency}. "
            f"Send the remaining {total - found} {currency} and its slip below."
        )
    elif checking:
        state = "checking"
        next_step = "Your slip is with the seller. They are checking it against their account."
    elif slips:
        state = "not_found"
        next_step = (
            "The seller could not find your payment. Check the details and send the slip "
            "again, or call them."
        )

    return {
        "state": state,
        "next_step": next_step,
        "items": [
            {
                "status": str(slip.status),
                "amount_claimed": str(slip.amount_claimed) if slip.amount_claimed is not None else None,
                "method": slip.method,
                "reference": slip.reference,
                "paid_on": slip.paid_on.isoformat() if slip.paid_on else None,
                "submitted_at": slip.created_at.isoformat() if slip.created_at else None,
                "reviewed_at": slip.reviewed_at.isoformat() if slip.reviewed_at else None,
                "review_note": slip.review_note,
            }
            for slip in slips
        ],
    }


@router.get("/quotations/{token}")
def view_quotation(token: str, db: DbSession, language: Language) -> dict:
    """A customer's view of a shared proforma, and their order tracking page."""
    quotation = get_quotation_by_token(db, token)
    tenant = db.get(Tenant, quotation.tenant_id)
    store = store_for_tenant(db, quotation.tenant_id)
    status_now = quotation_status_for(
        quotation, today=local_today(tenant.timezone if tenant else None)
    )
    payment = _payment_progress(quotation, status_now)
    paying = payment["state"] in ("checking", "paid", "part_paid")
    # A request the seller has not priced yet shows amounts only where the shop
    # shows prices to visitors anyway.
    amounts_visible = status_now != QuotationStatus.REQUESTED or bool(
        store and store.show_prices
    )

    def money(value) -> str | None:
        return str(value) if amounts_visible else None

    return {
        "number": quotation.number,
        "status": str(status_now),
        "next_step": say(payment["next_step"] or _NEXT_STEP.get(status_now, ""), language),
        # Paying, or saying you have, is a firmer yes than the button.
        "can_respond": status_now in (QuotationStatus.SENT, QuotationStatus.DRAFT)
        and not paying,
        # Whether there is anything to pay yet. The same rule the upload
        # endpoint enforces, stated once here so the screen cannot offer a
        # form the server will refuse: before the seller has priced it there
        # is no amount, whatever the shop's price display says.  Nor once the
        # seller has found all of it.
        "can_send_payment": status_now != QuotationStatus.REQUESTED
        and payment["state"] != "paid",
        "payment": {"state": payment["state"], "items": payment["items"]},
        "amounts_visible": amounts_visible,
        # "This is not a tax invoice", until the platform owner has confirmed
        # what an Ethiopian invoice must carry.
        "tax_notice": tax_notice(db),
        "issued_on": quotation.issued_on.isoformat(),
        "valid_until": quotation.valid_until.isoformat() if quotation.valid_until else None,
        "seller": {
            "name": tenant.name if tenant else None,
            "phone": tenant.phone if tenant else None,
            "address": tenant.address if tenant else None,
            "tin": tenant.tin if tenant else None,
            "logo_url": logo_url(tenant),
        },
        "shop": (
            {
                "slug": store.slug,
                "display_name": store.display_name,
                "contact_phone": store.contact_phone,
                "contact_email": store.contact_email,
                "telegram_username": telegram_or_none(store.telegram_username),
            }
            if store
            else None
        ),
        "customer": {
            "name": quotation.customer_name,
            "phone": quotation.customer_phone,
            "company": quotation.customer_company,
            "delivery_location": quotation.delivery_location,
        },
        "customer_message": quotation.customer_message,
        "currency": quotation.currency,
        "subtotal": money(quotation.subtotal),
        "discount_total": money(quotation.discount_total),
        "tax_total": money(quotation.tax_total),
        "delivery_charge": money(quotation.delivery_charge),
        "total_amount": money(quotation.total_amount),
        "terms": quotation.terms,
        "note": quotation.note,
        "lines": [
            {
                "description": line.description,
                "quantity": str(line.quantity),
                "unit_price": money(line.unit_price),
                "discount_amount": money(line.discount_amount),
                "tax_amount": money(line.tax_amount),
                "line_total": money(line.line_total),
            }
            for line in quotation.lines
        ],
        "disclaimer": say(
            "This is a proforma invoice, not a receipt. The seller gives you a receipt "
            "when the sale is made."
            if payment["state"] in ("paid", "part_paid")
            else "This is a proforma invoice. It is not a receipt and no payment has "
            "been recorded against it.",
            language,
        ),
    }


@router.post("/quotations/{token}/respond", dependencies=[Depends(limit_public_requests)])
def respond(token: str, db: DbSession, language: Language, accept: bool = True) -> dict:
    """Accept or decline.  Acceptance records intent; it posts no sale (PRD 14)."""
    quotation = respond_to_quotation(db, token, accept=accept)
    return {
        "number": quotation.number,
        "status": str(quotation.status),
        "message": say(
            "Thank you. The seller has been notified and will confirm your order."
            if accept
            else "Thank you for letting the seller know.",
            language,
        ),
    }


@router.get("/debts/{token}")
def customers_page(
    token: str,
    db: DbSession,
    language: Language,
    response: Response,
    shop: bool = Query(False, description="Somebody in the shop is looking, not the customer."),
) -> dict:
    """A customer's own page: what they took, what they paid, what is left."""
    # What somebody owes is not for any cache between here and them.
    response.headers["Cache-Control"] = "no-store"
    return debt_page.page(db, token, language=language, by_shop=shop)


@router.post("/debts/{token}/paid", dependencies=[Depends(limit_public_requests)])
def customer_says_paid(
    token: str, payload: SaidPaidIn, db: DbSession, language: Language, response: Response
) -> dict:
    """The number of a payment they made.  ``taken``: it is off what they owe."""
    response.headers["Cache-Control"] = "no-store"
    state = debt_page.say_paid(db, token, number=payload.number, amount=payload.amount)
    return {
        "state": state,
        "page": debt_page.page(db, token, language=language),
    }


@router.get("/files/{asset_id}")
def public_file(asset_id: uuid.UUID, db: DbSession) -> Response:
    """A public asset such as a product photo.  Only assets flagged public are served."""
    asset = db.get(FileAsset, asset_id)
    if asset is None or not asset.is_public:
        raise NotFoundError("File not found")
    storage = get_storage()
    direct = storage.url_for(asset.storage_key)
    if direct:
        return RedirectResponse(direct, status_code=status.HTTP_307_TEMPORARY_REDIRECT)
    return Response(
        content=storage.load(asset.storage_key),
        media_type=asset.content_type,
        headers={
            # Every upload gets a new id, so a file never changes behind its URL.
            "Cache-Control": "public, max-age=31536000, immutable",
            "Content-Disposition": f'inline; filename="{asset.filename}"',
            # The type above is the one read from the file.  A browser must
            # not guess another from the bytes.
            "X-Content-Type-Options": "nosniff",
        },
    )


@router.post(
    "/quotations/{token}/payment-slip",
    status_code=status.HTTP_201_CREATED,
    dependencies=[Depends(limit_public_requests)],
)
async def send_payment_slip(
    token: str,
    request: Request,
    db: DbSession,
    language: Language,
    file: UploadFile = File(..., description="A photo of the slip, or a PDF"),
    amount: Decimal | None = Form(None),
    method: str | None = Form(None),
    reference: str | None = Form(None),
    paid_on: date | None = Form(None),
    note: str | None = Form(None),
    sender_name: str | None = Form(None),
    sender_phone: str | None = Form(None),
) -> dict:
    """Tell the seller you have paid, and show them the slip.

    There is no payment gateway here by design: the buyer transfers by
    telebirr, CBE Birr or a bank deposit and sends the screenshot, which is
    how this trade already works.  The slip is a claim attached to the
    proforma, not a posting — the seller checks their own account and
    confirms, and the money reaches their books through the ordinary payment
    flow on the sale.
    """
    content = await read_upload(file)
    slip = attach_payment_slip(
        db,
        token,
        PaymentSlipInput(
            filename=file.filename or "slip",
            content_type=file.content_type or "application/octet-stream",
            content=content,
            amount_claimed=amount,
            method=method,
            reference=reference,
            paid_on=paid_on,
            note=note,
            sender_name=sender_name,
            sender_phone=sender_phone,
            source_ip=client_ip(request),
        ),
    )
    return {
        **payment_slip_as_dict(slip),
        "message": say(
            "Sent. The seller will check their account and confirm. "
            "Keep your own copy of the slip until they do.",
            language,
        ),
    }
