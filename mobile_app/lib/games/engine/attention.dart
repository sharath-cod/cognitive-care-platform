import 'dart:math';

import 'game_types.dart';

/// "Tap only when you see the star." The UI shows [stimuli] one at a time for [displayMs]
/// and reports each one with [record].
class AttentionGame implements CognitiveGame {
  AttentionGame({required this.difficulty, Random? random, this.timeMultiplier = 1.0}) {
    final Random rnd = random ?? Random();
    final int count = 10 + 2 * difficulty; // 12..20
    final int targets = max(3, (count * 0.35).round());
    final List<bool> isTarget = <bool>[
      ...List<bool>.filled(targets, true),
      ...List<bool>.filled(count - targets, false),
    ]..shuffle(rnd);
    stimuli = <String>[
      for (final bool t in isTarget) t ? target : _others[rnd.nextInt(_others.length)],
    ];
  }

  static const String target = '\u2605'; // star
  static const List<String> _others = <String>['\u25CF', '\u25A0', '\u25B2', '\u25C6'];

  @override
  final int difficulty;
  final double timeMultiplier;
  late final List<String> stimuli;

  int hits = 0;
  int misses = 0;
  int falseAlarms = 0;
  int correctRejections = 0;
  final List<int> _hitReactionMs = <int>[];
  int _recorded = 0;

  @override
  String get code => GameCodes.attentionTraining;
  @override
  bool get isComplete => _recorded >= stimuli.length;
  int get recorded => _recorded;
  int get targetCount => stimuli.where((String s) => s == target).length;

  /// Longer when the engine asks for extra time (slow responses), shorter at higher levels.
  int get displayMs => ((3200 - 400 * difficulty) * timeMultiplier).round();

  /// Must be called once per stimulus, in order.
  void record(int index, {required bool tapped, int? reactionMs}) {
    if (index != _recorded) {
      throw StateError('Stimulus $index recorded out of order (expected $_recorded)');
    }
    final bool isTarget = stimuli[index] == target;
    if (isTarget && tapped) {
      hits++;
      if (reactionMs != null) _hitReactionMs.add(reactionMs < 0 ? 0 : reactionMs);
    } else if (isTarget) {
      misses++;
    } else if (tapped) {
      falseAlarms++;
    } else {
      correctRejections++;
    }
    _recorded++;
  }

  /// score = 10 per correct tap, minus 5 per tap on a wrong shape (never below 0).
  /// accuracy = correct decisions (taps on stars + shapes correctly ignored) / shapes shown.
  @override
  GameResultData result({bool? completed}) {
    final int total = _recorded;
    return GameResultData(
      score: max(0, hits * 10 - falseAlarms * 5),
      accuracy: total == 0 ? 0 : clampAccuracy((hits + correctRejections) / total),
      avgResponseMs: meanOrNull(_hitReactionMs),
      errorCount: misses + falseAlarms,
      completed: completed ?? isComplete,
      metrics: <String, dynamic>{
        'shown': total,
        'hits': hits,
        'misses': misses,
        'false_alarms': falseAlarms,
        'display_ms': displayMs,
      },
    );
  }
}
