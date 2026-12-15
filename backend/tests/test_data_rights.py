import json
import uuid
from datetime import datetime, timedelta, timezone

from sqlalchemy import func, select

from app.models import (AuditLog, CognitiveAssessment, ConsentRecord, FamilyMember, GameResult, GameSession, Notification,
                        Patient, Reminder, User)
from tests.conftest import auth, iso, new_patient, patient_login, register, setup_patient


def fill(client, ctok, ptok, pid):
    client.post(f"/patients/{pid}/reminders", headers=auth(ctok), json={"kind": "meal", "title": "Lunch", "scheduled_at": iso(60)})
    client.post(f"/patients/{pid}/family-members", headers=auth(ctok), json={"name": "Ravi", "relationship_label": "Son"})
    client.post(f"/patients/{pid}/memories", headers=auth(ctok), json={"title": "Wedding"})
    s = client.post(f"/patients/{pid}/game-sessions", headers=auth(ptok), json={"game_code": "number_sequence", "difficulty": 2, "started_at": iso(-10)}).json()
    client.post(f"/patients/{pid}/game-sessions/{s['id']}/result", headers=auth(ptok), json={"score": 60, "accuracy": 0.6, "avg_response_ms": 2000.0, "error_count": 2})
    client.post(f"/patients/{pid}/emergency-alerts", headers=auth(ptok), json={"message": "help"})
    client.post(f"/patients/{pid}/consents", headers=auth(ptok), json={"purpose": "analytics", "granted": True, "policy_version": "v1"})
    client.post(f"/patients/{pid}/assessments", headers=auth(ctok), json={})


def counts(client, pid):
    u = uuid.UUID(pid)
    with client.Session() as s:
        return {
            "patient": s.scalar(select(func.count()).select_from(Patient).where(Patient.id == u)),
            "reminders": s.scalar(select(func.count()).select_from(Reminder).where(Reminder.patient_id == u)),
            "family": s.scalar(select(func.count()).select_from(FamilyMember).where(FamilyMember.patient_id == u)),
            "sessions": s.scalar(select(func.count()).select_from(GameSession).where(GameSession.patient_id == u)),
            "results": s.scalar(select(func.count()).select_from(GameResult).where(GameResult.patient_id == u)),
            "consents": s.scalar(select(func.count()).select_from(ConsentRecord).where(ConsentRecord.patient_id == u)),
            "alerts": s.scalar(select(func.count()).select_from(Notification).where(Notification.patient_id == u)),
            "assessments": s.scalar(select(func.count()).select_from(CognitiveAssessment).where(CognitiveAssessment.patient_id == u)),
        }


def test_export_contains_the_data_and_none_of_the_secrets(client):
    ctok, ptok, pid = setup_patient(client, pin="2468")
    fill(client, ctok, ptok, pid)
    r = client.get(f"/patients/{pid}/export", headers=auth(ctok))
    assert r.status_code == 200
    d = r.json()
    assert d["patient"]["preferred_name"] == "Asha" and d["export_format"].startswith("cognitive-care-patient-export")
    assert [x["title"] for x in d["reminders"]] == ["Lunch"] and d["family_members"][0]["name"] == "Ravi"
    assert d["game_sessions"][0]["result"]["score"] == 60 and d["alerts"] and d["assessments"] and len(d["consents"]) >= 2
    assert d["caregivers"][0]["is_primary"] is True
    text = json.dumps(d).lower()
    for secret in ("pin_hash", "password_hash", "scrypt$", "code_hash", "2468", "@example.com", "access_token", "jwt"):
        assert secret not in text, secret
    assert any(a["action"] == "patient.export" for a in client.get(f"/patients/{pid}/audit-logs", headers=auth(ctok)).json())


def test_patient_can_export_their_own_data_and_outsiders_cannot(client):
    ctok, ptok, pid = setup_patient(client, "a@example.com")
    other = register(client, "b@example.com")["access_token"]
    assert client.get(f"/patients/{pid}/export", headers=auth(ptok)).status_code == 200
    assert client.get(f"/patients/{pid}/export", headers=auth(other)).status_code == 403
    assert client.get(f"/patients/{pid}/export").status_code == 401


def test_erase_requires_the_patients_name(client):
    ctok, ptok, pid = setup_patient(client, name="Asha")
    r = client.post(f"/patients/{pid}/erase", headers=auth(ctok), json={"confirm_name": "asha"})  # wrong case
    assert r.status_code == 422 and r.json()["error"]["code"] == "confirmation_mismatch"
    assert client.post(f"/patients/{pid}/erase", headers=auth(ctok), json={}).status_code == 422
    assert counts(client, pid)["patient"] == 1


def test_only_the_patient_or_the_primary_caregiver_can_erase(client):
    ctok, ptok, pid = setup_patient(client, "a@example.com")
    code = client.post(f"/patients/{pid}/pairing-codes", headers=auth(ptok)).json()["code"]
    second = register(client, "b@example.com")["access_token"]
    client.post("/pairing/redeem", headers=auth(second), json={"code": code})
    outsider = register(client, "c@example.com")["access_token"]
    assert client.post(f"/patients/{pid}/erase", headers=auth(second), json={"confirm_name": "Asha"}).status_code == 403
    assert client.post(f"/patients/{pid}/erase", headers=auth(outsider), json={"confirm_name": "Asha"}).status_code == 403
    assert counts(client, pid)["patient"] == 1


def test_primary_caregiver_erases_everything_and_only_that_patient(client):
    ctok, ptok, pid = setup_patient(client, "a@example.com", name="Asha")
    c2, p2, pid2 = setup_patient(client, "b@example.com", pin="5555", name="Bimal")
    fill(client, ctok, ptok, pid)
    fill(client, c2, p2, pid2)
    before_other = counts(client, pid2)
    assert counts(client, pid)["reminders"] == 1 and counts(client, pid)["results"] == 1

    r = client.post(f"/patients/{pid}/erase", headers=auth(ctok), json={"confirm_name": "Asha"})
    assert r.status_code == 200 and r.json()["erased"] is True and r.json()["not_erased"]

    assert set(counts(client, pid).values()) == {0}  # every table is empty for that patient
    assert counts(client, pid2) == before_other  # the other patient is untouched
    assert client.get("/patients", headers=auth(ctok)).json() == []
    assert client.get(f"/patients/{pid}", headers=auth(ctok)).status_code == 403
    assert patient_login(client, pid, "1234").status_code == 401  # the patient can no longer sign in
    assert client.get("/auth/me", headers=auth(ptok)).status_code == 401  # and old tokens stop working
    with client.Session() as s:
        row = s.scalar(select(AuditLog).where(AuditLog.action == "patient.erase"))
        assert row is not None and row.patient_id is None and row.details == {"by": "primary_caregiver"}
        assert s.scalar(select(func.count()).select_from(User).where(User.display_name == "Asha", User.role == "patient")) == 0


def test_the_patient_can_erase_their_own_data(client):
    ctok, ptok, pid = setup_patient(client, name="Asha")
    fill(client, ctok, ptok, pid)
    r = client.post(f"/patients/{pid}/erase", headers=auth(ptok), json={"confirm_name": "Asha"})
    assert r.status_code == 200
    assert set(counts(client, pid).values()) == {0}
    with client.Session() as s:
        assert s.scalar(select(AuditLog).where(AuditLog.action == "patient.erase")).details == {"by": "patient"}
    assert client.get(f"/patients/{pid}", headers=auth(ctok)).status_code == 403
