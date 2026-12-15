"""Transparent baseline for NON-DIAGNOSTIC activity-trend monitoring ("baseline_v1").

This is NOT a machine-learning model, NOT clinically validated, and NOT a diagnostic tool.
It compares how games went in the last 2 weeks with the 6 weeks before, for the same
person, and reports sustained changes in plain language. Every number it uses is shown in
the output, so a caregiver or clinician can check the reasoning.

Design rules (see ai_engine/MODEL_CARD.md):
 * Adaptive difficulty would distort comparisons, so accuracy and speed are compared only
   between sessions of the SAME game at the SAME level.
 * A change must be SUSTAINED: it must appear in both halves of the recent period.
   One bad day never produces a flag.
 * Too little data means "not enough data", never a guess.
 * Wording is descriptive ("lower than usual"). It never names a condition.
"""
from __future__ import annotations

from collections import defaultdict
from dataclasses import asdict, dataclass
from datetime import date, timedelta
from math import exp, log
from statistics import median
from typing import Any

ALGORITHM_VERSION = "baseline_v1"

DISCLAIMER = (
    "This is an activity summary, not a diagnosis. It compares how games went recently with earlier weeks. "
    "Tiredness, mood, illness, a new phone or a different time of day can all change results. "
    "If you are worried about memory or thinking, please speak to a doctor."
)

FEATURE_NAMES = (
    "accuracy_change_pp",
    "response_time_change_pct",
    "active_days_per_week_change_pct",
    "completion_change_pp",
)


@dataclass(frozen=True)
class SessionRecord:
    day: date
    game: str
    difficulty: int
    accuracy: float  # 0..1
    response_ms: float | None
    completed: bool


@dataclass(frozen=True)
class AssessmentConfig:
    recent_days: int = 14
    baseline_days: int = 42
    accuracy_drop_pp: float = 10.0
    response_slowdown_pct: float = 25.0
    engagement_drop_pct: float = 40.0
    completion_drop_pp: float = 20.0
    min_recent_sessions: int = 6
    min_baseline_sessions: int = 10
    min_baseline_active_days: int = 5
    min_stratum_sessions: int = 2
    persistence_fraction: float = 1.0  # EACH half of the recent period must reach this share of the threshold


def _windows(as_of: date, cfg: AssessmentConfig):
    recent_start = as_of - timedelta(days=cfg.recent_days - 1)
    base_start = recent_start - timedelta(days=cfg.baseline_days)
    base_end = recent_start - timedelta(days=1)
    return base_start, base_end, recent_start, as_of


def _in(records: list[SessionRecord], start: date, end: date) -> list[SessionRecord]:
    return [r for r in records if start <= r.day <= end]


def _strata(records: list[SessionRecord]) -> dict[tuple[str, int], list[SessionRecord]]:
    out: dict[tuple[str, int], list[SessionRecord]] = defaultdict(list)
    for r in records:
        out[(r.game, r.difficulty)].append(r)
    return out


# ------------------------------------------------------------------ metrics
def accuracy_metric(recent: list[SessionRecord], base: list[SessionRecord], min_n: int):
    """Weighted mean (by recent sessions) of per-stratum accuracy change, in percentage points.
    Only COMPLETED sessions count. Returns (delta_pp | None, sessions_used)."""
    rs, bs = _strata([r for r in recent if r.completed]), _strata([r for r in base if r.completed])
    num = used = 0.0
    for key, rr in rs.items():
        bb = bs.get(key, [])
        if len(rr) >= min_n and len(bb) >= min_n:
            delta = (sum(x.accuracy for x in rr) / len(rr) - sum(x.accuracy for x in bb) / len(bb)) * 100
            num += delta * len(rr)
            used += len(rr)
    return (num / used if used else None), int(used)


