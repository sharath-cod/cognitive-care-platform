# Developer guide

## Principles that must not be broken
1. **Non-diagnostic.** No code, text or UI may claim to detect, diagnose or predict a condition. A single score is never evidence. `cognitive_assessments.is_diagnostic` is locked false by a database constraint; tests scan output for banned words.
2. **Offline-first.** The patient app must work with no network. Local writes never wait for the server; sync failure never deletes local data.
3. **Consent and least data.** Every caregiver read needs an active link and the patient's current sharing consent. Store only what is needed (birth year, not date of birth; no face embeddings; no location history).
4. **Honest status.** A language/capability is `tested` only with recorded evidence; documents say what is not verified.
5. **Secrets never logged or exported** (PINs, passwords, pairing codes, hashes). Tests check this.

## Layout
```
backend/app/        main.py (app factory), deps.py (auth/access), models.py, schemas.py, db.py, languages.py,
  routers/          auth, patients, pairing, consent, games, resources (reminders/memories/family/language), notifications,
                    sync, assessments, data_rights
  services/         audit, games, entities (shared create/update/delete + conflict rule), sync, assessment
  ai/               baseline.py (assessment), boundary.py (future model interface; no model exists)
  core/             config, security (hashing, tokens, codes), errors, logging, middleware, time
backend/alembic/    migrations 0001-0003        backend/tests/   pytest suites + fixtures
caregiver_dashboard/src/  api/ (typed client), auth/, pages/, components/, test/     tests/integration/ (real backend)
mobile_app/lib/     core/, auth/, data/ (db, repository, sync), games/{engine,ui}, reminders/, safety/, language/, screens/, settings/
mobile_app/test/    plain-Dart logic tests, shared sync suite (test/support), widget tests, phone<->backend integration test
database/, infrastructure/, tests/   reserved, currently empty (migrations live in backend/alembic; tests live next to the code)
```

## Everyday commands
```bash
bash scripts/run_all_tests.sh [backend|dashboard|mobile|phone|docker]
python3 scripts/generate_api_docs.py          # after changing any endpoint (a test fails if the docs are stale)
cd backend && alembic revision --autogenerate -m "what changed" --rev-id 0004   # then CHECK the file by hand
```

## How to add things
**An endpoint.** Add the route in `backend/app/routers/`, request/response models in `schemas.py`, use `patient_access` for patient data and `audit()` + `db.commit()` for sensitive actions. Add its description to `app/api_descriptions.py`, tests (authorised, unauthorised, validation, audit), then regenerate the API docs and run `tests/test_api_docs_current.py`.

**A database change.** Edit `models.py`, autogenerate a migration, read it, then run on PostgreSQL: `alembic upgrade head`, `alembic check` (must say no new operations), `alembic downgrade -1`, `alembic upgrade head`. Update `docs/ER_DIAGRAM.md`. Add a constraint test in `tests/test_db_constraints.py` (it runs on SQLite and PostgreSQL).

**A game.** Write the rules in `mobile_app/lib/games/engine/` (pure Dart), register it in `game_factory.dart` and `kGameInfos`, add its code to `GameCodes`, seed it in `backend/app/services/games.py` (`SEED_GAMES`), add title strings to `lib/language/strings.dart` (both languages), the dashboard's `GAME_NAMES` in `src/format.ts`, and tests: rules, scoring, every level playable. The backend and dashboard fixtures (`tool/emit_game_ops.dart`) must be regenerated.

**A consent purpose.** The list is a database CHECK constraint (`consent_records.purpose`), a pydantic `Literal` (`schemas.Purpose`), `PURPOSES` in the dashboard `format.ts`, and `kPurposes` in the mobile consent screen. Change all four and add a migration.

**A language.** Add it to `backend/app/languages.py` and `mobile_app/lib/language/language_registry.dart` (a cross-check test compares them; regenerate the fixture with `tool/emit_language_registry.dart`), add strings, and **do not** mark speech `tested` without evidence (procedure in `docs/VOICE_AND_LANGUAGE.md`).

**A synced entity.** Add it to `SPECS` (`services/entities.py`), the sync `SyncOp` literal, `kEntityTables`/`kEntityColumns` on the phone, and extend `docs/SYNC.md`. Test with the shared suite and the phone<->backend test.

## Testing approach
- Put logic in plain Dart (no Flutter imports) so it can be tested anywhere; `SyncService` depends on the `SyncStore` interface (SQLite on the phone, memory in tests).
- Backend tests run each database-level test on SQLite and PostgreSQL (`TEST_PG_URL`).
- Prefer tests that talk to the real thing (real backend, real PostgreSQL) over mocks. The dashboard integration tests and `phone_backend_integration_test.dart` do.
- After writing a test for important logic, break the logic on purpose and confirm the test fails (see the mutation checks in `docs/TESTING_REPORT.md`).
- Sandbox note: when Flutter is not installed, plain-Dart tests were run with the Dart SDK through a small `flutter_test` stand-in; with Flutter use `flutter test`.

## Pitfalls we hit (so you do not)
- **Datetimes.** SQLite returns naive datetimes. Use `core/time.as_utc`; never compare naive and aware values; use `synchronize_session=False` for bulk updates that compare datetimes.
- **Errors.** Raise `AppError`; do not return `JSONResponse(status, body)` with the arguments reversed. Commit before raising if you want an audit row to survive.
- **Access checks.** Unauthorised and nonexistent patients must give the same 403.
- **nginx.** `add_header` in a `location` replaces server-level headers; the security headers are included in every location.
- **Flutter routes.** A pushed route is not inside the signed-in providers; use `sessionRoute()` / `pushSession()` (the game screen once crashed because of this).
- **Hashes.** Changing `HASH_PEPPER` invalidates all PINs, passwords and pairing codes.
- **Browsers vs jsdom.** Dashboard tests run in jsdom; layout, print and CSP need a real browser.

## Known technical debt
In-memory rate limiter; stateless tokens without revocation; polling for alerts; last-writer-wins depends on device clocks; unencrypted local database on the phone; photos not synced; no push/SMS; no clinician accounts; Hindi text unreviewed; nothing in `mobile_app` has been compiled.
