import 'game_types.dart';

/// All limits are configurable. Defaults are conservative: difficulty moves by ONE step at a
/// time and only after a run of sessions at the current level, so it never jumps around.
class DifficultyConfig {
  const DifficultyConfig({
    this.minDifficulty = kMinDifficulty,
    this.maxDifficulty = kMaxDifficulty,
    this.raiseAfter = 3,
    this.lowerAfter = 2,
    this.goodAccuracy = 0.8,
    this.poorAccuracy = 0.5,
    this.slowFactor = 1.5,
    this.slowWindow = 3,
    this.timeStep = 0.25,
    this.maxTimeMultiplier = 2.0,
    this.defaultExpectedMs = 4000,
    this.expectedResponseMs = const <String, double>{
      GameCodes.attentionTraining: 900,
      GameCodes.memoryMatching: 3500,
    },
  });

  final int minDifficulty;
  final int maxDifficulty;

  /// Sessions in a row at the current level needed before raising it.
  final int raiseAfter;

  /// Poor sessions in a row at the current level before lowering it.
  final int lowerAfter;
  final double goodAccuracy;
  final double poorAccuracy;

  /// Responses slower than slowFactor x the expected time count as "slow".
  final double slowFactor;
  final int slowWindow;
  final double timeStep;
  final double maxTimeMultiplier;
  final double defaultExpectedMs;
  final Map<String, double> expectedResponseMs;

  double expectedFor(String gameCode) => expectedResponseMs[gameCode] ?? defaultExpectedMs;
}

enum DifficultyChange { same, raised, lowered }

class DifficultyDecision {
  const DifficultyDecision(this.difficulty, this.timeMultiplier, this.change, this.reason);
  final int difficulty;

  /// Multiply any on-screen timer by this (1.0 = normal, 2.0 = twice as long).
  final double timeMultiplier;
  final DifficultyChange change;
  final String reason;
}

class AdaptiveDifficultyEngine {
  const AdaptiveDifficultyEngine([this.config = const DifficultyConfig()]);
  final DifficultyConfig config;

  /// [history] is newest-first and may mix games and levels; only this game's trailing run at
  /// [currentDifficulty] is used. This gives hysteresis: after a change, new sessions at the new
  /// level are needed before the next change.
  DifficultyDecision decide({
    required String gameCode,
    required int currentDifficulty,
    required List<SessionOutcome> history,
    double currentTimeMultiplier = 1.0,
  }) {
    final int current = currentDifficulty.clamp(config.minDifficulty, config.maxDifficulty);
    final List<SessionOutcome> mine =
        history.where((SessionOutcome s) => s.gameCode == gameCode).toList();

    // Trailing run of sessions at the current level (newest first).
    final List<SessionOutcome> run = <SessionOutcome>[];
    for (final SessionOutcome s in mine) {
      if (s.difficulty != current) break;
      run.add(s);
    }
    if (run.isEmpty) {
      return DifficultyDecision(current, currentTimeMultiplier, DifficultyChange.same,
          mine.isEmpty ? 'First time: starting here.' : 'New level: keep going.');
    }

    // --- slow responses -> more time (never a punishment) ---
    final List<SessionOutcome> withTimes =
        run.where((SessionOutcome s) => s.avgResponseMs != null).take(config.slowWindow).toList();
    final bool enoughTimes = withTimes.length >= config.slowWindow;
    final double meanMs = enoughTimes
        ? withTimes.map((SessionOutcome s) => s.avgResponseMs!).reduce((double a, double b) => a + b) /
            withTimes.length
        : 0;
    final bool slow = enoughTimes && meanMs > config.slowFactor * config.expectedFor(gameCode);

    double timeMult = currentTimeMultiplier;
    if (slow) {
      timeMult = (timeMult + config.timeStep).clamp(1.0, config.maxTimeMultiplier).toDouble();
    } else if (enoughTimes && timeMult > 1.0) {
      timeMult = (timeMult - config.timeStep).clamp(1.0, config.maxTimeMultiplier).toDouble();
    }

    // --- repeated errors -> easier ---
    bool isPoor(SessionOutcome s) => !s.completed || s.accuracy < config.poorAccuracy;
    if (run.length >= config.lowerAfter && run.take(config.lowerAfter).every(isPoor)) {
      if (current > config.minDifficulty) {
        return DifficultyDecision(current - 1, timeMult, DifficultyChange.lowered,
            'Making it a little easier.');
      }
      return DifficultyDecision(current, timeMult, DifficultyChange.same,
          'Already at the easiest level.');
    }

    // --- consistent success -> a bit harder (not while responses are slow) ---
    bool isGood(SessionOutcome s) => s.completed && s.accuracy >= config.goodAccuracy;
    if (run.length >= config.raiseAfter && run.take(config.raiseAfter).every(isGood) && !slow) {
      if (current < config.maxDifficulty) {
        return DifficultyDecision(current + 1, timeMult, DifficultyChange.raised,
            'Going well. Trying a slightly harder level.');
      }
      return DifficultyDecision(current, timeMult, DifficultyChange.same, 'At the highest level.');
    }

    return DifficultyDecision(
      current,
      timeMult,
      DifficultyChange.same,
      slow ? 'Giving you extra time.' : 'Keep practising at this level.',
    );
  }
}

enum HelpLevel { none, hint, suggestBreak }

/// Offers help when nothing has been touched for a while. Two offers in a row without any
/// interaction escalate to suggesting a break. Any touch resets it.
class InactivityMonitor {
  InactivityMonitor({required DateTime Function() now, this.idleAfter = const Duration(seconds: 20)})
      : _now = now,
        _lastActivity = now();

  final DateTime Function() _now;
  final Duration idleAfter;
  DateTime _lastActivity;
  int consecutiveOffers = 0;
  int totalOffers = 0;

  void interaction() {
    _lastActivity = _now();
    consecutiveOffers = 0;
  }

  HelpLevel check() {
    if (_now().difference(_lastActivity) < idleAfter) return HelpLevel.none;
    _lastActivity = _now(); // wait another full period before the next offer
    consecutiveOffers++;
    totalOffers++;
    return consecutiveOffers >= 2 ? HelpLevel.suggestBreak : HelpLevel.hint;
  }
}
