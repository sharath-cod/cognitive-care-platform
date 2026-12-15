from fastapi import Request
from sqlalchemy import func, select
from sqlalchemy.orm import Session

from app.core.logging import request_id_ctx
from app.core.time import utcnow
from app.models import AuditLog, User
from datetime import timedelta


def audit(db: Session, action: str, *, actor: User | None = None, patient_id=None,
          entity_type: str | None = None, entity_id=None, details: dict | None = None) -> None:
    """Add an audit row. Caller commits. NEVER pass secrets (PINs, passwords, raw codes)."""
    db.add(AuditLog(
        created_at=utcnow(), actor_user_id=actor.id if actor else None,
        patient_id=patient_id, action=action, entity_type=entity_type,
        entity_id=str(entity_id) if entity_id is not None else None,
        request_id=request_id_ctx.get(), details=details))


def recent_count(db: Session, action: str, *, minutes: int, actor_id=None,
                 entity_type: str | None = None, entity_id: str | None = None) -> int:
    q = select(func.count()).select_from(AuditLog).where(
        AuditLog.action == action, AuditLog.created_at > utcnow() - timedelta(minutes=minutes))
    if actor_id is not None:
        q = q.where(AuditLog.actor_user_id == actor_id)
    if entity_type:
        q = q.where(AuditLog.entity_type == entity_type, AuditLog.entity_id == entity_id)
    return db.scalar(q) or 0
