import '../data/repository.dart';
import 'engine/difficulty.dart';
import 'engine/game_types.dart';

class GameSuggestion {
  const GameSuggestion(this.difficulty, this.timeMultiplier, this.reason, this.last);
  final int difficulty;
  final double timeMultiplier;
  final String reason;
  final SessionOutcome? last;
}

const AdaptiveDifficultyEngine kEngine = AdaptiveDifficultyEngine();

String _metaKey(String code) => 'time_mult_$code';

List<SessionOutcome> _history(List<Map<String, Object?>> rows) =>
    rows.map(SessionOutcome.fromRow).toList();

/// Read-only: what level to suggest next. Safe to call repeatedly.
Future<GameSuggestion> suggestFor(Repository repo, String code) async {
  final List<SessionOutcome> history = _history(await repo.gameSessions(gameCode: code, limit: 20));
  final double tm = double.tryParse(await repo.local.getMeta(_metaKey(code)) ?? '') ?? 1.0;
  if (history.isEmpty) return GameSuggestion(1, tm, 'A gentle start.', null);
  final DifficultyDecision d = kEngine.decide(
    gameCode: code,
    currentDifficulty: history.first.difficulty,
    history: history,
    currentTimeMultiplier: tm,
  );
  return GameSuggestion(d.difficulty, d.timeMultiplier, d.reason, history.first);
}

/// Call ONCE after a session is saved: stores the extra-time setting for next time.
Future<GameSuggestion> afterSession(Repository repo, String code) async {
  final GameSuggestion s = await suggestFor(repo, code);
  await repo.local.setMeta(_metaKey(code), s.timeMultiplier.toString());
  return s;
}
