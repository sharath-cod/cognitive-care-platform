"""Hashing, tokens and pairing codes. Standard library + PyJWT only.

PIN hashing note: a 4-6 digit PIN has a tiny keyspace, so hashing alone cannot
protect it from an attacker who steals the database. We combine scrypt (per-user
salt), a server-side pepper (kept outside the DB) and online lockout. Document
this trade-off; it is inherent to PIN login for elderly users.
"""
import base64
import hashlib
import hmac
import secrets
import uuid
from datetime import timedelta

import jwt

from app.core.config import get_settings
from app.core.time import utcnow

_N, _R, _P = 2**14, 8, 1
PAIRING_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"  # no I, O, 0, 1
PAIRING_LENGTH = 8


def _b64(b: bytes) -> str:
    return base64.b64encode(b).decode()


def _prepare(secret: str) -> bytes:
    return hmac.new(get_settings().hash_pepper.encode(), secret.encode(), hashlib.sha256).digest()


def hash_secret(secret: str) -> str:
    salt = secrets.token_bytes(16)
    h = hashlib.scrypt(_prepare(secret), salt=salt, n=_N, r=_R, p=_P, dklen=32)
    return f"scrypt${_N}${_R}${_P}${_b64(salt)}${_b64(h)}"


def verify_secret(secret: str, stored: str | None) -> bool:
    if not stored:
        return False
    try:
        scheme, n, r, p, salt, digest = stored.split("$")
        if scheme != "scrypt":
            return False
        h = hashlib.scrypt(_prepare(secret), salt=base64.b64decode(salt),
                           n=int(n), r=int(r), p=int(p), dklen=32)
        return hmac.compare_digest(h, base64.b64decode(digest))
    except Exception:
        return False


DUMMY_HASH = hash_secret("dummy-value-for-timing-equalisation")


def create_access_token(user_id: uuid.UUID, role: str, minutes: int) -> tuple[str, int]:
    s = get_settings()
    now = utcnow()
    payload = {"sub": str(user_id), "role": role, "iat": now,
               "exp": now + timedelta(minutes=minutes), "jti": uuid.uuid4().hex}
    return jwt.encode(payload, s.jwt_secret, algorithm="HS256"), minutes * 60


def decode_access_token(token: str) -> dict:
    return jwt.decode(token, get_settings().jwt_secret, algorithms=["HS256"],
                      options={"require": ["exp", "sub", "iat"]})


def generate_pairing_code() -> str:
    return "".join(secrets.choice(PAIRING_ALPHABET) for _ in range(PAIRING_LENGTH))


def normalise_pairing_code(code: str) -> str:
    return "".join(ch for ch in code.upper() if ch.isalnum())


def hash_pairing_code(code: str) -> str:
    key = get_settings().hash_pepper.encode()
    return hmac.new(key, normalise_pairing_code(code).encode(), hashlib.sha256).hexdigest()


def format_pairing_code(code: str) -> str:
    return f"{code[:4]}-{code[4:]}"


def email_key(email: str) -> str:
    return hashlib.sha256(email.strip().lower().encode()).hexdigest()
