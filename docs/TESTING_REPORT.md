# Testing report (Stage 11)

Every number below comes from a test run that was actually executed in the development sandbox
(Linux, Python 3.12, Node 22, PostgreSQL 16, Dart 3.14.2, nginx). "Written, not run" means the test exists but could
not be executed here. Nothing is reported as passed unless it was run.

## Summary by layer
Final verification run at the end of Stage 12 (all executed in the sandbox):
| Layer | What ran | Result |
|---|---|---|
| Backend (FastAPI + SQLAlchemy) | 354 tests on SQLite and real PostgreSQL 16, in four batches (sandbox time limit): 82 + 87 + 78 + 107 | **354 passed**, equal to the collected count |
| Backend in a fresh clone | all test files, clean virtualenv from `requirements-dev.txt` (fastapi 0.115.0, starlette 0.38.6) | passed (run at Stage 11; 15 tests added since were run in the final run above) |
| Migrations | upgrade, downgrade, drift check (`alembic check`) on PostgreSQL; upgrade also reaches 0003 on SQLite | clean, 3 migrations |
| API documentation | `docs/API.md` and `openapi.json` generated from the code; a test fails if they drift; every endpoint has a description | passes (57 endpoints) |
| Dashboard (React) | type check, production build, 44 unit/component tests | all pass |
| Dashboard against the real backend | 19 tests, no mocks, real PostgreSQL (also 17 of them earlier through real nginx with the shipped config) | **19 passed** |
| Phone game, reminder, safety, language logic and the sync engine (plain Dart) | 152 tests with the real Dart SDK (137 logic + 15 sync engine on in-memory storage) | **152 passed** |
| Phone sync against the real backend over HTTP | 9 tests: real `SyncService` + real game engine + real server | **9 passed** |
| Sync "mutation" check (Stage 11) | the sync code was deliberately broken 3 ways | each break was caught by the intended test |
| Docker files | static checker (also verified to fail on deliberate breakage) | passes |
| Documentation | `scripts/check_docs.py` (links, file paths, fences, endpoint count) and all 8 Mermaid diagrams through the real Mermaid parser (v10.9.3) | passes |
| Flutter screens, widget tests, SQLite storage tests, `flutter analyze`, `flutter build` | written | **NOT RUN** (no Flutter SDK, no Android device) |
| Docker build and `docker compose up` | | **NOT RUN** (no Docker) |

## Against the requirements in section 14 of the brief
| Requirement | Status |
|---|---|
| Backend: API endpoints, authentication, authorization, DB constraints, migrations, pairing codes, consent, audit logs | executed (see backend tests: auth 51, authorization, constraints 17 x2 DBs, migrations 3, pairing 15 x2, consent/audit 8 x2) |
| Mobile: game mechanics | executed (53 engine tests; 35 results from all 7 games accepted by the real server) |
| Mobile: reminder management | logic executed (recurrence, alert scheduling); screens written, not run |
| Mobile: offline functionality | sync engine executed on memory storage, including offline play, backoff, lost responses, conflicts; SQLite storage and screens written, not run |
| Mobile: widget tests, navigation | written (about 20 tests), **not run** |
| Dashboard: component tests, API integration, access control | executed |
| Integration: backend + database | executed (PostgreSQL) |
| Integration: mobile + backend | executed for the sync protocol and game results (real client code, real server); not with a real phone |
| Integration: dashboard + backend | executed |
| Integration: synchronization | executed (offline then reconnect, duplicate retry, conflict both ways, deletions, rejected changes, expired session, language preferences) |

## Bugs the tests found (and that were fixed)
Backend: reversed JSON response arguments and lost request ID on server errors (Stage 2); naive vs aware datetimes
(Stage 3); family members have no created_by column (Stage 4). Assessment: playing much less was hidden as "not enough
data", and the one-week-dip rule was too loose (about 12% false flags, now about 2-3% in simulation). Mobile: the game
screen was opened outside the app's provider scope, which would have crashed on starting a game (Stage 9). Dashboard:
the language form could be saved before the patient's settings loaded; nginx dropped the security headers on the main
page (Stage 10). This stage: placeholder secrets from `.env.example` would have been accepted by the production guard
(now rejected, with a test); the development JWT secret was shorter than the recommended length (now longer).

## How to run
    bash scripts/run_all_tests.sh              # everything available on this machine
    bash scripts/run_all_tests.sh backend|dashboard|mobile|phone|docker
Backend tests need PostgreSQL for the PostgreSQL parameters: create a user and a throwaway database, then
`export TEST_PG_URL=postgresql+psycopg2://ccp_user:PASSWORD@localhost:5432/ccp_test` (without it, only the SQLite
parameters run and the PostgreSQL ones are skipped). Phone tests that need no Flutter can be run with any Dart SDK
through a small `flutter_test` stand-in as done here; with Flutter installed use `flutter test`.

## What this does NOT show
- It does not show the Android app builds or runs. `flutter analyze` and `flutter build apk` have never been run.
- It does not show that notifications, camera, GPS, phone calls, speech or the SQLite storage work on a real phone.
- It does not show the Docker images build or that the containers start together.
- No browser testing, accessibility audit, load or performance testing, penetration test or independent security review.
- The assessment's simulation numbers describe invented players only. No clinical accuracy is claimed anywhere.
- The test counts above are counts of tests, not a measure of coverage; no coverage tool was run.
