"""A shop that buys at a new price, and looks at what it sells too cheaply."""

from __future__ import annotations

import itertools
from decimal import Decimal

from app.core.permissions import RoleName
from app.services.catalogue import PackInput, get_or_create_category
from tests.conftest import Business

PRICES = "/api/v1/prices"

_keys = itertools.count(1)


class Buying:
    """Goods with a cost and a price, bought through the same door as the apps use."""

    def __init__(self, client, business: Business, clock) -> None:
        self.client, self.business, self.clock, self.db = client, business, clock, business.db
        self.owner = business.headers()

    # ------------------------------------------------------------- the goods

    def has(self, name, *, cost=None, price=None, kind=None, left="10", packs=(), **more):
        """Goods that sell for ``price``, set when one cost ``cost``.

        ``packs`` are ``(name, units, price)``; a price of None is its pieces'.
        """
        self.clock.on(seconds=1)
        return self.business.add_product(
            name,
            selling_price=str(price) if price is not None else None,
            purchase_price=str(cost) if cost is not None else None,
            opening_stock=str(left) if left is not None else None,
            category_name=kind,
            packs=[
                PackInput(
                    name=pack,
                    units=Decimal(units),
                    selling_price=Decimal(own) if own is not None else None,
                )
                for pack, units, own in packs
            ],
            **more,
        )

    def kind(self, name):
        return get_or_create_category(self.db, self.business.ctx, name)

    # ------------------------------------------------------------- the doors

    def ask(self, method, path, headers=None, *, says=200, **more):
        self.clock.on(seconds=1)
        answer = self.client.request(method, path, headers=headers or self.owner, **more)
        assert answer.status_code == says, answer.text
        # What a rolled back request changed is not left lying in the session.
        self.db.expire_all()
        return answer.json()

    def buys(self, *lines, headers=None, transport=0, **more) -> dict:
        """Buy ``(product, how many, for how much each)``, or with a pack's name after.

        The whole answer; what now sells too cheaply is under ``too_low``.
        """
        payload = {
            "lines": [
                {
                    "variant_id": str(product.default_variant.id),
                    "quantity": str(quantity),
                    "unit_cost": str(cost),
                    "pack_id": str(self.pack(product, *pack).id) if pack else None,
                }
                for product, quantity, cost, *pack in lines
            ],
            "transport_cost": str(transport),
            **more,
        }
        total = sum(Decimal(str(q)) * Decimal(str(c)) for _, q, c, *_ in lines)
        payload.setdefault("amount_paid", str(total + Decimal(str(transport))))
        return self.ask("POST", "/api/v1/purchases", headers, says=201, json=payload)

    def too_low(self, *lines, **more) -> list[dict]:
        return self.buys(*lines, **more)["too_low"]

    def looks(self, headers=None, **more) -> dict:
        return self.ask("GET", PRICES, headers, **more)

    def listed(self, headers=None) -> list[str]:
        """The names of what is on the list, in its order."""
        return [self.said(item) for item in self.looks(headers)["items"]]

    @staticmethod
    def said(item: dict) -> str:
        return ", ".join(filter(None, (item["name"], item["variant_name"], item["pack_name"])))

    def item(self, name, headers=None) -> dict:
        [found] = [one for one in self.looks(headers)["items"] if self.said(one) == name]
        return found

    def raises(self, *lines, headers=None, says=200, **more) -> dict:
        """Raise ``(item or product, new price)``; a third says what the screen showed."""
        payload = {
            "lines": [self._line(*line) for line in lines],
            "idempotency_key": f"raise-{next(_keys)}",
            **more,
        }
        return self.ask("POST", f"{PRICES}/raise", headers, says=says, json=payload)

    @staticmethod
    def _line(what, to, shown=None) -> dict:
        if isinstance(what, dict):
            variant_id, pack_id, price = what["variant_id"], what["pack_id"], what["price"]
        else:
            variant = what.default_variant
            variant_id, pack_id, price = str(variant.id), None, variant.selling_price
        return {
            "variant_id": variant_id,
            "pack_id": pack_id,
            "price": str(shown if shown is not None else price),
            "to": str(to),
        }

    def puts_back(self, raise_id, headers=None, *, says=200) -> dict:
        return self.ask("POST", f"{PRICES}/raises/{raise_id}/put-back", headers, says=says)

    def leaves(self, item, headers=None, *, cost="shown", says=200) -> dict:
        return self.ask(
            "POST",
            f"{PRICES}/leave",
            headers,
            says=says,
            json={
                "variant_id": item["variant_id"],
                "pack_id": item["pack_id"],
                "cost": item["cost"] if cost == "shown" else cost,
            },
        )

    def corrects(self, item, cost, headers=None, *, says=200) -> dict:
        """What ``item`` really cost, where its purchase had a slip."""
        return self.ask(
            "POST",
            f"{PRICES}/cost",
            headers,
            says=says,
            json={
                "variant_id": item["variant_id"], "pack_id": item["pack_id"], "cost": str(cost),
            },  # fmt: skip
        )

    def list_of(self, headers=None, *, says=200, **query) -> dict:
        return self.ask(
            "GET", f"{PRICES}/list", headers, says=says, params={k: str(v) for k, v in query.items()}
        )

    def kinds(self, headers=None, *, says=200):
        return self.ask("GET", f"{PRICES}/kinds", headers, says=says)

    # ----------------------------------------------------------- the products

    def sets(self, product, headers=None, **changes) -> dict:
        """Change the product by hand: its price, or what it costs."""
        return self.ask(
            "PATCH",
            f"/api/v1/variants/{product.default_variant.id}",
            headers,
            json={name: str(value) if value is not None else None for name, value in changes.items()},
        )

    def price(self, product) -> Decimal:
        self.db.refresh(product.default_variant)
        return product.default_variant.selling_price

    @staticmethod
    def pack(product, name):
        [found] = [pack for pack in product.default_variant.packs if pack.name == name]
        return found

    def sold_out(self, product) -> None:
        self.business.sell(product, str(self._left(product)))

    def _left(self, product) -> Decimal:
        from app.services.inventory import get_balance

        return get_balance(
            self.db,
            self.business.tenant.id,
            product.default_variant.id,
            self.business.location.id,
        )

    # ------------------------------------------------------------ the people

    def person(self, role: RoleName, **more):
        user, _ = self.business.add_user(role, **more)
        return self.business.headers(user)
