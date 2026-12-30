"""Goods on shelves, counted through the same door as the apps use."""

from __future__ import annotations

from decimal import Decimal

from app.core.permissions import RoleName
from app.models.inventory import MovementReason
from app.services import spot_check
from app.services.inventory import StockPosting, adjust_stock, get_balance, post_movement
from app.services.sales import PaymentInput, SaleInput, SaleLineInput, create_sale
from tests.conftest import Business

SPOT = "/api/v1/stock/spot-check"


class Shelves:
    """A shop whose shelves are counted; nothing on them yet."""

    def __init__(self, client, business: Business, clock) -> None:
        self.client, self.business, self.clock, self.db = client, business, clock, business.db
        self.owner = business.headers()
        seller, self.seller_ctx = business.add_user(RoleName.SALESPERSON)
        self.seller = business.headers(seller)
        self.seller_name = seller.full_name

    # ------------------------------------------------------------- the goods

    def has(self, name: str, quantity="10", price="100", **more):
        self.clock.on(seconds=1)
        return self.business.add_product(
            name, opening_stock=str(quantity), selling_price=price, **more
        )

    def has_many(self, *names, **more) -> dict:
        return {name: self.has(name, **more) for name in names}

    def left(self, product, branch_location=None) -> Decimal:
        return get_balance(
            self.db,
            self.business.tenant.id,
            product.default_variant.id,
            (branch_location or self.business.location).id,
        )

    def sells(self, product, quantity=1, *, ctx=None, made=None, location=None, branch=None):
        """A sale of the goods; ``made`` earlier than now, on a phone without a connection."""
        self.clock.on(seconds=1)
        price = Decimal(product.default_variant.selling_price)
        create_sale(
            self.db,
            ctx or self.business.ctx,
            SaleInput(
                lines=[
                    SaleLineInput(
                        variant_id=product.default_variant.id, quantity=Decimal(quantity)
                    )
                ],
                payments=[PaymentInput(method="cash", amount=price * Decimal(quantity))],
                sold_at=made,
                branch_id=branch.id if branch else None,
            ),
        )
        self.clock.on(seconds=1)

    def by_hand(self, product, quantity, reason=MovementReason.LOSS, note="Broke") -> None:
        self.clock.on(seconds=1)
        adjust_stock(
            self.db,
            self.business.ctx,
            variant_id=product.default_variant.id,
            location_id=self.business.location.id,
            quantity=Decimal(quantity),
            reason=reason,
            note=note,
        )
        self.clock.on(seconds=1)

    def books(self, product, quantity) -> None:
        """Have the books say this, whatever it takes: below nothing too."""
        change = Decimal(quantity) - self.left(product)
        post_movement(
            self.db,
            self.business.ctx,
            StockPosting(
                variant_id=product.default_variant.id,
                location_id=self.business.location.id,
                quantity=change,
                reason=MovementReason.TRANSFER_IN if change > 0 else MovementReason.TRANSFER_OUT,
            ),
            allow_negative=True,
        )

    # --------------------------------------------------------------- counting

    def ask(self, method: str, path="", headers=None, *, fine=True, **more):
        self.clock.on(seconds=1)
        answer = self.client.request(method, SPOT + path, headers=headers or self.seller, **more)
        if fine:
            assert answer.status_code == 200, answer.text
            return answer.json()
        assert answer.status_code >= 400, answer.text
        return answer

    def looks(self, headers=None, *, day=None, branch=None, fine=True):
        params = {"day": day, "branch_id": str(branch.id) if branch else None}
        return self.ask(
            "GET",
            headers=headers,
            fine=fine,
            params={name: value for name, value in params.items() if value is not None},
        )

    def begins(self, headers=None, *, branch=None, fine=True):
        branch_id = str((branch or self.business.branch).id)
        return self.ask("POST", headers=headers, fine=fine, json={"branch_id": branch_id})

    def counts(self, item: dict, counted, headers=None, *, tries=None, fine=True):
        """Count one of them; what it is afterwards."""
        answer = self.ask(
            "PUT",
            f"/items/{item['id']}",
            headers,
            fine=fine,
            json={"counted": str(counted), "tries": item["tries"] if tries is None else tries},
        )
        return self.one(answer, item) if fine else answer

    def puts_right(self, item: dict, headers=None, *, fine=True):
        answer = self.ask(
            "POST", f"/items/{item['id']}/put-right", headers or self.owner, fine=fine
        )
        return self.one(answer, item) if fine else answer

    @staticmethod
    def one(branch: dict, item: dict) -> dict:
        [found] = [one for one in branch["items"] if one["id"] == item["id"]]
        return found

    def item(self, branch: dict, name: str) -> dict:
        [found] = [one for one in branch["items"] if one["name"] == name]
        return found

    def counts_wrong(self, item: dict, counted, headers=None) -> dict:
        """Both times the same, which does not fit."""
        return self.counts(self.counts(item, counted, headers), counted, headers)

    def all_right(self, branch: dict, headers=None, *, but=()) -> None:
        """Count everything as the books have it, except the ones named."""
        for item in branch["items"]:
            if item["name"] not in but:
                fits = get_balance(
                    self.db,
                    self.business.tenant.id,
                    _id(item["variant_id"]),
                    self._location(branch).id,
                )
                assert self.counts(item, fits, headers)["state"] == spot_check.State.RIGHT

    def _location(self, branch: dict):
        from app.models.organisation import Branch

        return self.db.get(Branch, _id(branch["id"])).default_location


def _id(text: str):
    import uuid

    return uuid.UUID(text)
