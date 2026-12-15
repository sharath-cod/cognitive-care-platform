import uuid

import jwt
from fastapi import Depends, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.errors import AppError
from app.core.security import decode_access_token
from app.db import get_db
from app.models import Caregiver, ConsentRecord, Patient, PatientCaregiverLink, User
from app.services.audit import audit

bearer = HTTPBearer(auto_error=False)


def get_current_user(creds: HTTPAuthorizationCredentials | None = Depends(bearer),
                     db: Session = Depends(get_db)) -> User:
    if creds is None:
        raise AppError(401, "not_authenticated", "Authentication required")
    try:
        claims = decode_access_token(creds.credentials)
        user = db.get(User, uuid.UUID(claims["sub"]))
    except (jwt.PyJWTError, ValueError):
        raise AppError(401, "invalid_token", "Invalid or expired token")
    if user is None or not user.is_active or user.role != claims.get("role"):
        raise AppError(401, "invalid_token", "Invalid or expired token")
    return user


def current_caregiver(user: User = Depends(get_current_user), db: Session = Depends(get_db)) -> Caregiver:
    if user.role != "caregiver":
        raise AppError(403, "forbidden", "Caregiver account required")
    cg = db.scalar(select(Caregiver).where(Caregiver.user_id == user.id))
    if cg is None:
        raise AppError(403, "forbidden", "Caregiver account required")
    return cg


def has_consent(db: Session, patient_id: uuid.UUID, purpose: str) -> bool:
    """Latest consent record for the purpose wins (consent is append-only)."""
    latest = db.scalar(
        select(ConsentRecord).where(ConsentRecord.patient_id == patient_id,
                                    ConsentRecord.purpose == purpose)
        .order_by(ConsentRecord.created_at.desc()).limit(1))
    return bool(latest and latest.granted)


class Access:
    """Result of an authorised patient lookup."""
    def __init__(self, patient: Patient, user: User, caregiver: Caregiver | None):
        self.patient, self.user, self.caregiver = patient, user, caregiver

    @property
    def is_patient(self) -> bool:
        return self.caregiver is None


def patient_access(patient_id: uuid.UUID, request: Request,
                   user: User = Depends(get_current_user), db: Session = Depends(get_db)) -> Access:
    """Patients: only themselves. Caregivers: active link AND current
    caregiver_sharing consent. Everything else is denied (and audited)."""
    patient = db.get(Patient, patient_id)
    allowed, caregiver = False, None
    if patient is not None:
        if user.role == "patient":
            allowed = patient.user_id == user.id
        elif user.role == "caregiver":
            caregiver = db.scalar(select(Caregiver).where(Caregiver.user_id == user.id))
            link = caregiver and db.scalar(select(PatientCaregiverLink).where(
                PatientCaregiverLink.patient_id == patient.id,
                PatientCaregiverLink.caregiver_id == caregiver.id,
                PatientCaregiverLink.status == "active"))
            allowed = bool(link) and has_consent(db, patient.id, "caregiver_sharing")
    if not allowed:
        audit(db, "access.denied", actor=user, patient_id=patient.id if patient else None,
              entity_type="patient", entity_id=patient_id, details={"path": request.url.path})
        db.commit()
        # Same response whether the patient exists or not: no existence leak.
        raise AppError(403, "forbidden", "You do not have access to this patient")
    return Access(patient, user, caregiver)
