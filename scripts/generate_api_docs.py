#!/usr/bin/env python3
"""Generates docs/openapi.json and docs/API.md from the real FastAPI application, so the API documentation
cannot drift from the code (tests/test_api_docs_current.py fails if the committed files are out of date).
Usage: python3 scripts/generate_api_docs.py"""
import json
import os
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "backend"))
os.environ.setdefault("DATABASE_URL", "sqlite:///./_docs_unused.db")

TAG_ORDER = ["health", "auth", "patients", "pairing", "consent", "games", "reminders", "memories", "family-members",
             "language", "devices", "notifications", "sync", "assessments", "data-rights"]
TAG_NOTES = {
    "health": "Liveness and readiness. No sign-in.",
    "auth": "Caregivers sign in with email and password; patients with a 4-6 digit PIN. Both return a bearer token.",
    "patients": "A patient sees only their own record. A caregiver needs an active link AND the patient's current `caregiver_sharing` consent.",
    "pairing": "Codes are random, stored hashed, valid once and expire after 15 minutes. Redeeming is limited to 5 failures per 10 minutes.",
    "consent": "Append-only. Withdrawing caregiver sharing removes caregiver access at once; only the patient can restore it.",
    "games": "Only the patient records game activity. Caregivers read it.",
    "reminders": "Patient or an authorised caregiver. Deletes are soft (tombstones) so phones learn about them.",
    "memories": "Patient or an authorised caregiver.",
    "family-members": "Patient or an authorised caregiver. A face-consent reference must point to a granted face_recognition consent.",
    "language": "Speech languages can only be set once a language has been marked tested (none yet).",
    "devices": "Devices that have synced for the patient.",
    "notifications": "In-app alerts. The emergency alert does not contact the emergency services.",
    "sync": "Patient token only. See docs/SYNC.md for the protocol.",
    "assessments": "Caregivers only; needs the patient's `analytics` consent. Not a diagnosis. See docs/AI_ASSESSMENT.md.",
    "data-rights": "Export: patient or an authorised caregiver. Erase: the patient or the main caregiver, after typing the patient's name.",
}


def build_schema():
    from app.main import create_app
    return create_app().openapi()


def first_sentence(text: str | None) -> str:
    if not text:
        return ""
    text = " ".join(text.split())
    for end in (". ", "? "):
        if end in text:
            return text.split(end)[0] + "."
    return text


def body_fields(schema: dict, op: dict) -> str:
    rb = op.get("requestBody", {}).get("content", {}).get("application/json", {}).get("schema")
    if not rb:
        return ""
    ref = rb.get("$ref")
    sch = schema["components"]["schemas"][ref.split("/")[-1]] if ref else rb
    req = set(sch.get("required", []))
    return ", ".join(f"`{k}`{'' if k in req else '?'}" for k in sch.get("properties", {}))


def render(schema: dict) -> str:
    by_tag: dict[str, list[tuple[str, str, dict]]] = {}
    for path, methods in schema["paths"].items():
        for method, op in methods.items():
            by_tag.setdefault((op.get("tags") or ["other"])[0], []).append((path, method.upper(), op))
    lines = ["# API reference", "",
             f"Generated from the application by `scripts/generate_api_docs.py` (version {schema['info']['version']}). "
             "Machine-readable version: [openapi.json](openapi.json). A running server also serves `/docs` (Swagger) and `/redoc`.", "",
             "## Conventions", "",
             "- Authentication: `Authorization: Bearer <token>` from the sign-in calls. A *signed in* call without a valid token returns 401.",
             "- Errors always look like `{\"error\": {\"code\", \"message\", \"details\", \"request_id\"}}`. The `X-Request-ID` response header carries the same id as the logs and audit entries.",
             "- Authorization failures return 403 with the same message whether or not the patient exists (no information leak).",
             "- Rate limit: 120 requests per minute per address (configurable); sign-in, PIN and pairing have stricter limits. Limited calls get 429 with `Retry-After`.",
             "- Dates are ISO 8601 with a time zone. A `?` after a field name means it is optional.", ""]
    for tag in TAG_ORDER + sorted(set(by_tag) - set(TAG_ORDER)):
        if tag not in by_tag:
            continue
        lines += [f"## {tag}", "", TAG_NOTES.get(tag, ""), "", "| Method | Path | What it does | Sign-in | Body | Success |", "|---|---|---|---|---|---|"]
        for path, method, op in sorted(by_tag[tag], key=lambda x: (x[0], x[1])):
            signed = "yes" if op.get("security") else "no"
            ok = next((c for c in op["responses"] if c.startswith("2")), "")
            what = first_sentence(op.get("description")) or op.get("summary", "")
            lines.append(f"| {method} | `{path}` | {what} | {signed} | {body_fields(schema, op)} | {ok} |")
        lines.append("")
    return "\n".join(lines).rstrip() + "\n"


def main() -> None:
    schema = build_schema()
    (ROOT / "docs" / "openapi.json").write_text(json.dumps(schema, indent=2, sort_keys=True) + "\n")
    (ROOT / "docs" / "API.md").write_text(render(schema))
    n = sum(len(m) for m in schema["paths"].values())
    print(f"wrote docs/openapi.json and docs/API.md ({n} operations)")


if __name__ == "__main__":
    main()
