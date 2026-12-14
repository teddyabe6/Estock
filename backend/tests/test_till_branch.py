"""Which branch a sale comes out of (PRD 4, 10).

A till says which branch it is selling from.  Somebody who works in more
than one branch chooses, and the sale and its stock follow the choice.  A
salesperson sells from the branch they are assigned to and from nowhere
else, whatever a phone sends.
"""

from __future__ import annotations

from decimal import Decimal

from app.core.permissions import RoleName
from app.models.inventory import MovementReason
from app.models.sales import Sale
from app.services.inventory import adjust_stock, available_quantity


def _branch(business, product, name="Bole", quantity="6"):
    """Another branch, with some of [product] on its shelf."""
    branch, location = business.add_branch(name)
    adjust_stock(
        business.db,
        business.ctx,
        variant_id=product.default_variant.id,
        location_id=location.id,
        quantity=Decimal(quantity),
        reason=MovementReason.ADJUSTMENT,
        note="Counted when the branch opened",
    )
    return branch


def _sell(client, business, user, product, branch=None):
    body = {
        "lines": [{"variant_id": str(product.default_variant.id), "quantity": "1"}],
        "payments": [{"method": "cash", "amount": "100.00"}],
    }
    if branch is not None:
        body["branch_id"] = str(branch.id)
    return client.post("/api/v1/sales", json=body, headers=business.headers(user))


def _on_hand(business, product, branch):
    return available_quantity(
        business.db, business.tenant.id, product.default_variant.id, branch.id
    )


def _sales(business):
    return business.db.query(Sale).filter(Sale.tenant_id == business.tenant.id).all()


def test_the_owner_sells_from_the_branch_they_chose(client, business):
    product = business.add_product("Sugar 1kg", selling_price="100", opening_stock="10")
    bole = _branch(business, product)
    owner, _ = business.add_user(RoleName.OWNER, all_branches=True)

    response = _sell(client, business, owner, product, branch=bole)

    assert response.status_code == 201, response.text
    assert [sale.branch_id for sale in _sales(business)] == [bole.id]
    assert _on_hand(business, product, bole) == Decimal("5")
    assert _on_hand(business, product, business.branch) == Decimal("10")


def test_a_salesperson_sells_from_their_own_branch_without_saying_so(client, business):
    product = business.add_product("Sugar 1kg", selling_price="100", opening_stock="10")
    bole = _branch(business, product)
    seller, _ = business.add_user(RoleName.SALESPERSON, branches=[bole])

    response = _sell(client, business, seller, product)

    assert response.status_code == 201, response.text
    assert [sale.branch_id for sale in _sales(business)] == [bole.id]
    assert _on_hand(business, product, bole) == Decimal("5")


def test_a_salesperson_cannot_sell_from_a_branch_they_are_not_assigned_to(
    client, business
):
    product = business.add_product("Sugar 1kg", selling_price="100", opening_stock="10")
    bole = _branch(business, product)
    seller, _ = business.add_user(RoleName.SALESPERSON, branches=[bole])

    response = _sell(client, business, seller, product, branch=business.branch)

    assert response.status_code == 403
    assert "access to this branch" in response.json()["message"]
    assert _sales(business) == []
    assert _on_hand(business, product, business.branch) == Decimal("10")
    assert _on_hand(business, product, bole) == Decimal("6")


def test_a_worker_of_two_branches_sells_from_either(client, business):
    """Neither is the main branch: the till's choice is what makes it work."""
    product = business.add_product("Sugar 1kg", selling_price="100", opening_stock="10")
    bole = _branch(business, product)
    piassa = _branch(business, product, name="Piassa", quantity="4")
    manager, _ = business.add_user(RoleName.MANAGER, branches=[bole, piassa])

    assert _sell(client, business, manager, product, branch=piassa).status_code == 201
    assert _sell(client, business, manager, product, branch=bole).status_code == 201
    refused = _sell(client, business, manager, product, branch=business.branch)

    assert refused.status_code == 403
    assert sorted(str(sale.branch_id) for sale in _sales(business)) == sorted(
        [str(piassa.id), str(bole.id)]
    )
    assert _on_hand(business, product, piassa) == Decimal("3")
    assert _on_hand(business, product, bole) == Decimal("5")
