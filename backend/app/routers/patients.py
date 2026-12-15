import uuid

from fastapi import APIRouter, Depends, Response
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.errors import AppError
from app.core.security import hash_secret, verify_secret
from app.core.time import utcnow
from app.db import get_db
from app.deps import Access, current_caregiver, get_current_user, has_consent, patient_access
from app.models import (AuditLog, Caregiver, ConsentRecord, LanguagePreference, Patient,
                        PatientCaregiverLink, User)
from app.schemas import (AuditOut, CaregiverLinkOut, PatientCreate, PatientOut, PatientUpdate,
                         PinChange)
from app.services.audit import audit

router = APIRouter(prefix="/patients", tags=["patients"])


@router.post("", response_model=PatientOut, status_code=201)
def create_patient(body: PatientCreate, cg: Caregiver = Depends(current_caregiver),
                   user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    if not body.caregiver_sharing_consent:
        raise AppError(400, "consent_required",
                       "Consent to share data with the caregiver is required to create a profile")
    pu = User(role="patient", display_name=body.preferred_name)
    db.add(pu); db.flush()
    patient = Patient(user_id=pu.id, preferred_name=body.preferred_name, birth_year=body.birth_year,
                      pin_hash=hash_secret(body.pin), primary_language=body.primary_language)
    db.add(patient); db.flush()
    db.add(LanguagePreference(patient_id=patient.id, interface_language=body.primary_language))
    db.add(PatientCaregiverLink(patient_id=patient.id, caregiver_id=cg.id, is_primary=True))
    db.add(ConsentRecord(patient_id=patient.id, purpose="caregiver_sharing", granted=True,
                         policy_version=body.policy_version, recorded_by_user_id=user.id,
                         created_at=utcnow()))
    audit(db, "patient.create", actor=user, patient_id=patient.id, entity_type="patient",
          entity_id=patient.id)
    db.commit()
    return patient


@router.get("", response_model=list[PatientOut])
def list_patients(user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    if user.role == "patient":
        return list(db.scalars(select(Patient).where(Patient.user_id == user.id)))
    cg = db.scalar(select(Caregiver).where(Caregiver.user_id == user.id))
    if cg is None:
        return []
    rows = db.scalars(select(Patient).join(PatientCaregiverLink,
                                           PatientCaregiverLink.patient_id == Patient.id)
                      .where(PatientCaregiverLink.caregiver_id == cg.id,
                             PatientCaregiverLink.status == "active"))
    # Hide patients whose caregiver_sharing consent was withdrawn.
    return [p for p in rows if has_consent(db, p.id, "caregiver_sharing")]


@router.get("/{patient_id}", response_model=PatientOut)
def get_patient(a: Access = Depends(patient_access)):
    return a.patient


@router.patch("/{patient_id}", response_model=PatientOut)
def update_patient(body: PatientUpdate, a: Access = Depends(patient_access), db: Session = Depends(get_db)):
    changes = body.model_dump(exclude_unset=True)
    for k, v in changes.items():
        if v is None and k == "preferred_name":
            raise AppError(422, "validation_error", "preferred_name cannot be null")
        setattr(a.patient, k, v)
    audit(db, "patient.update", actor=a.user, patient_id=a.patient.id, entity_type="patient",
          entity_id=a.patient.id, details={"fields": sorted(changes)})
    db.commit()
    return a.patient


@router.put("/{patient_id}/pin", status_code=204)
def change_pin(body: PinChange, a: Access = Depends(patient_access), db: Session = Depends(get_db)):
    if a.is_patient and not verify_secret(body.current_pin or "", a.patient.pin_hash):
        audit(db, "pin.change_failed", actor=a.user, patient_id=a.patient.id)
        db.commit()
        raise AppError(401, "invalid_credentials", "Current PIN is incorrect")
    a.patient.pin_hash = hash_secret(body.new_pin)
    a.patient.failed_pin_attempts, a.patient.locked_until = 0, None
    audit(db, "pin.change", actor=a.user, patient_id=a.patient.id,
          details={"by": "patient" if a.is_patient else "caregiver"})
    db.commit()
    return Response(status_code=204)


@router.get("/{patient_id}/caregivers", response_model=list[CaregiverLinkOut])
def list_caregivers(a: Access = Depends(patient_access), db: Session = Depends(get_db)):
    rows = db.execute(
        select(PatientCaregiverLink, User.display_name, Caregiver.phone)
        .join(Caregiver, Caregiver.id == PatientCaregiverLink.caregiver_id)
        .join(User, User.id == Caregiver.user_id)
        .where(PatientCaregiverLink.patient_id == a.patient.id,
               PatientCaregiverLink.status == "active")).all()
    return [CaregiverLinkOut(caregiver_id=l.caregiver_id, display_name=n,
                             relationship_label=l.relationship_label, is_primary=l.is_primary,
                             phone=ph if a.is_patient else None)
            for l, n, ph in rows]


@router.delete("/{patient_id}/caregivers/{caregiver_id}", status_code=204)
def revoke_caregiver(caregiver_id: uuid.UUID, a: Access = Depends(patient_access),
                     db: Session = Depends(get_db)):
    link = db.scalar(select(PatientCaregiverLink).where(
        PatientCaregiverLink.patient_id == a.patient.id,
        PatientCaregiverLink.caregiver_id == caregiver_id,
        PatientCaregiverLink.status == "active"))
    if link is None:
        raise AppError(404, "not_found", "No active link")
    mine = a.caregiver is not None and a.caregiver.id == caregiver_id
    my_link = None if a.is_patient else db.scalar(select(PatientCaregiverLink).where(
        PatientCaregiverLink.patient_id == a.patient.id,
        PatientCaregiverLink.caregiver_id == a.caregiver.id))
    if not (a.is_patient or mine or (my_link and my_link.is_primary)):
        raise AppError(403, "forbidden", "Only the patient, the primary caregiver, or the caregiver themselves can revoke")
    link.status, link.revoked_at = "revoked", utcnow()
    audit(db, "link.revoke", actor=a.user, patient_id=a.patient.id, entity_type="caregiver",
          entity_id=caregiver_id)
    db.commit()
    return Response(status_code=204)


@router.get("/{patient_id}/audit-logs", response_model=list[AuditOut])
def audit_logs(limit: int = 50, a: Access = Depends(patient_access), db: Session = Depends(get_db)):
    limit = max(1, min(limit, 200))
    return list(db.scalars(select(AuditLog).where(AuditLog.patient_id == a.patient.id)
                           .order_by(AuditLog.created_at.desc()).limit(limit)))
