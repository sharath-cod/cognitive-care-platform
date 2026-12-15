import re
from datetime import timedelta

import pytest
from sqlalchemy import select, update

from app.core.config import Settings, check_production_secrets
from app.core.security import (PAIRING_ALPHABET, create_access_token, generate_pairing_code,
                               hash_secret, verify_secret)
from app.core.time import utcnow
from app.models import Patient, User
from tests.conftest import PASSWORD, auth, new_patient, patient_login, register


# ---- unit: hashing & codes -------------------------------------------------
def test_hash_roundtrip_and_salt_uniqueness():
    h1, h2 = hash_secret("1234"), hash_secret("1234")
    assert h1 != h2 and verify_secret("1234", h1) and not verify_secret("1235", h1)
    assert "1234" not in h1


def test_verify_handles_garbage_hash():
    assert not verify_secret("x", None) and not verify_secret("x", "not-a-hash")


def test_pairing_codes_random_and_unambiguous():
    codes = {generate_pairing_code() for _ in range(500)}
    assert len(codes) == 500
    assert all(len(c) == 8 and set(c) <= set(PAIRING_ALPHABET) for c in codes)
    assert not any(ch in "IO01" for c in codes for ch in c)


def test_production_also_refuses_the_placeholders_from_env_example():
    for bad in ("change_me_to_a_long_random_string", "change_me_to_a_different_long_random_string", "CHANGEME" * 6, "short"):
        with pytest.raises(RuntimeError):
            check_production_secrets(Settings(environment="production", jwt_secret=bad, hash_pepper="y" * 40))
        with pytest.raises(RuntimeError):
            check_production_secrets(Settings(environment="production", jwt_secret="x" * 40, hash_pepper=bad))
    check_production_secrets(Settings(environment="production", jwt_secret="k9Qz" * 10, hash_pepper="Lm4v" * 10))


def test_production_refuses_default_secrets():
    with pytest.raises(RuntimeError):
        check_production_secrets(Settings(environment="production"))
    check_production_secrets(Settings(environment="production", jwt_secret="x" * 40, hash_pepper="y" * 40))
    check_production_secrets(Settings(environment="development"))


# ---- caregiver auth ---------------------------------------------------------
def test_register_login_me(client):
    reg = register(client)
    assert reg["role"] == "caregiver" and reg["caregiver_id"]
    r = client.post("/auth/caregivers/login", json={"email": "CG@example.com", "password": PASSWORD})
    assert r.status_code == 200
    me = client.get("/auth/me", headers=auth(r.json()["access_token"]))
    assert me.status_code == 200 and me.json()["role"] == "caregiver"


def test_password_stored_hashed(client):
    register(client)
    with client.Session() as s:
        u = s.scalar(select(User).where(User.email == "cg@example.com"))
        assert PASSWORD not in u.password_hash and u.password_hash.startswith("scrypt$")


@pytest.mark.parametrize("payload", [
    {"email": "bad", "password": PASSWORD, "display_name": "x"},
    {"email": "a@b.co", "password": "short", "display_name": "x"},
    {"email": "a@b.co", "password": PASSWORD, "display_name": ""},
])
def test_register_validation(client, payload):
    assert client.post("/auth/caregivers/register", json=payload).status_code == 422


def test_duplicate_email_conflict(client):
    register(client)
    r = client.post("/auth/caregivers/register",
                    json={"email": "CG@example.com", "password": PASSWORD, "display_name": "x"})
    assert r.status_code == 409 and r.json()["error"]["code"] == "email_taken"


def test_bad_credentials_are_indistinguishable(client):
    register(client)
    a = client.post("/auth/caregivers/login", json={"email": "cg@example.com", "password": "wrongwrongwrong"})
    b = client.post("/auth/caregivers/login", json={"email": "nobody@example.com", "password": PASSWORD})
    assert a.status_code == b.status_code == 401
    assert a.json()["error"]["message"] == b.json()["error"]["message"]


def test_login_throttle_after_repeated_failures(client):
    register(client)
    for _ in range(10):
        assert client.post("/auth/caregivers/login",
                           json={"email": "cg@example.com", "password": "wrongwrongwrong"}).status_code == 401
    r = client.post("/auth/caregivers/login", json={"email": "cg@example.com", "password": PASSWORD})
    assert r.status_code == 429 and r.json()["error"]["code"] == "login_throttled"


