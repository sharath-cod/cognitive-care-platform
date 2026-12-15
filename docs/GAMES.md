# Cognitive games and adaptive difficulty (Stage 6)

All rules live in pure Dart under `mobile_app/lib/games/engine/` (no Flutter imports), so they can be tested
without a device. The screens in `lib/games/ui/` only display the engine's state.

## Important
These games are for stimulation and enjoyment. A score describes how one game went on one day. It is NEVER a
diagnosis, and one score must never be read as evidence of any condition. The questions and puzzles are original and
simple; they are not taken from MMSE, MoCA or any other clinical test.

## Games, scoring and levels (levels 1-5, same limits as the backend)
| Game (backend code) | How it works | Score | Accuracy | Level changes |
|---|---|---|---|---|
| Memory Matching (`memory_matching`) | Flip two cards; matches stay up; a mismatch is shown, then hidden | 10 per pair, -1 per wrong pair | pairs found / pairs tried | 3 pairs at level 1, up to 7 at level 5 |
| Picture Recognition (`picture_recognition`) | Emoji picture, choose its name, 6 rounds | 10 right, -2 wrong, -1 per hint | right / answered | 3 options at level 1, up to 5 |
| Pattern Recognition (`pattern_recognition`) | Row of shapes, choose the next one | same | same | pattern length grows: AB, AAB, ABC, ABBC, ABAC |
| Word Association (`word_association`) | Choose the word that goes with the shown word | same | same | more options |
| Number Sequence (`number_sequence`) | Choose the next number | same | same | +1/+2, +2..+5, +5/+10 or counting down, alternating steps, doubling |
| Attention Training (`attention_training`) | Shapes appear one by one; tap only for the star | 10 per star tapped, -5 per wrong tap | correct decisions / shapes shown | 12 to 20 shapes; shapes stay on screen less time at higher levels |
| Today and Around Me (`orientation`) | Day, part of day, month, year, date, a kitchen item, optional caregiver-set city | same as quiz | same | 4 questions at level 1 up to 7 |

Every game also records response time, error count, completion and a small metrics object. A game stopped early is
saved as `completed = false`. Results are saved to the local database first and sent by the sync queue.

## Adaptive difficulty (`difficulty.dart`, all limits configurable in `DifficultyConfig`)
- Raise by ONE level after 3 sessions in a row at the current level with accuracy >= 80% (and no slowness).
- Lower by ONE level after 2 poor sessions in a row (accuracy < 50%, or stopped early).
- Slow responses (average over the last 3 sessions above 1.5 x the expected time) give EXTRA TIME instead of a
  penalty: the time multiplier goes up by 0.25 (max 2.0) and fades again when responses speed up. Slowness blocks a raise.
- Only the latest run of sessions at the current level counts, so after a change a few new sessions are needed before
  the next change (no jumping up and down). Only the same game is considered.
- Inactivity (`InactivityMonitor`): after 20 s with no touch a hint is offered; a second offer without any touch
  suggests a break. Any touch resets it.

## Verification status
- Executed: 53 engine unit tests, run with the real Dart SDK 3.14.2 through a small stand-in for `flutter_test`
  (the sandbox cannot download Flutter). The same test file runs unchanged under `flutter test`.
- Executed: the real Dart analyzer reports no issues on the engine files.
- Executed: 35 real results (7 games x 5 levels) produced by the Dart engine were pushed to the real backend sync
  endpoint on SQLite and PostgreSQL; all were accepted and de-duplicated on retry
  (`backend/tests/test_dart_engine_contract.py`; regenerate the fixture with `dart run tool/emit_game_ops.dart`).
- NOT executed: all Flutter screens (`lib/games/ui/*`, `suggestion.dart`, repository additions) and
  `test/games_ui_test.dart`. Run `flutter analyze && flutter test` and send me what it reports.

## Limits
- English only; Hindi and regional-language content comes in Stage 9. Pictures are emoji, which look different on
  different Android versions. Word pairs are everyday items but not reviewed by clinicians or local-language speakers.
- Orientation answers come from the phone's clock, so a wrong clock gives wrong answers. The city question needs a
  caregiver-set value that has no screen yet, so it is not asked at present.
- The suggested level uses only this phone's local history. Difficulty thresholds are reasonable defaults, not
  clinically validated values.
