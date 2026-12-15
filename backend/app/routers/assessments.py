"""Non-diagnostic activity-trend assessments. Caregiver-only: patients never see these.
Requires the patient's current `analytics` consent."""
import uuid
from datetime import timedelta

from fastapi import APIRouter, Depends
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.ai.baseline import ALGORITHM_VERSION, AssessmentConfig, DISCLAIMER
from app.core.errors import AppError
from app.core.time import utcnow
from app.db import get_db
from app.deps import Access, has_consent, patient_access
from app.models import CognitiveAssessment
from app.schemas import (AssessmentOut, AssessmentRunIn, ReviewRecordIn, ReviewRequestIn)
from app.services.assessment import assessment_out, build_records, run_assessment, weekly_overview
from app.services.audit import audit

router = APIRouter(prefix="/patients/{patient_id}/assessments", tags=["assessments"])


def caregiver_access(a: Access = Depends(patient_access)) -> Access:
    if a.is_patient:
        raise AppError(403, "forbidden", "Activity assessments are for caregivers")
    return a


def _get(db: Session, a: Access, assessment_id: uuid.UUID) -> CognitiveAssessment:
    row = db.get(CognitiveAssessment, assessment_id)
    if row is None or row.patient_id != a.patient.id:
        raise AppError(404, "not_found", "Assessment not found")
    return row


@router.post("", response_model=AssessmentOut, status_code=201)
def run(body: AssessmentRunIn, a: Access = Depends(caregiver_access), db: Session = Depends(get_db)):
    if not has_consent(db, a.patient.id, "analytics"):
        audit(db, "assessment.blocked_no_consent", actor=a.user, patient_id=a.patient.id)
        db.commit()
        raise AppError(403, "consent_required", "The patient has not consented to activity summaries (analytics)")
    today = utcnow().date()
    as_of = body.as_of or today
    if as_of > today:
        raise AppError(422, "invalid_date", "as_of cannot be in the future")
    result, recent_start = run_assessment(db, a.patient.id, as_of)
    row = CognitiveAssessment(
        patient_id=a.patient.id, period_start=recent_start, period_end=as_of, method=ALGORITHM_VERSION,
        indicators=result, summary=result["summary"], is_diagnostic=False, created_at=utcnow(), updated_at=utcnow())
    db.add(row); db.flush()
    audit(db, "assessment.run", actor=a.user, patient_id=a.patient.id, entity_type="assessment",
          entity_id=row.id, details={"level": result["level"], "algorithm": ALGORITHM_VERSION})
    db.commit()
    return assessment_out(row)


@router.get("", response_model=list[AssessmentOut])
def list_assessments(limit: int = 20, a: Access = Depends(caregiver_access), db: Session = Depends(get_db)):
    rows = db.scalars(select(CognitiveAssessment).where(CognitiveAssessment.patient_id == a.patient.id)
                      .order_by(CognitiveAssessment.created_at.desc()).limit(max(1, min(limit, 100))))
    return [assessment_out(r) for r in rows]


@router.get("/{assessment_id}", response_model=AssessmentOut)
def get_assessment(assessment_id: uuid.UUID, a: Access = Depends(caregiver_access), db: Session = Depends(get_db)):
    return assessment_out(_get(db, a, assessment_id))


@router.post("/{assessment_id}/request-review", response_model=AssessmentOut)
def request_review(assessment_id: uuid.UUID, body: ReviewRequestIn, a: Access = Depends(caregiver_access),
                   db: Session = Depends(get_db)):
    row = _get(db, a, assessment_id)
    if row.clinician_review_status == "reviewed":
        raise AppError(409, "already_reviewed", "This assessment has already been reviewed")
    if row.clinician_review_status == "not_requested":
        row.clinician_review_status, row.review_requested_at = "pending", utcnow()
        if body.note:
            row.review_note = body.note
        row.updated_at = utcnow()
        audit(db, "assessment.review_requested", actor=a.user, patient_id=a.patient.id,
              entity_type="assessment", entity_id=row.id)
        db.commit()
    return assessment_out(row)


@router.post("/{assessment_id}/review", response_model=AssessmentOut)
def record_review(assessment_id: uuid.UUID, body: ReviewRecordIn, a: Access = Depends(caregiver_access),
                  db: Session = Depends(get_db)):
    """Records that a clinician looked at this. The reviewer name is SELF-REPORTED and not verified:
    there are no clinician accounts yet."""
    row = _get(db, a, assessment_id)
    if row.clinician_review_status != "pending":
        raise AppError(409, "review_not_requested", "A review must be requested before it can be recorded")
    row.clinician_review_status, row.reviewed_at = "reviewed", utcnow()
    row.reviewed_by_name, row.review_note, row.updated_at = body.reviewer_name.strip(), body.note.strip(), utcnow()
    audit(db, "assessment.review_recorded", actor=a.user, patient_id=a.patient.id,
          entity_type="assessment", entity_id=row.id)
    db.commit()
    return assessment_out(row)


@router.get("/{assessment_id}/clinician-report")
def clinician_report(assessment_id: uuid.UUID, a: Access = Depends(caregiver_access), db: Session = Depends(get_db)):
    """A plain, shareable summary for a clinician: the same numbers plus a week-by-week table of the activity."""
    row = _get(db, a, assessment_id)
    out = assessment_out(row)
    span = AssessmentConfig().recent_days + AssessmentConfig().baseline_days
    weekly = weekly_overview(build_records(db, a.patient.id, row.period_end - timedelta(days=span), row.period_end))
    audit(db, "assessment.clinician_report", actor=a.user, patient_id=a.patient.id,
          entity_type="assessment", entity_id=row.id)
    db.commit()
    return {
        "report_type": "activity_summary_for_clinician",
        "generated_at": utcnow(),
        "patient": {"preferred_name": a.patient.preferred_name, "birth_year": a.patient.birth_year},
        "period": {"recent_start": row.period_start, "recent_end": row.period_end},
        "method": {"name": ALGORITHM_VERSION, "kind": "transparent rule-based comparison, not machine learning",
                   "validated": False, "thresholds": out["thresholds"]},
        "result": {"level": out["level"], "summary": out["summary"], "indicators": out["indicators"],
                   "data_quality": out["data_quality"]},
        "weekly_activity": weekly,
        "how_to_read": [
            "Each indicator compares the last 14 days with the 42 days before, for this person only.",
            "Accuracy and speed compare the same game at the same level, because levels adapt automatically.",
            "A change is reported only if it appears in both halves of the recent period.",
        ],
        "limitations": out["caveats"],
        "review": {"status": out["clinician_review_status"], "reviewed_by_self_reported": out["reviewed_by_name"],
                   "note": out["review_note"], "reviewed_at": out["reviewed_at"]},
        "is_diagnostic": False,
        "disclaimer": DISCLAIMER,
    }
