import uuid

import pytest

from app.languages import REGISTRY
from tests.conftest import auth, iso, register, setup_patient

REM = {"kind": "medicine", "title": "Morning tablet", "scheduled_at": "2030-01-01T08:00:00+05:30",
       "recurrence_rule": "FREQ=DAILY"}


def test_reminder_crud_by_caregiver(client):
    ctok, ptok, pid = setup_patient(client)
    r = client.post(f"/patients/{pid}/reminders", headers=auth(ctok), json=REM)
    assert r.status_code == 201 and r.json()["is_active"] is True
    rid = r.json()["id"]
    assert client.get(f"/patients/{pid}/reminders/{rid}", headers=auth(ptok)).json()["title"] == "Morning tablet"
    upd = client.put(f"/patients/{pid}/reminders/{rid}", headers=auth(ctok),
                     json={**REM, "title": "Evening tablet", "is_active": False})
    assert upd.status_code == 200 and upd.json()["title"] == "Evening tablet" and upd.json()["is_active"] is False
    assert client.delete(f"/patients/{pid}/reminders/{rid}", headers=auth(ctok)).status_code == 204
    assert client.get(f"/patients/{pid}/reminders", headers=auth(ctok)).json() == []
    assert client.get(f"/patients/{pid}/reminders/{rid}", headers=auth(ctok)).status_code == 404
    assert client.delete(f"/patients/{pid}/reminders/{rid}", headers=auth(ctok)).status_code == 404
    assert client.put(f"/patients/{pid}/reminders/{rid}", headers=auth(ctok), json=REM).status_code == 404


def test_patient_can_manage_own_reminders(client):
    _, ptok, pid = setup_patient(client)
    r = client.post(f"/patients/{pid}/reminders", headers=auth(ptok), json={**REM, "kind": "custom"})
    assert r.status_code == 201
    assert len(client.get(f"/patients/{pid}/reminders", headers=auth(ptok)).json()) == 1


@pytest.mark.parametrize("patch", [
    {"kind": "nap"}, {"title": ""}, {"scheduled_at": "2030-01-01T08:00:00"},
    {"recurrence_rule": "EVERY DAY"}, {"recurrence_rule": "FREQ=SECONDLY"}, {"notes": "x" * 2001},
])
def test_reminder_validation(client, patch):
    ctok, _, pid = setup_patient(client)
    assert client.post(f"/patients/{pid}/reminders", headers=auth(ctok), json={**REM, **patch}).status_code == 422


def test_client_supplied_id_and_conflict(client):
    ctok, _, pid = setup_patient(client)
    rid = str(uuid.uuid4())
    assert client.post(f"/patients/{pid}/reminders", headers=auth(ctok), json={**REM, "id": rid}).json()["id"] == rid
    again = client.post(f"/patients/{pid}/reminders", headers=auth(ctok), json={**REM, "id": rid})
    assert again.status_code == 409 and again.json()["error"]["code"] == "already_exists"


def test_cross_patient_ids_are_isolated(client):
    c1, _, p1 = setup_patient(client, "a@example.com", name="A")
    c2, _, p2 = setup_patient(client, "b@example.com", pin="5555", name="B")
    rid = client.post(f"/patients/{p1}/reminders", headers=auth(c1), json=REM).json()["id"]
    assert client.get(f"/patients/{p2}/reminders/{rid}", headers=auth(c2)).status_code == 404
    assert client.put(f"/patients/{p2}/reminders/{rid}", headers=auth(c2), json=REM).status_code == 409
    assert client.delete(f"/patients/{p2}/reminders/{rid}", headers=auth(c2)).status_code == 409
    assert client.get(f"/patients/{p1}/reminders/{rid}", headers=auth(c1)).status_code == 200


def test_outsiders_blocked_on_all_resource_routes(client):
    ctok, _, pid = setup_patient(client)
    other = register(client, "x@example.com")["access_token"]
    h = auth(other)
    for path in ("reminders", "memories", "family-members"):
        assert client.get(f"/patients/{pid}/{path}", headers=h).status_code == 403
        assert client.post(f"/patients/{pid}/{path}", headers=h, json={}).status_code == 403
    assert client.get(f"/patients/{pid}/language-preferences", headers=h).status_code == 403
    assert client.get(f"/patients/{pid}/devices", headers=h).status_code == 403
    assert client.post(f"/patients/{pid}/emergency-alerts", headers=h, json={}).status_code == 403


def test_memory_records(client):
    ctok, ptok, pid = setup_patient(client)
    m = client.post(f"/patients/{pid}/memories", headers=auth(ptok),
                    json={"title": "Wedding", "description": "Guwahati 1975", "occurred_on": "1975-02-10",
                          "media_uri": "file:///photos/wedding.jpg"})
    assert m.status_code == 201 and m.json()["occurred_on"] == "1975-02-10"
    assert len(client.get(f"/patients/{pid}/memories", headers=auth(ctok)).json()) == 1


