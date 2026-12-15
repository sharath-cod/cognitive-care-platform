import os
import subprocess
import sys
import uuid
from pathlib import Path

import pytest

BACKEND = Path(__file__).resolve().parents[1]
os.environ.setdefault("DATABASE_URL", f"sqlite:///{BACKEND}/test_app.db")
os.environ["RATE_LIMIT_PER_MINUTE"] = "1000"  # overridden per-test where needed

from sqlalchemy.orm import sessionmaker  # noqa: E402

from app.db import make_engine  # noqa: E402
from app.models import Base  # noqa: E402

PG_URL = os.environ.get("TEST_PG_URL")  # e.g. postgresql+psycopg2://user:pw@localhost/ccp_test


def alembic(cmd: str, url: str):
    return subprocess.run(
        [sys.executable, "-m", "alembic", *cmd.split()],
        cwd=BACKEND, env={**os.environ, "DATABASE_URL": url},
        capture_output=True, text=True,
    )


@pytest.fixture(params=["sqlite", "postgres"])
def engine(request, tmp_path):
    if request.param == "sqlite":
        eng = make_engine(f"sqlite:///{tmp_path}/t.db")
        Base.metadata.create_all(eng)
    else:
        if not PG_URL:
            pytest.skip("TEST_PG_URL not set")
        eng = make_engine(PG_URL)
        r = alembic("upgrade head", PG_URL)
        assert r.returncode == 0, r.stderr
    yield eng
    if request.param == "postgres":
        eng.dispose()
        alembic("downgrade base", PG_URL)
    eng.dispose()


@pytest.fixture
def session(engine):
    s = sessionmaker(bind=engine, expire_on_commit=False)()
    yield s
    s.close()


@pytest.fixture
def client(engine):
    from fastapi.testclient import TestClient
    from app.db import get_db
    from app.main import create_app
    Session = sessionmaker(bind=engine, autoflush=False, expire_on_commit=False)

    def _db():
        s = Session()
        try:
            yield s
        finally:
            s.close()

    app = create_app()
    app.dependency_overrides[get_db] = _db
    c = TestClient(app, raise_server_exceptions=False)
    c.Session = Session
    from app.services.games import seed_game_catalogue
    with Session() as s:
        seed_game_catalogue(s)
    return c


PASSWORD = "correct horse battery"


def auth(token):
    return {"Authorization": f"Bearer {token}"}


def register(client, email="cg@example.com", name="Care Giver"):
    r = client.post("/auth/caregivers/register",
                    json={"email": email, "password": PASSWORD, "display_name": name})
    assert r.status_code == 201, r.text
    return r.json()


def new_patient(client, token, pin="1234", name="Asha", consent=True):
    r = client.post("/patients", headers=auth(token), json={
        "preferred_name": name, "pin": pin, "caregiver_sharing_consent": consent,
        "policy_version": "v1"})
    return r


def patient_login(client, pid, pin):
    return client.post("/auth/patients/login", json={"patient_id": pid, "pin": pin})


def make_patient(s, name="Asha"):
    from app.models import Patient, User
    u = User(role="patient", display_name=name)
    s.add(u); s.flush()
    p = Patient(user_id=u.id, preferred_name=name)
    s.add(p); s.flush()
    return u, p


def make_game(s, code="memory_match"):
    from app.models import GameCatalogue
    g = GameCatalogue(code=code, name=code)
    s.add(g); s.flush()
    return g


from datetime import datetime, timedelta, timezone  # noqa: E402


def iso(delta_minutes=0):
    return (datetime.now(timezone.utc) + timedelta(minutes=delta_minutes)).isoformat()


def setup_patient(client, email="cg@example.com", pin="1234", name="Asha"):
    """Returns (caregiver_token, patient_token, patient_id)."""
    ctok = register(client, email)["access_token"]
    pid = new_patient(client, ctok, pin=pin, name=name).json()["id"]
    ptok = patient_login(client, pid, pin).json()["access_token"]
    return ctok, ptok, pid
