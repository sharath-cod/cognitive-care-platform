#!/usr/bin/env python3
"""Static checks of the Docker setup (use when Docker itself is not available).
Checks: compose parses; services/health checks/depends_on; every ${VAR} has a default or is in .env.example;
every COPY source in each Dockerfile exists; the .env.example database URL matches the compose service names."""
import pathlib
import re
import sys

import yaml

root = pathlib.Path(__file__).resolve().parents[1]
problems: list[str] = []
compose = yaml.safe_load((root / "docker-compose.yml").read_text())
services = compose["services"]
for name in ("db", "backend", "dashboard"):
    if name not in services:
        problems.append(f"service {name} missing")
for name in ("db", "backend"):
    if "healthcheck" not in services.get(name, {}):
        problems.append(f"{name} has no healthcheck")
if services["backend"].get("depends_on", {}).get("db", {}).get("condition") != "service_healthy":
    problems.append("backend must wait for a healthy db")
if "backend" not in (services["dashboard"].get("depends_on") or []):
    problems.append("dashboard must depend on backend")
if "pgdata" not in (compose.get("volumes") or {}) or not any("pgdata" in v for v in services["db"].get("volumes", [])):
    problems.append("database data is not on a named volume")

env_text = (root / ".env.example").read_text()
env_keys = set(re.findall(r"^([A-Z_]+)=", env_text, flags=re.M))
for var, default in re.findall(r"\$\{([A-Z_]+)(?::-([^}]*))?\}", (root / "docker-compose.yml").read_text()):
    if var not in env_keys and not default:
        problems.append(f"compose uses ${{{var}}} without a default and it is not in .env.example")
m = re.search(r"^DATABASE_URL=.*@([\w-]+):5432/", env_text, flags=re.M)
if not m or m.group(1) != "db":
    problems.append("DATABASE_URL in .env.example must point at the compose service 'db'")

for df in (root / "backend" / "Dockerfile", root / "caregiver_dashboard" / "Dockerfile"):
    ctx = df.parent
    stage_outputs: set[str] = set()
    for line in df.read_text().splitlines():
        m = re.match(r"\s*COPY\s+(?:--from=\S+\s+)?(.+?)\s+(\S+)\s*$", line)
        if not m or "--from=" in line:
            continue
        for src in m.group(1).split():
            if src != "." and not (ctx / src).exists():
                problems.append(f"{df.relative_to(root)}: COPY source '{src}' does not exist")
if "alembic upgrade head" not in (root / "backend" / "Dockerfile").read_text():
    problems.append("backend image must run migrations on start")
req = (root / "backend" / "requirements.txt").read_text()
for pkg in ("fastapi", "uvicorn", "sqlalchemy", "alembic", "psycopg2-binary", "pydantic-settings", "PyJWT"):
    if pkg.lower() not in req.lower():
        problems.append(f"requirements.txt is missing {pkg}")

print("\n".join(problems) if problems else "docker files: all static checks passed")
sys.exit(1 if problems else 0)
