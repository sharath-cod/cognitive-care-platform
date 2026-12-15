# Progress
## Stage 1 - Repository and infrastructure
- Created monorepo structure, .env.example, .gitignore, docker-compose.yml, Makefile, README.
- Minimal FastAPI /health and placeholder dashboard so containers can build.
- NOT yet verified: docker compose (see test results below).

### Stage 1 verification (actually run, in a sandbox)
- docker-compose.yml parses as valid YAML: PASS
- Backend /health via FastAPI TestClient returns 200 {"status":"ok"}: PASS
- `docker compose up --build`: NOT RUN (Docker unavailable in the sandbox). Run it on your machine.

## Stage 2 - Database and backend core
Built: FastAPI app factory, settings, JSON structured logging, request IDs, standard error shape,
in-memory rate limiting (per-process; replace with Redis for multi-instance), /health and /ready,
19 SQLAlchemy models, Alembic migration 0001, ER diagram (docs/ER_DIAGRAM.md), migrate-on-start Dockerfile.

Verified (actually run, sandbox with PostgreSQL 16.15):
- `alembic upgrade head` creates 19 tables; `alembic downgrade base` removes them; `alembic check` reports no drift.
- `pytest`: 48 passed (health, error shapes, request IDs, rate limit, logging, 17 constraint tests run on both
  SQLite and PostgreSQL, 3 migration tests on PostgreSQL).
- A real bug was found and fixed during testing (JSONResponse arguments reversed; request ID lost on 500s).

Not verified: Docker image build and compose startup (no Docker in sandbox).
Known limitations: rate limiter is in-memory; auth, pairing logic and feature endpoints come in Stages 3-4.

## Stage 3 - Authentication, pairing, consent, audit
Built: caregiver register/login, patient PIN login with lockout, JWT sessions, role + patient-level
authorization, patient create/read/update/PIN change, pairing code create/redeem/revoke, caregiver link
revocation, append-only consent, audit log + per-patient audit endpoint, production secret guard.
See docs/AUTH_AND_SECURITY.md.

Verified (actually run, PostgreSQL 16.15 + SQLite): `pytest` 162 passed (the same DB-level tests run on
both engines; API tests run on both). `alembic check` clean. Bugs found by tests and fixed: naive/aware
datetime comparison in a bulk UPDATE on SQLite.
Not verified: Docker build/compose; concurrent double-redeem under real parallel load.

## Stage 4 - Backend feature APIs
Built: game catalogue (7 games, idempotent seed), game sessions/results with idempotency and difficulty
bounds, daily progress aggregation, summary report (descriptive, with disclaimer), CRUD for reminders /
memory records / family members (shared service used by REST and sync), face-consent reference check,
language registry with separate interface/STT/TTS status and enforcement, language preferences,
notifications, emergency alerts (location only with consent), devices, offline sync push/pull with
duplicate prevention, last-writer-wins conflicts and tombstones. Migration 0002 adds `deleted_at`.
Docs: docs/SYNC.md, docs/API_OVERVIEW.md.

Verified (actually run; PostgreSQL 16.15 + SQLite): 277 tests passed, run in 4 batches because of
sandbox time limits (75 + 87 + 78 + 37). `alembic upgrade/downgrade/check` clean with migration 0002.
Bugs found by tests and fixed: FamilyMember has no created_by column; naive/aware datetime handling.

Not verified / limitations:
- Docker build and compose startup (no Docker in sandbox).
- No real parallel-request stress test of sync or pairing.
- Photo upload service does not exist; media URIs are opaque references.
- LWW depends on device clocks. No push notifications (FCM) or SMS; emergency alerts are in-app only.
- Rate limiter is still in-memory. Assessment (AI) endpoints come in Stage 7.

