"""Offline sync processing. See docs/SYNC.md for the protocol."""
import hashlib
import json
import uuid
from datetime import datetime, timedelta

from pydantic import ValidationError
from sqlalchemy import select
from sqlalchemy.exc import IntegrityError
from sqlalchemy.orm import Session

from app.core.errors import AppError
from app.core.time import as_utc, utcnow
from app.models import (Caregiver, Device, FamilyMember, GameResult, LanguagePreference, MemoryRecord,
                        Patient, PatientCaregiverLink, Reminder, SyncRecord, User)
from app.routers.resources import apply_language_pref
from app.schemas import (FamilyOut, LanguagePrefIn, LanguagePrefOut, MemoryOut, ReminderOut, ResultIn,
                         SessionCreate, SyncOp)
from app.services.entities import SPECS, soft_delete, upsert
from app.services.games import ensure_result, ensure_session

PULL_OVERLAP = timedelta(seconds=5)
PULL_LIMIT = 1000


def get_device(db: Session, patient: Patient, device_uuid: str, platform, app_version) -> Device:
    d = db.scalar(select(Device).where(Device.device_uuid == device_uuid))
    if d is not None and d.patient_id != patient.id:
        raise AppError(409, "device_conflict", "Device is registered to another patient")
    if d is None:
        d = Device(patient_id=patient.id, device_uuid=device_uuid, platform=platform,
                   app_version=app_version, created_at=utcnow(), updated_at=utcnow())
        db.add(d)
    d.platform, d.app_version, d.last_seen_at = platform or d.platform, app_version or d.app_version, utcnow()
    db.flush()
    return d


def _apply(db: Session, patient: Patient, user: User, device: Device, op: SyncOp) -> tuple[str, dict]:
    et = op.entity_type
    if et == "game_session":
        if op.op == "delete":
            raise AppError(422, "unsupported_operation", "Game sessions cannot be deleted")
        sc = SessionCreate.model_validate({**op.data, "id": op.entity_id})
        s, created = ensure_session(db, patient, op.entity_id, sc.game_code, sc.difficulty,
                                    sc.started_at, device.id)
        status = "applied" if created else "duplicate"
        if "result" in op.data and op.data["result"]:
            r = ResultIn.model_validate(op.data["result"])
            _, rc = ensure_result(db, patient, s, score=r.score, accuracy=r.accuracy,
                                  avg_response_ms=r.avg_response_ms, error_count=r.error_count,
                                  completed=r.completed, ended_at=r.ended_at, metrics=r.metrics)
            status = "applied" if (created or rc) else "duplicate"
        return status, {}
    if et == "language_preference":
        if op.entity_id != patient.id:
            raise AppError(422, "invalid_entity_id", "language_preference entity_id must equal the patient id")
        if op.op == "delete":
            raise AppError(422, "unsupported_operation", "Language preferences cannot be deleted")
        data = LanguagePrefIn.model_validate(op.data).model_dump()
        lp, st = apply_language_pref(db, patient, data, op.client_modified_at)
        return ("conflict", {"server_state": LanguagePrefOut.model_validate(lp).model_dump(mode="json")}) \
            if st == "conflict" else ("applied", {})
    spec = SPECS[et]
    Out = {"reminder": ReminderOut, "memory_record": MemoryOut, "family_member": FamilyOut}[et]
    if op.op == "delete":
        obj, st = soft_delete(db, spec, patient, op.entity_id, client_modified_at=op.client_modified_at)
    else:
        data = spec.In.model_validate({**op.data, "id": op.entity_id}).model_dump()
        data.pop("id", None)
        obj, st = upsert(db, spec, patient, user, op.entity_id, data, client_modified_at=op.client_modified_at)
    if st == "conflict":
        return "conflict", {"server_state": Out.model_validate(obj).model_dump(mode="json")}
    return "applied", {}


def process_push(db: Session, patient: Patient, user: User, device: Device, ops: list[SyncOp]) -> list[dict]:
    results = []
    for op in ops:
        prior = db.scalar(select(SyncRecord).where(SyncRecord.device_id == device.id,
                                                   SyncRecord.client_op_id == op.client_op_id))
        if prior is not None:
            results.append({"client_op_id": op.client_op_id, "status": "duplicate",
                            "original_status": prior.status})
            continue
        extra: dict = {}
        try:
            with db.begin_nested():
                status, extra = _apply(db, patient, user, device, op)
        except AppError as e:
            status, extra = "rejected", {"error": {"code": e.code, "message": e.message}}
        except ValidationError as e:
            status = "rejected"
            extra = {"error": {"code": "validation_error", "message": "Invalid data",
                               "details": [{"loc": list(x["loc"]), "msg": x["msg"]} for x in e.errors()]}}
        digest = hashlib.sha256(json.dumps(op.model_dump(mode="json"), sort_keys=True).encode()).hexdigest()
        try:
            with db.begin_nested():
                db.add(SyncRecord(patient_id=patient.id, device_id=device.id, client_op_id=op.client_op_id,
                                  entity_type=op.entity_type, entity_id=op.entity_id, status=status,
                                  payload_hash=digest, created_at=utcnow(), updated_at=utcnow()))
        except IntegrityError:  # same op raced in from a parallel request
            results.append({"client_op_id": op.client_op_id, "status": "duplicate", "original_status": None})
            continue
        results.append({"client_op_id": op.client_op_id, "status": status, **extra})
    return results


def pull_changes(db: Session, patient: Patient, since: datetime | None) -> dict:
    started = utcnow()
    out: dict = {}
    truncated = False
    for key, Model, Out in (("reminders", Reminder, ReminderOut), ("memory_records", MemoryRecord, MemoryOut),
                            ("family_members", FamilyMember, FamilyOut)):
        q = select(Model).where(Model.patient_id == patient.id).order_by(Model.updated_at, Model.id).limit(PULL_LIMIT)
        if since is not None:
            q = q.where(Model.updated_at >= since)
        rows = list(db.scalars(q))
        truncated = truncated or len(rows) == PULL_LIMIT
        out[key] = [Out.model_validate(r).model_dump(mode="json") for r in rows]
    lp = db.scalar(select(LanguagePreference).where(LanguagePreference.patient_id == patient.id))
    out["language_preference"] = (LanguagePrefOut.model_validate(lp).model_dump(mode="json")
                                  if lp and (since is None or as_utc(lp.updated_at) >= since) else None)
    # Contacts the patient may call (also offline). Full list every time; it is small.
    contacts = db.execute(
        select(User.display_name, Caregiver.phone, PatientCaregiverLink.relationship_label,
               PatientCaregiverLink.is_primary)
        .join(Caregiver, Caregiver.user_id == User.id)
        .join(PatientCaregiverLink, PatientCaregiverLink.caregiver_id == Caregiver.id)
        .where(PatientCaregiverLink.patient_id == patient.id, PatientCaregiverLink.status == "active")
        .order_by(PatientCaregiverLink.is_primary.desc(), User.display_name)).all()
    out["caregiver_contacts"] = [{"display_name": n, "phone": ph, "relationship_label": rl, "is_primary": ip}
                                 for n, ph, rl, ip in contacts]
    out["truncated"] = truncated
    out["server_time"] = started.isoformat()
    # Overlap protects against rows committed just after `started` with an earlier timestamp.
    # Clients upsert by id, so re-receiving a row is harmless.
    out["next_since"] = (started - PULL_OVERLAP).isoformat()
    return out
