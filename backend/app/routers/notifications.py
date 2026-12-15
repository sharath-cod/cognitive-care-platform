import uuid

from fastapi import APIRouter, Depends
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.errors import AppError
from app.core.time import utcnow
from app.db import get_db
from app.deps import Access, get_current_user, has_consent, patient_access
from app.models import Caregiver, Notification, PatientCaregiverLink, User
from app.schemas import EmergencyIn, NotificationOut

router = APIRouter(tags=["notifications"])


@router.get("/notifications", response_model=list[NotificationOut])
def my_notifications(unread_only: bool = False, limit: int = 50, user: User = Depends(get_current_user),
                     db: Session = Depends(get_db)):
    q = select(Notification).where(Notification.recipient_user_id == user.id)
    if unread_only:
        q = q.where(Notification.read_at.is_(None))
    return list(db.scalars(q.order_by(Notification.created_at.desc()).limit(max(1, min(limit, 200)))))


@router.post("/notifications/{notification_id}/read", response_model=NotificationOut)
def mark_read(notification_id: uuid.UUID, user: User = Depends(get_current_user), db: Session = Depends(get_db)):
    n = db.get(Notification, notification_id)
    if n is None or n.recipient_user_id != user.id:
        raise AppError(404, "not_found", "Notification not found")
    if n.read_at is None:
        n.read_at = utcnow()
        db.commit()
    return n


@router.post("/patients/{patient_id}/emergency-alerts")
def emergency_alert(body: EmergencyIn, a: Access = Depends(patient_access), db: Session = Depends(get_db)):
    """Patient presses the emergency button. Notifies every ACTIVELY linked caregiver.
    Pressing the button is itself the patient's act of sharing, so caregiver_sharing
    consent is not required for this alert. Coordinates are included only when the
    patient has current location_sharing consent. This does NOT contact emergency
    services; the app must show the local emergency number (112 in India)."""
    if not a.is_patient:
        raise AppError(403, "forbidden", "Only the patient can raise an emergency alert")
    location_ok = has_consent(db, a.patient.id, "location_sharing")
    text = body.message or "Needs help"
    if body.latitude is not None and body.longitude is not None and location_ok:
        text += f" | Location: {body.latitude:.5f}, {body.longitude:.5f}"
    caregivers = db.scalars(
        select(Caregiver).join(PatientCaregiverLink, PatientCaregiverLink.caregiver_id == Caregiver.id)
        .where(PatientCaregiverLink.patient_id == a.patient.id, PatientCaregiverLink.status == "active")).all()
    now = utcnow()
    for cg in caregivers:
        db.add(Notification(recipient_user_id=cg.user_id, patient_id=a.patient.id, kind="emergency",
                            severity="emergency", title=f"Emergency alert from {a.patient.preferred_name}",
                            body=text, created_at=now, updated_at=now))
    from app.services.audit import audit
    audit(db, "emergency.alert", actor=a.user, patient_id=a.patient.id,
          details={"notified": len(caregivers), "location_included": "Location:" in text})
    db.commit()
    return {"notified_caregivers": len(caregivers), "location_shared": "Location:" in text,
            "note": "No caregiver is linked. Call the local emergency number (112 in India)."
            if not caregivers else "Caregivers have been notified. If in danger, call 112."}
