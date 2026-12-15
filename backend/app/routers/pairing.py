import uuid
from datetime import timedelta

from fastapi import APIRouter, Depends, Response
from sqlalchemy import select, update
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.errors import AppError
from app.core.security import (format_pairing_code, generate_pairing_code, hash_pairing_code)
from app.core.time import as_utc, utcnow
from app.db import get_db
from app.deps import Access, current_caregiver, get_current_user, has_consent, patient_access
from app.models import Caregiver, PairingCode, Patient, PatientCaregiverLink, User
from app.schemas import PairingCodeOut, RedeemRequest
from app.services.audit import audit, recent_count

router = APIRouter(tags=["pairing"])


@router.post("/patients/{patient_id}/pairing-codes", response_model=PairingCodeOut, status_code=201)
def create_code(a: Access = Depends(patient_access), db: Session = Depends(get_db)):
    now = utcnow()
    # Only one live code at a time: revoke older unredeemed ones.
    db.execute(update(PairingCode).where(
        PairingCode.patient_id == a.patient.id, PairingCode.redeemed_at.is_(None),
        PairingCode.revoked_at.is_(None)).values(revoked_at=now)
        .execution_options(synchronize_session=False))
    raw = generate_pairing_code()
    pc = PairingCode(patient_id=a.patient.id, code_hash=hash_pairing_code(raw),
                     expires_at=now + timedelta(minutes=get_settings().pairing_ttl_minutes))
    db.add(pc); db.flush()
    audit(db, "pairing.create", actor=a.user, patient_id=a.patient.id, entity_type="pairing_code",
          entity_id=pc.id)  # raw code is never logged
    db.commit()
    return PairingCodeOut(id=pc.id, code=format_pairing_code(raw), expires_at=pc.expires_at)


@router.delete("/patients/{patient_id}/pairing-codes/{code_id}", status_code=204)
def revoke_code(code_id: uuid.UUID, a: Access = Depends(patient_access), db: Session = Depends(get_db)):
    pc = db.scalar(select(PairingCode).where(PairingCode.id == code_id,
                                             PairingCode.patient_id == a.patient.id))
    if pc is None:
        raise AppError(404, "not_found", "Pairing code not found")
    if pc.redeemed_at is not None:
        raise AppError(409, "already_redeemed", "Code was already used")
    if pc.revoked_at is None:
        pc.revoked_at = utcnow()
    audit(db, "pairing.revoke", actor=a.user, patient_id=a.patient.id, entity_type="pairing_code",
          entity_id=pc.id)
    db.commit()
    return Response(status_code=204)


@router.post("/pairing/redeem")
def redeem(body: RedeemRequest, cg: Caregiver = Depends(current_caregiver),
           user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    s = get_settings()
    if recent_count(db, "pairing.redeem_failed", minutes=s.pairing_failure_window_minutes,
                    actor_id=user.id) >= s.pairing_max_failures:
        raise AppError(429, "pairing_throttled", "Too many invalid codes. Try again later.")

    def fail(reason: str):
        audit(db, "pairing.redeem_failed", actor=user, details={"reason": reason})
        db.commit()
        # Same message for every reason: do not reveal which codes exist.
        raise AppError(400, "invalid_pairing_code", "Invalid, expired or already used code")

    now = utcnow()
    pc = db.scalar(select(PairingCode).where(PairingCode.code_hash == hash_pairing_code(body.code)))
    if pc is None:
        fail("unknown")
    if pc.revoked_at is not None:
        fail("revoked")
    if pc.redeemed_at is not None:
        fail("already_used")
    if as_utc(pc.expires_at) <= now:
        fail("expired")
    if not has_consent(db, pc.patient_id, "caregiver_sharing"):
        audit(db, "pairing.redeem_blocked_no_consent", actor=user, patient_id=pc.patient_id)
        db.commit()
        raise AppError(403, "consent_required", "The patient has not consented to caregiver access")
    # Atomic single-use claim: only one concurrent redeemer can flip redeemed_at.
    claimed = db.execute(update(PairingCode).where(
        PairingCode.id == pc.id, PairingCode.redeemed_at.is_(None), PairingCode.revoked_at.is_(None),
        PairingCode.expires_at > now).values(redeemed_at=now, redeemed_by_caregiver_id=cg.id)
        .execution_options(synchronize_session=False))
    if claimed.rowcount != 1:
        db.rollback()
        fail("race_lost")
    link = db.scalar(select(PatientCaregiverLink).where(
        PatientCaregiverLink.patient_id == pc.patient_id, PatientCaregiverLink.caregiver_id == cg.id))
    if link is None:
        db.add(PatientCaregiverLink(patient_id=pc.patient_id, caregiver_id=cg.id))
    else:
        link.status, link.revoked_at = "active", None
    audit(db, "pairing.redeem", actor=user, patient_id=pc.patient_id, entity_type="pairing_code",
          entity_id=pc.id)
    db.commit()
    patient = db.get(Patient, pc.patient_id)
    return {"patient_id": patient.id, "preferred_name": patient.preferred_name}
