# AI assessment (Stage 8): non-diagnostic activity trends

See `ai_engine/MODEL_CARD.md` for the method, limits and honest evidence status. In short: a transparent rule-based
comparison of recent games against earlier ones for the same person. It is not machine learning, not validated, not a
diagnosis.

## API (caregivers only; patients get 403)
| Call | Purpose |
|---|---|
| `POST /patients/{id}/assessments` body `{ "as_of": "YYYY-MM-DD" }` (optional) | compute and store an assessment. Needs the patient's current `analytics` consent |
| `GET /patients/{id}/assessments`, `GET .../{aid}` | stored assessments |
| `POST .../{aid}/request-review` | mark "pending clinician review" (optional note) |
| `POST .../{aid}/review` `{ "reviewer_name", "note" }` | record that a clinician reviewed it. The name is self-reported, not verified (no clinician accounts yet) |
| `GET .../{aid}/clinician-report` | shareable JSON: result, method (validated: false), week-by-week activity table, limitations |

Each result has `level` (`not_enough_data`, `no_change_noted`, `some_change_noted`, `several_changes_noted`), a plain
`summary`, four `indicators` with their numbers, `data_quality`, `caveats`, `thresholds` and a `disclaimer`.
`is_diagnostic` is always false (also enforced by a database constraint). Every run, review and report is audited.

## Verified
Tests executed on SQLite and PostgreSQL: algorithm behaviour (23 tests), API, consent, access control, review workflow,
report, audit, wording (no condition names or alarming words), migration 0003.
Simulated-player check: see `ai_engine/EVALUATION_SYNTHETIC.md` (simulation only).

## Not done
No learned model, TensorFlow Lite, SHAP or LIME (interface only). No clinician accounts or verified reviewer identity.
No dashboard screen for this yet (Stage 10). The MMSE/MoCA-inspired concept was NOT used: the games are original and the
assessment never reproduces any restricted test material.
