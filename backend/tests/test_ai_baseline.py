import json
import math
from datetime import date, timedelta

import pytest

from app.ai.baseline import (DISCLAIMER, FEATURE_NAMES, AssessmentConfig, SessionRecord, compute_assessment)
from app.ai.boundary import ModelUnavailable, active_model

AS_OF = date(2026, 12, 1)
GAMES = (("memory_matching", 2), ("number_sequence", 3))


def gen(*, acc=lambda d: 0.8, rt=lambda d: 2000.0, dpw=lambda d: 6, abandon=lambda d, i: False, games=GAMES, start=-55):
    """Deterministic synthetic history. d = days relative to AS_OF (<= 0)."""
    out, n = [], 0
    for d in range(start, 1):
        if d % 7 >= dpw(d):
            continue
        game, diff = games[n % len(games)]
        n += 1
        done = not abandon(d, n)
        a = acc(d) + 0.03 * math.sin(d)
        out.append(SessionRecord(AS_OF + timedelta(days=d), game, diff, min(1, max(0, a if done else 0.3)),
                                 rt(d) * (1 + 0.04 * math.cos(d)), done))
    return out


def by_key(result):
    return {i["key"]: i for i in result["indicators"]}


def run(records, cfg=AssessmentConfig()):
    return compute_assessment(records, AS_OF, cfg)


def test_stable_patient_has_no_flags():
    r = run(gen())
    assert r["level"] == "no_change_noted"
    assert all(i["status"] == "stable" and not i["flagged"] for i in r["indicators"])
    assert r["is_diagnostic"] is False


def test_sustained_accuracy_drop_is_flagged_alone():
    r = run(gen(acc=lambda d: 0.58 if d >= -13 else 0.80))
    ind = by_key(r)
    assert ind["accuracy"]["flagged"] and ind["accuracy"]["value"] < -15
    assert ind["accuracy"]["persistent"] is True
    assert not ind["response_time"]["flagged"] and not ind["engagement"]["flagged"]
    assert r["level"] == "some_change_noted"
    assert "right answers" in r["summary"]


def test_a_bad_week_that_does_not_last_is_not_flagged():
    # first half of the recent period is bad, second half is back to normal
    r = run(gen(acc=lambda d: 0.35 if -13 <= d <= -7 else 0.80))
    a = by_key(r)["accuracy"]
    assert a["value"] <= -10  # the average did drop...
    assert a["persistent"] is False and not a["flagged"]  # ...but it was not sustained
    assert a["status"] == "stable" and "not counted as a sustained change" in a["message"]
    assert r["level"] == "no_change_noted"


def test_cannot_confirm_when_half_the_period_has_no_games():
    # all recent games happen in the second half only
    recs = [x for x in gen(acc=lambda d: 0.5 if d >= -13 else 0.8) if not (-13 <= (x.day - AS_OF).days <= -7)]
    a = by_key(run(recs))["accuracy"]
    assert not a["flagged"]
    assert a["persistent"] is None or a["persistent"] is False


def test_changed_game_levels_are_not_compared():
    base = gen(acc=lambda d: 0.85, games=(("memory_matching", 2),), start=-55)
    recent = [SessionRecord(x.day, x.game, 4, 0.5, x.response_ms, True) for x in base if x.day >= AS_OF - timedelta(days=13)]
    r = run([x for x in base if x.day < AS_OF - timedelta(days=13)] + recent)
    assert by_key(r)["accuracy"]["status"] == "insufficient_data"
    assert by_key(r)["accuracy"]["value"] is None and not by_key(r)["accuracy"]["flagged"]
    assert any("levels not played before" in c for c in r["caveats"])


def test_harder_level_with_same_skill_is_not_a_drop():
    # baseline at level 2 (0.85); recent: half the games at level 2 (0.85) and half at new level 4 (0.5)
    base = gen(acc=lambda d: 0.85, games=(("memory_matching", 2),))
    recs = [x for x in base if x.day < AS_OF - timedelta(days=13)]
    for i, x in enumerate(x for x in base if x.day >= AS_OF - timedelta(days=13)):
        recs.append(SessionRecord(x.day, x.game, 2 if i % 2 else 4, 0.85 if i % 2 else 0.5, x.response_ms, True))
    assert not by_key(run(recs))["accuracy"]["flagged"]


def test_sustained_slowing_is_flagged():
    r = run(gen(rt=lambda d: 2900.0 if d >= -13 else 2000.0))
    s = by_key(r)["response_time"]
    assert s["flagged"] and 35 < s["value"] < 55 and s["persistent"] is True
    assert "longer than usual" in s["message"]


def test_fewer_days_played_is_flagged():
    r = run(gen(dpw=lambda d: 3 if d >= -13 else 6))
    e = by_key(r)["engagement"]
    assert e["flagged"] and e["value"] <= -40 and "fewer days" in e["message"]


def test_stopping_games_part_way_is_flagged_and_abandoned_games_do_not_count_as_accuracy():
    r = run(gen(abandon=lambda d, i: d >= -13 and i % 2 == 0))
    ind = by_key(r)
    assert ind["completion"]["flagged"] and ind["completion"]["value"] < -20
    assert not ind["accuracy"]["flagged"]  # partial accuracy of stopped games is ignored