@pytest.mark.parametrize("uri", ["javascript:alert(1)", "file:///a b.jpg", "ftp://x/y", "https://x y"])
def test_unsafe_media_uri_rejected(client, uri):
    ctok, _, pid = setup_patient(client)
    assert client.post(f"/patients/{pid}/memories", headers=auth(ctok),
                       json={"title": "t", "media_uri": uri}).status_code == 422


def test_family_member_and_face_consent_rules(client):
    ctok, ptok, pid = setup_patient(client)
    fam = {"name": "Ravi", "relationship_label": "Son", "photo_uri": "file:///p/ravi.jpg"}
    assert client.post(f"/patients/{pid}/family-members", headers=auth(ctok), json=fam).status_code == 201
    # referencing a consent that does not exist / is not face_recognition is refused
    bad = client.post(f"/patients/{pid}/family-members", headers=auth(ctok),
                      json={**fam, "face_consent_id": str(uuid.uuid4())})
    assert bad.status_code == 422 and bad.json()["error"]["code"] == "invalid_face_consent"
    analytics = client.post(f"/patients/{pid}/consents", headers=auth(ptok),
                            json={"purpose": "analytics", "granted": True, "policy_version": "v1"})
    from sqlalchemy import select
    from app.models import ConsentRecord
    with client.Session() as s:
        aid = s.scalar(select(ConsentRecord.id).where(ConsentRecord.purpose == "analytics"))
    wrong = client.post(f"/patients/{pid}/family-members", headers=auth(ctok),
                        json={**fam, "face_consent_id": str(aid)})  # a consent of the wrong purpose
    assert wrong.status_code == 422 and wrong.json()["error"]["code"] == "invalid_face_consent"
    # real face consent works; after withdrawal new enrolment is refused
    assert client.post(f"/patients/{pid}/consents", headers=auth(ptok),
                       json={"purpose": "face_recognition", "granted": True, "policy_version": "v1"}).status_code == 201
    with client.Session() as s:
        cid = s.scalar(select(ConsentRecord.id).where(ConsentRecord.purpose == "face_recognition"))
    ok = client.post(f"/patients/{pid}/family-members", headers=auth(ctok), json={**fam, "face_consent_id": str(cid)})
    assert ok.status_code == 201
    client.post(f"/patients/{pid}/consents", headers=auth(ptok),
                json={"purpose": "face_recognition", "granted": False, "policy_version": "v1"})
    refused = client.post(f"/patients/{pid}/family-members", headers=auth(ctok),
                          json={**fam, "name": "Sita", "face_consent_id": str(cid)})
    assert refused.status_code == 422 and refused.json()["error"]["code"] == "consent_withdrawn"


# ---- languages ---------------------------------------------------------------
def test_language_registry_separates_capabilities_and_claims_nothing_tested():
    from tests.conftest import PASSWORD  # noqa
    from fastapi.testclient import TestClient
    from app.main import create_app
    reg = TestClient(create_app()).get("/languages").json()
    codes = [r["code"] for r in reg]
    assert codes == ["en", "hi", "as", "mni", "kha", "brx", "lus", "grt", "trp"]
    assert all(set(r) >= {"interface_translation", "speech_recognition", "speech_synthesis"} for r in reg)
    assert not any("tested" in (r["speech_recognition"], r["speech_synthesis"], r["interface_translation"]) for r in reg)


def test_language_preferences_rules(client, monkeypatch):
    ctok, ptok, pid = setup_patient(client)
    assert client.get(f"/patients/{pid}/language-preferences", headers=auth(ctok)).json()["interface_language"] == "en"
    ok = client.put(f"/patients/{pid}/language-preferences", headers=auth(ptok),
                    json={"interface_language": "hi", "font_scale": 1.5, "high_contrast": True})
    assert ok.status_code == 200 and ok.json()["font_scale"] == 1.5
    assert client.get(f"/patients/{pid}", headers=auth(ptok)).json()["primary_language"] == "hi"
    def put(**kw):
        return client.put(f"/patients/{pid}/language-preferences", headers=auth(ptok),
                          json={"interface_language": "en", **kw})
    assert put(interface_language="mni").json()["error"]["code"] == "language_not_supported"  # planned only
    assert put(interface_language="xx").status_code == 422
    assert put(speech_recognition_language="en").json()["error"]["code"] == "language_not_supported"  # untested
    assert put(tts_language="hi").json()["error"]["code"] == "language_not_supported"
    assert put(font_scale=5).status_code == 422
    monkeypatch.setitem(REGISTRY["en"], "stt", "tested")  # speech only after real testing
    assert put(speech_recognition_language="en").status_code == 200
