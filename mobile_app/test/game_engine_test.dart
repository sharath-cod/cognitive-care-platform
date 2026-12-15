import 'dart:math';

import 'package:cognitive_care/games/engine/attention.dart';
import 'package:cognitive_care/games/engine/difficulty.dart';
import 'package:cognitive_care/games/engine/game_factory.dart';
import 'package:cognitive_care/games/engine/game_types.dart';
import 'package:cognitive_care/games/engine/memory_match.dart';
import 'package:cognitive_care/games/engine/quiz.dart';
import 'package:flutter_test/flutter_test.dart';

SessionOutcome outcome({
  String game = GameCodes.memoryMatching,
  int difficulty = 2,
  double accuracy = 0.9,
  double? ms = 1000,
  bool completed = true,
}) =>
    SessionOutcome(
      gameCode: game,
      difficulty: difficulty,
      accuracy: accuracy,
      avgResponseMs: ms,
      completed: completed,
      errorCount: 0,
      startedAt: DateTime.utc(2026, 12, 1),
    );

/// Plays a quiz perfectly (or all wrong) and returns it.
QuizGame playQuiz(QuizGame g, {bool allCorrect = true, int ms = 1000}) {
  while (!g.isComplete) {
    final Question q = g.current;
    final int wrong = (q.correctIndex + 1) % q.options.length;
    g.answer(allCorrect ? q.correctIndex : wrong, ms);
  }
  return g;
}

