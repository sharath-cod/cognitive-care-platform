#!/usr/bin/env python3
"""Behaviour check of the baseline on SIMULATED players. Run:  python ai_engine/evaluate_synthetic.py

IMPORTANT: this uses invented data. It shows that the rules do what they were designed to do
(flag sustained changes, ignore one-off dips and level changes). It says NOTHING about clinical
accuracy, sensitivity or specificity, because no real patient data or clinical labels are involved.
"""
import math
import pathlib
import random
import sys
from datetime import date, timedelta

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "backend"))
from app.ai.baseline import AssessmentConfig, SessionRecord, compute_assessment  # noqa: E402

AS_OF = date(2026, 12, 1)
GAMES = (("memory_matching", 2), ("number_sequence", 3), ("picture_recognition", 2))
N = 500


def simulate(rng: random.Random, scenario: str) -> list[SessionRecord]:
    mu = {g: rng.uniform(0.55, 0.92) for g, _ in GAMES}
    rt0 = {g: rng.uniform(1200, 4500) for g, _ in GAMES}
    dpw = rng.uniform(3.5, 6.5)
    out = []
    for d in range(-55, 1):
        recent = d >= -13
        first_half = -13 <= d <= -7
        p = dpw / 7
        if scenario == "engagement_drop" and recent:
            p *= 0.4
        if rng.random() > p:
            continue
        game, diff = rng.choice(GAMES)
        acc = mu[game] + rng.gauss(0, 0.08)
        rt = rt0[game] * math.exp(rng.gauss(0, 0.2))
        if scenario == "accuracy_drop" and recent:
            acc -= rng.uniform(0.12, 0.25)
        if scenario == "slowing" and recent:
            rt *= rng.uniform(1.3, 1.6)
        if scenario == "transient_dip" and first_half:
            acc -= 0.30
        if scenario == "harder_levels" and recent and rng.random() < 0.7:
            diff += 1
            acc -= 0.10
        done = rng.random() > 0.05
        out.append(SessionRecord(AS_OF + timedelta(days=d), game, diff, min(1, max(0, acc)) if done else 0.3, rt, done))
    return out


def main() -> None:
    cfg = AssessmentConfig()
    scenarios = [
        ("stable", "No real change (should NOT be flagged)", False),
        ("transient_dip", "Bad first week only, then normal (should NOT be flagged)", False),
        ("harder_levels", "Moved to harder game levels, same skill (should NOT be flagged)", False),
        ("accuracy_drop", "Right answers 12-25 points lower for 2 weeks (should be flagged)", True),
        ("slowing", "Answers 30-60% slower for 2 weeks (should be flagged)", True),
        ("engagement_drop", "Plays on 60% fewer days for 2 weeks (should be flagged)", True),
    ]
    lines = ["# Synthetic behaviour check of baseline_v1", "",
             "**This uses simulated players only. It says nothing about clinical accuracy.** It checks that the rules "
             "behave as designed. Real-world performance is unknown and must be measured with consented, labelled, "
             "clinically reviewed data before any claim is made.", "",
             f"{N} simulated players per scenario, fixed random seed, default thresholds.", "",
             "| Scenario | Flagged | No change noted | Not enough data |", "|---|---|---|---|"]
    print("\n".join(lines[-2:]))
    for i, (key, desc, should_flag) in enumerate(scenarios):
        rng = random.Random(1000 + i)
        levels = [compute_assessment(simulate(rng, key), AS_OF, cfg)["level"] for _ in range(N)]
        flagged = sum(l in ("some_change_noted", "several_changes_noted") for l in levels)
        none = sum(l == "no_change_noted" for l in levels)
        short = sum(l == "not_enough_data" for l in levels)
        row = f"| {desc} | {100 * flagged / N:.1f}% | {100 * none / N:.1f}% | {100 * short / N:.1f}% |"
        lines.append(row)
        print(row)
    lines += ["", "Reading the table: for the first three rows a LOW 'Flagged' share is good (few false alarms); for the "
              "last three rows a HIGH share is good (changes noticed). 'Not enough data' players are neither.",
              "", "Regenerate with `python ai_engine/evaluate_synthetic.py`."]
    pathlib.Path(__file__).with_name("EVALUATION_SYNTHETIC.md").write_text("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()
