import logging
import time
import uuid
from collections import defaultdict, deque

from starlette.middleware.base import BaseHTTPMiddleware
from starlette.requests import Request
from starlette.responses import JSONResponse

from app.core.errors import error_body
from app.core.logging import request_id_ctx

log = logging.getLogger("app.access")


class RequestIdMiddleware(BaseHTTPMiddleware):
    async def dispatch(self, request: Request, call_next):
        rid = request.headers.get("X-Request-ID") or uuid.uuid4().hex
        request.state.request_id = rid
        token = request_id_ctx.set(rid)
        start = time.perf_counter()
        try:
            response = await call_next(request)
        finally:
            ms = round((time.perf_counter() - start) * 1000, 1)
            log.info(
                "request",
                extra={"extra_fields": {
                    "method": request.method, "path": request.url.path, "duration_ms": ms,
                }},
            )
            request_id_ctx.reset(token)
        response.headers["X-Request-ID"] = rid
        return response


class RateLimitMiddleware(BaseHTTPMiddleware):
    """In-memory sliding window per client IP.

    LIMITATION: state is per-process. Behind multiple workers/instances, use a
    shared store (e.g. Redis). Stricter per-route limits (PIN login, pairing
    redemption) are added in Stage 3.
    """

    EXEMPT = {"/health", "/ready"}

    def __init__(self, app, limit_per_minute: int):
        super().__init__(app)
        self.limit = limit_per_minute
        self.hits: dict[str, deque] = defaultdict(deque)

    async def dispatch(self, request: Request, call_next):
        if request.url.path in self.EXEMPT:
            return await call_next(request)
        key = request.client.host if request.client else "unknown"
        now = time.monotonic()
        window = self.hits[key]
        while window and now - window[0] > 60:
            window.popleft()
        if len(window) >= self.limit:
            retry = max(1, int(60 - (now - window[0])))
            body = error_body("rate_limited", "Too many requests")
            return JSONResponse(body, status_code=429, headers={"Retry-After": str(retry)})
        window.append(now)
        return await call_next(request)
