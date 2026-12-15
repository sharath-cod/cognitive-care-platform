from fastapi import APIRouter, Depends
from fastapi.responses import JSONResponse
from sqlalchemy import text
from sqlalchemy.orm import Session

from app.core.errors import error_body
from app.db import get_db

router = APIRouter(tags=["health"])


@router.get("/health")
def health():
    """Liveness: process is up. Does not touch the database."""
    return {"status": "ok"}


@router.get("/ready")
def ready(db: Session = Depends(get_db)):
    """Readiness: database reachable."""
    try:
        db.execute(text("SELECT 1"))
    except Exception:
        return JSONResponse(error_body("not_ready", "Database unavailable"), status_code=503)
    return {"status": "ready"}
