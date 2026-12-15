from fastapi import APIRouter, Depends, Query
from pydantic import AwareDatetime
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.errors import AppError
from app.db import get_db
from app.deps import get_current_user
from app.models import Patient, User
from app.schemas import SyncPush
from app.services.audit import audit
from app.services.sync import get_device, process_push, pull_changes

router = APIRouter(prefix="/sync", tags=["sync"])


def current_patient(user: User = Depends(get_current_user), db: Session = Depends(get_db)) -> Patient:
    p = db.scalar(select(Patient).where(Patient.user_id == user.id)) if user.role == "patient" else None
    if p is None:
        raise AppError(403, "forbidden", "Patient token required for sync")
    return p


@router.post("/push")
def push(body: SyncPush, patient: Patient = Depends(current_patient), user: User = Depends(get_current_user),
         db: Session = Depends(get_db)):
    device = get_device(db, patient, body.device_uuid, body.platform, body.app_version)
    results = process_push(db, patient, user, device, body.operations)
    counts: dict[str, int] = {}
    for r in results:
        counts[r["status"]] = counts.get(r["status"], 0) + 1
    audit(db, "sync.push", actor=user, patient_id=patient.id, details={"ops": len(results), **counts})
    db.commit()
    return {"results": results, "counts": counts}


@router.get("/pull")
def pull(device_uuid: str = Query(min_length=1, max_length=64), since: AwareDatetime | None = None,
         patient: Patient = Depends(current_patient), db: Session = Depends(get_db)):
    get_device(db, patient, device_uuid, None, None)
    data = pull_changes(db, patient, since)
    db.commit()
    return data