def test_unauthenticated_and_bad_tokens(client):
    assert client.get("/auth/me").status_code == 401
    assert client.get("/auth/me", headers=auth("garbage")).status_code == 401
    tok = register(client)["access_token"]
    assert client.get("/auth/me", headers=auth(tok[:-3] + "abc")).status_code == 401


def test_expired_token_rejected(client):
    reg = register(client)
    import uuid
    tok, _ = create_access_token(uuid.UUID(reg["user_id"]), "caregiver", minutes=-1)
    assert client.get("/auth/me", headers=auth(tok)).status_code == 401


def test_deactivated_user_token_rejected(client):
    reg = register(client)
    with client.Session() as s:
        s.execute(update(User).where(User.email == "cg@example.com").values(is_active=False)); s.commit()
    assert client.get("/auth/me", headers=auth(reg["access_token"])).status_code == 401


def test_role_mismatch_token_rejected(client):
    reg = register(client)
    import uuid
    tok, _ = create_access_token(uuid.UUID(reg["user_id"]), "patient", minutes=5)  # forged role
    assert client.get("/auth/me", headers=auth(tok)).status_code == 401


# ---- patient PIN ------------------------------------------------------------
def make(client):
    tok = register(client)["access_token"]
    pid = new_patient(client, tok).json()["id"]
    return tok, pid


def test_patient_pin_login_ok_and_hashed(client):
    tok, pid = make(client)
    r = patient_login(client, pid, "1234")
    assert r.status_code == 200 and r.json()["role"] == "patient" and r.json()["patient_id"] == pid
    with client.Session() as s:
        p = s.get(Patient, __import__("uuid").UUID(pid))
        assert "1234" not in p.pin_hash and p.pin_hash.startswith("scrypt$")


@pytest.mark.parametrize("pin", ["123", "1234567", "12a4", "", "abcd"])
def test_pin_format_validated(client, pin):
    tok = register(client)["access_token"]
    assert new_patient(client, tok, pin=pin).status_code == 422


def test_wrong_pin_and_unknown_patient_same_response(client):
    _, pid = make(client)
    a = patient_login(client, pid, "9999")
    b = patient_login(client, "00000000-0000-0000-0000-000000000000", "1234")
    assert a.status_code == b.status_code == 401
    assert a.json()["error"]["message"] == b.json()["error"]["message"]


def test_pin_lockout_then_expiry(client):
    _, pid = make(client)
    for _ in range(5):
        assert patient_login(client, pid, "0000").status_code == 401
    locked = patient_login(client, pid, "1234")  # correct PIN is refused while locked
    assert locked.status_code == 429 and locked.json()["error"]["code"] == "pin_locked"
    with client.Session() as s:
        s.execute(update(Patient).values(locked_until=utcnow() - timedelta(minutes=1))); s.commit()
    assert patient_login(client, pid, "1234").status_code == 200


def test_success_resets_failed_counter(client):
    _, pid = make(client)
    for _ in range(4):
        patient_login(client, pid, "0000")
    assert patient_login(client, pid, "1234").status_code == 200
    for _ in range(4):  # would lock if counter had not reset
        assert patient_login(client, pid, "0000").status_code == 401
    assert patient_login(client, pid, "1234").status_code == 200


def test_patient_changes_pin_needs_current(client):
    _, pid = make(client)
    ptok = patient_login(client, pid, "1234").json()["access_token"]
    bad = client.put(f"/patients/{pid}/pin", headers=auth(ptok), json={"new_pin": "5678", "current_pin": "0000"})
    assert bad.status_code == 401
    assert client.put(f"/patients/{pid}/pin", headers=auth(ptok), json={"new_pin": "5678"}).status_code == 401
    ok = client.put(f"/patients/{pid}/pin", headers=auth(ptok), json={"new_pin": "5678", "current_pin": "1234"})
    assert ok.status_code == 204
    assert patient_login(client, pid, "1234").status_code == 401
    assert patient_login(client, pid, "5678").status_code == 200


def test_caregiver_reset_pin_clears_lock(client):
    ctok, pid = make(client)
    for _ in range(5):
        patient_login(client, pid, "0000")
    assert client.put(f"/patients/{pid}/pin", headers=auth(ctok), json={"new_pin": "4321"}).status_code == 204
    assert patient_login(client, pid, "4321").status_code == 200
