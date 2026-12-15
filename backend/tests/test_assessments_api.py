import math
import uuid
from datetime import datetime, time, timedelta, timezone

from sqlalchemy import select

from app.models import AuditLog, GameCatalogue, GameResult, GameSession
from tests.conftest import auth, register, setup_patient

GAMES = (("memory_matching", 2), ("number_sequence", 3))


def seed(client, pid, *, acc=lambda d: 0.8, rt=lambda d: 2000.0, dpw=lambda d: 6, abandon=lambda d, i: False):
    """Insert a deterministic play history ending today (d = days relative to today)."""
    today = datetime.now(timezone.utc).date()
    with client.Session() as s:
        ids = {g.code: g.id for g in s.scalars(select(GameCatalogue))}
        n = 0
        for d in range(-55, 1):
            if d % 7 >= dpw(d):
                continue
            game, diff = GAMES[n % 2]
            n += 1
            done = not abandon(d, n)
            started = datetime.combine(today + timedelta(days=d), time(12), tzinfo=timezone.utc)
            a = min(1, max(0, acc(d) + 0.03 * math.sin(d)))
            sess = GameSession(patient_id=uuid.UUID(pid), game_id=ids[game], difficulty=diff, started_at=started,
                               ended_at=started + timedelta(minutes=5), status="completed" if done else "abandoned")
            s.add(sess); s.flush()
            s.add(GameResult(session_id=sess.id, patient_id=uuid.UUID(pid), score=int(a * 100),
                             accuracy=a if done else 0.3, avg_response_ms=rt(d) * (1 + 0.04 * math.cos(d)),
                             error_count=0, completed=done))
        s.commit()


def allow_analytics(client, ptok, pid, granted=True):
    r = client.post(f"/patients/{pid}/consents", headers=auth(ptok),
                    json={"purpose": "analytics", "granted": granted, "policy_version": "v1"})
    assert r.status_code == 201


def run(client, ctok, pid, **body):
    return client.post(f"/patients/{pid}/assessments", headers=auth(ctok), json=body)


def test_requires_analytics_consent_and_is_audited(client):
    ctok, ptok, pid = setup_patient(client)
    r = run(client, ctok, pid)
    assert r.status_code == 403 and r.json()["error"]["code"] == "consent_required"
    with client.Session() as s:
        assert s.scalar(select(AuditLog).where(AuditLog.action == "assessment.blocked_no_consent")) is not None
    allow_analytics(client, ptok, pid)
    assert run(client, ctok, pid).status_code == 201
    allow_analytics(client, ptok, pid, granted=False)  # withdrawn again
    assert run(client, ctok, pid).status_code == 403


def test_empty_history_says_not_enough_data(client):
    ctok, ptok, pid = setup_patient(client)
    allow_analytics(client, ptok, pid)
    r = run(client, ctok, pid)
    body = r.json()
    assert r.status_code == 201 and body["level"] == "not_enough_data"
    assert body["is_diagnostic"] is False and body["method"] == "baseline_v1"
    assert "not a diagnosis" in body["disclaimer"] and body["data_quality"]["sufficient"] is False
    assert all(i["status"] == "insufficient_data" for i in body["indicators"])


def test_stable_history_has_no_flags(client):
    ctok, ptok, pid = setup_patient(client)
    allow_analytics(client, ptok, pid)
    seed(client, pid)
    body = run(client, ctok, pid).json()
    assert body["level"] == "no_change_noted" and not any(i["flagged"] for i in body["indicators"])


def test_sustained_drop_is_flagged_stored_and_listed(client):
    ctok, ptok, pid = setup_patient(client)
    allow_analytics(client, ptok, pid)
    seed(client, pid, acc=lambda d: 0.55 if d >= -13 else 0.80)
    body = run(client, ctok, pid).json()
    acc = next(i for i in body["indicators"] if i["key"] == "accuracy")
    assert body["level"] == "some_change_noted" and acc["flagged"] and acc["value"] < -15
    listed = client.get(f"/patients/{pid}/assessments", headers=auth(ctok)).json()
    assert [x["id"] for x in listed] == [body["id"]]
    assert client.get(f"/patients/{pid}/assessments/{body['id']}", headers=auth(ctok)).json()["summary"] == body["summary"]


def test_a_non_sustained_dip_is_not_flagged(client):
    ctok, ptok, pid = setup_patient(client)
    allow_analytics(client, ptok, pid)
    seed(client, pid, acc=lambda d: 0.35 if -13 <= d <= -7 else 0.80)
    body = run(client, ctok, pid).json()
    assert body["level"] == "no_change_noted"


def test_only_this_patients_games_are_used(client):
    ctok, ptok, pid = setup_patient(client, "a@example.com", name="A")
    c2, p2, pid2 = setup_patient(client, "b@example.com", pin="5555", name="B")
    allow_analytics(client, ptok, pid)
    seed(client, pid)  # A is stable
    seed(client, pid2, acc=lambda d: 0.4 if d >= -13 else 0.8)  # B dropped, B has no consent record for analytics
    assert run(client, ctok, pid).json()["level"] == "no_change_noted"


def test_backdated_run_and_future_date_rejected(client):
    ctok, ptok, pid = setup_patient(client)
    allow_analytics(client, ptok, pid)
    seed(client, pid)
    past = (datetime.now(timezone.utc) - timedelta(days=10)).date().isoformat()
    r = run(client, ctok, pid, as_of=past)
    assert r.status_code == 201 and r.json()["period_end"] == past
    future = (datetime.now(timezone.utc) + timedelta(days=3)).date().isoformat()
    assert run(client, ctok, pid, as_of=future).json()["error"]["code"] == "invalid_date"


