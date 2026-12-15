from functools import lru_cache
from pydantic import field_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


def normalise_database_url(v: str) -> str:
    """Hosts such as Render/Heroku hand out postgres:// or postgresql://; SQLAlchemy needs the driver name."""
    if v.startswith("postgres://"):
        v = "postgresql://" + v[len("postgres://"):]
    if v.startswith("postgresql://"):
        v = "postgresql+psycopg2://" + v[len("postgresql://"):]
    return v


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    app_name: str = "Cognitive Care Platform API"
    environment: str = "development"
    database_url: str = "sqlite:///./dev.db"
    jwt_secret: str = "dev-only-jwt-secret-change-me-0123456789abcdef"
    jwt_expire_minutes: int = 60            # caregivers
    patient_token_minutes: int = 480        # patients: long enough to avoid repeated PIN entry
    hash_pepper: str = "dev-only-pepper-change-me"
    pin_max_attempts: int = 5
    pin_lock_minutes: int = 15
    pairing_ttl_minutes: int = 15
    pairing_max_failures: int = 5           # per caregiver per window
    pairing_failure_window_minutes: int = 10
    login_max_failures: int = 10            # per email per window
    login_failure_window_minutes: int = 15
    cors_origins: str = "http://localhost:5173"
    log_level: str = "INFO"
    rate_limit_per_minute: int = 120

    @field_validator("database_url")
    @classmethod
    def _normalise_database_url(cls, v: str) -> str:
        return normalise_database_url(v)


def _weak_secret(value: str) -> bool:
    v = value.lower()
    return len(value) < 32 or v.startswith("dev-only") or "change_me" in v or "changeme" in v


def check_production_secrets(s: "Settings") -> None:
    """Refuse to start in production with default, placeholder or short secrets."""
    if s.environment == "production":
        weak = [n for n in ("jwt_secret", "hash_pepper") if _weak_secret(getattr(s, n))]
        if weak:
            raise RuntimeError(f"Refusing to start in production with weak/default secrets: {weak}")


@lru_cache
def get_settings() -> Settings:
    return Settings()
