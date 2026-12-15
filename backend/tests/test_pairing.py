from datetime import timedelta

from sqlalchemy import select, update

from app.core.time import utcnow
from app.models import PairingCode
from tests.conftest import auth, new_patient, patient_login, register


def setup(client):
    owner = register(client, "owner@example.com")["access_token"]
    pid = new_patient(client, owner).json()["id"]
    other = register(client, "other@example.com")["access_token"]
    return owner, other, pid


def code_for(client, owner, pid):
    r = client.post(f"/patients/{pid}/pairing-codes", headers=auth(owner))
    assert r.status_code == 201, r.text
    return r.json()


def test_code_format_and_not_stored_raw(client):
    owner, _, pid = setup(client)
    c = code_for(client, owner, pid)
    assert len(c["code"]) == 9 and c["code"][4] == "-"
    raw = c["code"].replace("-", "")
    with client.Session() as s:
        hashes = [p.code_hash for p in s.scalars(select(PairingCode))]
    assert hashes and all(raw not in h and h != raw for h in hashes)


def test_redeem_grants_access(client):
    owner, other, pid = setup(client)
    assert client.get(f"/patients/{pid}", headers=auth(other)).status_code == 403
    c = code_for(client, owner, pid)
    r = client.post("/pairing/redeem", headers=auth(other), json={"code": c["code"]})
    assert r.status_code == 200 and r.json()["patient_id"] == pid
    assert client.get(f"/patients/{pid}", headers=auth(other)).status_code == 200
    assert len(client.get(f"/patients/{pid}/caregivers", headers=auth(owner)).json()) == 2


def test_code_is_single_use(client):
    owner, other, pid = setup(client)
    third = register(client, "third@example.com")["access_token"]
    c = code_for(client, owner, pid)
    assert client.post("/pairing/redeem", headers=auth(other), json={"code": c["code"]}).status_code == 200
    r = client.post("/pairing/redeem", headers=auth(third), json={"code": c["code"]})
    assert r.status_code == 400 and r.json()["error"]["code"] == "invalid_pairing_code"
    assert client.get(f"/patients/{pid}", headers=auth(third)).status_code == 403


def test_redeem_is_case_and_dash_insensitive(client):
    owner, other, pid = setup(client)
    c = code_for(client, owner, pid)
    sloppy = c["code"].lower().replace("-", " ")
    assert client.post("/pairing/redeem", headers=auth(other), json={"code": sloppy}).status_code == 200


def test_expired_code_rejected(client):
    owner, other, pid = setup(client)
    c = code_for(client, owner, pid)
    with client.Session() as s:
        s.execute(update(PairingCode).values(created_at=utcnow() - timedelta(days=2),
                                             expires_at=utcnow() - timedelta(days=1))); s.commit()
    r = client.post("/pairing/redeem", headers=auth(other), json={"code": c["code"]})
    assert r.status_code == 400 and r.json()["error"]["code"] == "invalid_pairing_code"


def test_revoked_code_rejected(client):
    owner, other, pid = setup(client)
    c = code_for(client, owner, pid)
    assert client.delete(f"/patients/{pid}/pairing-codes/{c['id']}", headers=auth(owner)).status_code == 204
    assert client.post("/pairing/redeem", headers=auth(other), json={"code": c["code"]}).status_code == 400


def test_new_code_revokes_previous(client):
    owner, other, pid = setup(client)
    old = code_for(client, owner, pid)
    new = code_for(client, owner, pid)
    assert client.post("/pairing/redeem", headers=auth(other), json={"code": old["code"]}).status_code == 400
    assert client.post("/pairing/redeem", headers=auth(other), json={"code": new["code"]}).status_code == 200


def test_cannot_revoke_redeemed_code(client):
    owner, other, pid = setup(client)
    c = code_for(client, owner, pid)
    client.post("/pairing/redeem", headers=auth(other), json={"code": c["code"]})
    assert client.delete(f"/patients/{pid}/pairing-codes/{c['id']}", headers=auth(owner)).status_code == 409


