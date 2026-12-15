"""Language registry. Interface translation, speech recognition (STT) and speech
synthesis (TTS) are tracked SEPARATELY. A capability is only 'tested' after it has
been checked with real examples; nothing is 'tested' yet.

Status values: registry_only < planned < in_progress < tested
"""
REGISTRY: dict[str, dict] = {
    "en":  {"name": "English", "interface": "in_progress", "stt": "planned", "tts": "planned"},
    "hi":  {"name": "Hindi", "interface": "in_progress", "stt": "planned", "tts": "planned"},
    "as":  {"name": "Assamese", "interface": "planned", "stt": "planned", "tts": "planned"},
    "mni": {"name": "Meitei (Manipuri)", "interface": "planned", "stt": "planned", "tts": "planned"},
    "kha": {"name": "Khasi", "interface": "planned", "stt": "planned", "tts": "planned"},
    "brx": {"name": "Bodo", "interface": "planned", "stt": "planned", "tts": "planned"},
    "lus": {"name": "Mizo", "interface": "registry_only", "stt": "registry_only", "tts": "registry_only"},
    "grt": {"name": "Garo", "interface": "registry_only", "stt": "registry_only", "tts": "registry_only"},
    "trp": {"name": "Kokborok", "interface": "registry_only", "stt": "registry_only", "tts": "registry_only"},
}
USABLE_INTERFACE = {"in_progress", "tested"}
USABLE_SPEECH = {"tested"}

# A capability may only be "tested" with recorded evidence of real examples on a real device:
#   EVIDENCE[(code, "stt")] = {"tested_on": "2027-01-15", "device": "...", "tester": "...", "examples": 25}
# Nothing is tested yet, so this is empty. tests/test_languages.py enforces the rule.
EVIDENCE: dict[tuple[str, str], dict] = {}
MIN_EVIDENCE_EXAMPLES = 20


def evidence_problems() -> list[str]:
    """Every capability marked tested must have evidence; evidence must not exist for untested ones."""
    out = []
    for code, v in REGISTRY.items():
        for cap in ("interface", "stt", "tts"):
            ev = EVIDENCE.get((code, cap))
            if v[cap] == "tested" and not ev:
                out.append(f"{code}.{cap} is marked tested without evidence")
            if v[cap] != "tested" and ev:
                out.append(f"{code}.{cap} has evidence but is not marked tested")
            if ev and (ev.get("examples", 0) < MIN_EVIDENCE_EXAMPLES or not ev.get("tester") or not ev.get("device")):
                out.append(f"{code}.{cap} evidence is incomplete")
    return out


def registry_view() -> list[dict]:
    return [{"code": c, "name": v["name"], "interface_translation": v["interface"],
             "speech_recognition": v["stt"], "speech_synthesis": v["tts"]} for c, v in REGISTRY.items()]
