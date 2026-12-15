from tests.conftest import auth, register, setup_patient


def pair_second_caregiver(client, ptok, pid, email="two@example.com"):
    code = client.post(f"/patients/{pid}/pairing-codes", headers=auth(ptok)).json()["code"]
    tok = register(client, email)["access_token"]
    assert client.post("/pairing/redeem", headers=auth(tok), json={"code": code}).status_code == 200
    return tok


def test_emergency_notifies_all_linked_caregivers(client):
    c1, ptok, pid = setup_patient(client)
    c2 = pair_second_caregiver(client, ptok, pid)
    r = client.post(f"/patients/{pid}/emergency-alerts", headers=auth(ptok), json={"message": "I fell"})
    assert r.status_code == 200 and r.json()["notified_caregivers"] == 2 and not r.json()["location_shared"]
    for tok in (c1, c2):
        n = client.get("/notifications", headers=auth(tok)).json()
        assert len(n) == 1 and n[0]["severity"] == "emergency" and "I fell" in n[0]["body"]
    assert client.get("/notifications", headers=auth(ptok)).json() == []


def test_location_only_with_consent(client):
    c1, ptok, pid = setup_patient(client)
    loc = {"latitude": 26.14449, "longitude": 91.73616}
    r = client.post(f"/patients/{pid}/emergency-alerts", headers=auth(ptok), json=loc)
    assert r.json()["location_shared"] is False
    assert "Location" not in client.get("/notifications", headers=auth(c1)).json()[0]["body"]
    client.post(f"/patients/{pid}/consents", headers=auth(ptok),
                json={"purpose": "location_sharing", "granted": True, "policy_version": "v1"})
    r = client.post(f"/patients/{pid}/emergency-alerts", headers=auth(ptok), json=loc)
    assert r.json()["location_shared"] is True
    assert any("26.14449" in n["body"] for n in client.get("/notifications", headers=auth(c1)).json())
    client.post(f"/patients/{pid}/consents", headers=auth(ptok),
                json={"purpose": "location_sharing", "granted": False, "policy_version": "v1"})
    assert client.post(f"/patients/{pid}/emergency-alerts", headers=auth(ptok), json=loc).json()["location_shared"] is False


def test_emergency_only_for_patient_and_valid_coords(client):
    c1, ptok, pid = setup_patient(client)
    assert client.post(f"/patients/{pid}/emergency-alerts", headers=auth(c1), json={}).status_code == 403
    assert client.post(f"/patients/{pid}/emergency-alerts", headers=auth(ptok),
                       json={"latitude": 200, "longitude": 0}).status_code == 422


def test_emergency_with_no_caregiver_points_to_112(client):
    c1, ptok, pid = setup_patient(client)
    cg_id = client.get(f"/patients/{pid}/caregivers", headers=auth(ptok)).json()[0]["caregiver_id"]
    client.delete(f"/patients/{pid}/caregivers/{cg_id}", headers=auth(ptok))
    r = client.post(f"/patients/{pid}/emergency-alerts", headers=auth(ptok), json={}).json()
    assert r["notified_caregivers"] == 0 and "112" in r["note"]


def test_revoked_caregiver_not_notified(client):
    c1, ptok, pid = setup_patient(client)
    c2 = pair_second_caregiver(client, ptok, pid)
    links = client.get(f"/patients/{pid}/caregivers", headers=auth(ptok)).json()
    second = [l for l in links if not l["is_primary"]][0]["caregiver_id"]
    client.delete(f"/patients/{pid}/caregivers/{second}", headers=auth(ptok))
    client.post(f"/patients/{pid}/emergency-alerts", headers=auth(ptok), json={})
    assert client.get("/notifications", headers=auth(c2)).json() == []


def test_mark_read_and_isolation(client):
    c1, ptok, pid = setup_patient(client)
    client.post(f"/patients/{pid}/emergency-alerts", headers=auth(ptok), json={})
    nid = client.get("/notifications?unread_only=true", headers=auth(c1)).json()[0]["id"]
    other = register(client, "o@example.com")["access_token"]
    assert client.post(f"/notifications/{nid}/read", headers=auth(other)).status_code == 404
    assert client.post(f"/notifications/{nid}/read", headers=auth(c1)).json()["read_at"] is not None
    assert client.get("/notifications?unread_only=true", headers=auth(c1)).json() == []
    assert client.get("/notifications").status_code == 401
