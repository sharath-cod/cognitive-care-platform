from datetime import date, datetime, timedelta, timezone

import pytest
from sqlalchemy.exc import IntegrityError

from app.models import (
    AuditLog, CognitiveAssessment, ConsentRecord, Device, GameResult, GameSession,
    LanguagePreference, PairingCode, Patient, PatientCaregiverLink, Caregiver,
    Reminder, SyncRecord, User,
)
from tests.conftest import make_game, make_patient

NOW = datetime.now(timezone.utc)


def expect_integrity(s, obj):
    s.add(obj)
    with pytest.raises(IntegrityError):
        s.flush()
    s.rollback()


def test_non_patient_user_requires_email(session):
    expect_integrity(session, User(role="caregiver", display_name="X"))


def test_invalid_role_rejected(session):
    expect_integrity(session, User(role="hacker", display_name="X", email="a@b.c"))


def test_duplicate_email_rejected(session):
    session.add(User(role="caregiver", display_name="A", email="a@b.c")); session.flush()
    expect_integrity(session, User(role="caregiver", display_name="B", email="a@b.c"))


def test_one_patient_profile_per_user(session):
    u, _ = make_patient(session)
    expect_integrity(session, Patient(user_id=u.id, preferred_name="dup"))


def test_game_result_ranges(session):
    _, p = make_patient(session); g = make_game(session)
    gs = GameSession(patient_id=p.id, game_id=g.id, difficulty=1, started_at=NOW)
    session.add(gs); session.flush()
    expect_integrity(session, GameResult(session_id=gs.id, patient_id=p.id, score=-1, accuracy=0.5))
    expect_integrity(session, GameResult(session_id=gs.id, patient_id=p.id, score=5, accuracy=1.5))


def test_one_result_per_session(session):
    _, p = make_patient(session); g = make_game(session)
    gs = GameSession(patient_id=p.id, game_id=g.id, difficulty=1, started_at=NOW)
    session.add(gs); session.flush()
    session.add(GameResult(session_id=gs.id, patient_id=p.id, score=5, accuracy=0.5)); session.flush()
    expect_integrity(session, GameResult(session_id=gs.id, patient_id=p.id, score=6, accuracy=0.6))


def test_session_cannot_end_before_start(session):
    _, p = make_patient(session); g = make_game(session)
    expect_integrity(session, GameSession(
        patient_id=p.id, game_id=g.id, difficulty=1, started_at=NOW, ended_at=NOW - timedelta(hours=1)))


def test_assessment_can_never_be_diagnostic(session):
    _, p = make_patient(session)
    expect_integrity(session, CognitiveAssessment(
        patient_id=p.id, period_start=date(2026, 1, 1), period_end=date(2026, 1, 7),
        method="baseline_v1", indicators={}, is_diagnostic=True))


def test_assessment_period_order(session):
    _, p = make_patient(session)
    expect_integrity(session, CognitiveAssessment(
        patient_id=p.id, period_start=date(2026, 2, 1), period_end=date(2026, 1, 1),
        method="baseline_v1", indicators={}))


def test_pairing_code_hash_unique_and_expiry_valid(session):
    _, p = make_patient(session)
    session.add(PairingCode(patient_id=p.id, code_hash="h1", expires_at=NOW + timedelta(minutes=10)))
    session.flush()
    expect_integrity(session, PairingCode(patient_id=p.id, code_hash="h1", expires_at=NOW + timedelta(minutes=10)))
    expect_integrity(session, PairingCode(patient_id=p.id, code_hash="h2", expires_at=NOW - timedelta(days=1)))


def test_link_unique_and_status(session):
    _, p = make_patient(session)
    cu = User(role="caregiver", display_name="C", email="c@x.y"); session.add(cu); session.flush()
    c = Caregiver(user_id=cu.id); session.add(c); session.flush()
    session.add(PatientCaregiverLink(patient_id=p.id, caregiver_id=c.id)); session.flush()
    expect_integrity(session, PatientCaregiverLink(patient_id=p.id, caregiver_id=c.id))
    expect_integrity(session, PatientCaregiverLink(patient_id=p.id, caregiver_id=c.id, status="weird"))


def test_consent_purpose_validated(session):
    _, p = make_patient(session)
    expect_integrity(session, ConsentRecord(
        patient_id=p.id, purpose="sell_data", granted=True, policy_version="1"))


def test_reminder_kind_validated(session):
    _, p = make_patient(session)
    expect_integrity(session, Reminder(patient_id=p.id, kind="nap", title="x", scheduled_at=NOW))


def test_sync_duplicate_prevention(session):
    import uuid
    _, p = make_patient(session)
    d = Device(patient_id=p.id, device_uuid="dev-1"); session.add(d); session.flush()
    kw = dict(patient_id=p.id, device_id=d.id, client_op_id="op-1", entity_type="game_result",
              entity_id=uuid.uuid4(), status="applied")
    session.add(SyncRecord(**kw)); session.flush()
    expect_integrity(session, SyncRecord(**kw))


def test_language_font_scale_range(session):
    _, p = make_patient(session)
    expect_integrity(session, LanguagePreference(patient_id=p.id, font_scale=9.0))


def test_foreign_key_enforced(session):
    import uuid
    expect_integrity(session, Patient(user_id=uuid.uuid4(), preferred_name="ghost"))


def test_cascade_delete_user_removes_patient_data(session):
    u, p = make_patient(session)
    session.add(Reminder(patient_id=p.id, kind="meal", title="lunch", scheduled_at=NOW)); session.flush()
    session.delete(u); session.flush()
    assert session.query(Patient).count() == 0 and session.query(Reminder).count() == 0


def test_audit_log_survives_actor_deletion(session):
    u, _ = make_patient(session)
    a = AuditLog(actor_user_id=u.id, action="login"); session.add(a); session.flush()
    session.delete(u); session.flush(); session.refresh(a)
    assert a.actor_user_id is None and session.query(AuditLog).count() == 1
