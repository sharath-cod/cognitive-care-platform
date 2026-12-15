"""Reminders, memory records, family members (one generic CRUD factory),
plus language preferences and devices."""
import uuid

from fastapi import APIRouter, Depends, Response
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.errors import AppError
from app.core.time import utcnow
from app.db import get_db
from app.deps import Access, patient_access
from app.languages import REGISTRY, USABLE_INTERFACE, USABLE_SPEECH, registry_view
from app.models import Device, LanguagePreference
from app.schemas import (DeviceOut, FamilyOut, LanguagePrefIn, LanguagePrefOut, MemoryOut, ReminderOut)
from app.services.audit import audit
from app.services.entities import SPECS, soft_delete, upsert


def build_crud(path: str, entity_type: str, Out):
    spec = SPECS[entity_type]
    In = spec.In
    router = APIRouter(prefix=f"/patients/{{patient_id}}/{path}", tags=[path])

    @router.get("", response_model=list[Out])
    def list_items(limit: int = 200, offset: int = 0, a: Access = Depends(patient_access),
                   db: Session = Depends(get_db)):
        limit, offset = max(1, min(limit, 500)), max(0, offset)
        return list(db.scalars(select(spec.Model).where(
            spec.Model.patient_id == a.patient.id, spec.Model.deleted_at.is_(None))
            .order_by(spec.Model.created_at, spec.Model.id).limit(limit).offset(offset)))

    @router.post("", response_model=Out, status_code=201)
    def create_item(body: In, a: Access = Depends(patient_access), db: Session = Depends(get_db)):
        data = body.model_dump()
        eid = data.pop("id", None) or uuid.uuid4()
        obj, _ = upsert(db, spec, a.patient, a.user, eid, data, mode="create")
        audit(db, f"{entity_type}.create", actor=a.user, patient_id=a.patient.id,
              entity_type=entity_type, entity_id=obj.id)
        db.commit()
        return obj

    @router.get("/{item_id}", response_model=Out)
    def get_item(item_id: uuid.UUID, a: Access = Depends(patient_access), db: Session = Depends(get_db)):
        obj = db.get(spec.Model, item_id)
        if obj is None or obj.patient_id != a.patient.id or obj.deleted_at is not None:
            raise AppError(404, "not_found", f"{entity_type} not found")
        return obj

    @router.put("/{item_id}", response_model=Out)
    def update_item(item_id: uuid.UUID, body: In, a: Access = Depends(patient_access),
                    db: Session = Depends(get_db)):
        data = body.model_dump()
        data.pop("id", None)
        obj, _ = upsert(db, spec, a.patient, a.user, item_id, data, mode="update")
        audit(db, f"{entity_type}.update", actor=a.user, patient_id=a.patient.id,
              entity_type=entity_type, entity_id=obj.id)
        db.commit()
        return obj

    @router.delete("/{item_id}", status_code=204)
    def delete_item(item_id: uuid.UUID, a: Access = Depends(patient_access), db: Session = Depends(get_db)):
        obj, _ = soft_delete(db, spec, a.patient, item_id)
        audit(db, f"{entity_type}.delete", actor=a.user, patient_id=a.patient.id,
              entity_type=entity_type, entity_id=obj.id)
        db.commit()
        return Response(status_code=204)

    return router


reminders_router = build_crud("reminders", "reminder", ReminderOut)
memories_router = build_crud("memories", "memory_record", MemoryOut)
family_router = build_crud("family-members", "family_member", FamilyOut)

misc = APIRouter(tags=["language", "devices"])


@misc.get("/languages")
def languages():
    """Public registry with separate status per capability. 'tested' means verified with real examples."""
    return registry_view()


def validate_language_pref(data: dict) -> None:
    il = data["interface_language"]
    if il not in REGISTRY or REGISTRY[il]["interface"] not in USABLE_INTERFACE:
        raise AppError(422, "language_not_supported", f"Interface language '{il}' is not available yet")
    for field, cap in (("speech_recognition_language", "stt"), ("tts_language", "tts")):
        v = data.get(field)
        if v is not None and (v not in REGISTRY or REGISTRY[v][cap] not in USABLE_SPEECH):
            raise AppError(422, "language_not_supported",
                           f"{field} '{v}' has not been tested yet and cannot be enabled")


def apply_language_pref(db: Session, patient, data: dict, client_modified_at=None):
    from app.core.time import as_utc
    validate_language_pref(data)
    lp = db.scalar(select(LanguagePreference).where(LanguagePreference.patient_id == patient.id))
    now = utcnow()
    if lp is None:
        lp = LanguagePreference(patient_id=patient.id, created_at=now, updated_at=now, **data)
        db.add(lp); db.flush()
        return lp, "created"
    if client_modified_at is not None and as_utc(lp.updated_at) > as_utc(client_modified_at):
        return lp, "conflict"
    for k, v in data.items():
        setattr(lp, k, v)
    lp.updated_at = now
    patient.primary_language = data["interface_language"]
    db.flush()
    return lp, "updated"


@misc.get("/patients/{patient_id}/language-preferences", response_model=LanguagePrefOut)
def get_language_pref(a: Access = Depends(patient_access), db: Session = Depends(get_db)):
    lp = db.scalar(select(LanguagePreference).where(LanguagePreference.patient_id == a.patient.id))
    if lp is None:
        raise AppError(404, "not_found", "No language preferences set")
    return lp


@misc.put("/patients/{patient_id}/language-preferences", response_model=LanguagePrefOut)
def put_language_pref(body: LanguagePrefIn, a: Access = Depends(patient_access), db: Session = Depends(get_db)):
    lp, _ = apply_language_pref(db, a.patient, body.model_dump())
    audit(db, "language.update", actor=a.user, patient_id=a.patient.id,
          details={"interface": body.interface_language})
    db.commit()
    return lp


@misc.get("/patients/{patient_id}/devices", response_model=list[DeviceOut])
def list_devices(a: Access = Depends(patient_access), db: Session = Depends(get_db)):
    return list(db.scalars(select(Device).where(Device.patient_id == a.patient.id)
                           .order_by(Device.last_seen_at.desc())))
