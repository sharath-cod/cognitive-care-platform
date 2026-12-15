# Cognitive Care Platform

An **assistive, offline-first** platform for elderly people living with memory problems, built for communities in North
East India where specialists, reliable internet and regional-language software can be scarce.
A patient uses a simple Android app (cognitive games, daily reminders, family memories, an emergency button).
Caregivers use a web dashboard (activity, reminders, family, alerts, consent, reports).

> **This is a support tool. It does not diagnose, treat or screen for dementia or any other condition.**
> Game scores and the activity assessment describe how games went; they are not medical results.
> The emergency button alerts caregivers inside the app; it does **not** call the emergency services (call 112).

Academic project (SIH003 mini project, AI&DS). No clinical validation, no real-patient testing, no security audit.
See [docs/FINAL_REPORT.md](docs/FINAL_REPORT.md) for exactly what works and what does not.

## Status at a glance
| Part | What exists | Verified how |
|---|---|---|
| Backend (FastAPI, PostgreSQL/SQLite) | 57 endpoints: auth, pairing, consent, games, reminders, memories, sync, alerts, assessments, export/erase | 354 automated tests, SQLite and real PostgreSQL |
| Caregiver dashboard (React) | all required screens | 44 unit tests + 19 real-backend integration tests, production build, nginx |
| Game, reminder, safety, language and sync logic (plain Dart) | seven games, adaptive difficulty, recurrence, face-match policy, emergency flow, voice commands, sync engine | 152 tests with the real Dart SDK; sync also run against the real backend |
| Android app (Flutter) | screens for sign-in, home, games, reminders, family/memories, emergency, consent, settings, voice | **written but never compiled or run** (no Flutter SDK was available) |
| Docker deployment | compose, Dockerfiles, nginx | **static checks only**; images never built |
| Speech (listening/speaking) | adapters + honest gating | **no language tested**; nothing is claimed to work |
| Face recognition | decision rules only | no model, no screen |

## Quick start
```bash
cp .env.example .env            # then edit the secrets (see docs/INSTALLATION.md)
docker compose up --build       # dashboard http://localhost:5173 , API docs http://localhost:8000/docs
```
Without Docker, and for the phone app, see [docs/INSTALLATION.md](docs/INSTALLATION.md).
Run all tests that your machine can run: `bash scripts/run_all_tests.sh`.

## Repository layout
```
backend/             FastAPI app, models, Alembic migrations, tests          (Python 3.12)
caregiver_dashboard/ React 18 + TypeScript dashboard, nginx config           (Node 22)
mobile_app/          Flutter app, game engine, sync engine, tests            (Flutter >= 3.22)
ai_engine/           model card + synthetic evaluation (the code lives in backend/app/ai)
docs/                all documentation (index below)
scripts/             test runners, API-doc generator, Android setup, Docker checks
docker-compose.yml   PostgreSQL + backend + dashboard
database/ infrastructure/ tests/   reserved folders (see docs/DEVELOPER_GUIDE.md)
```

## Documentation
| Read this | For |
|---|---|
| [docs/FINAL_REPORT.md](docs/FINAL_REPORT.md) | implementation report, acceptance criteria, limitations, exact commands |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | system design with diagrams |
| [docs/INSTALLATION.md](docs/INSTALLATION.md) | install and run everything |
| [docs/USER_GUIDE.md](docs/USER_GUIDE.md) | how patients and caregivers use it |
| [docs/DEVELOPER_GUIDE.md](docs/DEVELOPER_GUIDE.md) | how to work on and extend the code |
| [docs/API.md](docs/API.md), [openapi.json](docs/openapi.json) | API reference (generated from the code) |
| [docs/ER_DIAGRAM.md](docs/ER_DIAGRAM.md) | database design |
| [docs/PRIVACY_AND_ETHICS.md](docs/PRIVACY_AND_ETHICS.md) | data, consent, DPDP Act 2023 review, ethics |
| [docs/AI_ASSESSMENT.md](docs/AI_ASSESSMENT.md), [ai_engine/MODEL_CARD.md](ai_engine/MODEL_CARD.md) | the non-diagnostic assessment |
| [docs/SYNC.md](docs/SYNC.md), [docs/MOBILE.md](docs/MOBILE.md) | offline sync and the phone app |
| [docs/GAMES.md](docs/GAMES.md), [docs/SAFETY_AND_REMINDERS.md](docs/SAFETY_AND_REMINDERS.md), [docs/VOICE_AND_LANGUAGE.md](docs/VOICE_AND_LANGUAGE.md) | feature details and limits |
| [docs/AUTH_AND_SECURITY.md](docs/AUTH_AND_SECURITY.md) | sign-in, pairing, consent, audit |
| [docs/DASHBOARD.md](docs/DASHBOARD.md) | the web dashboard |
| [docs/DEPLOYMENT.md](docs/DEPLOYMENT.md) | putting it on a server safely |
| [docs/TESTING_REPORT.md](docs/TESTING_REPORT.md) | what was tested and what was not |
| [docs/PROGRESS.md](docs/PROGRESS.md) | stage-by-stage development log |

## Licence
No licence has been chosen yet. Do not use with real patients until the items in
[docs/PRIVACY_AND_ETHICS.md](docs/PRIVACY_AND_ETHICS.md) and [docs/FINAL_REPORT.md](docs/FINAL_REPORT.md) are resolved.
