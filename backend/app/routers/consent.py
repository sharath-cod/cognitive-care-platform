from fastapi import APIRouter, Depends
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.time import utcnow
from app.db import get_db
from app.deps import Access, patient_access
from app.models import ConsentRecord
from app.schemas import ConsentIn, ConsentOut, ConsentState
from app.services.audit import audit

router = APIRouter(prefix="/patients/{patient_id}/consents", tags=["consent"])


def _out(r: ConsentRecord) -> ConsentOut:
    return ConsentOut(purpose=r.purpose, granted=r.granted, policy_version=r.policy_version,
                      recorded_at=r.created_at)


@router.post("", response_model=ConsentOut, status_code=201)
def record_consent(body: ConsentIn, a: Access = Depends(patient_access), db: Session = Depends(get_db)):
    """Append-only. Withdrawal is a new row with granted=false, never an edit."""
    rec = ConsentRecord(patient_id=a.patient.id, purpose=body.purpose, granted=body.granted,
                        policy_version=body.policy_version, recorded_by_user_id=a.user.id,
                        created_at=utcnow())
    db.add(rec); db.flush()
    audit(db, "consent.grant" if body.granted else "consent.withdraw", actor=a.user,
          patient_id=a.patient.id, entity_type="consent", entity_id=rec.id,
          details={"purpose": body.purpose, "by": "patient" if a.is_patient else "caregiver"})
    db.commit()
    return _out(rec)


@router.get("", response_model=ConsentState)
def get_consents(a: Access = Depends(patient_access), db: Session = Depends(get_db)):
    rows = list(db.scalars(select(ConsentRecord).where(ConsentRecord.patient_id == a.patient.id)
                           .order_by(ConsentRecord.created_at.desc())))
    latest: dict[str, ConsentRecord] = {}
    for r in rows:  # newest first
        latest.setdefault(r.purpose, r)
    return ConsentState(current=[_out(r) for r in latest.values()], history=[_out(r) for r in rows])
