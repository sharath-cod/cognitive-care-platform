"""Shared create/update/delete logic for caregiver/patient-managed records.
Used by both the REST routers and the sync endpoint so rules stay identical.

Conflict rule (documented in docs/SYNC.md): last-writer-wins by timestamp. A change
carrying `client_modified_at` older than the server row's `updated_at` is NOT applied
(status 'conflict'); the server row wins and is returned to the client.
"""
import uuid
from dataclasses import dataclass
from typing import Callable

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.errors import AppError
from app.core.time import as_utc, utcnow
from app.models import (ConsentRecord, FamilyMember, MemoryRecord, Patient, Reminder, User)
from app.schemas import FamilyIn, MemoryIn, ReminderIn


@dataclass
class Spec:
    entity_type: str
    Model: type
    In: type
    fields: tuple[str, ...]
    validate: Callable[[Session, Patient, dict], None] | None = None


def _validate_family(db: Session, patient: Patient, data: dict) -> None:
    cid = data.get("face_consent_id")
    if cid is None:
        return
    rec = db.get(ConsentRecord, cid)
    if rec is None or rec.patient_id != patient.id or rec.purpose != "face_recognition" or not rec.granted:
        raise AppError(422, "invalid_face_consent", "face_consent_id must be a granted face_recognition consent")
    latest = db.scalar(select(ConsentRecord).where(
        ConsentRecord.patient_id == patient.id, ConsentRecord.purpose == "face_recognition")
        .order_by(ConsentRecord.created_at.desc()).limit(1))
    if latest is None or not latest.granted:
        raise AppError(422, "consent_withdrawn", "Face recognition consent has been withdrawn")


SPECS: dict[str, Spec] = {
    "reminder": Spec("reminder", Reminder, ReminderIn,
                     ("kind", "title", "notes", "scheduled_at", "recurrence_rule", "is_active")),
    "memory_record": Spec("memory_record", MemoryRecord, MemoryIn,
                          ("title", "description", "media_uri", "occurred_on")),
    "family_member": Spec("family_member", FamilyMember, FamilyIn,
                          ("name", "relationship_label", "description", "photo_uri", "face_consent_id"),
                          _validate_family),
}


def _owned(obj, patient: Patient):
    if obj is not None and obj.patient_id != patient.id:
        raise AppError(409, "id_conflict", "ID already in use")  # never reveal other patients' data
    return obj


def upsert(db: Session, spec: Spec, patient: Patient, actor: User, entity_id: uuid.UUID, data: dict,
           *, client_modified_at=None, mode: str = "upsert"):
    """mode: 'create' (409 if exists), 'update' (404 if missing), 'upsert'.
    Returns (obj, status) with status in created | updated | conflict."""
    obj = _owned(db.get(spec.Model, entity_id), patient)
    if obj is None and mode == "update":
        raise AppError(404, "not_found", f"{spec.entity_type} not found")
    if obj is not None and mode == "create":
        raise AppError(409, "already_exists", f"{spec.entity_type} already exists")
    if obj is not None and mode == "update" and obj.deleted_at is not None and client_modified_at is None:
        raise AppError(404, "not_found", f"{spec.entity_type} not found")
    if spec.validate:
        spec.validate(db, patient, data)
    now = utcnow()
    if obj is None:
        extra = {"created_by_user_id": actor.id} if hasattr(spec.Model, "created_by_user_id") else {}
        obj = spec.Model(id=entity_id, patient_id=patient.id, created_at=now, updated_at=now, **extra,
                         **{f: data[f] for f in spec.fields if f in data})
        db.add(obj); db.flush()
        return obj, "created"
    if client_modified_at is not None and as_utc(obj.updated_at) > as_utc(client_modified_at):
        return obj, "conflict"
    for f in spec.fields:
        if f in data:
            setattr(obj, f, data[f])
    obj.deleted_at = None  # an accepted newer write resurrects a tombstone
    obj.updated_at = now
    db.flush()
    return obj, "updated"


def soft_delete(db: Session, spec: Spec, patient: Patient, entity_id: uuid.UUID, *, client_modified_at=None):
    obj = _owned(db.get(spec.Model, entity_id), patient)
    if obj is None or (obj.deleted_at is not None and client_modified_at is None):
        raise AppError(404, "not_found", f"{spec.entity_type} not found")
    if client_modified_at is not None and as_utc(obj.updated_at) > as_utc(client_modified_at):
        return obj, "conflict"
    if obj.deleted_at is None:
        obj.deleted_at = utcnow()
        obj.updated_at = obj.deleted_at
        db.flush()
    return obj, "deleted"