## Stage 5 - Flutter app shell and offline storage
Written (NOT compiled or run; no Flutter SDK in the sandbox): pubspec, theme (teal/blue, high contrast,
adjustable font size), splash, onboarding, caregiver setup, patient choose/create, PIN pad + login with offline
verifier, bottom navigation shell, home (today's reminders from local DB, sync banner), settings (font size,
high contrast, language choice, sync status + Sync now, privacy text, lock), SQLite schema, repository (atomic
local write + queue), sync service (backoff, idempotent retries, conflict/rejected/duplicate handling, pull with
tombstones), API client, bootstrap script (android/ folder, INTERNET permission, minSdk 23).
Tests written (NOT executed): PIN verifier (7), offline sync/repository (about 20, using sqflite_common_ffi),
navigation/PIN pad/onboarding/settings/sync wording (about 15).
Checks I could run: bracket balance and import resolution on all Dart files (pass).

Known gaps: games, reminder/memory screens, emergency, notifications, voice, Hindi strings, language preference sync,
AuthController tests, integration test against the real backend, Android release signing, HTTPS.

## Stage 6 - Cognitive gaming engine
Built: seven games and an adaptive difficulty engine (pure Dart, `lib/games/engine/`), game screens (intro with level
choice and suggestion, play views for quiz / memory / attention, completion screen, inactivity help, hints), Games tab
and Progress tab (local performance history) wired into the app, local persistence through the sync queue.
Docs: docs/GAMES.md.

Verified (actually run): Dart SDK 3.14.2 installed in the sandbox. 53 engine tests passed (through a flutter_test
stand-in); real Dart analyzer clean on the engine; 35 Dart-generated game results accepted by the real backend on
SQLite and PostgreSQL (3 tests passed). The full backend suite was not rerun after adding that one test file.
NOT verified: Flutter screens and widget tests (no Flutter SDK). Stage 5 sync/repository Dart code is still unexecuted.

## Stage 7 - Memory assistance and safety
Built: recurrence engine, reminder alert scheduling, notification adapter, reminders screen, family-member and memory
screens with photos (kept on the phone), face-matching safety policy (no model, no screen), emergency flow and screen
(confirm, retries, honest failure, call buttons, cached caregiver contacts), one-shot location with consent,
privacy/consent screen, safe-zone decision logic (not wired). Backend: caregiver phone shown only to the patient,
caregiver contacts in sync pull. Android patch script. Docs: SAFETY_AND_REMINDERS.md, MOBILE_SETUP.md.

Verified (run): 102 pure-Dart tests; Dart parser on all 61 files; patch script on sample templates; backend contact
tests (3) and 70 re-run tests on SQLite + PostgreSQL. Full backend suite not re-run after this change.
NOT verified: all Flutter screens and plugin code (no Flutter SDK / device).
Gaps: face recognition model and screens, photo upload, wandering data collection and alerts, spoken reminders,
"taken" tracking, push/SMS delivery of emergency alerts, notifications screen.

## Stage 8 - AI assessment (non-diagnostic)
Built: transparent baseline `baseline_v1` (same-game-same-level comparison, sustained-change rule, per-indicator data
sufficiency, descriptive wording), model integration boundary (no model), assessment API (caregiver-only, needs
`analytics` consent, audited), clinician-review workflow (self-reported reviewer) and clinician report, migration 0003,
model card, synthetic behaviour check. Docs: docs/AI_ASSESSMENT.md, ai_engine/MODEL_CARD.md,
ai_engine/EVALUATION_SYNTHETIC.md.

Verified (actually run): FULL backend suite, 335 tests passed on SQLite and PostgreSQL 16.15 (run in 4 batches because of
sandbox time limits: 75 + 87 + 78 + 95). Migration 0003 up/down/check clean. 23 algorithm tests, 13 API tests.
Found and fixed by the simulation: playing much less was hidden as "not enough data"; the persistence rule was too loose
(about 12% false flags after a one-week dip, now about 2-3%).
Simulation (invented players only, NOT clinical accuracy): no-change players flagged about 2-3%; simulated sustained
changes flagged about 66-90%.
Not done: learned model / TFLite / SHAP / LIME; clinician accounts; dashboard screens (Stage 10); real-data validation.
Note on numbering: voice and language is Stage 9, caregiver dashboard Stage 10.

