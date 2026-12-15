import uuid

from tests.conftest import auth, iso, register, setup_patient

DEV = "device-abc"


def op(entity_type, entity_id=None, data=None, op="upsert", opid=None, modified=None):
    return {"client_op_id": opid or uuid.uuid4().hex, "entity_type": entity_type, "op": op,
            "entity_id": str(entity_id or uuid.uuid4()), "data": data or {},
            **({"client_modified_at": modified} if modified else {})}


def push(client, tok, ops, device=DEV):
    r = client.post("/sync/push", headers=auth(tok), json={"device_uuid": device, "platform": "android",
                                                           "app_version": "1.0", "operations": ops})
    assert r.status_code == 200, r.text
    return r.json()


def session_data(result=True, game="memory_matching"):
    d = {"game_code": game, "difficulty": 2, "started_at": iso(-20)}
    if result:
        d["result"] = {"score": 70, "accuracy": 0.7, "avg_response_ms": 1200, "error_count": 1,
                       "completed": True, "ended_at": iso(-15)}
    return d


REM = {"kind": "meal", "title": "Lunch", "scheduled_at": "2030-01-01T13:00:00+05:30"}


def test_push_game_session_with_result_then_visible_to_caregiver(client):
    ctok, ptok, pid = setup_patient(client)
    out = push(client, ptok, [op("game_session", data=session_data())])
    assert out["results"][0]["status"] == "applied"
    s = client.get(f"/patients/{pid}/game-sessions", headers=auth(ctok)).json()
    assert len(s) == 1 and s[0]["result"]["score"] == 70
    assert client.get(f"/patients/{pid}/progress", headers=auth(ctok)).json()[0]["sessions"] == 1


def test_duplicate_operation_is_not_applied_twice(client):
    ctok, ptok, pid = setup_patient(client)
    o = op("game_session", data=session_data())
    assert push(client, ptok, [o])["results"][0]["status"] == "applied"
    r = push(client, ptok, [o])["results"][0]
    assert r["status"] == "duplicate" and r["original_status"] == "applied"
    assert len(client.get(f"/patients/{pid}/game-sessions", headers=auth(ctok)).json()) == 1


def test_same_session_resent_under_new_op_id_is_duplicate(client):
    ctok, ptok, pid = setup_patient(client)
    sid = uuid.uuid4()
    push(client, ptok, [op("game_session", sid, session_data())])
    r = push(client, ptok, [op("game_session", sid, session_data())])["results"][0]
    assert r["status"] == "duplicate"
    assert len(client.get(f"/patients/{pid}/game-sessions", headers=auth(ctok)).json()) == 1


def test_result_can_arrive_after_session(client):
    ctok, ptok, pid = setup_patient(client)
    sid = uuid.uuid4()
    assert push(client, ptok, [op("game_session", sid, session_data(result=False))])["results"][0]["status"] == "applied"
    assert push(client, ptok, [op("game_session", sid, session_data())])["results"][0]["status"] == "applied"
    row = client.get(f"/patients/{pid}/game-sessions", headers=auth(ctok)).json()[0]
    assert row["result"]["score"] == 70 and row["status"] == "completed"


def test_batch_is_partial_not_all_or_nothing(client):
    ctok, ptok, pid = setup_patient(client)
    ops = [op("reminder", data=REM),
           op("game_session", data={**session_data(), "game_code": "nope"}),
           op("reminder", data={**REM, "kind": "nap"}),
           op("memory_record", data={"title": "Garden"})]
    res = push(client, ptok, ops)
    assert [r["status"] for r in res["results"]] == ["applied", "rejected", "rejected", "applied"]
    assert res["results"][1]["error"]["code"] == "unknown_game"
    assert res["results"][2]["error"]["code"] == "validation_error"
    assert res["counts"] == {"applied": 2, "rejected": 2}
    assert len(client.get(f"/patients/{pid}/reminders", headers=auth(ctok)).json()) == 1
    assert len(client.get(f"/patients/{pid}/memories", headers=auth(ctok)).json()) == 1


def test_rejected_op_is_recorded_and_not_retried(client):
    _, ptok, _ = setup_patient(client)
    bad = op("reminder", data={**REM, "kind": "nap"})
    assert push(client, ptok, [bad])["results"][0]["status"] == "rejected"
    again = push(client, ptok, [bad])["results"][0]
    assert again["status"] == "duplicate" and again["original_status"] == "rejected"


