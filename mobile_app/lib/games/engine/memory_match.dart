import 'dart:math';

import 'game_types.dart';

enum FlipOutcome { ignored, first, match, mismatch }

/// Cards are flipped two at a time. After a mismatch the UI shows both cards for a moment and
/// then calls [resolveMismatch]; flips are ignored until then.
class MemoryMatchGame implements CognitiveGame {
  MemoryMatchGame({required this.difficulty, Random? random}) {
    final Random rnd = random ?? Random();
    pairCount = 2 + difficulty; // difficulty 1..5 -> 3..7 pairs
    final List<String> pool = List<String>.of(_symbols)..shuffle(rnd);
    cards = <String>[...pool.take(pairCount), ...pool.take(pairCount)]..shuffle(rnd);
    _matched = List<bool>.filled(cards.length, false);
  }

  static const List<String> _symbols = <String>[
    '\u{1F34E}', '\u{1F511}', '\u23F0', '\u{1F333}', '\u{1F697}',
    '\u{1F3E0}', '\u{1F415}', '\u{1F426}', '\u{1F4D6}', '\u2615',
  ];

  @override
  final int difficulty;
  late final int pairCount;
  late final List<String> cards;
  late final List<bool> _matched;

  int? _first;
  int? _second;
  bool pendingMismatch = false;
  int matches = 0;
  int errors = 0;
  final List<int> _responseTimesMs = <int>[];

  @override
  String get code => GameCodes.memoryMatching;
  @override
  bool get isComplete => matches == pairCount;
  int get attempts => matches + errors;

  bool isMatched(int i) => _matched[i];
  bool isFaceUp(int i) => _matched[i] || i == _first || i == _second;

  /// How long to show all cards at the start; more time when the engine asks for it.
  Duration previewDuration({double timeMultiplier = 1.0}) =>
      Duration(milliseconds: (2500 * timeMultiplier).round());

  /// [responseMs] = time since the previous flip (or since the cards were shown).
  FlipOutcome flip(int index, int responseMs) {
    if (index < 0 || index >= cards.length) return FlipOutcome.ignored;
    if (isComplete || pendingMismatch || _matched[index] || index == _first) {
      return FlipOutcome.ignored;
    }
    _responseTimesMs.add(responseMs < 0 ? 0 : responseMs);
    if (_first == null) {
      _first = index;
      return FlipOutcome.first;
    }
    _second = index;
    if (cards[_first!] == cards[index]) {
      _matched[_first!] = true;
      _matched[index] = true;
      matches++;
      _first = null;
      _second = null;
      return FlipOutcome.match;
    }
    errors++;
    pendingMismatch = true;
    return FlipOutcome.mismatch;
  }

  void resolveMismatch() {
    if (!pendingMismatch) return;
    _first = null;
    _second = null;
    pendingMismatch = false;
  }

  /// score = 10 per pair found, minus 1 per wrong pair (never below 0).
  /// accuracy = pairs found / pairs tried.
  @override
  GameResultData result({bool? completed}) {
    final int tried = attempts;
    return GameResultData(
      score: max(0, matches * 10 - errors),
      accuracy: tried == 0 ? 0 : clampAccuracy(matches / tried),
      avgResponseMs: meanOrNull(_responseTimesMs),
      errorCount: errors,
      completed: completed ?? isComplete,
      metrics: <String, dynamic>{'pairs': pairCount, 'matched': matches, 'tries': tried},
    );
  }
}
