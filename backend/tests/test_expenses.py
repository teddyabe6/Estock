"""Expenses: money spent that bought no stock, and where it went.

What these tests pin:

* Anybody may write down what they spent.  The owner, and a manager for
  their own branches, sees every expense and the totals; anyone else sees
  only what they wrote down themselves, and nobody sees another shop's.
* Every expense has its own number, like every other document.
* A mistake is cancelled with a reason, never edited or deleted: it stays,
  marked, and leaves every total.
* The sales report says what was spent over the same days and what the
  sales left after it.
"""

from __future__ import annotations

from datetime import timedelta
from decimal import Decimal

from app.core.clock import local_today
from app.core.permissions import RoleName

URL = "/api/v1/expenses"


def _today(business):
    return local_today(business.tenant.timezone)


def _spend(client, business, user=None, **fields):
    body = {"category": "transport", "amount": "150"}
    body.update(fields)
    return client.post(URL, json=body, headers=business.headers(user))


# -- writing an expense down ------------------------------------------------- #


def test_an_expense_is_numbered_and_names_who_wrote_it_down(client, business):
    response = _spend(client, business, paid_to="Abebe the porter", note="Unloading sugar")
    assert response.status_code == 201, response.text
    expense = response.json()
    year = _today(business).year
    assert expense["number"] == f"E-{year}-000001"
    assert expense["category"] == "transport"
    assert expense["amount"] == "150.00"
    assert expense["currency"] == business.tenant.currency
    assert expense["spent_on"] == _today(business).isoformat()
    assert expense["payment_method"] == "cash"
    assert expense["paid_to"] == "Abebe the porter"
    assert expense["status"] == "recorded"
    assert expense["branch_name"] == business.branch.name
    assert expense["recorded_by_name"] == business.owner.full_name

    second = _spend(client, business, category="rent", amount="5000").json()
    assert second["number"] == f"E-{year}-000002"


def test_every_role_may_write_an_expense_down(client, business):
    for role in (RoleName.MANAGER, RoleName.SALESPERSON, RoleName.STOCK_USER):
        user, _ = business.add_user(role)
        response = _spend(client, business, user)
        assert response.status_code == 201, (role, response.text)


def test_a_retried_save_records_the_expense_once(client, business):
    first = _spend(client, business, idempotency_key="phone-123")
    again = _spend(client, business, idempotency_key="phone-123")
    assert first.status_code == 201
    assert again.json()["id"] == first.json()["id"]
    assert client.get(URL, headers=business.headers()).json()["total"] == 1


def test_an_expense_can_be_dated_back_but_not_ahead(client, business):
    today = _today(business)
    yesterday = _spend(client, business, spent_on=(today - timedelta(days=1)).isoformat())
    assert yesterday.status_code == 201
    assert yesterday.json()["spent_on"] == (today - timedelta(days=1)).isoformat()

    tomorrow = _spend(client, business, spent_on=(today + timedelta(days=1)).isoformat())
    assert tomorrow.status_code == 422
    assert "after today" in tomorrow.json()["message"]

    long_ago = _spend(client, business, spent_on=(today - timedelta(days=400)).isoformat())
    assert long_ago.status_code == 422
    assert "one year back" in long_ago.json()["message"]


def test_an_expense_is_paid_in_money_not_a_credit_note(client, business):
    response = _spend(client, business, payment_method="credit_note")
    assert response.status_code == 422
    assert "paid in money" in response.json()["message"]
    assert _spend(client, business, payment_method="telebirr").status_code == 201


def test_other_needs_a_word_on_what_it_was(client, business):
    bare = _spend(client, business, category="other")
    assert bare.status_code == 422
    assert "what this expense was for" in bare.json()["message"]
    assert _spend(client, business, category="other", note="Guard for the night").status_code == 201


def test_nothing_is_spent_for_free(client, business):
    assert _spend(client, business, amount="0").status_code == 422
    assert _spend(client, business, amount="-5").status_code == 422
    assert _spend(client, business, category="holiday").status_code == 422


def test_the_message_comes_in_amharic_when_asked(client, business):
    today = _today(business)
    response = client.post(
        URL,
        json={
            "category": "rent",
            "amount": "100",
            "spent_on": (today + timedelta(days=3)).isoformat(),
        },
        headers={**business.headers(), "Accept-Language": "am"},
    )
    assert response.status_code == 422
    assert response.json()["message"] == "የወጪው ቀን ከዛሬ በኋላ መሆን አይችልም።"


