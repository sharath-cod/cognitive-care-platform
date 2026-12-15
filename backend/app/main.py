import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware

from app.api_descriptions import apply_descriptions
from app.core.config import check_production_secrets, get_settings
from app.core.errors import register_error_handlers
from app.core.logging import configure_logging
from app.core.middleware import RateLimitMiddleware, RequestIdMiddleware
from app.db import SessionLocal
from app.services.games import seed_game_catalogue
from app.routers import assessments, auth, consent, data_rights, games, health, notifications, pairing, patients, resources, sync


@asynccontextmanager
async def lifespan(_: FastAPI):
    # Seed the game catalogue (idempotent). Tolerate a DB that has not been migrated yet.
    try:
        with SessionLocal() as db:
            seed_game_catalogue(db)
    except Exception:
        logging.getLogger("app").warning("game catalogue seed skipped (database not ready)")
    yield


def create_app() -> FastAPI:
    s = get_settings()
    check_production_secrets(s)
    configure_logging(s.log_level)
    app = FastAPI(
        title=s.app_name,
        description="Assistive, non-diagnostic cognitive gaming and memory platform.",
        version="1.0.0",
        lifespan=lifespan,
    )
    app.add_middleware(RateLimitMiddleware, limit_per_minute=s.rate_limit_per_minute)
    app.add_middleware(
        CORSMiddleware,
        allow_origins=[o.strip() for o in s.cors_origins.split(",") if o.strip()],
        allow_methods=["*"], allow_headers=["*"],
    )
    app.add_middleware(RequestIdMiddleware)  # outermost: ID is set for everything
    register_error_handlers(app)
    for r in (health.router, auth.router, patients.router, pairing.router, consent.router,
              games.router, resources.reminders_router, resources.memories_router,
              resources.family_router, resources.misc, notifications.router, sync.router,
              assessments.router, data_rights.router):
        apply_descriptions(r)
        app.include_router(r)
    return app


app = create_app()
