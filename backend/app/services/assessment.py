from datetime import date, datetime, timedelta, timezone

from sqlalchemy import select
from sqlalchemy.orm import Session

from app.ai.baseline import ALGORITHM_VERSION, AssessmentConfig, SessionRecord, compute_assessment
from app.core.time import as_utc
from app.models import CognitiveAssessment, GameCatalogue, GameResult, GameSession


def build_records(db: Session, patient_id, start: date, end: date) -> list[SessionRecord]:
    lo = datetime(start.year, start.month, start.day, tzinfo=timezone.utc)
    hi = datetime(end.year, end.month, end.day, tzinfo=timezone.utc) + timedelta(days=1)
    rows = db.execute(
        select(GameSession.started_at, GameSession.difficulty, GameCatalogue.code, GameResult.accuracy,
               GameResult.avg_response_ms, GameResult.completed)
        .join(GameResult, GameResult.session_id == GameSession.id)
        .join(GameCatalogue, GameCatalogue.id == GameSession.game_id)
        .where(GameSession.patient_id == patient_id, GameSession.started_at >= lo, GameSession.started_at < hi)
        .order_by(GameSession.started_at)).all()
    return [SessionRecord(as_utc(s).date(), code, int(d), float(a), (None if ms is None else float(ms)), bool(c))
            for s, d, code, a, ms, c in rows]


def run_assessment(db: Session, patient_id, as_of: date, cfg: AssessmentConfig = AssessmentConfig()) -> tuple[dict, date]:
    span = cfg.recent_days + cfg.baseline_days
    records = build_records(db, patient_id, as_of - timedelta(days=span), as_of)
    result = compute_assessment(records, as_of, cfg)
    return result, as_of - timedelta(days=cfg.recent_days - 1)


def assessment_out(row: CognitiveAssessment) -> dict:
    stored = row.indicators or {}
    return {
        "id": row.id, "method": row.method, "created_at": row.created_at,
        "period_start": row.period_start, "period_end": row.period_end,
        "level": stored.get("level", "unknown"), "summary": row.summary,
        "indicators": stored.get("indicators", []), "data_quality": stored.get("data_quality", {}),
        "caveats": stored.get("caveats", []), "thresholds": stored.get("thresholds", {}),
        "is_diagnostic": False,  # always; also enforced by a database CHECK constraint
        "disclaimer": stored.get("disclaimer", ""),
        "clinician_review_status": row.clinician_review_status,
        "review_requested_at": row.review_requested_at, "reviewed_at": row.reviewed_at,
        "reviewed_by_name": row.reviewed_by_name, "review_note": row.review_note,
    }


def weekly_overview(records: list[SessionRecord]) -> list[dict]:
    """Plain weekly table for clinicians: what was played and how it went (Monday-start weeks)."""
    from collections import defaultdict
    from statistics import median
    weeks: dict[date, list[SessionRecord]] = defaultdict(list)
    for r in records:
        weeks[r.day - timedelta(days=r.day.weekday())].append(r)
    out = []
    for ws in sorted(weeks):
        rs = weeks[ws]
        done = [r for r in rs if r.completed]
        times = [r.response_ms for r in done if r.response_ms is not None]
        out.append({
            "week_start": ws.isoformat(), "games_started": len(rs), "games_finished": len(done),
            "days_played": len({r.day for r in rs}),
            "average_right_answers_percent": round(100 * sum(r.accuracy for r in done) / len(done), 1) if done else None,
            "median_answer_time_ms": round(median(times)) if times else None,
        })
    return out


__all__ = ["ALGORITHM_VERSION", "build_records", "run_assessment", "assessment_out", "weekly_overview"]
