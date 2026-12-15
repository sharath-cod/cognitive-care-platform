#!/usr/bin/env bash
# Starts PostgreSQL + the REAL backend, runs the dashboard integration tests against it, then stops the backend.
# Needs: a local PostgreSQL with user ccp_user / password testpass (see docs/TESTING.md), python deps, node deps.
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PORT="${INT_PORT:-8765}"
DB="ccp_int"
export PGPASSWORD=testpass
service postgresql start >/dev/null 2>&1 || true
sleep 3
su postgres -c "psql -q -c 'DROP DATABASE IF EXISTS $DB;'" >/dev/null 2>&1
su postgres -c "psql -q -c 'CREATE DATABASE $DB OWNER ccp_user;'" >/dev/null 2>&1
export DATABASE_URL="postgresql+psycopg2://ccp_user:testpass@localhost:5432/$DB"
export RATE_LIMIT_PER_MINUTE=100000
cd "$ROOT/backend" && python3 -m alembic upgrade head >/dev/null 2>&1 || { echo "migration failed"; exit 1; }
setsid python3 -m uvicorn app.main:app --port "$PORT" --log-level warning > /tmp/int_backend.log 2>&1 &
SERVER=$!
for i in $(seq 1 40); do curl -sf "http://127.0.0.1:$PORT/ready" >/dev/null && break; sleep 0.5; done
curl -sf "http://127.0.0.1:$PORT/ready" >/dev/null || { echo "backend did not start"; cat /tmp/int_backend.log; kill $SERVER 2>/dev/null; exit 1; }
cd "$ROOT/caregiver_dashboard"
API_URL="http://127.0.0.1:$PORT" npx vitest run --project integration "$@"
CODE=$?
kill $SERVER 2>/dev/null
exit $CODE
