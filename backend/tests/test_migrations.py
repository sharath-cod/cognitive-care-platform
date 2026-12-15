import pytest
from sqlalchemy import inspect

from app.db import make_engine
from tests.conftest import PG_URL, alembic

pytestmark = pytest.mark.skipif(not PG_URL, reason="TEST_PG_URL not set")

EXPECTED = {
    "users", "patients", "caregivers", "patient_caregiver_links", "pairing_codes",
    "consent_records", "game_catalogue", "game_sessions", "game_results", "memory_records",
    "family_members", "reminders", "notifications", "cognitive_assessments",
    "progress_history", "language_preferences", "devices", "sync_records", "audit_logs",
}


def tables():
    e = make_engine(PG_URL)
    try:
        return set(inspect(e).get_table_names()) - {"alembic_version"}
    finally:
        e.dispose()


def test_upgrade_downgrade_roundtrip_on_postgres():
    assert alembic("downgrade base", PG_URL).returncode == 0
    assert alembic("upgrade head", PG_URL).returncode == 0
    assert tables() == EXPECTED
    assert alembic("downgrade base", PG_URL).returncode == 0
    assert tables() == set()


def test_models_match_migrations_no_drift():
    assert alembic("upgrade head", PG_URL).returncode == 0
    r = alembic("check", PG_URL)
    alembic("downgrade base", PG_URL)
    assert r.returncode == 0, r.stdout + r.stderr


def test_indexes_exist_for_hot_queries():
    assert alembic("upgrade head", PG_URL).returncode == 0
    e = make_engine(PG_URL)
    names = {i["name"] for i in inspect(e).get_indexes("game_sessions")}
    e.dispose(); alembic("downgrade base", PG_URL)
    assert "ix_sessions_patient_started" in names