def test_offline_created_reminder_then_caregiver_edit_wins_over_stale_client(client):
    ctok, ptok, pid = setup_patient(client)
    rid = uuid.uuid4()
    push(client, ptok, [op("reminder", rid, REM, modified=iso(-60))])
    # caregiver edits online
    client.put(f"/patients/{pid}/reminders/{rid}", headers=auth(ctok), json={**REM, "title": "Early lunch"})
    # patient's phone (offline since an hour ago) pushes an older edit
    r = push(client, ptok, [op("reminder", rid, {**REM, "title": "Late lunch"}, modified=iso(-30))])["results"][0]
    assert r["status"] == "conflict" and r["server_state"]["title"] == "Early lunch"
    assert client.get(f"/patients/{pid}/reminders/{rid}", headers=auth(ctok)).json()["title"] == "Early lunch"


def test_newer_client_edit_is_applied(client):
    ctok, ptok, pid = setup_patient(client)
    rid = uuid.uuid4()
    push(client, ptok, [op("reminder", rid, REM)])
    r = push(client, ptok, [op("reminder", rid, {**REM, "title": "Changed"}, modified=iso(+5))])["results"][0]
    assert r["status"] == "applied"
    assert client.get(f"/patients/{pid}/reminders/{rid}", headers=auth(ctok)).json()["title"] == "Changed"


def test_delete_creates_tombstone_visible_in_pull(client):
    ctok, ptok, pid = setup_patient(client)
    rid = uuid.uuid4()
    push(client, ptok, [op("reminder", rid, REM)])
    client.delete(f"/patients/{pid}/reminders/{rid}", headers=auth(ctok))
    pulled = client.get(f"/sync/pull?device_uuid={DEV}", headers=auth(ptok)).json()
    item = [r for r in pulled["reminders"] if r["id"] == str(rid)][0]
    assert item["deleted_at"] is not None  # the phone learns it must remove it
    assert client.get(f"/patients/{pid}/reminders", headers=auth(ctok)).json() == []


def test_stale_delete_loses_to_newer_server_edit(client):
    ctok, ptok, pid = setup_patient(client)
    rid = uuid.uuid4()
    push(client, ptok, [op("reminder", rid, REM)])
    r = push(client, ptok, [op("reminder", rid, op="delete", modified=iso(-120))])["results"][0]
    assert r["status"] == "conflict"
    assert len(client.get(f"/patients/{pid}/reminders", headers=auth(ctok)).json()) == 1


def test_sync_delete_then_newer_write_resurrects(client):
    ctok, ptok, pid = setup_patient(client)
    rid = uuid.uuid4()
    push(client, ptok, [op("reminder", rid, REM)])
    assert push(client, ptok, [op("reminder", rid, op="delete", modified=iso(+1))])["results"][0]["status"] == "applied"
    assert client.get(f"/patients/{pid}/reminders", headers=auth(ctok)).json() == []
    assert push(client, ptok, [op("reminder", rid, REM, modified=iso(+2))])["results"][0]["status"] == "applied"
    assert len(client.get(f"/patients/{pid}/reminders", headers=auth(ctok)).json()) == 1


def test_pull_returns_only_changes_since_cursor(client):
    ctok, ptok, pid = setup_patient(client)
    client.post(f"/patients/{pid}/reminders", headers=auth(ctok), json=REM)
    first = client.get(f"/sync/pull?device_uuid={DEV}", headers=auth(ptok)).json()
    assert len(first["reminders"]) == 1 and first["language_preference"] is not None and not first["truncated"]
    future = iso(+10)
    nothing = client.get("/sync/pull", params={"device_uuid": DEV, "since": future}, headers=auth(ptok)).json()
    assert nothing["reminders"] == [] and nothing["language_preference"] is None
    client.post(f"/patients/{pid}/memories", headers=auth(ctok), json={"title": "New"})
    again = client.get("/sync/pull", params={"device_uuid": DEV, "since": first["next_since"]}, headers=auth(ptok)).json()
    assert [m["title"] for m in again["memory_records"]] == ["New"]


def test_pull_is_scoped_to_own_patient(client):
    c1, p1, pid1 = setup_patient(client, "a@example.com", name="A")
    c2, p2, pid2 = setup_patient(client, "b@example.com", pin="5555", name="B")
    client.post(f"/patients/{pid1}/reminders", headers=auth(c1), json=REM)
    assert client.get("/sync/pull?device_uuid=d2", headers=auth(p2)).json()["reminders"] == []


def test_sync_requires_patient_token(client):
    ctok, ptok, pid = setup_patient(client)
    assert client.post("/sync/push", headers=auth(ctok), json={"device_uuid": DEV, "operations": []}).status_code == 403
    assert client.get(f"/sync/pull?device_uuid={DEV}", headers=auth(ctok)).status_code == 403
    assert client.post("/sync/push", json={"device_uuid": DEV, "operations": []}).status_code == 401


