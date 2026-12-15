import json
import subprocess
from pathlib import Path

from app.languages import EVIDENCE, REGISTRY, evidence_problems, registry_view

FIXTURE = Path(__file__).parent / "fixtures" / "dart_language_registry.json"
ORDER = ["en", "hi", "as", "mni", "kha", "brx", "lus", "grt", "trp"]


def test_no_language_is_claimed_tested_without_evidence():
    assert evidence_problems() == []
    assert EVIDENCE == {}  # nothing has been tested yet
    assert not any(v[c] == "tested" for v in REGISTRY.values() for c in ("interface", "stt", "tts"))


def test_the_rule_actually_catches_unsupported_claims(monkeypatch):
    monkeypatch.setitem(REGISTRY["hi"], "stt", "tested")
    assert any("hi.stt is marked tested without evidence" in p for p in evidence_problems())
    monkeypatch.setitem(EVIDENCE, ("hi", "stt"), {"tested_on": "2027-01-01", "device": "Pixel", "tester": "A", "examples": 3})
    assert any("incomplete" in p for p in evidence_problems())
    monkeypatch.setitem(EVIDENCE, ("hi", "stt"), {"tested_on": "2027-01-01", "device": "Pixel", "tester": "A", "examples": 25})
    assert evidence_problems() == []
    monkeypatch.setitem(EVIDENCE, ("as", "tts"), {"tested_on": "2027-01-01", "device": "Pixel", "tester": "A", "examples": 25})
    assert any("as.tts has evidence but is not marked tested" in p for p in evidence_problems())


def test_registry_has_the_required_languages_and_separate_statuses():
    assert [r["code"] for r in registry_view()] == ORDER
    assert all({"interface_translation", "speech_recognition", "speech_synthesis"} <= set(r) for r in registry_view())


def test_mobile_registry_matches_backend_registry():
    """The Dart registry (emitted by `dart run tool/emit_language_registry.dart`) must equal the backend one."""
    dart = json.loads(FIXTURE.read_text())
    assert dart == registry_view()
