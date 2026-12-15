// Regenerates backend/tests/fixtures/dart_engine_ops.json:
//   cd mobile_app && dart run tool/emit_game_ops.dart > ../backend/tests/fixtures/dart_engine_ops.json
import 'dart:convert';
import 'dart:math';
import 'package:cognitive_care/games/engine/attention.dart';
import 'package:cognitive_care/games/engine/game_factory.dart';
import 'package:cognitive_care/games/engine/game_types.dart';
import 'package:cognitive_care/games/engine/memory_match.dart';
import 'package:cognitive_care/games/engine/quiz.dart';

void main() {
  final List<Map<String, dynamic>> ops = [];
  int n = 0;
  for (final String code in GameCodes.all) {
    for (int d = 1; d <= 5; d++) {
      final rnd = Random(d * 7);
      final g = buildGame(code, difficulty: d, random: rnd, now: () => DateTime.utc(2026, 12, 2, 9));
      if (g is QuizGame) {
        while (!g.isComplete) { g.answer(g.current.correctIndex, 900 + rnd.nextInt(2000)); }
      } else if (g is MemoryMatchGame) {
        for (int i = 0; i < g.cards.length; i++) {
          if (!g.isMatched(i)) { g.flip(i, 800); g.flip(List.generate(g.cards.length, (k) => k).firstWhere((k) => k != i && g.cards[k] == g.cards[i]), 700); }
        }
      } else if (g is AttentionGame) {
        for (int i = 0; i < g.stimuli.length; i++) { final s = g.stimuli[i] == AttentionGame.target; g.record(i, tapped: s, reactionMs: s ? 500 : null); }
      }
      final started = DateTime.utc(2026, 12, 2, 9, n);
      ops.add({
        'client_op_id': 'op-${n++}', 'entity_type': 'game_session', 'op': 'upsert',
        'entity_id': '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}',
        'client_modified_at': started.toIso8601String(),
        'data': {'game_code': code, 'difficulty': d, 'started_at': started.toIso8601String(),
                 'result': g.result().toJson(started.add(const Duration(minutes: 4)))},
      });
    }
  }
  print(jsonEncode(ops));
}
