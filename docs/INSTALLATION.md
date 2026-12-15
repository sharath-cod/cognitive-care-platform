# Installation

> The Docker steps and the Flutter app were **not run** by the author (no Docker or Flutter in the build environment).
> Everything else below was run. If a step fails, that is useful information: please report it.

## Requirements
| For | Needs |
|---|---|
| Everything with Docker | Docker Desktop or Docker Engine with Compose v2 |
| Backend without Docker | Python 3.12, PostgreSQL 16 (recommended) or SQLite |
| Dashboard | Node 22 and npm 10 |
| Phone app | Flutter >= 3.22 (Dart >= 3.4), Android SDK, an Android 8+ phone or emulator |

## A. Everything with Docker
```bash
git clone <your repository url> cognitive-care-platform && cd cognitive-care-platform
cp .env.example .env
```
Edit `.env`. At minimum set long random values (the app refuses placeholder secrets when `ENVIRONMENT=production`):
```bash
python3 -c "import secrets; print(secrets.token_urlsafe(48))"    # run twice: JWT_SECRET and HASH_PEPPER
```
Also change `POSTGRES_PASSWORD` and put the same password inside `DATABASE_URL`.
```bash
docker compose up --build         # first start builds the images and runs the database migrations
docker compose logs -f            # follow the logs
docker compose down               # stop (data stays in the pgdata volume)
docker compose down -v            # stop AND delete the database (destroys all data)
```
Open the dashboard at http://localhost:5173 (create a caregiver account, then add a patient). The API documentation is at
http://localhost:8000/docs. Health: http://localhost:8000/health and /ready.

**Changing `HASH_PEPPER` later makes every existing PIN and password stop working.** Back it up with the database.

## B. Backend without Docker
```bash
cd backend
python3 -m venv .venv && . .venv/bin/activate
pip install -r requirements-dev.txt
# PostgreSQL (recommended). Create a user and database first, e.g.:
#   createuser ccp_user -P ; createdb ccp_db -O ccp_user
export DATABASE_URL=postgresql+psycopg2://ccp_user:PASSWORD@localhost:5432/ccp_db
alembic upgrade head              # creates the tables
uvicorn app.main:app --reload --port 8000
```
SQLite also works for a quick try (`export DATABASE_URL=sqlite:///./dev.db`, then the same commands); the automated tests
use both. PostgreSQL is what the project was designed and tested for.

## C. Dashboard without Docker
```bash
cd caregiver_dashboard
npm install
npm run dev                       # http://localhost:5173 ; /api is proxied to http://localhost:8000
# production build: npm run build   (output in dist/)
```
To point the proxy at another backend: `VITE_BACKEND=http://host:8000 npm run dev`.

## D. The Android app
```bash
flutter --version                 # >= 3.22
bash scripts/bootstrap_mobile.sh  # creates mobile_app/android, adds permissions, minSdk 23, desugaring, flutter pub get
cd mobile_app
flutter analyze                   # please run this first and report problems: the code has never been compiled
flutter test
```
Run against your backend:
```bash
flutter run                                                        # emulator: backend on your computer is http://10.0.2.2:8000
flutter run --dart-define=API_BASE_URL=http://192.168.1.20:8000    # real phone on the same Wi-Fi (use your computer's address)
flutter build apk --debug
```
The phone must reach the backend: allow port 8000 through your computer's firewall. Development builds allow plain HTTP;
**a real deployment must use HTTPS** ([DEPLOYMENT.md](DEPLOYMENT.md)).

First launch: onboarding -> caregiver setup (needs internet, once) -> choose or create the patient -> PIN. After that the
patient can open the app with the PIN even offline.

## E. Running the tests
```bash
bash scripts/run_all_tests.sh                 # everything your machine can run
bash scripts/run_all_tests.sh backend         # or: dashboard | mobile | phone | docker
```
Backend tests need PostgreSQL for the PostgreSQL parameters:
```bash
# one-time: create a throwaway user and database
createuser ccp_user -P ; createdb ccp_test -O ccp_user
export TEST_PG_URL=postgresql+psycopg2://ccp_user:PASSWORD@localhost:5432/ccp_test
cd backend && python -m pytest -q
```
Without `TEST_PG_URL` only the SQLite parameters run. Details and results: [TESTING_REPORT.md](TESTING_REPORT.md).

## Troubleshooting
| Symptom | Likely cause |
|---|---|
| Backend exits at start: "Refusing to start in production with weak/default secrets" | set real `JWT_SECRET` / `HASH_PEPPER` (32+ characters, not the placeholders) |
| Dashboard shows "Cannot reach the server" | backend not running, or `/api` proxy points to the wrong address |
| Phone says "No internet connection. First-time setup needs internet." | wrong `API_BASE_URL`, firewall, or phone not on the same network |
| Everyone is signed out after an hour | caregiver tokens last 60 minutes; sign in again |
| 429 "Too many requests" | rate limit (120 per minute per address by default; set `RATE_LIMIT_PER_MINUTE`) |
| PINs stopped working after a redeploy | `HASH_PEPPER` changed |
