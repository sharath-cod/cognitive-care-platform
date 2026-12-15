import uuid
from datetime import datetime, timedelta, timezone

from tests.conftest import auth, iso, register, setup_patient


def start(client, ptok, pid, game="memory_matching", difficulty=2, sid=None, when=None):
    body = {"game_code": game, "difficulty": difficulty, "started_at": when or iso(-10)}
    if sid:
        body["id"] = sid
    return client.post(f"/patients/{pid}/game-sessions", headers=auth(ptok), json=body)


def finish(client, ptok, pid, sid, score=80, acc=0.8, rt=1500.0, **kw):
    return client.post(f"/patients/{pid}/game-sessions/{sid}/result", headers=auth(ptok),
                       json={"score": score, "accuracy": acc, "avg_response_ms": rt, "error_count": 2, **kw})


def test_catalogue_has_the_seven_games(client):
    ctok, _, _ = setup_patient(client)
    codes = [g["code"] for g in client.get("/games", headers=auth(ctok)).json()]
    assert codes == sorted(["memory_matching", "picture_recognition", "pattern_recognition", "word_association",
                            "number_sequence", "attention_training", "orientation"])
    assert client.get("/games").status_code == 401


def test_play_and_read_back(client):
    ctok, ptok, pid = setup_patient(client)
    s = start(client, ptok, pid)
    assert s.status_code == 201 and s.json()["status"] == "in_progress"
    r = finish(client, ptok, pid, s.json()["id"])
    assert r.status_code == 200 and r.json()["status"] == "completed" and r.json()["result"]["score"] == 80
    lst = client.get(f"/patients/{pid}/game-sessions", headers=auth(ctok)).json()
    assert len(lst) == 1 and lst[0]["game_code"] == "memory_matching" and lst[0]["result"]["accuracy"] == 0.8


def test_abandoned_session_status(client):
    _, ptok, pid = setup_patient(client)
    sid = start(client, ptok, pid).json()["id"]
    assert finish(client, ptok, pid, sid, completed=False).json()["status"] == "abandoned"


def test_session_creation_is_idempotent_with_client_id(client):
    _, ptok, pid = setup_patient(client)
    sid = str(uuid.uuid4())
    assert start(client, ptok, pid, sid=sid).status_code == 201
    assert start(client, ptok, pid, sid=sid).status_code == 201  # same session, no duplicate row
    assert len(client.get(f"/patients/{pid}/game-sessions", headers=auth(ptok)).json()) == 1


def test_result_submission_is_idempotent_first_write_wins(client):
    _, ptok, pid = setup_patient(client)
    sid = start(client, ptok, pid).json()["id"]
    finish(client, ptok, pid, sid, score=50)
    again = finish(client, ptok, pid, sid, score=99)
    assert again.json()["result"]["score"] == 50


def test_validation_rules(client):
    _, ptok, pid = setup_patient(client)
    assert start(client, ptok, pid, game="nope").json()["error"]["code"] == "unknown_game"
    assert start(client, ptok, pid, difficulty=9).json()["error"]["code"] == "difficulty_out_of_range"
    assert start(client, ptok, pid, when="2026-01-01T10:00:00").status_code == 422  # naive datetime
    sid = start(client, ptok, pid).json()["id"]
    assert finish(client, ptok, pid, sid, acc=1.5).status_code == 422
    assert finish(client, ptok, pid, sid, score=-1).status_code == 422
    assert finish(client, ptok, pid, sid, ended_at=iso(-600)).json()["error"]["code"] == "invalid_times"
    assert finish(client, ptok, pid, sid, metrics={"x": "y" * 9000}).status_code == 422


def test_caregiver_can_read_but_not_write_game_activity(client):
    ctok, ptok, pid = setup_patient(client)
    assert start(client, ctok, pid).status_code == 403
    sid = start(client, ptok, pid).json()["id"]
    assert finish(client, ctok, pid, sid).status_code == 403
    assert client.get(f"/patients/{pid}/game-sessions", headers=auth(ctok)).status_code == 200


def test_outsider_blocked_from_games_progress_reports(client):
    ctok, ptok, pid = setup_patient(client)
    other = register(client, "x@example.com")["access_token"]
    for path in (f"/patients/{pid}/game-sessions", f"/patients/{pid}/progress", f"/patients/{pid}/reports/summary"):
        assert client.get(path, headers=auth(other)).status_code == 403
    assert start(client, other, pid).status_code == 403


def test_other_patients_session_not_reachable(client):
    c1, p1, pid1 = setup_patient(client, "a@example.com", name="A")
    c2, p2, pid2 = setup_patient(client, "b@example.com", pin="5555", name="B")
    sid = start(client, p1, pid1).json()["id"]
    assert finish(client, p2, pid2, sid).status_code == 404


def test_progress_aggregates_per_day_and_game(client):
    ctok, ptok, pid = setup_patient(client)
    for score, acc, rt in ((60, 0.6, 2000.0), (80, 0.8, 1000.0)):
        sid = start(client, ptok, pid).json()["id"]
        finish(client, ptok, pid, sid, score=score, acc=acc, rt=rt)
    sid = start(client, ptok, pid, game="number_sequence").json()["id"]
    finish(client, ptok, pid, sid, score=10, acc=0.1, rt=None)
    abandoned = start(client, ptok, pid).json()["id"]
    finish(client, ptok, pid, abandoned, score=0, acc=0.0, completed=False)  # must not count
    rows = client.get(f"/patients/{pid}/progress", headers=auth(ctok)).json()
    mm = [r for r in rows if r["game_code"] == "memory_matching"][0]
    assert mm["sessions"] == 2 and mm["avg_score"] == 70 and abs(mm["avg_accuracy"] - 0.7) < 1e-9
    assert mm["avg_response_ms"] == 1500
    ns = [r for r in rows if r["game_code"] == "number_sequence"][0]
    assert ns["avg_response_ms"] is None
    only = client.get(f"/patients/{pid}/progress?game_code=number_sequence", headers=auth(ctok)).json()
    assert [r["game_code"] for r in only] == ["number_sequence"]


def test_progress_date_filter(client):
    ctok, ptok, pid = setup_patient(client)
    old = (datetime.now(timezone.utc) - timedelta(days=40)).isoformat()
    sid = start(client, ptok, pid, when=old).json()["id"]
    finish(client, ptok, pid, sid, ended_at=(datetime.now(timezone.utc) - timedelta(days=40, minutes=-5)).isoformat())
    sid = start(client, ptok, pid).json()["id"]
    finish(client, ptok, pid, sid)
    recent_from = (datetime.now(timezone.utc) - timedelta(days=7)).date().isoformat()
    assert len(client.get(f"/patients/{pid}/progress?from={recent_from}", headers=auth(ctok)).json()) == 1
    assert len(client.get(f"/patients/{pid}/progress", headers=auth(ctok)).json()) == 2


def test_summary_report(client):
    ctok, ptok, pid = setup_patient(client)
    empty = client.get(f"/patients/{pid}/reports/summary", headers=auth(ctok)).json()
    assert empty["overall"]["sessions"] == 0 and empty["overall"]["avg_score"] is None
    for score in (60, 80):
        finish(client, ptok, pid, start(client, ptok, pid).json()["id"], score=score)
    rep = client.get(f"/patients/{pid}/reports/summary?days=7", headers=auth(ctok)).json()
    assert rep["overall"]["sessions"] == 2 and rep["overall"]["avg_score"] == 70 and rep["active_days"] == 1
    assert rep["per_game"][0]["game_code"] == "memory_matching" and len(rep["weekly"]) >= 1
    assert "not a diagnosis" in rep["disclaimer"]
