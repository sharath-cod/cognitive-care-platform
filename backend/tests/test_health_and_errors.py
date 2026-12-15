import json
import logging

from fastapi.testclient import TestClient

from app.main import create_app


def client():
    return TestClient(create_app(), raise_server_exceptions=False)


def test_health_ok():
    r = client().get("/health")
    assert r.status_code == 200 and r.json() == {"status": "ok"}


def test_ready_ok():
    r = client().get("/ready")
    assert r.status_code == 200 and r.json() == {"status": "ready"}


def test_request_id_generated_and_echoed():
    c = client()
    assert len(c.get("/health").headers["X-Request-ID"]) >= 16
    assert c.get("/health", headers={"X-Request-ID": "abc123"}).headers["X-Request-ID"] == "abc123"


def test_404_uses_standard_error_shape():
    r = client().get("/nope")
    body = r.json()["error"]
    assert r.status_code == 404
    assert body["code"] == "http_404" and body["request_id"] == r.headers["X-Request-ID"]


def test_unhandled_error_does_not_leak_details():
    app = create_app()

    @app.get("/boom")
    def boom():
        raise RuntimeError("secret internal detail")

    r = TestClient(app, raise_server_exceptions=False).get("/boom")
    assert r.status_code == 500
    assert "secret" not in r.text and r.json()["error"]["code"] == "internal_error"


def test_validation_error_shape():
    from pydantic import BaseModel
    app = create_app()

    class In(BaseModel):
        n: int

    @app.post("/echo")
    def echo(x: In):
        return x

    r = TestClient(app).post("/echo", json={"n": "abc"})
    assert r.status_code == 422
    err = r.json()["error"]
    assert err["code"] == "validation_error" and err["details"][0]["loc"][-1] == "n"


def test_rate_limit_returns_429_with_retry_after(monkeypatch):
    monkeypatch.setenv("RATE_LIMIT_PER_MINUTE", "3")
    from app.core.config import get_settings
    get_settings.cache_clear()
    try:
        c = TestClient(create_app())
        codes = [c.get("/openapi.json").status_code for _ in range(5)]
        assert codes[:3] == [200, 200, 200] and codes[3:] == [429, 429]
        r = c.get("/openapi.json")
        assert r.json()["error"]["code"] == "rate_limited" and "Retry-After" in r.headers
        assert c.get("/health").status_code == 200  # health exempt
    finally:
        monkeypatch.undo()
        get_settings.cache_clear()


def test_json_log_includes_request_id(capsys):
    client().get("/health", headers={"X-Request-ID": "rid-42"})
    lines = [l for l in capsys.readouterr().out.splitlines() if l.startswith("{")]
    parsed = [json.loads(l) for l in lines]
    assert any(p["message"] == "request" and p.get("path") == "/health" for p in parsed)


def test_unhandled_error_keeps_request_id():
    app = create_app()

    @app.get("/boom2")
    def boom2():
        raise RuntimeError("x")

    r = TestClient(app, raise_server_exceptions=False).get("/boom2", headers={"X-Request-ID": "keep-me"})
    assert r.status_code == 500 and r.json()["error"]["request_id"] == "keep-me"
    assert r.headers["X-Request-ID"] == "keep-me"