def response_metric(recent: list[SessionRecord], base: list[SessionRecord], min_n: int):
    """Weighted geometric change in median response time per stratum, as % (positive = slower)."""
    rs = _strata([r for r in recent if r.response_ms is not None and r.completed])
    bs = _strata([r for r in base if r.response_ms is not None and r.completed])
    num = used = 0.0
    for key, rr in rs.items():
        bb = bs.get(key, [])
        if len(rr) >= min_n and len(bb) >= min_n:
            mr, mb = median(x.response_ms for x in rr), median(x.response_ms for x in bb)
            if mr > 0 and mb > 0:
                num += log(mr / mb) * len(rr)
                used += len(rr)
    return ((exp(num / used) - 1) * 100 if used else None), int(used)


def _active_days(records: list[SessionRecord]) -> int:
    return len({r.day for r in records})


def engagement_metric(recent: list[SessionRecord], base: list[SessionRecord], recent_len: int, base_len: int):
    """% change in active days per week (negative = fewer active days)."""
    b = _active_days(base) / (base_len / 7)
    r = _active_days(recent) / (recent_len / 7)
    return ((r - b) / b * 100) if b > 0 else None


def completion_metric(recent: list[SessionRecord], base: list[SessionRecord]):
    """Change in the share of started games that were finished, in percentage points."""
    if not recent or not base:
        return None
    r = sum(x.completed for x in recent) / len(recent)
    b = sum(x.completed for x in base) / len(base)
    return (r - b) * 100


# --------------------------------------------------------------- indicators
@dataclass
class Indicator:
    key: str
    title: str
    status: str  # stable | unfavourable_change | favourable_change | insufficient_data
    flagged: bool  # unfavourable AND beyond threshold AND sustained
    value: float | None
    unit: str
    threshold: float
    persistent: bool | None
    sessions_used: int
    message: str


def _judge(value, threshold, unfavourable_when_negative: bool):
    """Returns 'unfavourable' | 'favourable' | 'stable' for a metric against its threshold."""
    if value is None:
        return None
    bad = -value if unfavourable_when_negative else value
    if bad >= threshold:
        return "unfavourable"
    if bad <= -threshold:
        return "favourable"
    return "stable"


def _persistent(half_values: list[float | None], threshold: float, frac: float, unfavourable_when_negative: bool):
    """True only if BOTH halves are unfavourable by at least frac x threshold. None = cannot tell."""
    if any(v is None for v in half_values):
        return None
    bad = [(-v if unfavourable_when_negative else v) for v in half_values]
    return all(b >= threshold * frac for b in bad)


def _insufficient(key, title, unit, threshold, why) -> Indicator:
    return Indicator(key, title, "insufficient_data", False, None, unit, threshold, None, 0, why)