def test_device_cannot_be_shared_between_patients(client):
    c1, p1, _ = setup_patient(client, "a@example.com", name="A")
    c2, p2, _ = setup_patient(client, "b@example.com", pin="5555", name="B")
    push(client, p1, [], device="shared")
    r = client.post("/sync/push", headers=auth(p2), json={"device_uuid": "shared", "operations": []})
    assert r.status_code == 409 and r.json()["error"]["code"] == "device_conflict"


def test_devices_listed_for_caregiver(client):
    ctok, ptok, pid = setup_patient(client)
    push(client, ptok, [], device="phone-1")
    devs = client.get(f"/patients/{pid}/devices", headers=auth(ctok)).json()
    assert devs[0]["device_uuid"] == "phone-1" and devs[0]["platform"] == "android" and devs[0]["last_seen_at"]


def test_cannot_overwrite_another_patients_record_via_sync(client):
    c1, p1, pid1 = setup_patient(client, "a@example.com", name="A")
    c2, p2, pid2 = setup_patient(client, "b@example.com", pin="5555", name="B")
    rid = client.post(f"/patients/{pid1}/reminders", headers=auth(c1), json=REM).json()["id"]
    r = push(client, p2, [op("reminder", rid, {**REM, "title": "Hijack"})], device="d2")["results"][0]
    assert r["status"] == "rejected" and r["error"]["code"] == "id_conflict"
    assert client.get(f"/patients/{pid1}/reminders/{rid}", headers=auth(c1)).json()["title"] == "Lunch"


def test_language_preference_sync_rules(client):
    ctok, ptok, pid = setup_patient(client)
    wrong_id = push(client, ptok, [op("language_preference", uuid.uuid4(), {"interface_language": "hi"})])
    assert wrong_id["results"][0]["error"]["code"] == "invalid_entity_id"
    ok = push(client, ptok, [op("language_preference", pid, {"interface_language": "hi", "font_scale": 1.4},
                                modified=iso(+1))])
    assert ok["results"][0]["status"] == "applied"
    stale = push(client, ptok, [op("language_preference", pid, {"interface_language": "en"}, modified=iso(-500))])
    assert stale["results"][0]["status"] == "conflict" and stale["results"][0]["server_state"]["interface_language"] == "hi"
    unsupported = push(client, ptok, [op("language_preference", pid, {"interface_language": "kha"})])
    assert unsupported["results"][0]["error"]["code"] == "language_not_supported"


def test_batch_size_limit_and_audit(client):
    ctok, ptok, pid = setup_patient(client)
    too_many = [op("memory_record", data={"title": "x"}) for _ in range(201)]
    assert client.post("/sync/push", headers=auth(ptok), json={"device_uuid": DEV, "operations": too_many}).status_code == 422
    push(client, ptok, [op("memory_record", data={"title": "x"})])
    actions = [l["action"] for l in client.get(f"/patients/{pid}/audit-logs", headers=auth(ctok)).json()]
    assert "sync.push" in actions


def test_game_sessions_cannot_be_deleted_via_sync(client):
    _, ptok, _ = setup_patient(client)
    r = push(client, ptok, [op("game_session", op="delete")])["results"][0]
    assert r["status"] == "rejected" and r["error"]["code"] == "unsupported_operation"


def test_offline_round_trip_scenario(client):
    """Phone works offline for a while, then reconnects: pushes play history, pulls caregiver changes."""
    ctok, ptok, pid = setup_patient(client)
    # caregiver prepares content while the phone is offline
    client.post(f"/patients/{pid}/reminders", headers=auth(ctok), json=REM)
    client.post(f"/patients/{pid}/family-members", headers=auth(ctok),
                json={"name": "Ravi", "relationship_label": "Son"})
    # the phone played three games offline
    ops = [op("game_session", data=session_data(game=g)) for g in ("memory_matching", "number_sequence", "orientation")]
    res = push(client, ptok, ops)
    assert res["counts"] == {"applied": 3}
    pulled = client.get(f"/sync/pull?device_uuid={DEV}", headers=auth(ptok)).json()
    assert len(pulled["reminders"]) == 1 and pulled["family_members"][0]["name"] == "Ravi"
    # retrying the whole batch after a network drop changes nothing
    retry = push(client, ptok, ops)
    assert retry["counts"] == {"duplicate": 3}
    assert len(client.get(f"/patients/{pid}/game-sessions", headers=auth(ctok)).json()) == 3
