"""Access to and erasure of a patient's data (data-protection rights).

Export: the patient or any authorised caregiver. Erase: the patient, or the patient's PRIMARY caregiver acting for them,
and only after typing the patient's name. Secrets (PIN/password hashes, pairing-code hashes) are never exported.
"""
from fastapi import APIRouter, Depends
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.errors import AppError
from app.core.time import utcnow
from app.db import get_db
from app.deps import Access, patient_access
from app.models import (AuditLog, Caregiver, CognitiveAssessment, ConsentRecord, Device, FamilyMember, GameCatalogue,
                        GameResult, GameSession, LanguagePreference, MemoryRecord, Notification, PatientCaregiverLink,
                        ProgressHistory, Reminder, User)
from app.schemas import EraseIn
from app.services.audit import audit

router = APIRouter(prefix="/patients/{patient_id}", tags=["data-rights"])


def _iso(v):
    return v.isoformat() if hasattr(v, "isoformat") else v


@router.get("/export")
def export_data(a: Access = Depends(patient_access), db: Session = Depends(get_db)):
    p = a.patient
    pid = p.id
    sessions = db.execute(
        select(GameSession, GameCatalogue.code, GameResult)
        .join(GameCatalogue, GameCatalogue.id == GameSession.game_id)
        .outerjoin(GameResult, GameResult.session_id == GameSession.id)
        .where(GameSession.patient_id == pid).order_by(GameSession.started_at)).all()
    caregivers = db.execute(
        select(User.display_name, PatientCaregiverLink)
        .join(Caregiver, Caregiver.user_id == User.id)
        .join(PatientCaregiverLink, PatientCaregiverLink.caregiver_id == Caregiver.id)
        .where(PatientCaregiverLink.patient_id == pid)).all()
    lp = db.scalar(select(LanguagePreference).where(LanguagePreference.patient_id == pid))
    games = {g.id: g.code for g in db.scalars(select(GameCatalogue))}
    out = {
        "export_format": "cognitive-care-patient-export/1",
        "generated_at": utcnow().isoformat(),
        "notes": ["Includes everything the server holds about this patient.",
                  "Data stored only on the patient's phone (for example photos) is not on the server and is not included.",
                  "PIN and password hashes and pairing-code hashes are never exported."],
        "patient": {"id": str(pid), "preferred_name": p.preferred_name, "birth_year": p.birth_year,
                    "primary_language": p.primary_language, "created_at": _iso(p.created_at)},
        "language_preferences": None if lp is None else {
            "interface_language": lp.interface_language, "speech_recognition_language": lp.speech_recognition_language,
            "tts_language": lp.tts_language, "font_scale": lp.font_scale, "high_contrast": lp.high_contrast},
        "caregivers": [{"display_name": n, "relationship": l.relationship_label, "is_primary": l.is_primary,
                        "status": l.status, "linked_at": _iso(l.created_at), "revoked_at": _iso(l.revoked_at)} for n, l in caregivers],
        "consents": [{"purpose": c.purpose, "granted": c.granted, "policy_version": c.policy_version, "recorded_at": _iso(c.created_at)}
                     for c in db.scalars(select(ConsentRecord).where(ConsentRecord.patient_id == pid).order_by(ConsentRecord.created_at))],
        "devices": [{"device_uuid": d.device_uuid, "platform": d.platform, "app_version": d.app_version, "last_seen_at": _iso(d.last_seen_at)}
                    for d in db.scalars(select(Device).where(Device.patient_id == pid))],
        "game_sessions": [{"id": str(s.id), "game": code, "difficulty": s.difficulty, "started_at": _iso(s.started_at),
                           "ended_at": _iso(s.ended_at), "status": s.status,
                           "result": None if r is None else {"score": r.score, "accuracy": r.accuracy, "avg_response_ms": r.avg_response_ms,
                                                              "error_count": r.error_count, "completed": r.completed, "metrics": r.metrics}}
                          for s, code, r in sessions],
        "progress_history": [{"date": _iso(x.period_date), "game": games.get(x.game_id), "sessions": x.sessions_count,
                              "avg_score": x.avg_score, "avg_accuracy": x.avg_accuracy, "avg_response_ms": x.avg_response_ms}
                             for x in db.scalars(select(ProgressHistory).where(ProgressHistory.patient_id == pid))],
        "reminders": [{"id": str(x.id), "kind": x.kind, "title": x.title, "notes": x.notes, "scheduled_at": _iso(x.scheduled_at),
                       "recurrence_rule": x.recurrence_rule, "is_active": x.is_active, "deleted_at": _iso(x.deleted_at)}
                      for x in db.scalars(select(Reminder).where(Reminder.patient_id == pid))],
        "memories": [{"id": str(x.id), "title": x.title, "description": x.description, "media_uri": x.media_uri,
                      "occurred_on": _iso(x.occurred_on), "deleted_at": _iso(x.deleted_at)}
                     for x in db.scalars(select(MemoryRecord).where(MemoryRecord.patient_id == pid))],
        "family_members": [{"id": str(x.id), "name": x.name, "relationship": x.relationship_label, "description": x.description,
                            "photo_uri": x.photo_uri, "deleted_at": _iso(x.deleted_at)}
                           for x in db.scalars(select(FamilyMember).where(FamilyMember.patient_id == pid))],
        "alerts": [{"kind": x.kind, "severity": x.severity, "title": x.title, "body": x.body, "created_at": _iso(x.created_at)}
                   for x in db.scalars(select(Notification).where(Notification.patient_id == pid))],
        "assessments": [{"id": str(x.id), "method": x.method, "period_start": _iso(x.period_start), "period_end": _iso(x.period_end),
                         "summary": x.summary, "details": x.indicators, "is_diagnostic": x.is_diagnostic,
                         "clinician_review_status": x.clinician_review_status, "reviewed_by_self_reported": x.reviewed_by_name,
                         "review_note": x.review_note} for x in db.scalars(select(CognitiveAssessment).where(CognitiveAssessment.patient_id == pid))],
        "audit_log": [{"action": x.action, "at": _iso(x.created_at), "entity_type": x.entity_type, "entity_id": x.entity_id, "request_id": x.request_id}
                      for x in db.scalars(select(AuditLog).where(AuditLog.patient_id == pid).order_by(AuditLog.created_at).limit(5000))],
    }
    audit(db, "patient.export", actor=a.user, patient_id=pid, entity_type="patient", entity_id=pid)
    db.commit()
    return out


