from fastapi import APIRouter, Depends, Request
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.config import get_settings
from app.core.errors import AppError
from app.core.security import (DUMMY_HASH, create_access_token, email_key, hash_secret,
                               verify_secret)
from app.core.time import as_utc, utcnow
from app.db import get_db
from app.deps import get_current_user
from app.models import Caregiver, Patient, User
from app.schemas import CaregiverLogin, CaregiverRegister, PatientLogin, TokenOut
from app.services.audit import audit, recent_count
from datetime import timedelta

router = APIRouter(prefix="/auth", tags=["auth"])


def _token(user: User, *, patient: Patient | None = None, caregiver: Caregiver | None = None) -> TokenOut:
    s = get_settings()
    minutes = s.patient_token_minutes if user.role == "patient" else s.jwt_expire_minutes
    tok, ttl = create_access_token(user.id, user.role, minutes)
    return TokenOut(access_token=tok, expires_in=ttl, role=user.role, user_id=user.id,
                    patient_id=patient.id if patient else None,
                    caregiver_id=caregiver.id if caregiver else None)


@router.post("/caregivers/register", response_model=TokenOut, status_code=201)
def register_caregiver(body: CaregiverRegister, db: Session = Depends(get_db)):
    email = body.email.lower()
    user = User(role="caregiver", display_name=body.display_name, email=email,
                password_hash=hash_secret(body.password))
    try:
        db.add(user); db.flush()
    except IntegrityError:
        db.rollback()
        raise AppError(409, "email_taken", "An account with this email already exists")
    cg = Caregiver(user_id=user.id, phone=body.phone, organisation=body.organisation)
    db.add(cg); db.flush()
    audit(db, "caregiver.register", actor=user, entity_type="caregiver", entity_id=cg.id)
    db.commit()
    return _token(user, caregiver=cg)


@router.post("/caregivers/login", response_model=TokenOut)
def login_caregiver(body: CaregiverLogin, db: Session = Depends(get_db)):
    s = get_settings()
    key = email_key(body.email)
    if recent_count(db, "login.failure", minutes=s.login_failure_window_minutes,
                    entity_type="login_email", entity_id=key) >= s.login_max_failures:
        raise AppError(429, "login_throttled", "Too many failed attempts. Try again later.")
    user = db.scalar(select(User).where(User.email == body.email.lower(), User.role == "caregiver"))
    ok = verify_secret(body.password, user.password_hash if user else DUMMY_HASH)
    if not (user and ok and user.is_active):
        audit(db, "login.failure", entity_type="login_email", entity_id=key)
        db.commit()
        raise AppError(401, "invalid_credentials", "Invalid email or password")
    user.last_login_at = utcnow()
    cg = db.scalar(select(Caregiver).where(Caregiver.user_id == user.id))
    audit(db, "login.success", actor=user)
    db.commit()
    return _token(user, caregiver=cg)


@router.post("/patients/login", response_model=TokenOut)
def login_patient(body: PatientLogin, db: Session = Depends(get_db)):
    s = get_settings()
    patient = db.get(Patient, body.patient_id)
    user = db.get(User, patient.user_id) if patient else None
    if patient and user and user.is_active:
        locked = as_utc(patient.locked_until)
        if locked and locked > utcnow():
            audit(db, "pin.attempt_while_locked", actor=user, patient_id=patient.id)
            db.commit()
            raise AppError(429, "pin_locked", "Too many wrong PINs. Ask your caregiver or wait.",
                           {"retry_after_seconds": int((locked - utcnow()).total_seconds())})
    ok = verify_secret(body.pin, patient.pin_hash if patient else DUMMY_HASH)
    if not (patient and user and user.is_active and ok):
        if patient:
            patient.failed_pin_attempts += 1
            audit(db, "pin.failure", actor=user, patient_id=patient.id)
            if patient.failed_pin_attempts >= s.pin_max_attempts:
                patient.locked_until = utcnow() + timedelta(minutes=s.pin_lock_minutes)
                patient.failed_pin_attempts = 0
                audit(db, "pin.locked", actor=user, patient_id=patient.id)
        db.commit()
        raise AppError(401, "invalid_credentials", "Invalid patient or PIN")
    patient.failed_pin_attempts, patient.locked_until = 0, None
    user.last_login_at = utcnow()
    audit(db, "login.success", actor=user, patient_id=patient.id)
    db.commit()
    return _token(user, patient=patient)


@router.get("/me")
def me(user: User = Depends(get_current_user)):
    return {"user_id": user.id, "role": user.role, "display_name": user.display_name}
