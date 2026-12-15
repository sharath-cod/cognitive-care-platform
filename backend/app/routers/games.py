import uuid
from datetime import date, datetime, timedelta, timezone

from fastapi import APIRouter, Depends, Query
from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.errors import AppError
from app.core.time import as_utc, utcnow
from app.db import get_db
from app.deps import Access, get_current_user, patient_access
from app.models import Device, GameCatalogue, GameResult, GameSession, ProgressHistory, User
from app.schemas import GameOut, ResultIn, ResultOut, SessionCreate, SessionOut
from app.services.audit import audit
from app.services.games import ensure_result, ensure_session

router = APIRouter(tags=["games"])


def patient_only(a: Access = Depends(patient_access)) -> Access:
    if not a.is_patient:
        raise AppError(403, "forbidden", "Only the patient can record game activity")
    return a


def _session_out(s: GameSession, code: str, r: GameResult | None) -> SessionOut:
    return SessionOut(id=s.id, game_code=code, difficulty=s.difficulty, started_at=s.started_at,
                      ended_at=s.ended_at, status=s.status,
                      result=ResultOut.model_validate(r) if r else None)


@router.get("/games", response_model=list[GameOut])
def list_games(_: User = Depends(get_current_user), db: Session = Depends(get_db)):
    return list(db.scalars(select(GameCatalogue).where(GameCatalogue.is_active.is_(True))
                           .order_by(GameCatalogue.code)))


@router.post("/patients/{patient_id}/game-sessions", response_model=SessionOut, status_code=201)
def create_session(body: SessionCreate, a: Access = Depends(patient_only), db: Session = Depends(get_db)):
    device_id = None
    if body.device_uuid:
        d = db.scalar(select(Device).where(Device.device_uuid == body.device_uuid,
                                           Device.patient_id == a.patient.id))
        device_id = d.id if d else None
    s, created = ensure_session(db, a.patient, body.id or uuid.uuid4(), body.game_code,
                                body.difficulty, body.started_at, device_id)
    db.commit()
    code = db.get(GameCatalogue, s.game_id).code
    return _session_out(s, code, db.scalar(select(GameResult).where(GameResult.session_id == s.id)))


@router.post("/patients/{patient_id}/game-sessions/{session_id}/result", response_model=SessionOut)
def submit_result(session_id: uuid.UUID, body: ResultIn, a: Access = Depends(patient_only),
                  db: Session = Depends(get_db)):
    """Idempotent: a second submission returns the stored first result unchanged."""
    s = db.get(GameSession, session_id)
    if s is None or s.patient_id != a.patient.id:
        raise AppError(404, "not_found", "Session not found")
    r, created = ensure_result(db, a.patient, s, score=body.score, accuracy=body.accuracy,
                               avg_response_ms=body.avg_response_ms, error_count=body.error_count,
                               completed=body.completed, ended_at=body.ended_at, metrics=body.metrics)
    db.commit()
    return _session_out(s, db.get(GameCatalogue, s.game_id).code, r)


@router.get("/patients/{patient_id}/game-sessions", response_model=list[SessionOut])
def list_sessions(game_code: str | None = None, limit: int = 50, offset: int = 0,
                  a: Access = Depends(patient_access), db: Session = Depends(get_db)):
    limit, offset = max(1, min(limit, 200)), max(0, offset)
    q = (select(GameSession, GameCatalogue.code)
         .join(GameCatalogue, GameCatalogue.id == GameSession.game_id)
         .where(GameSession.patient_id == a.patient.id)
         .order_by(GameSession.started_at.desc(), GameSession.id).limit(limit).offset(offset))
    if game_code:
        q = q.where(GameCatalogue.code == game_code)
    rows = db.execute(q).all()
    results = {r.session_id: r for r in db.scalars(
        select(GameResult).where(GameResult.session_id.in_([s.id for s, _ in rows])))} if rows else {}
    return [_session_out(s, code, results.get(s.id)) for s, code in rows]


@router.get("/patients/{patient_id}/progress")
def progress(from_date: date | None = Query(default=None, alias="from"), to_date: date | None = Query(default=None, alias="to"),
             game_code: str | None = None, a: Access = Depends(patient_access), db: Session = Depends(get_db)):
    q = (select(ProgressHistory, GameCatalogue.code)
         .join(GameCatalogue, GameCatalogue.id == ProgressHistory.game_id)
         .where(ProgressHistory.patient_id == a.patient.id, ProgressHistory.sessions_count > 0)
         .order_by(ProgressHistory.period_date, GameCatalogue.code))
    if from_date:
        q = q.where(ProgressHistory.period_date >= from_date)
    if to_date:
        q = q.where(ProgressHistory.period_date <= to_date)
    if game_code:
        q = q.where(GameCatalogue.code == game_code)
    return [{"date": p.period_date, "game_code": c, "sessions": p.sessions_count, "avg_score": p.avg_score,
             "avg_accuracy": p.avg_accuracy, "avg_response_ms": p.avg_response_ms}
            for p, c in db.execute(q).all()]


@router.get("/patients/{patient_id}/reports/summary")
def summary(days: int = 30, a: Access = Depends(patient_access), db: Session = Depends(get_db)):
    """Activity summary for caregivers. Descriptive only: not a diagnosis, and a single
    score is never evidence of a condition."""
    days = max(1, min(days, 365))
    end = utcnow().date()
    start = end - timedelta(days=days - 1)
    rows = db.execute(
        select(ProgressHistory, GameCatalogue.code)
        .join(GameCatalogue, GameCatalogue.id == ProgressHistory.game_id)
        .where(ProgressHistory.patient_id == a.patient.id, ProgressHistory.sessions_count > 0,
               ProgressHistory.period_date >= start, ProgressHistory.period_date <= end)).all()

    def agg(items):
        n = sum(p.sessions_count for p, _ in items)
        if n == 0:
            return {"sessions": 0, "avg_score": None, "avg_accuracy": None, "avg_response_ms": None}

        def w(attr):
            pairs = [(getattr(p, attr), p.sessions_count) for p, _ in items if getattr(p, attr) is not None]
            tot = sum(c for _, c in pairs)
            return round(sum(v * c for v, c in pairs) / tot, 3) if tot else None
        return {"sessions": n, "avg_score": w("avg_score"), "avg_accuracy": w("avg_accuracy"),
                "avg_response_ms": w("avg_response_ms")}

    per_game = {}
    for p, c in rows:
        per_game.setdefault(c, []).append((p, c))
    weeks: dict[date, list] = {}
    for p, c in rows:
        weeks.setdefault(p.period_date - timedelta(days=p.period_date.weekday()), []).append((p, c))
    return {
        "period": {"from": start, "to": end, "days": days},
        "overall": agg(rows), "active_days": len({p.period_date for p, _ in rows}),
        "per_game": [{"game_code": k, **agg(v)} for k, v in sorted(per_game.items())],
        "weekly": [{"week_start": k, **agg(v)} for k, v in sorted(weeks.items())],
        "disclaimer": "Activity summary only. This is not a diagnosis; a single score is not evidence of any condition.",
    }