@router.post("/erase")
def erase_data(body: EraseIn, a: Access = Depends(patient_access), db: Session = Depends(get_db)):
    """Permanently deletes the patient and everything linked to them. Cannot be undone."""
    p = a.patient
    if not a.is_patient:
        link = db.scalar(select(PatientCaregiverLink).where(
            PatientCaregiverLink.patient_id == p.id, PatientCaregiverLink.caregiver_id == a.caregiver.id,
            PatientCaregiverLink.status == "active"))
        if link is None or not link.is_primary:
            raise AppError(403, "forbidden", "Only the patient or their main caregiver can erase their data")
    if body.confirm_name.strip() != p.preferred_name:
        raise AppError(422, "confirmation_mismatch", "Type the patient's name exactly to confirm")
    patient_id, patient_user_id = p.id, p.user_id
    # The audit entry is kept so there is a record that an erasure happened. It holds no name or health data,
    # and its link to the patient is cleared by the database when the patient row is deleted.
    audit(db, "patient.erase", actor=a.user, patient_id=None, entity_type="patient", entity_id=patient_id,
          details={"by": "patient" if a.is_patient else "primary_caregiver"})
    db.flush()
    user = db.get(User, patient_user_id)
    db.delete(user)  # cascades through the foreign keys to the patient and all of their data
    db.commit()
    return {"erased": True, "patient_id": str(patient_id),
            "retained": ["A record that an erasure took place (no name, no health data)."],
            "not_erased": ["Data stored only on the patient's phone. Remove it by uninstalling the app or clearing its storage.",
                           "Backups of the database, until they expire."]}
