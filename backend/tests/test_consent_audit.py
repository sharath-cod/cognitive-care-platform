import json

from tests.conftest import PASSWORD, auth, new_patient, patient_login, register


def setup(client):
    ctok = register(client)["access_token"]
    pid = new_patient(client, ctok, pin="2468").json()["id"]
    return ctok, pid


def consent(client, tok, pid, purpose, granted):
    return client.post(f"/patients/{pid}/consents", headers=auth(tok),
                       json={"purpose": purpose, "granted": granted, "policy_version": "v1"})


def test_create_patient_requires_consent(client):
    ctok = register(client)["access_token"]
    r = new_patient(client, ctok, consent=False)
    assert r.status_code == 400 and r.json()["error"]["code"] == "consent_required"
    assert client.get("/patients", headers=auth(ctok)).json() == []


def test_initial_consent_recorded(client):
    ctok, pid = setup(client)
    st = client.get(f"/patients/{pid}/consents", headers=auth(ctok)).json()
    assert [c["purpose"] for c in st["current"]] == ["caregiver_sharing"] and st["current"][0]["granted"]


def test_consent_is_append_only_history(client):
    ctok, pid = setup(client)
    assert consent(client, ctok, pid, "location_sharing", True).status_code == 201
    assert consent(client, ctok, pid, "location_sharing", False).status_code == 201
    st = client.get(f"/patients/{pid}/consents", headers=auth(ctok)).json()
    loc = [c for c in st["current"] if c["purpose"] == "location_sharing"][0]
    assert loc["granted"] is False
    assert len([h for h in st["history"] if h["purpose"] == "location_sharing"]) == 2


def test_invalid_purpose_rejected(client):
    ctok, pid = setup(client)
    assert consent(client, ctok, pid, "sell_data", True).status_code == 422


def test_withdrawing_sharing_cuts_caregiver_access_and_only_patient_can_restore(client):
    ctok, pid = setup(client)
    ptok = patient_login(client, pid, "2468").json()["access_token"]
    assert consent(client, ptok, pid, "caregiver_sharing", False).status_code == 201
    assert client.get(f"/patients/{pid}", headers=auth(ctok)).status_code == 403
    assert client.get("/patients", headers=auth(ctok)).json() == []
    assert consent(client, ctok, pid, "caregiver_sharing", True).status_code == 403  # caregiver can't re-grant
    assert client.get(f"/patients/{pid}", headers=auth(ptok)).status_code == 200      # patient unaffected
    assert consent(client, ptok, pid, "caregiver_sharing", True).status_code == 201
    assert client.get(f"/patients/{pid}", headers=auth(ctok)).status_code == 200


def test_audit_trail_covers_key_actions(client):
    ctok, pid = setup(client)
    ptok = patient_login(client, pid, "2468").json()["access_token"]
    patient_login(client, pid, "0000")
    client.post(f"/patients/{pid}/pairing-codes", headers=auth(ptok))
    consent(client, ptok, pid, "analytics", True)
    actions = {l["action"] for l in client.get(f"/patients/{pid}/audit-logs", headers=auth(ptok)).json()}
    assert {"patient.create", "login.success", "pin.failure", "pairing.create", "consent.grant"} <= actions


def test_audit_log_never_contains_secrets(client):
    ctok, pid = setup(client)
    ptok = patient_login(client, pid, "2468").json()["access_token"]
    patient_login(client, pid, "1357")
    code = client.post(f"/patients/{pid}/pairing-codes", headers=auth(ptok)).json()["code"]
    other = register(client, "o@example.com")["access_token"]
    client.post("/pairing/redeem", headers=auth(other), json={"code": code})
    client.post("/pairing/redeem", headers=auth(other), json={"code": "QQQQ-QQQQ"})
    client.put(f"/patients/{pid}/pin", headers=auth(ptok), json={"new_pin": "8642", "current_pin": "2468"})
    from sqlalchemy import select
    from app.models import AuditLog
    with client.Session() as s:
        blob = json.dumps([(a.action, a.details, a.entity_id) for a in s.scalars(select(AuditLog))], default=str)
    for secret in ["2468", "1357", "8642", code.replace("-", ""), "QQQQ", PASSWORD]:
        assert secret not in blob


def test_audit_entries_carry_request_id(client):
    ctok, pid = setup(client)
    logs = client.get(f"/patients/{pid}/audit-logs", headers=auth(ctok)).json()
    assert logs and all(l["request_id"] for l in logs)


def test_failed_logins_audited_without_actor(client):
    register(client)
    client.post("/auth/caregivers/login", json={"email": "cg@example.com", "password": "wrongwrongwrong"})
    from sqlalchemy import select
    from app.models import AuditLog
    with client.Session() as s:
        row = s.scalar(select(AuditLog).where(AuditLog.action == "login.failure"))
        assert row is not None and row.actor_user_id is None and "cg@example.com" not in str(row.entity_id)
