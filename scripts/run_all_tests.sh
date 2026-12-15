#!/usr/bin/env bash
# Runs every test layer that can run on this machine and prints a summary.
#   bash scripts/run_all_tests.sh              # everything available
#   bash scripts/run_all_tests.sh docker       # one section: backend | dashboard | mobile | phone | docker | docs
# Needs for the full run: PostgreSQL (user ccp_user/testpass, see docs/TESTING_REPORT.md), Python deps, Node deps,
# and either Flutter (`flutter test`) or nothing (the mobile part is then skipped and reported as SKIPPED).
set -uo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SECTIONS="${1:-all}"
declare -a RESULTS=()
FAILED=0

run() {  # run <label> <command...>
  local label="$1"; shift
  echo "=== $label"
  if "$@"; then RESULTS+=("PASS     $label"); else RESULTS+=("FAIL     $label"); FAILED=1; fi
}
skip() { RESULTS+=("SKIPPED  $1 ($2)"); }
want() { [[ "$SECTIONS" == "all" || "$SECTIONS" == "$1" ]]; }

if want docker; then
  run "Docker files, static checks" python3 "$ROOT/scripts/check_docker_files.py"
fi

if want docs; then
  run "Documentation (links, paths, diagrams, endpoint count)" python3 "$ROOT/scripts/check_docs.py"
fi

if want backend; then
  export TEST_PG_URL="${TEST_PG_URL:-postgresql+psycopg2://ccp_user:testpass@localhost:5432/ccp_test}"
  run "Backend (pytest, SQLite and PostgreSQL)" bash -c "cd '$ROOT/backend' && python3 -m pytest -q -p no:cacheprovider"
fi

if want dashboard; then
  run "Dashboard type check" bash -c "cd '$ROOT/caregiver_dashboard' && npx tsc --noEmit"
  run "Dashboard unit tests" bash -c "cd '$ROOT/caregiver_dashboard' && npx vitest run --project unit"
  run "Dashboard production build" bash -c "cd '$ROOT/caregiver_dashboard' && npm run build"
  run "Dashboard against the real backend (integration)" bash "$ROOT/scripts/run_dashboard_integration.sh"
fi

if want mobile; then
  if command -v flutter >/dev/null; then
    run "Flutter analyze" bash -c "cd '$ROOT/mobile_app' && flutter analyze"
    run "Flutter tests" bash -c "cd '$ROOT/mobile_app' && flutter test"
  else
    skip "Flutter analyze and tests" "Flutter is not installed"
  fi
fi

if want phone; then
  if command -v flutter >/dev/null; then
    run "Phone sync against the real backend" bash "$ROOT/scripts/run_phone_integration.sh"
  else
    skip "Phone sync against the real backend" "Flutter is not installed"
  fi
fi

echo; echo "================ SUMMARY"; printf '%s\n' "${RESULTS[@]}"
exit $FAILED
