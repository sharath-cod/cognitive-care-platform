"""Cross-check: real game results produced by the Dart game engine (all 7 games x 5 levels)
must be accepted by the backend sync endpoint exactly as the app would send them."""
import json
import uuid
from pathlib import Path

from tests.conftest import auth, setup_patient

OPS = json.loads((Path(__file__).parent / "fixtures" / "dart_engine_ops.json").read_text())


def test_fixture_covers_every_game_and_level():
    assert len(OPS) == 35
    assert {(o["data"]["game_code"], o["data"]["difficulty"]) for o in OPS} == {
        (g, d) for g in ["memory_matching", "picture_recognition", "pattern_recognition", "word_association",
                         "number_sequence", "attention_training", "orientation"] for d in range(1, 6)}


def test_backend_accepts_every_dart_generated_result(client):
    ctok, ptok, pid = setup_patient(client)
    r = client.post("/sync/push", headers=auth(ptok), json={"device_uuid": "dart-sim", "platform": "android",
                                                           "app_version": "0.1.0", "operations": OPS})
    assert r.status_code == 200, r.text
    results = r.json()["results"]
    assert [x["status"] for x in results] == ["applied"] * 35, [x for x in results if x["status"] != "applied"]

    sessions = client.get(f"/patients/{pid}/game-sessions?limit=200", headers=auth(ctok)).json()
    assert len(sessions) == 35 and all(s["status"] == "completed" and s["result"] for s in sessions)
    assert all(0 <= s["result"]["accuracy"] <= 1 and s["result"]["score"] >= 0 for s in sessions)

    # resending the same batch (network retry) changes nothing
    again = client.post("/sync/push", headers=auth(ptok), json={"device_uuid": "dart-sim", "operations": OPS})
    assert {x["status"] for x in again.json()["results"]} == {"duplicate"}

    summary = client.get(f"/patients/{pid}/reports/summary?days=30", headers=auth(ctok)).json()
    assert summary["overall"]["sessions"] == 35 and len(summary["per_game"]) == 7
