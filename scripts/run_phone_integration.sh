#!/usr/bin/env bash
# Starts PostgreSQL + the REAL backend, then runs the phone-side sync tests against it.
# Uses `flutter test` when Flutter is installed (phone code + real backend). Without Flutter it prints how to run it.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PORT="${INT_PORT:-8766}"; DB="ccp_phone"; export PGPASSWORD=testpass
service postgresql start >/dev/null 2>&1 || true; sleep 3
su postgres -c "psql -q -c 'DROP DATABASE IF EXISTS $DB;'" >/dev/null 2>&1
su postgres -c "psql -q -c 'CREATE DATABASE $DB OWNER ccp_user;'" >/dev/null 2>&1
export DATABASE_URL="postgresql+psycopg2://ccp_user:testpass@localhost:5432/$DB" RATE_LIMIT_PER_MINUTE=100000
(cd "$ROOT/backend" && python3 -m alembic upgrade head >/dev/null 2>&1) || { echo "migration failed"; exit 1; }
(cd "$ROOT/backend" && setsid python3 -m uvicorn app.main:app --port "$PORT" --log-level warning >/tmp/phone_backend.log 2>&1 &)
for i in $(seq 1 40); do curl -sf "http://127.0.0.1:$PORT/ready" >/dev/null && break; sleep 0.5; done
curl -sf "http://127.0.0.1:$PORT/ready" >/dev/null || { echo "backend did not start"; exit 1; }
cd "$ROOT/mobile_app"
if command -v flutter >/dev/null; then API_URL="http://127.0.0.1:$PORT" flutter test test/phone_backend_integration_test.dart; CODE=$?
else echo "Flutter not found. Backend is running on :$PORT; run: API_URL=http://127.0.0.1:$PORT flutter test test/phone_backend_integration_test.dart"; CODE=0; fi
pkill -f "uvicorn app.main:app --port $PORT" 2>/dev/null
exit $CODE
