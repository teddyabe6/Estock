"""Who sees an invitation, and what it says about the person invited.

An invitation is matched to an account by email or phone number.  Anybody
can open a shop and invite anybody, so the invitation must not hand over
the account it points at, nor say whose it is.
"""

from __future__ import annotations

from app.core.permissions import RoleName
from app.core.security import create_access_token, hash_password

API = "/api/v1"


def _invite(client, business, **person) -> dict:
    response = client.post(
        f"{API}/team/invite",
        headers=business.headers(),
        json={"role_name": "salesperson", **person},
    )
    assert response.status_code == 201, response.text
    return response.json()


def _pending(client, headers) -> dict:
    team = client.get(f"{API}/team", headers=headers)
    assert team.status_code == 200, team.text
    return next(row for row in team.json() if row["status"] == "invited")


def test_only_the_people_who_manage_the_team_see_an_invitation_link(client, business):
    """The link lets its holder join as the person invited — as an owner, here."""
    manager, _ = business.add_user(RoleName.MANAGER)
    invited = _invite(
        client, business, email="second-owner@example.com", full_name="Second Owner",
        role_name="owner", all_branches=True,
    )
    assert invited["invitation_url"] and invited["access_code"]

    for_the_owner = _pending(client, business.headers())
    assert for_the_owner["invitation_url"] == invited["invitation_url"]
    assert for_the_owner["access_code"] == invited["access_code"]

    for_the_manager = _pending(client, business.headers(manager))
    assert for_the_manager["invitation_url"] is None
    assert for_the_manager["access_code"] is None


def test_a_support_session_does_not_see_invitation_links(client, business):
    """Support looks and never changes; a link would let it join and change."""
    _invite(client, business, phone="0944556677", full_name="New Manager", role_name="manager")
    support = create_access_token(
        subject=business.owner.id,
        tenant_id=business.tenant.id,
        expires_minutes=60,
        extra_claims={"support": True, "granted_by": "test"},
    )
    seen = _pending(client, {"Authorization": f"Bearer {support}"})
    assert seen["invitation_url"] is None
    assert seen["access_code"] is None


def test_an_invitation_does_not_say_whose_account_it_found(client, business, other_business):
    """Inviting a number or an email is not a way to look up who owns it."""
    victim = business.owner
    victim.phone = "+251911223344"
    business.db.flush()

    invited = _invite(client, other_business, email=victim.email, full_name="Somebody")
    for row in (invited, _pending(client, other_business.headers())):
        assert row["user"]["full_name"] == "Somebody"
        assert row["user"]["email"] == victim.email
        assert row["user"]["phone"] is None
        assert victim.full_name not in str(row)
        assert "911223344" not in str(row)


def test_an_invitation_by_phone_does_not_show_the_email_behind_the_number(
    client, business, other_business
):
    victim = business.owner
    victim.phone = "+251911223344"
    business.db.flush()

    invited = _invite(client, other_business, phone="0911223344", full_name="Somebody")
    for row in (invited, _pending(client, other_business.headers())):
        assert row["user"]["full_name"] == "Somebody"
        assert row["user"]["phone"] == "+251911223344"
        assert row["user"]["email"] is None
        assert victim.email not in str(row)


def test_an_invitation_does_not_add_a_phone_number_to_an_account_in_use(
    client, business, other_business
):
    """Support finds an owner by the number on the account; nobody else may set it."""
    staff, _ = business.add_user(RoleName.MANAGER, email="staff@addisretail.et")
    staff.password_hash = hash_password("staff-password-1")
    business.db.flush()
    assert staff.phone is None
    _invite(
        client, other_business, email="staff@addisretail.et", phone="0955667788",
        full_name="Whoever",
    )
    business.db.refresh(staff)
    assert staff.phone is None


def test_a_new_person_invited_by_email_and_phone_gets_both(client, business):
    """Nothing changes for somebody with no account yet: the code works with the number."""
    invited = _invite(
        client, business, email="new@addisretail.et", phone="0912345678", full_name="Selam",
    )
    assert invited["user"]["email"] == "new@addisretail.et"
    assert invited["user"]["phone"] == "+251912345678"
    joined = client.post(
        f"{API}/auth/redeem-code",
        json={"phone": "0912345678", "code": invited["access_code"], "password": "selam-pass-1"},
    )
    assert joined.status_code == 200, joined.text


def test_the_team_list_shows_the_account_once_the_person_has_joined(
    client, business, other_business
):
    """After they accept it is their own choice to be seen by this business."""
    newcomer = other_business.owner
    invited = _invite(client, business, email=newcomer.email, full_name="Typed By The Inviter")
    token = invited["invitation_url"].split("token=")[1]
    accepted = client.post(
        f"{API}/auth/accept-invitation",
        json={"token": token, "password": "test-password-123"},
    )
    assert accepted.status_code == 200, accepted.text

    team = client.get(f"{API}/team", headers=business.headers()).json()
    row = next(member for member in team if member["user"]["id"] == str(newcomer.id))
    assert row["status"] == "active"
    assert row["user"]["full_name"] == newcomer.full_name


def test_turning_access_on_does_not_accept_an_invitation_for_somebody(client, business):
    """Only the person invited can join; the owner's switch does not do it for them."""
    invited = _invite(client, business, phone="0912345678", full_name="Selam")

    for switch in ("active", "disabled", "active"):
        changed = client.patch(
            f"{API}/team/{invited['id']}", headers=business.headers(), json={"status": switch}
        )
        assert changed.status_code == 200, changed.text
        assert changed.json()["status"] == ("disabled" if switch == "disabled" else "invited")

    # …and the person still joins the usual way.
    waiting = _pending(client, business.headers())
    joined = client.post(
        f"{API}/auth/redeem-code",
        json={"phone": "0912345678", "code": waiting["access_code"], "password": "selam-pass-1"},
    )
    assert joined.status_code == 200, joined.text


def test_somebody_who_joined_can_be_turned_off_and_on_again(client, business):
    invited = _invite(client, business, phone="0912345678", full_name="Selam")
    client.post(
        f"{API}/auth/redeem-code",
        json={"phone": "0912345678", "code": invited["access_code"], "password": "selam-pass-1"},
    )
    for switch in ("disabled", "active"):
        changed = client.patch(
            f"{API}/team/{invited['id']}", headers=business.headers(), json={"status": switch}
        )
        assert changed.json()["status"] == switch