def test_failed_redemptions_throttled_then_blocks_even_valid_code(client):
    owner, other, pid = setup(client)
    c = code_for(client, owner, pid)
    for _ in range(5):
        assert client.post("/pairing/redeem", headers=auth(other), json={"code": "AAAA-BBBB"}).status_code == 400
    r = client.post("/pairing/redeem", headers=auth(other), json={"code": c["code"]})
    assert r.status_code == 429 and r.json()["error"]["code"] == "pairing_throttled"


def test_unknown_and_used_codes_give_same_message(client):
    owner, other, pid = setup(client)
    c = code_for(client, owner, pid)
    client.post("/pairing/redeem", headers=auth(other), json={"code": c["code"]})
    third = register(client, "t@example.com")["access_token"]
    a = client.post("/pairing/redeem", headers=auth(third), json={"code": c["code"]}).json()
    b = client.post("/pairing/redeem", headers=auth(third), json={"code": "ZZZZ-ZZZZ"}).json()
    assert a["error"]["message"] == b["error"]["message"]


def test_patient_can_create_code_but_not_redeem(client):
    owner, other, pid = setup(client)
    ptok = patient_login(client, pid, "1234").json()["access_token"]
    c = code_for(client, ptok, pid)
    assert client.post("/pairing/redeem", headers=auth(ptok), json={"code": c["code"]}).status_code == 403
    assert client.post("/pairing/redeem", headers=auth(other), json={"code": c["code"]}).status_code == 200


def test_redeem_requires_consent(client):
    owner, other, pid = setup(client)
    ptok = patient_login(client, pid, "1234").json()["access_token"]
    c = code_for(client, ptok, pid)
    client.post(f"/patients/{pid}/consents", headers=auth(ptok),
                json={"purpose": "caregiver_sharing", "granted": False, "policy_version": "v1"})
    r = client.post("/pairing/redeem", headers=auth(other), json={"code": c["code"]})
    assert r.status_code == 403 and r.json()["error"]["code"] == "consent_required"
    # code is not burned by the consent refusal
    client.post(f"/patients/{pid}/consents", headers=auth(ptok),
                json={"purpose": "caregiver_sharing", "granted": True, "policy_version": "v1"})
    assert client.post("/pairing/redeem", headers=auth(other), json={"code": c["code"]}).status_code == 200


def test_revoke_link_removes_access_and_can_repair(client):
    owner, other, pid = setup(client)
    c = code_for(client, owner, pid)
    cg_id = client.post("/pairing/redeem", headers=auth(other), json={"code": c["code"]})
    links = client.get(f"/patients/{pid}/caregivers", headers=auth(owner)).json()
    other_id = [l for l in links if not l["is_primary"]][0]["caregiver_id"]
    assert client.delete(f"/patients/{pid}/caregivers/{other_id}", headers=auth(owner)).status_code == 204
    assert client.get(f"/patients/{pid}", headers=auth(other)).status_code == 403
    c2 = code_for(client, owner, pid)
    assert client.post("/pairing/redeem", headers=auth(other), json={"code": c2["code"]}).status_code == 200
    assert client.get(f"/patients/{pid}", headers=auth(other)).status_code == 200


def test_revoke_link_permissions(client):
    owner, other, pid = setup(client)
    c = code_for(client, owner, pid)
    client.post("/pairing/redeem", headers=auth(other), json={"code": c["code"]})
    links = client.get(f"/patients/{pid}/caregivers", headers=auth(owner)).json()
    owner_id = [l for l in links if l["is_primary"]][0]["caregiver_id"]
    other_id = [l for l in links if not l["is_primary"]][0]["caregiver_id"]
    # secondary caregiver cannot remove the primary
    assert client.delete(f"/patients/{pid}/caregivers/{owner_id}", headers=auth(other)).status_code == 403
    # but can remove themselves
    assert client.delete(f"/patients/{pid}/caregivers/{other_id}", headers=auth(other)).status_code == 204


def test_patient_can_revoke_any_caregiver(client):
    owner, other, pid = setup(client)
    ptok = patient_login(client, pid, "1234").json()["access_token"]
    owner_id = client.get(f"/patients/{pid}/caregivers", headers=auth(ptok)).json()[0]["caregiver_id"]
    assert client.delete(f"/patients/{pid}/caregivers/{owner_id}", headers=auth(ptok)).status_code == 204
    assert client.get(f"/patients/{pid}", headers=auth(owner)).status_code == 403
