"""A shop's own logo, on the proformas it sends (PRD 14)."""

from __future__ import annotations

import struct
import zlib

from app.models.access import RoleName


def tiny_png(rgb: bytes = b"\x0b\x6e\x5c") -> bytes:
    """A real one-pixel PNG, made without an image library."""

    def chunk(kind: bytes, data: bytes) -> bytes:
        crc = zlib.crc32(kind + data) & 0xFFFFFFFF
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", crc)

    header = struct.pack(">IIBBBBB", 1, 1, 8, 2, 0, 0, 0)
    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", header)
        + chunk(b"IDAT", zlib.compress(b"\x00" + rgb))
        + chunk(b"IEND", b"")
    )


def _upload(client, headers, content: bytes, name="logo.png", kind="image/png"):
    return client.post(
        "/api/v1/business/logo", files={"file": (name, content, kind)}, headers=headers
    )


def _path(url: str) -> str:
    return "/api/v1" + url.split("/api/v1", 1)[1]


def _sent_proforma(client, business) -> dict:
    product = business.add_product("Quoted", selling_price="700", opening_stock="10")
    created = client.post(
        "/api/v1/shop/quotations",
        json={
            "customer_name": "Sara Haile",
            "lines": [{"variant_id": str(product.default_variant.id), "quantity": "1"}],
        },
        headers=business.headers(),
    ).json()
    sent = client.post(
        f"/api/v1/shop/quotations/{created['id']}/send", headers=business.headers()
    ).json()
    token = sent["share"]["url"].rsplit("/", 1)[-1]
    return client.get(f"/api/v1/public/quotations/{token}").json()


def test_a_shop_without_a_logo_says_so(client, business):
    assert client.get("/api/v1/business", headers=business.headers()).json()["logo_url"] is None
    assert _sent_proforma(client, business)["seller"]["logo_url"] is None


def test_the_owner_uploads_a_logo_and_the_proforma_carries_it(client, business):
    picture = tiny_png()
    response = _upload(client, business.headers(), picture)
    assert response.status_code == 200, response.text
    url = response.json()["logo_url"]
    assert url and "/public/files/" in url

    # Anybody with the proforma's link can see it: no account needed.
    served = client.get(_path(url))
    assert served.status_code == 200
    assert served.headers["content-type"] == "image/png"
    assert served.content == picture

    proforma = _sent_proforma(client, business)
    assert proforma["seller"]["logo_url"] == url


def test_a_new_logo_replaces_the_old_one_everywhere(client, business):
    first = _upload(client, business.headers(), tiny_png()).json()["logo_url"]
    second = _upload(client, business.headers(), tiny_png(b"\xff\x00\x00")).json()["logo_url"]
    assert second != first
    assert client.get(_path(first)).status_code == 404, "nothing keeps serving the old one"
    assert client.get(_path(second)).status_code == 200


def test_removing_the_logo_takes_it_off(client, business):
    url = _upload(client, business.headers(), tiny_png()).json()["logo_url"]
    removed = client.delete("/api/v1/business/logo", headers=business.headers())
    assert removed.status_code == 200
    assert removed.json()["logo_url"] is None
    assert client.get(_path(url)).status_code == 404
    assert _sent_proforma(client, business)["seller"]["logo_url"] is None


def test_what_the_file_is_comes_from_the_file(client, business):
    # A phone that sends no type at all: still a PNG, and served as one.
    unlabelled = _upload(
        client, business.headers(), tiny_png(), name="logo", kind="application/octet-stream"
    )
    assert unlabelled.status_code == 200, unlabelled.text
    assert client.get(_path(unlabelled.json()["logo_url"])).headers["content-type"] == "image/png"

    # Something that only says it is a picture is refused, in Amharic too.
    fake = _upload(client, business.headers(), b"<html><script>alert(1)</script></html>")
    assert fake.status_code == 422
    assert fake.json()["message"] == "That file is not a picture. Use a PNG, JPEG or WebP picture."
    amharic = _upload(
        client, {**business.headers(), "Accept-Language": "am"}, b"GIF89a not allowed either"
    )
    assert amharic.json()["message"].startswith("ይህ ፋይል ስዕል አይደለም")


def test_a_logo_has_to_be_small(client, business):
    big = tiny_png() + b"\x00" * (2 * 1024 * 1024)
    response = _upload(client, business.headers(), big)
    assert response.status_code == 422
    assert "smaller than 2MB" in response.json()["message"]
    assert client.get("/api/v1/business", headers=business.headers()).json()["logo_url"] is None


def test_only_someone_who_runs_the_shop_changes_it(client, business):
    salesperson, _ = business.add_user(RoleName.SALESPERSON)
    response = _upload(client, business.headers(salesperson), tiny_png())
    assert response.status_code == 403
    assert client.delete(
        "/api/v1/business/logo", headers=business.headers(salesperson)
    ).status_code == 403


def test_one_shops_logo_is_not_anothers(client, business, other_business):
    _upload(client, business.headers(), tiny_png())
    theirs = client.get("/api/v1/business", headers=other_business.headers()).json()
    assert theirs["logo_url"] is None


# --------------------------------------------------------------------------- #
# On receipts and in the online shop
# --------------------------------------------------------------------------- #


def test_a_receipt_carries_the_logo(client, business):
    product = business.add_product("Sold", selling_price="100", opening_stock="5")
    sale = business.sell(product, paid="100").sale
    path = f"/api/v1/sales/{sale.id}/receipt"
    assert client.get(path, headers=business.headers()).json()["business"]["logo_url"] is None

    url = _upload(client, business.headers(), tiny_png()).json()["logo_url"]
    assert client.get(path, headers=business.headers()).json()["business"]["logo_url"] == url


def test_the_online_shop_and_the_marketplace_carry_the_logo(client, business):
    from tests.test_storefront import publish

    store = publish(business)
    product = business.add_product(
        "Listed", selling_price="100", opening_stock="5", is_published=True
    )
    product.on_marketplace = True
    business.db.flush()

    def shop_page() -> dict:
        return client.get(f"/api/v1/public/shops/{store.slug}").json()

    def market() -> tuple[dict, dict, dict]:
        shops = client.get("/api/v1/market/shops").json()["shops"]
        listing = client.get("/api/v1/market/products").json()["items"]
        one = client.get(f"/api/v1/market/products/{product.id}").json()
        return (
            next(s for s in shops if s["slug"] == store.slug),
            next(p for p in listing if p["id"] == str(product.id))["shop"],
            one["shop"],
        )

    assert shop_page()["logo_url"] is None
    assert all(shop["logo_url"] is None for shop in market())

    url = _upload(client, business.headers(), tiny_png()).json()["logo_url"]
    assert shop_page()["logo_url"] == url
    assert all(shop["logo_url"] == url for shop in market())