def test_an_expense_is_spent_from_one_of_your_own_branches(client, business):
    other, _ = business.add_branch("Piassa")
    seller, _ = business.add_user(RoleName.SALESPERSON)  # assigned to the main branch only
    response = _spend(client, business, seller, branch_id=str(other.id))
    assert response.status_code == 403
    assert _spend(client, business, branch_id=str(other.id)).status_code == 201


# -- who sees what ----------------------------------------------------------- #


def test_people_see_their_own_and_the_owner_sees_everything(client, business):
    seller, _ = business.add_user(RoleName.SALESPERSON)
    stock_user, _ = business.add_user(RoleName.STOCK_USER)
    mine = _spend(client, business, seller, category="tea_food", amount="60").json()
    _spend(client, business, stock_user, amount="200")
    owners = _spend(client, business, category="rent", amount="4000").json()

    seen = client.get(URL, headers=business.headers(seller)).json()
    assert [e["id"] for e in seen["items"]] == [mine["id"]]
    assert seen["total_amount"] == "60.00"

    everything = client.get(URL, headers=business.headers()).json()
    assert everything["total"] == 3
    assert everything["total_amount"] == "4260.00"

    # Another person's expense is not there for the seller to open...
    assert client.get(f"{URL}/{owners['id']}", headers=business.headers(seller)).status_code == 404
    # ...nor the totals.
    assert client.get("/api/v1/reports/expenses", headers=business.headers(seller)).status_code == 403


def test_a_manager_sees_only_their_own_branches(client, business):
    piassa, _ = business.add_branch("Piassa")
    manager, _ = business.add_user(RoleName.MANAGER, branches=[piassa])
    here = _spend(client, business, branch_id=str(piassa.id), amount="300").json()
    _spend(client, business, amount="900")  # the main branch

    seen = client.get(URL, headers=business.headers(manager)).json()
    assert [e["id"] for e in seen["items"]] == [here["id"]]
    summary = client.get("/api/v1/reports/expenses", headers=business.headers(manager)).json()
    assert summary["total"] == "300.00"


def test_another_shop_never_sees_them(client, business, other_business):
    expense = _spend(client, business).json()
    assert client.get(URL, headers=other_business.headers()).json()["total"] == 0
    assert (
        client.get(f"{URL}/{expense['id']}", headers=other_business.headers()).status_code == 404
    )
    assert (
        client.post(
            f"{URL}/{expense['id']}/void",
            json={"reason": "Not ours"},
            headers=other_business.headers(),
        ).status_code
        == 404
    )


def test_the_list_finds_by_number_payee_or_note_and_filters(client, business):
    today = _today(business)
    _spend(client, business, category="utilities", paid_to="EEU", amount="700")
    _spend(client, business, category="rent", note="December rent", amount="5000")
    old = _spend(
        client, business, amount="40", spent_on=(today - timedelta(days=40)).isoformat()
    ).json()

    def listed(**params):
        rows = client.get(URL, params=params, headers=business.headers()).json()["items"]
        return [row["amount"] for row in rows]

    assert listed(q="eeu") == ["700.00"]
    assert listed(q="december") == ["5000.00"]
    assert listed(q=old["number"]) == ["40.00"]
    assert listed(category="rent") == ["5000.00"]
    assert sorted(listed(date_from=(today - timedelta(days=7)).isoformat())) == [
        "5000.00",
        "700.00",
    ]
    # Newest spending first.
    assert listed()[-1] == "40.00"


# -- cancelling a mistake ---------------------------------------------------- #