def test_patients_never_see_assessments(client):
    ctok, ptok, pid = setup_patient(client)
    allow_analytics(client, ptok, pid)
    aid = run(client, ctok, pid).json()["id"]
    for call in (client.post(f"/patients/{pid}/assessments", headers=auth(ptok), json={}),
                 client.get(f"/patients/{pid}/assessments", headers=auth(ptok)),
                 client.get(f"/patients/{pid}/assessments/{aid}", headers=auth(ptok)),
                 client.get(f"/patients/{pid}/assessments/{aid}/clinician-report", headers=auth(ptok)),
                 client.post(f"/patients/{pid}/assessments/{aid}/request-review", headers=auth(ptok), json={})):
        assert call.status_code == 403


def test_outsiders_and_cross_patient_ids_are_blocked(client):
    c1, p1, pid1 = setup_patient(client, "a@example.com", name="A")
    c2, p2, pid2 = setup_patient(client, "b@example.com", pin="5555", name="B")
    allow_analytics(client, p1, pid1)
    allow_analytics(client, p2, pid2)
    aid = run(client, c1, pid1).json()["id"]
    outsider = c2
    assert client.get(f"/patients/{pid1}/assessments", headers=auth(outsider)).status_code == 403
    assert client.get(f"/patients/{pid1}/assessments/{aid}", headers=auth(outsider)).status_code == 403
    assert run(client, outsider, pid1).status_code == 403
    # own patient path with someone else's assessment id
    assert client.get(f"/patients/{pid2}/assessments/{aid}", headers=auth(c2)).status_code == 404
    assert client.get(f"/patients/{pid1}/assessments").status_code == 401


def test_clinician_review_workflow(client):
    ctok, ptok, pid = setup_patient(client)
    allow_analytics(client, ptok, pid)
    aid = run(client, ctok, pid).json()["id"]
    base = f"/patients/{pid}/assessments/{aid}"
    assert client.get(base, headers=auth(ctok)).json()["clinician_review_status"] == "not_requested"
    # cannot record a review that was never requested
    assert client.post(f"{base}/review", headers=auth(ctok), json={"reviewer_name": "Dr X", "note": "ok"}).status_code == 409
    r = client.post(f"{base}/request-review", headers=auth(ctok), json={"note": "Family is worried about forgetting names"})
    assert r.json()["clinician_review_status"] == "pending" and r.json()["review_requested_at"]
    again = client.post(f"{base}/request-review", headers=auth(ctok), json={})  # idempotent
    assert again.status_code == 200 and again.json()["clinician_review_status"] == "pending"
    done = client.post(f"{base}/review", headers=auth(ctok), json={"reviewer_name": "Dr Rao", "note": "Seen; routine follow-up"})
    d = done.json()
    assert d["clinician_review_status"] == "reviewed" and d["reviewed_by_name"] == "Dr Rao" and d["reviewed_at"]
    assert client.post(f"{base}/request-review", headers=auth(ctok), json={}).status_code == 409
    assert client.post(f"{base}/review", headers=auth(ctok), json={"reviewer_name": "Dr Y", "note": "again"}).status_code == 409
    assert client.post(f"{base}/review", headers=auth(ctok), json={"reviewer_name": "", "note": "x"}).status_code == 422
    with client.Session() as s:
        actions = {a.action for a in s.scalars(select(AuditLog))}
    assert {"assessment.run", "assessment.review_requested", "assessment.review_recorded"} <= actions


def test_clinician_report_content(client):
    ctok, ptok, pid = setup_patient(client, name="Asha")
    allow_analytics(client, ptok, pid)
    seed(client, pid, acc=lambda d: 0.55 if d >= -13 else 0.80)
    aid = run(client, ctok, pid).json()["id"]
    rep = client.get(f"/patients/{pid}/assessments/{aid}/clinician-report", headers=auth(ctok)).json()
    assert rep["report_type"] == "activity_summary_for_clinician" and rep["patient"]["preferred_name"] == "Asha"
    assert rep["method"]["validated"] is False and "not machine learning" in rep["method"]["kind"]
    assert rep["is_diagnostic"] is False and "not a diagnosis" in rep["disclaimer"]
    assert len(rep["weekly_activity"]) >= 6 and rep["weekly_activity"][0]["games_started"] > 0
    assert rep["result"]["level"] == "some_change_noted" and rep["limitations"] and rep["how_to_read"]
    with client.Session() as s:
        assert s.scalar(select(AuditLog).where(AuditLog.action == "assessment.clinician_report")) is not None


def test_api_wording_is_descriptive_not_diagnostic(client):
    ctok, ptok, pid = setup_patient(client)
    allow_analytics(client, ptok, pid)
    seed(client, pid, acc=lambda d: 0.5 if d >= -13 else 0.8, rt=lambda d: 3500.0 if d >= -13 else 2000.0)
    body = run(client, ctok, pid).json()
    text = " ".join([body["summary"], *body["caveats"], *[i["message"] for i in body["indicators"]]]).lower()
    for w in ("dementia", "alzheimer", "decline", "deteriorat", "impair", "risk of", "diagnosed with"):
        assert w not in text
    assert body["level"] == "several_changes_noted"


def test_abandoned_games_are_included_as_completion_signal(client):
    ctok, ptok, pid = setup_patient(client)
    allow_analytics(client, ptok, pid)
    seed(client, pid, abandon=lambda d, i: d >= -13 and i % 2 == 0)
    body = run(client, ctok, pid).json()
    comp = next(i for i in body["indicators"] if i["key"] == "completion")
    assert comp["flagged"]