void main() {
  group('adaptive difficulty', () {
    const AdaptiveDifficultyEngine engine = AdaptiveDifficultyEngine();

    DifficultyDecision decide(List<SessionOutcome> h, {int current = 2, double tm = 1.0, String game = GameCodes.memoryMatching}) =>
        engine.decide(gameCode: game, currentDifficulty: current, history: h, currentTimeMultiplier: tm);

    test('first time keeps the chosen level', () {
      final DifficultyDecision d = decide(<SessionOutcome>[]);
      expect(d.difficulty, 2);
      expect(d.change, DifficultyChange.same);
    });

    test('consistent success raises difficulty by exactly one', () {
      final DifficultyDecision d = decide(List<SessionOutcome>.generate(3, (_) => outcome()));
      expect(d.difficulty, 3);
      expect(d.change, DifficultyChange.raised);
    });

    test('two good sessions are not enough to raise', () {
      expect(decide(List<SessionOutcome>.generate(2, (_) => outcome())).difficulty, 2);
    });

    test('one mediocre session in the run blocks a raise', () {
      final DifficultyDecision d = decide(<SessionOutcome>[outcome(), outcome(accuracy: 0.7), outcome()]);
      expect(d.change, DifficultyChange.same);
    });

    test('repeated errors lower difficulty by one', () {
      final DifficultyDecision d = decide(List<SessionOutcome>.generate(2, (_) => outcome(accuracy: 0.3)));
      expect(d.difficulty, 1);
      expect(d.change, DifficultyChange.lowered);
    });

    test('abandoned sessions count as poor', () {
      final DifficultyDecision d = decide(List<SessionOutcome>.generate(2, (_) => outcome(completed: false, accuracy: 0.9)));
      expect(d.change, DifficultyChange.lowered);
    });

    test('a single bad session does not lower', () {
      expect(decide(<SessionOutcome>[outcome(accuracy: 0.1), outcome()]).change, DifficultyChange.same);
    });

    test('limits are respected', () {
      final List<SessionOutcome> good = List<SessionOutcome>.generate(3, (_) => outcome(difficulty: 5));
      expect(decide(good, current: 5).difficulty, 5);
      final List<SessionOutcome> bad = List<SessionOutcome>.generate(2, (_) => outcome(difficulty: 1, accuracy: 0.1));
      expect(decide(bad, current: 1).difficulty, 1);
    });

    test('limits are configurable', () {
      const AdaptiveDifficultyEngine custom =
          AdaptiveDifficultyEngine(DifficultyConfig(maxDifficulty: 3, raiseAfter: 2));
      final DifficultyDecision up = custom.decide(
          gameCode: GameCodes.memoryMatching,
          currentDifficulty: 2,
          history: List<SessionOutcome>.generate(2, (_) => outcome()));
      expect(up.difficulty, 3);
      final DifficultyDecision capped = custom.decide(
          gameCode: GameCodes.memoryMatching,
          currentDifficulty: 3,
          history: List<SessionOutcome>.generate(2, (_) => outcome(difficulty: 3)));
      expect(capped.difficulty, 3);
    });

    test('hysteresis: after a change only sessions at the new level count', () {
      // newest first: one session at the new level 3, older ones at level 2
      final List<SessionOutcome> h = <SessionOutcome>[
        outcome(difficulty: 3),
        outcome(difficulty: 2),
        outcome(difficulty: 2),
        outcome(difficulty: 2),
      ];
      expect(decide(h, current: 3).change, DifficultyChange.same);
    });

    test('only the same game counts', () {
      final List<SessionOutcome> other =
          List<SessionOutcome>.generate(3, (_) => outcome(game: GameCodes.numberSequence));
      expect(decide(other).change, DifficultyChange.same);
    });

    test('slow responses give extra time and block a raise', () {
      final List<SessionOutcome> h = List<SessionOutcome>.generate(3, (_) => outcome(ms: 9000));
      final DifficultyDecision d = decide(h);
      expect(d.timeMultiplier, 1.25);
      expect(d.difficulty, 2);
      expect(d.reason, contains('extra time'));
    });

    test('extra time is capped', () {
      final List<SessionOutcome> h = List<SessionOutcome>.generate(3, (_) => outcome(ms: 9000));
      expect(decide(h, tm: 2.0).timeMultiplier, 2.0);
    });

    test('extra time fades when responses speed up again', () {
      final List<SessionOutcome> h = List<SessionOutcome>.generate(3, (_) => outcome(ms: 800, accuracy: 0.7));
      expect(decide(h, tm: 1.5).timeMultiplier, 1.25);
      expect(decide(h, tm: 1.0).timeMultiplier, 1.0);
    });

    test('slow AND inaccurate: easier level plus extra time', () {
      final List<SessionOutcome> h = List<SessionOutcome>.generate(3, (_) => outcome(ms: 9000, accuracy: 0.2));
      final DifficultyDecision d = decide(h);
      expect(d.change, DifficultyChange.lowered);
      expect(d.timeMultiplier, 1.25);
    });

    test('no response-time data means no time change', () {
      final List<SessionOutcome> h = List<SessionOutcome>.generate(3, (_) => outcome(ms: null, accuracy: 0.7));
      expect(decide(h).timeMultiplier, 1.0);
    });

    test('SessionOutcome.fromRow reads local database rows', () {
      final SessionOutcome o = SessionOutcome.fromRow(<String, Object?>{
        'game_code': 'number_sequence',
        'difficulty': 3,
        'accuracy': 0.75,
        'avg_response_ms': 1500,
        'completed': 1,
        'error_count': 2,
        'started_at': '2026-12-01T09:00:00+00:00',
        'score': 40,
      });
      expect(o.accuracy, 0.75);
      expect(o.completed, isTrue);
      expect(o.avgResponseMs, 1500.0);
      expect(o.score, 40);
    });
  });

  group('inactivity', () {
    test('offers a hint after the idle time, then suggests a break, interaction resets', () {
      DateTime t = DateTime.utc(2026, 12, 1, 10);
      final InactivityMonitor m = InactivityMonitor(now: () => t, idleAfter: const Duration(seconds: 20));
      t = t.add(const Duration(seconds: 10));
      expect(m.check(), HelpLevel.none);
      t = t.add(const Duration(seconds: 11));
      expect(m.check(), HelpLevel.hint);
      t = t.add(const Duration(seconds: 5));
      expect(m.check(), HelpLevel.none); // must wait a full period again
      t = t.add(const Duration(seconds: 16));
      expect(m.check(), HelpLevel.suggestBreak);
      m.interaction();
      expect(m.consecutiveOffers, 0);
      t = t.add(const Duration(seconds: 21));
      expect(m.check(), HelpLevel.hint);
      expect(m.totalOffers, 3);
    });
  });

  group('memory matching', () {
    test('pair count grows with difficulty and every card has exactly one twin', () {
      for (int d = 1; d <= 5; d++) {
        final MemoryMatchGame g = MemoryMatchGame(difficulty: d, random: Random(1));
        expect(g.pairCount, 2 + d);
        expect(g.cards.length, 2 * (2 + d));
        final Map<String, int> counts = <String, int>{};
        for (final String c in g.cards) {
          counts[c] = (counts[c] ?? 0) + 1;
        }
        expect(counts.values.every((int n) => n == 2), isTrue);
      }
    });

    int twinOf(MemoryMatchGame g, int i) => List<int>.generate(g.cards.length, (int k) => k).firstWhere((int k) => k != i && g.cards[k] == g.cards[i]);
    int nonTwin(MemoryMatchGame g, int i) => List<int>.generate(g.cards.length, (int k) => k).firstWhere((int k) => k != i && g.cards[k] != g.cards[i]);

    test('matching pair stays face up', () {
      final MemoryMatchGame g = MemoryMatchGame(difficulty: 1, random: Random(2));
      expect(g.flip(0, 800), FlipOutcome.first);
      expect(g.flip(twinOf(g, 0), 900), FlipOutcome.match);
      expect(g.isMatched(0), isTrue);
      expect(g.matches, 1);
    });

    test('mismatch blocks further flips until resolved', () {
      final MemoryMatchGame g = MemoryMatchGame(difficulty: 1, random: Random(2));
      g.flip(0, 500);
      final int other = nonTwin(g, 0);
      expect(g.flip(other, 500), FlipOutcome.mismatch);
      expect(g.errors, 1);
      expect(g.flip(1, 500), FlipOutcome.ignored);
      g.resolveMismatch();
      expect(g.isFaceUp(0), isFalse);
      expect(g.flip(0, 500), FlipOutcome.first);
    });

    test('ignores flipping the same card twice, matched cards and bad indexes', () {
      final MemoryMatchGame g = MemoryMatchGame(difficulty: 1, random: Random(3));
      g.flip(0, 100);
      expect(g.flip(0, 100), FlipOutcome.ignored);
      expect(g.flip(99, 100), FlipOutcome.ignored);
      expect(g.flip(-1, 100), FlipOutcome.ignored);
      g.flip(twinOf(g, 0), 100);
      expect(g.flip(0, 100), FlipOutcome.ignored);
    });

    test('perfect game: completes with accuracy 1', () {
      final MemoryMatchGame g = MemoryMatchGame(difficulty: 2, random: Random(4));
      for (int i = 0; i < g.cards.length; i++) {
        if (!g.isMatched(i)) {
          g.flip(i, 1000);
          g.flip(twinOf(g, i), 1000);
        }
      }
      final GameResultData r = g.result();
      expect(g.isComplete, isTrue);
      expect(r.completed, isTrue);
      expect(r.accuracy, 1.0);
      expect(r.score, g.pairCount * 10);
      expect(r.avgResponseMs, 1000.0);
      expect(r.errorCount, 0);
    });

    test('errors lower accuracy and score, abandoned game reports completed=false', () {
      final MemoryMatchGame g = MemoryMatchGame(difficulty: 1, random: Random(5));
      g.flip(0, 100);
      g.flip(nonTwin(g, 0), 100);
      g.resolveMismatch();
      g.flip(0, 100);
      g.flip(twinOf(g, 0), 100);
      final GameResultData r = g.result();
      expect(r.accuracy, 0.5);
      expect(r.score, 9);
      expect(r.completed, isFalse);
      expect(r.errorCount, 1);
    });

    test('preview time scales with the time multiplier', () {
      final MemoryMatchGame g = MemoryMatchGame(difficulty: 1, random: Random(1));
      expect(g.previewDuration().inMilliseconds, 2500);
      expect(g.previewDuration(timeMultiplier: 2).inMilliseconds, 5000);
    });
  });

  group('quiz mechanics', () {
    QuizGame small() => QuizGame(code: 'x', difficulty: 1, questions: const <Question>[
          Question(prompt: 'q1', options: <String>['a', 'b', 'c'], correctIndex: 1),
          Question(prompt: 'q2', options: <String>['a', 'b', 'c'], correctIndex: 0),
        ]);

    test('scoring: 10 per right, minus 2 per wrong, minus 1 per hint', () {
      final QuizGame g = small();
      expect(g.hint(), isTrue);
      expect(g.answer(1, 2000), isTrue);
      expect(g.answer(2, 4000), isFalse);
      final GameResultData r = g.result();
      expect(r.score, 7);
      expect(r.accuracy, 0.5);
      expect(r.avgResponseMs, 3000.0);
      expect(r.errorCount, 1);
      expect(r.metrics['hints'], 1);
      expect(g.isComplete, isTrue);
    });

    test('a hint hides one wrong option, once per question, and hidden options cannot be chosen', () {
      final QuizGame g = small();
      expect(g.hint(), isTrue);
      expect(g.hint(), isFalse);
      final int hidden = List<int>.generate(3, (int i) => i).firstWhere(g.isHidden);
      expect(hidden == 1, isFalse);
      expect(g.answer(hidden, 100), isFalse);
      expect(g.index, 0); // nothing was recorded
    });

    test('hints reset for the next question', () {
      final QuizGame g = small();
      g.hint();
      g.answer(1, 100);
      expect(g.isHidden(0) || g.isHidden(2), isFalse);
      expect(g.hint(), isTrue);
    });

    test('score never goes below zero', () {
      final QuizGame g = playQuiz(small(), allCorrect: false);
      expect(g.result().score, 0);
    });

    test('cannot answer after the end; bad index throws', () {
      final QuizGame g = playQuiz(small());
      expect(() => g.answer(0, 1), throwsA(isA<StateError>()));
      final QuizGame h = small();
      expect(() => h.answer(7, 1), throwsA(isA<RangeError>()));
    });

    test('quitting early reports completed=false', () {
      final QuizGame g = small();
      g.answer(1, 100);
      expect(g.result().completed, isFalse);
    });
  });

  group('question builders (every level, many seeds)', () {
    void checkWellFormed(QuizGame g) {
      for (final Question q in g.questions) {
        expect(q.options.toSet().length, q.options.length, reason: 'duplicate options in ${q.prompt}');
        expect(q.correctIndex >= 0 && q.correctIndex < q.options.length, isTrue);
        expect(q.options.length >= 3 && q.options.length <= 5, isTrue);
      }
    }

    for (final String code in <String>[
      GameCodes.pictureRecognition,
      GameCodes.patternRecognition,
      GameCodes.wordAssociation,
      GameCodes.numberSequence,
      GameCodes.orientation,
    ]) {
      test('$code: well formed and perfectly playable at all levels', () {
        for (int d = 1; d <= 5; d++) {
          for (int seed = 0; seed < 40; seed++) {
            final QuizGame g = buildGame(code, difficulty: d, random: Random(seed), now: () => DateTime(2026, 12, 2, 9)) as QuizGame;
            checkWellFormed(g);
            expect(g.code, code);
            final QuizGame played = playQuiz(g);
            expect(played.result().accuracy, 1.0);
            expect(played.result().completed, isTrue);
          }
        }
      });
    }

    test('picture recognition: 6 rounds, no repeated picture, option count grows', () {
      final QuizGame g = buildPictureRecognition(difficulty: 1, random: Random(1));
      expect(g.total, 6);
      expect(g.questions.map((Question q) => q.visual).toSet().length, 6);
      expect(g.questions.first.options.length, 3);
      expect(buildPictureRecognition(difficulty: 5, random: Random(1)).questions.first.options.length, 5);
    });

    test('word association answers are the real partner words', () {
      final QuizGame g = buildWordAssociation(difficulty: 3, random: Random(7));
      for (final Question q in g.questions) {
        expect(q.options[q.correctIndex], isNotNull);
      }
      final Question rice = buildWordAssociation(difficulty: 1, random: Random(0), rounds: 20).questions.firstWhere((Question q) => q.visual == 'Rice');
      expect(rice.options[rice.correctIndex], 'Bowl');
    });

    test('pattern recognition: answer continues the pattern', () {
      for (int seed = 0; seed < 30; seed++) {
        final QuizGame g = buildPatternRecognition(difficulty: 3, random: Random(seed));
        for (final Question q in g.questions) {
          final List<String> seq = q.visual!.replaceAll('?', '').trim().split(RegExp(r'\s+'));
          // unit A B C repeated: next must equal the element 3 positions back
          expect(q.options[q.correctIndex], seq[seq.length - 3]);
        }
      }
    });

    test('number sequence: answer follows the shown rule', () {
      for (int seed = 0; seed < 30; seed++) {
        final QuizGame g1 = buildNumberSequence(difficulty: 1, random: Random(seed));
        for (final Question q in g1.questions) {
          final List<int> n = q.visual!.replaceAll('?', '').split(',').map((String s) => s.trim()).where((String s) => s.isNotEmpty).map(int.parse).toList();
          final int step = n[1] - n[0];
          expect(int.parse(q.options[q.correctIndex]), n.last + step);
        }
        final QuizGame g5 = buildNumberSequence(difficulty: 5, random: Random(seed));
        for (final Question q in g5.questions) {
          final List<int> n = q.visual!.replaceAll('?', '').split(',').map((String s) => s.trim()).where((String s) => s.isNotEmpty).map(int.parse).toList();
          expect(int.parse(q.options[q.correctIndex]), n.last * 2);
        }
      }
    });

    test('number sequence never offers non-positive options', () {
      for (int d = 1; d <= 5; d++) {
        for (int seed = 0; seed < 40; seed++) {
          for (final Question q in buildNumberSequence(difficulty: d, random: Random(seed)).questions) {
            expect(q.options.every((String o) => int.parse(o) > 0), isTrue);
          }
        }
      }
    });
  });

  group('orientation', () {
    final DateTime wed = DateTime(2026, 12, 2, 9, 30); // a Wednesday morning

    String answerOf(QuizGame g, String promptStart) {
      final Question q = g.questions.firstWhere((Question q) => q.prompt.startsWith(promptStart));
      return q.options[q.correctIndex];
    }

    test('answers come from the (injected) clock', () {
      final QuizGame g = buildOrientation(difficulty: 3, random: Random(1), now: () => wed);
      expect(answerOf(g, 'What day of the week'), 'Wednesday');
      expect(answerOf(g, 'Which month'), 'December');
      expect(answerOf(g, 'Is it morning'), 'Morning');
      expect(answerOf(g, 'Which year'), '2026');
      expect(answerOf(g, 'What is today'), '2');
    });

    test('part of day boundaries', () {
      expect(partOfDay(4), 'Night');
      expect(partOfDay(5), 'Morning');
      expect(partOfDay(12), 'Afternoon');
      expect(partOfDay(17), 'Evening');
      expect(partOfDay(21), 'Night');
    });

    test('question count grows with difficulty', () {
      expect(buildOrientation(difficulty: 1, random: Random(1), now: () => wed).total, 4);
      expect(buildOrientation(difficulty: 2, random: Random(1), now: () => wed).total, 5);
      expect(buildOrientation(difficulty: 3, random: Random(1), now: () => wed).total, 7);
    });

    test('caregiver-provided city becomes an "around me" question and is the right answer', () {
      final QuizGame g = buildOrientation(
          difficulty: 1, random: Random(1), now: () => wed, context: const OrientationContext(city: 'Shillong'));
      expect(answerOf(g, 'Which town or city'), 'Shillong');
      final Question q = g.questions.firstWhere((Question q) => q.prompt.startsWith('Which town'));
      expect(q.options.where((String o) => o == 'Shillong').length, 1);
    });
  });

  group('attention training', () {
    test('stimulus count, targets and timing follow the level', () {
      final AttentionGame easy = AttentionGame(difficulty: 1, random: Random(1));
      final AttentionGame hard = AttentionGame(difficulty: 5, random: Random(1));
      expect(easy.stimuli.length, 12);
      expect(hard.stimuli.length, 20);
      expect(easy.targetCount >= 3, isTrue);
      expect(easy.displayMs, 2800);
      expect(hard.displayMs, 1200);
      expect(AttentionGame(difficulty: 5, random: Random(1), timeMultiplier: 2).displayMs, 2400);
    });

    test('perfect play: tap every star, ignore the rest', () {
      final AttentionGame g = AttentionGame(difficulty: 2, random: Random(3));
      for (int i = 0; i < g.stimuli.length; i++) {
        final bool star = g.stimuli[i] == AttentionGame.target;
        g.record(i, tapped: star, reactionMs: star ? 600 : null);
      }
      final GameResultData r = g.result();
      expect(g.isComplete, isTrue);
      expect(r.accuracy, 1.0);
      expect(r.errorCount, 0);
      expect(r.avgResponseMs, 600.0);
      expect(r.score, g.targetCount * 10);
    });

    test('misses and false alarms are counted separately', () {
      final AttentionGame g = AttentionGame(difficulty: 1, random: Random(4));
      for (int i = 0; i < g.stimuli.length; i++) {
        final bool star = g.stimuli[i] == AttentionGame.target;
        g.record(i, tapped: !star); // always wrong
      }
      expect(g.hits, 0);
      expect(g.misses, g.targetCount);
      expect(g.falseAlarms, g.stimuli.length - g.targetCount);
      final GameResultData r = g.result();
      expect(r.accuracy, 0.0);
      expect(r.score, 0);
      expect(r.avgResponseMs, isNull);
    });

    test('responses must be recorded in order', () {
      final AttentionGame g = AttentionGame(difficulty: 1, random: Random(1));
      expect(() => g.record(3, tapped: false), throwsA(isA<StateError>()));
    });

    test('ending early reports completed=false', () {
      final AttentionGame g = AttentionGame(difficulty: 1, random: Random(1));
      g.record(0, tapped: g.stimuli[0] == AttentionGame.target, reactionMs: 500);
      expect(g.result().completed, isFalse);
    });
  });

  group('integration with the backend contract', () {
    test('result JSON matches the API schema fields and limits', () {
      final QuizGame g = playQuiz(buildNumberSequence(difficulty: 2, random: Random(1)));
      final Map<String, dynamic> j = g.result().toJson(DateTime.utc(2026, 12, 1, 10));
      expect(j.keys.toSet(), equals(<String>{'score', 'accuracy', 'avg_response_ms', 'error_count', 'completed', 'ended_at', 'metrics'}));
      expect((j['accuracy'] as double) >= 0 && (j['accuracy'] as double) <= 1, isTrue);
      expect(j['ended_at'], '2026-12-01T10:00:00.000Z');
    });

    test('all seven backend game codes can be built at every level', () {
      expect(GameCodes.all.length, 7);
      for (final String code in GameCodes.all) {
        for (int d = 1; d <= 5; d++) {
          expect(buildGame(code, difficulty: d, random: Random(d)).code, code);
        }
      }
      expect(buildGame(GameCodes.memoryMatching, difficulty: 99, random: Random(1)).difficulty, 5);
      expect(() => buildGame('nope', difficulty: 1), throwsA(isA<ArgumentError>()));
    });

    test('every game has instructions', () {
      expect(kGameInfos.map((GameInfo g) => g.code).toList(), equals(GameCodes.all));
      expect(kGameInfos.every((GameInfo g) => g.instructions.length > 20), isTrue);
    });
  });
}
