import uuid
from datetime import datetime, timedelta, timezone

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.core.errors import AppError
from app.core.time import as_utc, utcnow
from app.models import GameCatalogue, GameResult, GameSession, Patient, ProgressHistory

SEED_GAMES = [
    ("memory_matching", "Memory Matching", "Match pairs of cards."),
    ("picture_recognition", "Picture Recognition", "Recognise familiar pictures."),
    ("pattern_recognition", "Pattern Recognition", "Find the next item in a pattern."),
    ("word_association", "Word Association", "Pick the word that goes together."),
    ("number_sequence", "Number Sequence", "Continue a number sequence."),
    ("attention_training", "Attention Training", "Tap only the right targets."),
    ("orientation", "Orientation - Today and Around Me", "Day, date, place and surroundings."),
]


def seed_game_catalogue(db: Session) -> int:
    """Idempotent. Returns number of games inserted."""
    have = set(db.scalars(select(GameCatalogue.code)))
    added = 0
    for code, name, desc in SEED_GAMES:
        if code not in have:
            db.add(GameCatalogue(code=code, name=name, description=desc, min_difficulty=1, max_difficulty=5))
            added += 1
    db.commit()
    return added


def get_game(db: Session, code: str) -> GameCatalogue:
    g = db.scalar(select(GameCatalogue).where(GameCatalogue.code == code, GameCatalogue.is_active.is_(True)))
    if g is None:
        raise AppError(422, "unknown_game", f"Unknown game '{code}'")
    return g


def ensure_session(db: Session, patient: Patient, session_id: uuid.UUID, game_code: str,
                   difficulty: int, started_at: datetime, device_id=None) -> tuple[GameSession, bool]:
    """Idempotent: first write wins. Returns (session, created)."""
    existing = db.get(GameSession, session_id)
    if existing is not None:
        if existing.patient_id != patient.id:
            raise AppError(409, "id_conflict", "ID already in use")
        return existing, False
    g = get_game(db, game_code)
    if not (g.min_difficulty <= difficulty <= g.max_difficulty):
        raise AppError(422, "difficulty_out_of_range",
                       f"Difficulty must be {g.min_difficulty}-{g.max_difficulty} for {g.code}")
    s = GameSession(id=session_id, patient_id=patient.id, game_id=g.id, device_id=device_id,
                    difficulty=difficulty, started_at=started_at, status="in_progress",
                    created_at=utcnow(), updated_at=utcnow())
    db.add(s); db.flush()
    return s, True


def ensure_result(db: Session, patient: Patient, session: GameSession, *, score: int, accuracy: float,
                  avg_response_ms: float | None, error_count: int, completed: bool,
                  ended_at: datetime | None, metrics: dict | None) -> tuple[GameResult, bool]:
    existing = db.scalar(select(GameResult).where(GameResult.session_id == session.id))
    if existing is not None:
        return existing, False
    end = ended_at or utcnow()
    if as_utc(end) < as_utc(session.started_at):
        raise AppError(422, "invalid_times", "ended_at is before started_at")
    r = GameResult(session_id=session.id, patient_id=patient.id, score=score, accuracy=accuracy,
                   avg_response_ms=avg_response_ms, error_count=error_count, completed=completed,
                   metrics=metrics, created_at=utcnow(), updated_at=utcnow())
    session.ended_at = end
    session.status = "completed" if completed else "abandoned"
    session.updated_at = utcnow()
    db.add(r); db.flush()
    recompute_progress(db, patient.id, session.game_id, as_utc(session.started_at).date())
    return r, True


def recompute_progress(db: Session, patient_id, game_id, day) -> None:
    """Daily aggregate over COMPLETED results for sessions started that UTC day."""
    start = datetime(day.year, day.month, day.day, tzinfo=timezone.utc)
    rows = db.execute(
        select(GameResult.score, GameResult.accuracy, GameResult.avg_response_ms)
        .join(GameSession, GameSession.id == GameResult.session_id)
        .where(GameResult.patient_id == patient_id, GameSession.game_id == game_id,
               GameResult.completed.is_(True),
               GameSession.started_at >= start, GameSession.started_at < start + timedelta(days=1))).all()
    ph = db.scalar(select(ProgressHistory).where(
        ProgressHistory.patient_id == patient_id, ProgressHistory.game_id == game_id,
        ProgressHistory.period_date == day))
    if not rows:
        if ph is not None:
            ph.sessions_count, ph.avg_score, ph.avg_accuracy, ph.avg_response_ms = 0, None, None, None
        return
    n = len(rows)
    rt = [r[2] for r in rows if r[2] is not None]
    vals = dict(sessions_count=n, avg_score=sum(r[0] for r in rows) / n,
                avg_accuracy=sum(r[1] for r in rows) / n,
                avg_response_ms=(sum(rt) / len(rt)) if rt else None)
    if ph is None:
        db.add(ProgressHistory(patient_id=patient_id, game_id=game_id, period_date=day,
                               created_at=utcnow(), updated_at=utcnow(), **vals))
    else:
        for k, v in vals.items():
            setattr(ph, k, v)
        ph.updated_at = utcnow()
    db.flush()