def test_several_flags_give_the_strongest_level():
    r = run(gen(acc=lambda d: 0.55 if d >= -13 else 0.8, rt=lambda d: 3000.0 if d >= -13 else 2000.0))
    assert r["level"] == "several_changes_noted"
    assert sum(i["flagged"] for i in r["indicators"]) >= 2
    assert "speak to a doctor" in r["summary"]


def test_improvement_is_reported_but_not_flagged():
    r = run(gen(acc=lambda d: 0.95 if d >= -13 else 0.75))
    a = by_key(r)["accuracy"]
    assert a["status"] == "favourable_change" and not a["flagged"]
    assert r["level"] == "no_change_noted"


def test_not_enough_data():
    r = run(gen(dpw=lambda d: 1))
    assert r["level"] == "not_enough_data"
    assert all(i["status"] == "insufficient_data" and not i["flagged"] and i["value"] is None for i in r["indicators"])
    assert r["data_quality"]["sufficient"] is False and r["data_quality"]["reasons"]
    r2 = run([])
    assert r2["level"] == "not_enough_data"


def test_too_little_baseline_history_is_not_enough_data():
    r = run(gen(start=-20))  # only about 6 days of baseline
    assert r["level"] == "not_enough_data"


def test_thresholds_are_configurable():
    recs = gen(acc=lambda d: 0.62 if d >= -13 else 0.80)
    assert by_key(run(recs))["accuracy"]["flagged"]
    assert not by_key(run(recs, AssessmentConfig(accuracy_drop_pp=30)))["accuracy"]["flagged"]


def test_single_session_strata_are_ignored():
    recs = gen(games=(("memory_matching", 2),))
    recs.append(SessionRecord(AS_OF, "word_association", 1, 0.0, 9000.0, True))  # one lonely terrible session
    assert not by_key(run(recs))["accuracy"]["flagged"]


def test_output_never_names_a_condition_or_uses_alarming_words():
    cases = [gen(), gen(acc=lambda d: 0.5 if d >= -13 else 0.8, rt=lambda d: 3500.0 if d >= -13 else 2000.0),
             gen(dpw=lambda d: 1), gen(acc=lambda d: 0.95 if d >= -13 else 0.75)]
    banned = ("dementia", "alzheimer", "decline", "deteriorat", "impair", "risk of", "patient has", "diagnosed with")
    for recs in cases:
        r = run(recs)
        text = " ".join([r["summary"], *r["caveats"], *[i["message"] for i in r["indicators"]]]).lower()
        for w in banned:
            assert w not in text, (w, text)
        assert "not a diagnosis" in r["disclaimer"]
        assert r["is_diagnostic"] is False


def test_pure_and_deterministic_and_json_serialisable():
    recs = gen(acc=lambda d: 0.6 if d >= -13 else 0.8)
    before = list(recs)
    a, b = run(recs), run(recs)
    assert a == b and recs == before
    json.dumps(a)  # must be storable in the JSON column


def test_every_indicator_shows_its_numbers_for_checking():
    r = run(gen(acc=lambda d: 0.6 if d >= -13 else 0.8))
    for i in r["indicators"]:
        assert {"key", "title", "status", "flagged", "value", "unit", "threshold", "persistent", "sessions_used", "message"} <= set(i)
    assert r["thresholds"]["accuracy_drop_pp"] == 10.0
    assert r["data_quality"]["recent_sessions"] > 0 and r["data_quality"]["baseline_sessions"] > 0


def test_no_trained_model_exists_and_none_is_claimed_validated():
    m = active_model()
    assert m.validated is False
    with pytest.raises(ModelUnavailable):
        m.predict([0.0] * len(FEATURE_NAMES))
    with pytest.raises(ModelUnavailable):
        m.explain([0.0] * len(FEATURE_NAMES))
    assert FEATURE_NAMES == ("accuracy_change_pp", "response_time_change_pct",
                             "active_days_per_week_change_pct", "completion_change_pp")
    assert "not a diagnosis" in DISCLAIMER


def test_playing_far_less_is_noticed_even_when_there_are_too_few_recent_games_to_compare_answers():
    r = run(gen(dpw=lambda d: 1 if d >= -13 else 6))  # about 2 recent games, strong baseline
    ind = by_key(r)
    assert ind["accuracy"]["status"] == "insufficient_data" and ind["response_time"]["status"] == "insufficient_data"
    assert ind["completion"]["status"] == "insufficient_data"
    assert ind["engagement"]["flagged"]
    assert r["level"] == "some_change_noted" and r["data_quality"]["recent_adequate"] is False


def test_no_games_at_all_recently_is_reported_plainly():
    r = run([x for x in gen() if x.day < AS_OF - timedelta(days=13)])
    e = by_key(r)["engagement"]
    assert e["flagged"] and e["value"] == -100.0 and "No games were played" in e["message"]
    assert r["level"] == "some_change_noted"


def test_without_an_adequate_baseline_nothing_is_flagged_even_if_recent_play_stopped():
    r = run(gen(start=-20, dpw=lambda d: 6 if d < -13 else 0))
    assert r["level"] == "not_enough_data" and not any(i["flagged"] for i in r["indicators"])


def test_a_change_must_reach_the_threshold_in_both_halves():
    # drop only in the second half of the recent period: not counted (first half is normal)
    r = run(gen(acc=lambda d: 0.45 if d >= -6 else 0.80))
    a = by_key(r)["accuracy"]
    assert not a["flagged"] and a["persistent"] is False