## Stage 9 - Voice and language
Built: language registry with separate interface / listening / speaking status and an evidence rule (app + backend, kept
identical by a cross-check test); voice availability gating (speech off until verified, optional labelled experimental
mode); 100 English and Hindi strings with consistency tests; voice-command parser (English, Hindi, romanised Hindi) with
negation / ambiguity / emergency-confirm safety rules; spoken dates, times and reminders; Talk to me screen, read-aloud
button, language support card; language preference sync; platform speech adapters; Android patch for speech.
Docs: docs/VOICE_AND_LANGUAGE.md (includes the real-device speech test procedure).

Verified (run): 137 pure-Dart tests (Dart 3.14.2); Dart registry == backend registry; backend language tests; patch
script on fresh and upgraded manifests; parser accepted all 71 Dart files; all translation keys resolve.
NOT verified: every Flutter screen and plugin (no Flutter SDK), and ALL speech (no language tested; Bhashini/Whisper not
integrated). Hindi text not reviewed by native speakers. Full backend suite not re-run after this small change (languages
tests only).
Bug fixed: GamePlayScreen was pushed outside the provider scope (would have crashed on starting a game).

## Stage 10 - React caregiver dashboard
Built: login/sign-up, patient list/create/link, profile + caregivers + pairing codes + PIN reset + activity log, game
activity, progress (weekly/monthly, charts with data tables), reminders, family & memories, alerts with a live banner,
consent management, assessments + clinician review + clinician report, language preferences, route protection and
access-denied handling, nginx + Dockerfile (security headers, SPA routing, /api proxy). Docs: docs/DASHBOARD.md.

Verified (actually run): type check clean; production build; 41 unit tests; 17 integration tests against the real backend
on PostgreSQL (no mocks); the same 17 through a real nginx with the shipped config; nginx routing, caching and header checks.
Bugs found by the tests and fixed: settings form could overwrite unloaded preferences; nginx dropped security headers.
NOT verified: any real browser (layout, keyboard, print, CSP), accessibility audit, Docker build/compose.
Limitations: alerts are polled (30 s), no push/SMS; photos not shown; no password reset/2FA.

## Stage 11 - Integration and testing
Done: SyncService now depends on a small storage interface (LocalDb implements it for the app; an in-memory store runs the
SAME code in tests); shared sync test suite (15 tests) for both storages; phone-to-backend integration tests (9) using the
real sync code and game engine against the real server; mutation check of the sync tests; fresh-clone verification of the
backend (pinned dependencies) and dashboard; static Docker checker; consolidated runner scripts/run_all_tests.sh;
docs/TESTING_REPORT.md. Fixes: production guard now rejects `.env.example` placeholders; longer dev JWT secret.

Verified (actually run): backend 339 + 1 new test on SQLite and PostgreSQL; clean-clone backend run with fastapi 0.115.0;
dashboard 41 unit + 17 real-backend integration; 152 plain-Dart tests; 9 phone-to-backend tests; Docker static checks.
NOT run: Flutter analyze/test/build, widget tests, SQLite storage tests, Docker build/compose, browser, device.

## Stage 12 - Documentation and privacy review
Done: README, ARCHITECTURE (6 Mermaid diagrams), INSTALLATION, USER_GUIDE, DEVELOPER_GUIDE, DEPLOYMENT, PRIVACY_AND_ETHICS (data
inventory, DPDP Act mapping with honest status, risks, pre-pilot checklist), FINAL_REPORT (acceptance criteria, limitations, exact
commands), generated API reference (57 endpoints, drift test, every endpoint described), updated ER and testing documents.
New product features found necessary by the privacy review: patient data export (`GET /patients/{id}/export`) and erasure
(`POST /patients/{id}/erase`, patient or main caregiver, typed name, cascade, audit kept) with dashboard controls.
Fixes: placeholder secrets rejected in production; stricter secret guard test.

Verified (actually run): backend 354/354 on SQLite + PostgreSQL; dashboard 44 unit + 19 real-backend integration + build;
152 plain-Dart tests; 9 phone-to-backend tests; Docker static check; docs checker; all 8 Mermaid diagrams parse.
NOT verified: Flutter build/screens/widget tests/SQLite storage, Docker build and compose, any real browser or device, speech,
and the legal position (needs a lawyer).