def compute_assessment(records: list[SessionRecord], as_of: date, cfg: AssessmentConfig = AssessmentConfig()) -> dict[str, Any]:
    base_start, base_end, recent_start, recent_end = _windows(as_of, cfg)
    base = _in(records, base_start, base_end)
    recent = _in(records, recent_start, recent_end)
    mid = recent_start + timedelta(days=cfg.recent_days // 2)
    half1, half2 = _in(recent, recent_start, mid - timedelta(days=1)), _in(recent, mid, recent_end)
    half_len = (cfg.recent_days // 2, cfg.recent_days - cfg.recent_days // 2)

    quality = {
        "recent_sessions": len(recent),
        "baseline_sessions": len(base),
        "recent_active_days": _active_days(recent),
        "baseline_active_days": _active_days(base),
        "recent_period": [recent_start.isoformat(), recent_end.isoformat()],
        "baseline_period": [base_start.isoformat(), base_end.isoformat()],
    }
    reasons = []
    if len(recent) < cfg.min_recent_sessions:
        reasons.append(f"only {len(recent)} games in the last {cfg.recent_days} days (need {cfg.min_recent_sessions})")
    if len(base) < cfg.min_baseline_sessions:
        reasons.append(f"only {len(base)} games in the {cfg.baseline_days} days before (need {cfg.min_baseline_sessions})")
    if _active_days(base) < cfg.min_baseline_active_days:
        reasons.append(f"games on only {_active_days(base)} different days earlier (need {cfg.min_baseline_active_days})")
    quality["sufficient"] = not reasons
    quality["reasons"] = reasons
    baseline_ok = len(base) >= cfg.min_baseline_sessions and _active_days(base) >= cfg.min_baseline_active_days
    recent_ok = len(recent) >= cfg.min_recent_sessions
    quality["baseline_adequate"], quality["recent_adequate"] = baseline_ok, recent_ok

    specs = [
        ("accuracy", "Right answers", "percentage points", cfg.accuracy_drop_pp, True),
        ("response_time", "Speed of answering", "percent", cfg.response_slowdown_pct, False),
        ("engagement", "Days played per week", "percent", cfg.engagement_drop_pct, True),
        ("completion", "Finishing games", "percentage points", cfg.completion_drop_pp, True),
    ]
    indicators: list[Indicator] = []
    if not baseline_ok:
        for key, title, unit, thr, _ in specs:
            indicators.append(_insufficient(key, title, unit, thr, "Not enough earlier activity yet to compare."))
    else:
        few = "Too few recent games to compare (a change in how much is played is shown below)."
        # --- accuracy / speed / completion need enough recent games
        if recent_ok:
            v, n = accuracy_metric(recent, base, cfg.min_stratum_sessions)
            h = [accuracy_metric(x, base, 1)[0] for x in (half1, half2)]
            indicators.append(_make(
                "accuracy", "Right answers", "percentage points", cfg.accuracy_drop_pp, True, v, n, h, cfg,
                unfav=lambda x: f"Right answers were about {abs(x):.0f} points lower than usual over the last {cfg.recent_days} days, "
                                f"at the same game levels (compared with the {cfg.baseline_days} days before).",
                fav=lambda x: f"Right answers were about {abs(x):.0f} points higher than usual at the same game levels.",
                stable=lambda x: "Right answers were about the same as usual at the same game levels.",
                none="No games at the same level in both periods, so right answers could not be compared."))
            v, n = response_metric(recent, base, cfg.min_stratum_sessions)
            h = [response_metric(x, base, 1)[0] for x in (half1, half2)]
            indicators.append(_make(
                "response_time", "Speed of answering", "percent", cfg.response_slowdown_pct, False, v, n, h, cfg,
                unfav=lambda x: f"Answers took about {abs(x):.0f}% longer than usual over the last {cfg.recent_days} days, at the same levels.",
                fav=lambda x: f"Answers were about {abs(x):.0f}% quicker than usual at the same levels.",
                stable=lambda x: "Answer speed was about the same as usual.",
                none="Not enough timed answers at the same level in both periods to compare speed."))
        else:
            indicators.append(_insufficient("accuracy", "Right answers", "percentage points", cfg.accuracy_drop_pp, few))
            indicators.append(_insufficient("response_time", "Speed of answering", "percent", cfg.response_slowdown_pct, few))
        # --- engagement: needs only an adequate baseline (playing much less IS the signal)
        v = engagement_metric(recent, base, cfg.recent_days, cfg.baseline_days)
        h = [engagement_metric(x, base, hl, cfg.baseline_days) for x, hl in zip((half1, half2), half_len)]
        indicators.append(_make(
            "engagement", "Days played per week", "percent", cfg.engagement_drop_pct, True, v, len(recent), h, cfg,
            unfav=lambda x: (f"No games were played in the last {cfg.recent_days} days." if x <= -99.9
                             else f"Games were played on about {abs(x):.0f}% fewer days per week than usual."),
            fav=lambda x: f"Games were played on about {abs(x):.0f}% more days per week than usual.",
            stable=lambda x: "The number of days played per week was about the same as usual.",
            none="Could not compare how often games were played."))
        if recent_ok:
            v = completion_metric(recent, base)
            h = [completion_metric(x, base) if x else None for x in (half1, half2)]
            indicators.append(_make(
                "completion", "Finishing games", "percentage points", cfg.completion_drop_pp, True, v, len(recent), h, cfg,
                unfav=lambda x: f"About {abs(x):.0f} points fewer games were finished than usual (more were stopped part-way).",
                fav=lambda x: f"About {abs(x):.0f} points more games were finished than usual.",
                stable=lambda x: "The share of games finished was about the same as usual.",
                none="Could not compare how many games were finished."))
        else:
            indicators.append(_insufficient("completion", "Finishing games", "percentage points", cfg.completion_drop_pp, few))
        order = {k: n for n, (k, *_rest) in enumerate(specs)}
        indicators.sort(key=lambda i: order[i.key])
    flagged = [i for i in indicators if i.flagged]
    if flagged:
        level = "some_change_noted" if len(flagged) == 1 else "several_changes_noted"
    elif quality["sufficient"]:
        level = "no_change_noted"
    else:
        level = "not_enough_data"

    caveats = [
        "Results depend on mood, tiredness, illness, the time of day and how familiar the person is with the phone.",
        "Only games at the same level were compared, because the app changes levels to suit the person.",
        "Based only on games played in this app; it cannot see anything else about the person's day.",
        "The thresholds are reasonable defaults chosen by the developers. They have not been clinically validated.",
    ]
    if not reasons:
        base_levels = {(r.game, r.difficulty) for r in base}
        new = [r for r in recent if (r.game, r.difficulty) not in base_levels]
        if recent and len(new) / len(recent) > 0.3:
            caveats.append("Many recent games were at levels not played before, so fewer games could be compared.")

    return {
        "algorithm": ALGORITHM_VERSION,
        "level": level,
        "summary": _summary(level, indicators),
        "indicators": [asdict(i) for i in indicators],
        "data_quality": quality,
        "caveats": caveats,
        "thresholds": asdict(cfg),
        "is_diagnostic": False,
        "disclaimer": DISCLAIMER,
    }


def _make(key, title, unit, thr, unfav_when_negative, value, n, halves, cfg, *, unfav, fav, stable, none) -> Indicator:
    verdict = _judge(value, thr, unfav_when_negative)
    if verdict is None:
        return _insufficient(key, title, unit, thr, none)
    if verdict == "unfavourable":
        persistent = _persistent(halves, thr, cfg.persistence_fraction, unfav_when_negative)
        if persistent:
            return Indicator(key, title, "unfavourable_change", True, round(value, 1), unit, thr, True, n, unfav(value))
        amt = f"{abs(value):.0f} points" if unit.startswith("percentage") else f"{abs(value):.0f}%"
        why = ("it did not show throughout the recent period, so it is not counted as a sustained change."
               if persistent is False else
               "there was not enough activity in both halves of the recent period to confirm it is sustained.")
        return Indicator(key, title, "stable", False, round(value, 1), unit, thr, persistent, n,
                         f"{title}: a difference of about {amt} was seen, but {why}")
    if verdict == "favourable":
        return Indicator(key, title, "favourable_change", False, round(value, 1), unit, thr, None, n, fav(value))
    return Indicator(key, title, "stable", False, round(value, 1), unit, thr, None, n, stable(value))


def _summary(level: str, indicators: list[Indicator]) -> str:
    if level == "not_enough_data":
        return "There is not enough activity yet to compare recent weeks with earlier ones. No sustained change in how much the games were played was noted."
    if level == "no_change_noted":
        return "No sustained change in how activities went was noted compared with earlier weeks."
    names = ", ".join(i.title.lower() for i in indicators if i.flagged)
    if level == "some_change_noted":
        return (f"One sustained change was noted ({names}). This describes the games only and does not say why. "
                "If you are worried about memory or thinking, please speak to a doctor.")
    return (f"Several sustained changes were noted ({names}). This describes the games only and does not say why. "
            "If you are worried about memory or thinking, please speak to a doctor.")
