"""The committed API documentation must match the code. Regenerate with: python3 scripts/generate_api_docs.py"""
import importlib.util
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def _gen():
    spec = importlib.util.spec_from_file_location("gen_api_docs", ROOT / "scripts" / "generate_api_docs.py")
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


def test_openapi_and_api_md_are_up_to_date():
    m = _gen()
    schema = m.build_schema()
    assert json.loads((ROOT / "docs" / "openapi.json").read_text()) == json.loads(json.dumps(schema, sort_keys=True)), \
        "docs/openapi.json is out of date: run python3 scripts/generate_api_docs.py"
    assert (ROOT / "docs" / "API.md").read_text() == m.render(schema), "docs/API.md is out of date: run python3 scripts/generate_api_docs.py"


def test_every_operation_is_documented_with_a_description():
    m = _gen()
    schema = m.build_schema()
    missing = [f"{meth.upper()} {path}" for path, ms in schema["paths"].items() for meth, op in ms.items()
               if not op.get("description")]
    assert not missing, f"endpoints without a human-written description: {missing}"
