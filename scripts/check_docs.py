#!/usr/bin/env python3
"""Checks the documentation: relative links resolve, file paths mentioned in `code` exist, code fences are balanced,
Mermaid diagrams start with a known diagram type, and the README's endpoint count matches the real API."""
import json
import pathlib
import re
import sys

root = pathlib.Path(__file__).resolve().parents[1]
docs = [root / "README.md", *sorted((root / "docs").glob("*.md")), *sorted((root / "ai_engine").glob("*.md")),
        root / "mobile_app" / "README.md"]
problems: list[str] = []
MERMAID = ("flowchart", "graph", "sequenceDiagram", "erDiagram", "classDiagram", "stateDiagram", "gantt")
PREFIXES = ("backend/", "mobile_app/", "caregiver_dashboard/", "docs/", "scripts/", "ai_engine/")

for f in docs:
    text = f.read_text()
    rel = f.relative_to(root)
    if text.count("```") % 2:
        problems.append(f"{rel}: unbalanced ``` fences")
    for body in re.findall(r"```mermaid\n(.*?)```", text, flags=re.S):
        first = body.strip().splitlines()[0].strip() if body.strip() else ""
        if not first.startswith(MERMAID):
            problems.append(f"{rel}: mermaid block starts with '{first[:30]}'")
    for target in re.findall(r"\]\(([^)\s]+)\)", text):
        if target.startswith(("http://", "https://", "mailto:", "#")):
            continue
        path = (f.parent / target.split("#")[0]).resolve()
        if not path.exists():
            problems.append(f"{rel}: broken link -> {target}")
    for code in re.findall(r"`([^`\n]+)`", text):
        c = code.strip().rstrip(",.;:")
        if not c.startswith(PREFIXES) or any(ch in c for ch in "*{}<>|$ ") or "..." in c:
            continue
        c = c.split("::")[0].split("#")[0]
        if not (root / c).exists() and not (f.parent / c).exists():
            problems.append(f"{rel}: mentions `{c}` which does not exist")

openapi = json.loads((root / "docs" / "openapi.json").read_text())
count = sum(len(m) for m in openapi["paths"].values())
readme = (root / "README.md").read_text()
m = re.search(r"(\d+) endpoints", readme)
if not m or int(m.group(1)) != count:
    problems.append(f"README says {m.group(1) if m else '?'} endpoints but the API has {count}")

print("\n".join(problems) if problems else f"docs: {len(docs)} files checked, all links, paths, fences and diagrams OK ({count} endpoints)")
sys.exit(1 if problems else 0)
