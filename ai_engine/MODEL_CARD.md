# Model card: `baseline_v1` (activity-trend baseline)

**What it is.** A transparent, rule-based comparison of how one person's games went in the last 14 days against the
42 days before. It is NOT machine learning, NOT trained on any data, NOT clinically validated, and NOT a diagnostic
tool. The code is `backend/app/ai/baseline.py`.

**Intended use.** Give caregivers (and, if they choose, a clinician) a plain-language view of sustained changes in game
activity, to prompt a conversation. It must never be used to diagnose, to rule out, or to decide treatment.

**Not intended for.** Diagnosing or screening for any condition; judging a single game or a single day; comparing
different people with each other; any decision about care, capacity, insurance, employment or legal matters.

## Inputs
Per finished game: date, game, level (1-5), accuracy (0-1), average response time, completed or stopped. Nothing else
(no audio, images, location, text or health data).

## Method
1. **Windows.** Recent = last 14 days. Baseline = the 42 days before that.
2. **Same level only.** Because the app adapts game levels, accuracy and speed are compared only between sessions of the
   same game at the same level (strata with at least 2 sessions in both periods), weighted by recent sessions.
3. **Indicators** (thresholds are configurable defaults, chosen by the developers, NOT validated):
   | Indicator | Compares | Flag when |
   |---|---|---|
   | Right answers | mean accuracy of completed games, same game and level | at least 10 percentage points lower |
   | Speed of answering | median response time, same game and level | at least 25% slower |
   | Days played per week | active days per week | at least 40% fewer |
   | Finishing games | share of started games that were completed | at least 20 points lower |
4. **Sustained only.** The change must reach the full threshold in BOTH halves of the recent 14 days. A bad week followed
   by a normal week is not flagged. If a half has no data the change cannot be confirmed and is not flagged.
5. **Enough data.** Needs at least 10 earlier games on at least 5 different days. Answer-based indicators also need at
   least 6 recent games; playing much less is still reported. Otherwise the result is "not enough data", never a guess.
6. **Level.** 0 flags = "no change noted"; 1 = "some change noted"; 2 or more = "several changes noted". Improvements
   are reported but never flagged.
7. **Wording.** Descriptive ("lower than usual"). It never names a condition and always carries a disclaimer and a list
   of caveats. A database constraint keeps `is_diagnostic` false.

## Evidence (honest status)
- Unit and API tests check that the rules behave as designed (including: one bad week, changed levels, too little data,
  consent, access control).
- `ai_engine/evaluate_synthetic.py` simulates players (see `EVALUATION_SYNTHETIC.md`). On invented data, with default
  thresholds, no-change players were flagged about 2-3% of the time and simulated sustained changes were flagged about
  66-90% of the time. **These numbers describe simulated data only. They are not sensitivity or specificity, and no
  clinical accuracy is claimed.**
- No real patient data, clinical labels, expert review, or fairness analysis exist yet.

## Known limitations and risks
- A flag can have many causes (illness, mood, tiredness, a new phone, a different helper, poor sleep, medication).
- Games are in English only so far, may suit some people, languages and levels of education better than others, and
  scores depend on touch-screen familiarity. Cultural and educational fairness has NOT been assessed.
- Repeated weekly runs on a stable person will produce occasional false flags (about 2% per run in simulation).
- Thresholds are not calibrated to age, education or baseline ability.
- It only sees activity inside this app.
- Unverified self-reported reviewer names: there are no clinician accounts.

## Safeguards built in
Caregiver-only (patients never see it); needs the patient's `analytics` consent; every run, review and report is in the
audit log; descriptive wording; clinician report with the raw weekly table; `validated = false` is stated in every
clinician report.

## Future model boundary (TensorFlow Lite, SHAP, LIME)
`backend/app/ai/boundary.py` defines the interface a learned model would have to meet. No model exists, and
`active_model()` raises `ModelUnavailable`. Before any learned model: consented labelled data from the target population,
ethics and clinical review, fairness analysis across language/age/education/device, calibration, and prospective validation
with reported error rates. SHAP/LIME explanations only make sense once such a model exists; the baseline is already
explained by the numbers it prints.