def test_a_mistake_is_cancelled_with_a_reason_and_leaves_the_totals(client, business):
    seller, _ = business.add_user(RoleName.SALESPERSON)
    wrong = _spend(client, business, seller, amount="1500").json()
    _spend(client, business, seller, amount="150")

    no_reason = client.post(
        f"{URL}/{wrong['id']}/void", json={"reason": ""}, headers=business.headers(seller)
    )
    assert no_reason.status_code == 422

    cancelled = client.post(
        f"{URL}/{wrong['id']}/void",
        json={"reason": "Typed one zero too many"},
        headers=business.headers(seller),
    )
    assert cancelled.status_code == 200, cancelled.text
    body = cancelled.json()
    assert body["status"] == "voided"
    assert body["void_reason"] == "Typed one zero too many"
    assert body["voided_by_name"] == seller.full_name

    # Kept, and marked...
    listed = client.get(URL, headers=business.headers()).json()
    assert listed["total"] == 2
    assert listed["total_amount"] == "150.00"
    # ...and out of the owner's totals.
    summary = client.get("/api/v1/reports/expenses", headers=business.headers()).json()
    assert summary["total"] == "150.00"
    assert summary["count"] == 1

    again = client.post(
        f"{URL}/{wrong['id']}/void", json={"reason": "Again"}, headers=business.headers()
    )
    assert again.status_code == 409


def test_only_the_writer_or_a_viewer_may_cancel(client, business):
    seller, _ = business.add_user(RoleName.SALESPERSON)
    other_seller, _ = business.add_user(RoleName.SALESPERSON)
    expense = _spend(client, business, seller).json()

    refused = client.post(
        f"{URL}/{expense['id']}/void",
        json={"reason": "Not mine to cancel"},
        headers=business.headers(other_seller),
    )
    assert refused.status_code == 404

    by_owner = client.post(
        f"{URL}/{expense['id']}/void",
        json={"reason": "Paid from my pocket instead"},
        headers=business.headers(),
    )
    assert by_owner.status_code == 200


# -- where the money went ---------------------------------------------------- #


def test_the_summary_says_where_the_money_went(client, business):
    today = _today(business)
    piassa, _ = business.add_branch("Piassa")
    seller, _ = business.add_user(RoleName.SALESPERSON)
    _spend(client, business, category="rent", amount="5000")
    _spend(client, business, category="transport", amount="300", payment_method="telebirr")
    _spend(client, business, seller, category="transport", amount="200")
    _spend(client, business, category="tea_food", amount="80", branch_id=str(piassa.id))
    # Last month's, so outside "this month".
    _spend(
        client,
        business,
        category="repairs",
        amount="999",
        spent_on=(today.replace(day=1) - timedelta(days=1)).isoformat(),
    )

    summary = client.get(
        "/api/v1/reports/expenses", params={"period": "month"}, headers=business.headers()
    ).json()
    assert summary["total"] == "5580.00"
    assert summary["count"] == 4
    assert [(row["category"], row["total"]) for row in summary["by_category"]] == [
        ("rent", "5000.00"),
        ("transport", "500.00"),
        ("tea_food", "80.00"),
    ]
    branches = {row["branch_name"]: row["total"] for row in summary["by_branch"]}
    assert branches == {business.branch.name: "5500.00", "Piassa": "80.00"}
    people = {row["name"]: row["total"] for row in summary["by_person"]}
    assert people == {business.owner.full_name: "5380.00", seller.full_name: "200.00"}
    methods = {row["method"]: row["total"] for row in summary["by_payment_method"]}
    assert methods == {"cash": "5280.00", "telebirr": "300.00"}

    one_branch = client.get(
        "/api/v1/reports/expenses",
        params={"period": "month", "branch_id": str(piassa.id)},
        headers=business.headers(),
    ).json()
    assert one_branch["total"] == "80.00"


def test_the_sales_report_shows_profit_after_expenses(client, business):
    product = business.add_product("Sugar", selling_price="100", purchase_price="60")
    business.sell(product, quantity="5")  # 500 sold, 300 cost: 200 gross profit
    _spend(client, business, category="tea_food", amount="50")

    report = client.get(
        "/api/v1/reports/sales", params={"period": "today"}, headers=business.headers()
    ).json()["summary"]
    assert Decimal(report["gross_profit"]) == Decimal("200.00")
    assert report["expenses"] == "50.00"
    assert Decimal(report["profit_after_expenses"]) == Decimal("150.00")

    seller, _ = business.add_user(RoleName.SALESPERSON)
    theirs = client.get(
        "/api/v1/reports/sales", params={"period": "today"}, headers=business.headers(seller)
    )
    if theirs.status_code == 200:
        assert "expenses" not in theirs.json()["summary"]
        assert "profit_after_expenses" not in theirs.json()["summary"]
