import 'dart:math';

import 'game_types.dart';

class Question {
  const Question({
    required this.prompt,
    required this.options,
    required this.correctIndex,
    this.visual,
  });

  final String prompt;

  /// Big text/emoji shown above the options (picture, shape row, number row...).
  final String? visual;
  final List<String> options;
  final int correctIndex;
}

/// Multiple-choice engine shared by Picture Recognition, Pattern Recognition, Word Association,
/// Number Sequence and Orientation. A wrong answer is recorded and the game moves on (no
/// retries, no pressure). A hint hides one wrong option.
class QuizGame implements CognitiveGame {
  QuizGame({required this.code, required this.difficulty, required this.questions})
      : assert(questions.isNotEmpty);

  @override
  final String code;
  @override
  final int difficulty;
  final List<Question> questions;

  int _index = 0;
  int correct = 0;
  int errors = 0;
  int hintsUsed = 0;
  final List<int> _responseTimesMs = <int>[];
  final Set<int> _hidden = <int>{};
  bool _hintUsedThisQuestion = false;

  int get index => _index;
  int get answered => _index;
  int get total => questions.length;
  @override
  bool get isComplete => _index >= questions.length;
  Question get current {
    if (isComplete) throw StateError('Game is complete');
    return questions[_index];
  }

  bool isHidden(int optionIndex) => _hidden.contains(optionIndex);

  /// Hides one wrong option. Allowed once per question. Returns false if not possible.
  bool hint() {
    if (isComplete || _hintUsedThisQuestion) return false;
    final Question q = current;
    for (int i = 0; i < q.options.length; i++) {
      if (i != q.correctIndex && !_hidden.contains(i)) {
        _hidden.add(i);
        _hintUsedThisQuestion = true;
        hintsUsed++;
        return true;
      }
    }
    return false;
  }

  /// Returns true if the answer was right. Hidden options cannot be chosen.
  bool answer(int optionIndex, int responseMs) {
    final Question q = current;
    if (optionIndex < 0 || optionIndex >= q.options.length) {
      throw RangeError.index(optionIndex, q.options);
    }
    if (_hidden.contains(optionIndex)) return false;
    final bool ok = optionIndex == q.correctIndex;
    if (ok) {
      correct++;
    } else {
      errors++;
    }
    _responseTimesMs.add(responseMs < 0 ? 0 : responseMs);
    _index++;
    _hidden.clear();
    _hintUsedThisQuestion = false;
    return ok;
  }

  /// score = 10 per correct answer, minus 2 per wrong answer, minus 1 per hint (never below 0).
  /// accuracy = correct / answered.
  @override
  GameResultData result({bool? completed}) => GameResultData(
        score: max(0, correct * 10 - errors * 2 - hintsUsed),
        accuracy: answered == 0 ? 0 : clampAccuracy(correct / answered),
        avgResponseMs: meanOrNull(_responseTimesMs),
        errorCount: errors,
        completed: completed ?? isComplete,
        metrics: <String, dynamic>{
          'questions': total,
          'answered': answered,
          'hints': hintsUsed,
        },
      );
}

// ------------------------------------------------------------------ builders

int _optionCount(int difficulty) => 2 + (difficulty + 1) ~/ 2; // 1,2 -> 3 ; 3,4 -> 4 ; 5 -> 5

/// Shuffles [options] and returns the question with the right index.
Question _make(String prompt, String? visual, String correct, List<String> wrong, Random rnd) {
  final List<String> options = <String>[correct, ...wrong]..shuffle(rnd);
  return Question(prompt: prompt, visual: visual, options: options, correctIndex: options.indexOf(correct));
}

List<T> _sample<T>(List<T> source, int n, Random rnd) => (List<T>.of(source)..shuffle(rnd)).take(n).toList();

const List<(String, String)> _pictures = <(String, String)>[
  ('\u{1F34E}', 'Apple'), ('\u{1F511}', 'Key'), ('\u23F0', 'Clock'), ('\u2602\uFE0F', 'Umbrella'),
  ('\u{1F45F}', 'Shoe'), ('\u{1F333}', 'Tree'), ('\u{1F697}', 'Car'), ('\u{1F3E0}', 'House'),
  ('\u{1F415}', 'Dog'), ('\u{1F426}', 'Bird'), ('\u{1F4D6}', 'Book'), ('\u2615', 'Cup of tea'),
  ('\u{1F41F}', 'Fish'), ('\u{1F34C}', 'Banana'), ('\u{1F6B2}', 'Bicycle'), ('\u{1F319}', 'Moon'),
  ('\u2600\uFE0F', 'Sun'), ('\u{1F338}', 'Flower'), ('\u{1F944}', 'Spoon'), ('\u{1F388}', 'Balloon'),
];

QuizGame buildPictureRecognition({required int difficulty, Random? random, int rounds = 6}) {
  final Random rnd = random ?? Random();
  final List<(String, String)> chosen = _sample(_pictures, rounds, rnd);
  final int n = _optionCount(difficulty);
  final List<Question> qs = <Question>[
    for (final (String emoji, String name) in chosen)
      _make(
        'What is this?',
        emoji,
        name,
        _sample(_pictures.where(((String, String) p) => p.$2 != name).map(((String, String) p) => p.$2).toList(),
            n - 1, rnd),
        rnd,
      ),
  ];
  return QuizGame(code: GameCodes.pictureRecognition, difficulty: difficulty, questions: qs);
}

const List<String> _shapes = <String>['\u25B2', '\u25A0', '\u25CF', '\u2605', '\u25C6', '\u2665'];

/// Pattern units by difficulty (letters are mapped to random shapes).
const Map<int, List<int>> _units = <int, List<int>>{
  1: <int>[0, 1], // A B
  2: <int>[0, 0, 1], // A A B
  3: <int>[0, 1, 2], // A B C
  4: <int>[0, 1, 1, 2], // A B B C
  5: <int>[0, 1, 0, 2], // A B A C
};

QuizGame buildPatternRecognition({required int difficulty, Random? random, int rounds = 6}) {
  final Random rnd = random ?? Random();
  final List<int> unit = _units[difficulty.clamp(1, 5)]!;
  final int letters = unit.reduce(max) + 1;
  final List<Question> qs = <Question>[];
  for (int r = 0; r < rounds; r++) {
    final List<String> mapping = _sample(_shapes, letters, rnd);
    final int shown = unit.length * 2 + rnd.nextInt(unit.length); // at least two full repeats
    final List<String> seq = <String>[for (int i = 0; i < shown; i++) mapping[unit[i % unit.length]]];
    final String answer = mapping[unit[shown % unit.length]];
    final List<String> wrong = _sample(_shapes.where((String s) => s != answer).toList(), _optionCount(difficulty) - 1, rnd);
    qs.add(_make('What comes next?', '${seq.join('  ')}  ?', answer, wrong, rnd));
  }
  return QuizGame(code: GameCodes.patternRecognition, difficulty: difficulty, questions: qs);
}

const List<(String, String)> _wordPairs = <(String, String)>[
  ('Tea', 'Cup'), ('Rice', 'Bowl'), ('Key', 'Lock'), ('Needle', 'Thread'), ('Pen', 'Paper'),
  ('Shoe', 'Sock'), ('Rain', 'Umbrella'), ('Bed', 'Sleep'), ('Soap', 'Wash'), ('Toothbrush', 'Toothpaste'),
  ('Doctor', 'Medicine'), ('Farmer', 'Field'), ('Fire', 'Smoke'), ('Bird', 'Nest'), ('Cow', 'Milk'),
  ('Hammer', 'Nail'), ('Lamp', 'Light'), ('Phone', 'Call'), ('Boat', 'River'), ('Book', 'Page'),
];

QuizGame buildWordAssociation({required int difficulty, Random? random, int rounds = 6}) {
  final Random rnd = random ?? Random();
  final List<(String, String)> chosen = _sample(_wordPairs, rounds, rnd);
  final int n = _optionCount(difficulty);
  final List<Question> qs = <Question>[
    for (final (String word, String partner) in chosen)
      _make(
        'Which word goes best with:',
        word,
        partner,
        _sample(_wordPairs.where(((String, String) p) => p.$2 != partner && p.$1 != word).map(((String, String) p) => p.$2).toList(),
            n - 1, rnd),
        rnd,
      ),
  ];
  return QuizGame(code: GameCodes.wordAssociation, difficulty: difficulty, questions: qs);
}

/// Builds one arithmetic-style sequence for the level. Returns (shown terms, next term).
(List<int>, int) _sequence(int difficulty, Random rnd) {
  switch (difficulty.clamp(1, 5)) {
    case 1:
      final int step = 1 + rnd.nextInt(2); // +1 or +2
      final int start = 1 + rnd.nextInt(10);
      return (<int>[for (int i = 0; i < 4; i++) start + step * i], start + step * 4);
    case 2:
      final int step = 2 + rnd.nextInt(4); // +2..+5
      final int start = 1 + rnd.nextInt(15);
      return (<int>[for (int i = 0; i < 4; i++) start + step * i], start + step * 4);
    case 3:
      if (rnd.nextBool()) {
        final int step = rnd.nextBool() ? 5 : 10;
        final int start = 5 * (1 + rnd.nextInt(6));
        return (<int>[for (int i = 0; i < 4; i++) start + step * i], start + step * 4);
      }
      final int step = 2 + rnd.nextInt(4);
      final int start = 40 + rnd.nextInt(30); // counting down stays positive
      return (<int>[for (int i = 0; i < 4; i++) start - step * i], start - step * 4);
    case 4:
      final int a = 2 + rnd.nextInt(3); // alternate +a, +b
      final int b = a + 1 + rnd.nextInt(2);
      final int start = 1 + rnd.nextInt(10);
      final List<int> terms = <int>[start];
      for (int i = 0; i < 5; i++) {
        terms.add(terms.last + (i.isEven ? a : b));
      }
      return (terms.sublist(0, 5), terms[5]);
    default:
      final int start = 1 + rnd.nextInt(3); // doubling
      return (<int>[for (int i = 0; i < 4; i++) start * (1 << i)], start * (1 << 4));
  }
}

QuizGame buildNumberSequence({required int difficulty, Random? random, int rounds = 6}) {
  final Random rnd = random ?? Random();
  final int n = _optionCount(difficulty);
  final List<Question> qs = <Question>[];
  for (int r = 0; r < rounds; r++) {
    final (List<int> shown, int next) = _sequence(difficulty, rnd);
    final Set<int> wrong = <int>{};
    final List<int> offsets = <int>[1, -1, 2, -2, 3, 4, -3, 5];
    for (final int o in (List<int>.of(offsets)..shuffle(rnd))) {
      final int cand = next + o;
      if (cand > 0 && cand != next && !shown.contains(cand)) wrong.add(cand);
      if (wrong.length == n - 1) break;
    }
    qs.add(_make('Which number comes next?', '${shown.join(',  ')},  ?', '$next',
        wrong.map((int v) => '$v').toList(), rnd));
  }
  return QuizGame(code: GameCodes.numberSequence, difficulty: difficulty, questions: qs);
}

/// Optional personal facts a caregiver can set for the "Around me" question.
class OrientationContext {
  const OrientationContext({this.city});
  final String? city;
}

const List<String> _weekdays = <String>[
  'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday',
];
const List<String> _months = <String>[
  'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September',
  'October', 'November', 'December',
];
const List<String> _cities = <String>[
  'Guwahati', 'Shillong', 'Imphal', 'Aizawl', 'Agartala', 'Kohima', 'Itanagar', 'Gangtok', 'Dibrugarh', 'Silchar',
];

String partOfDay(int hour) {
  if (hour >= 5 && hour < 12) return 'Morning';
  if (hour >= 12 && hour < 17) return 'Afternoon';
  if (hour >= 17 && hour < 21) return 'Evening';
  return 'Night';
}

/// "Today and Around Me": original, simple orientation questions. Answers come from the device
/// clock (so the clock must be right) and from an optional caregiver-provided city.
/// These are not taken from any clinical test.
QuizGame buildOrientation({
  required int difficulty,
  Random? random,
  DateTime Function()? now,
  OrientationContext? context,
}) {
  final Random rnd = random ?? Random();
  final DateTime t = (now ?? DateTime.now)();
  final List<Question> qs = <Question>[];

  final String day = _weekdays[t.weekday - 1];
  qs.add(_make('What day of the week is it today?', null, day,
      _sample(_weekdays.where((String d) => d != day).toList(), 3, rnd), rnd));

  final String pod = partOfDay(t.hour);
  qs.add(Question(
    prompt: 'Is it morning, afternoon, evening or night now?',
    options: const <String>['Morning', 'Afternoon', 'Evening', 'Night'],
    correctIndex: const <String>['Morning', 'Afternoon', 'Evening', 'Night'].indexOf(pod),
  ));

  final String month = _months[t.month - 1];
  qs.add(_make('Which month is it?', null, month,
      _sample(_months.where((String m) => m != month).toList(), 3, rnd), rnd));

  qs.add(_make('Which of these is usually found in a kitchen?', null, 'Cooking pot',
      <String>['Pillow', 'Shoe', 'Umbrella'], rnd));

  if (difficulty >= 2) {
    final String year = '${t.year}';
    qs.add(_make('Which year is it?', null, year, <String>['${t.year - 1}', '${t.year - 2}', '${t.year + 1}'], rnd));
  }
  if (difficulty >= 3) {
    final String date = '${t.day}';
    final Set<int> others = <int>{};
    while (others.length < 3) {
      final int c = 1 + rnd.nextInt(28);
      if (c != t.day) others.add(c);
    }
    qs.add(_make("What is today's date (the day of the month)?", null, date, others.map((int d) => '$d').toList(), rnd));
  }
  final String? city = context?.city;
  if (city != null && city.trim().isNotEmpty) {
    qs.add(_make('Which town or city are you in?', null, city,
        _sample(_cities.where((String c) => c.toLowerCase() != city.toLowerCase()).toList(), 3, rnd), rnd));
  } else if (difficulty >= 3) {
    qs.add(_make('Which of these do you wear on your feet?', null, 'Sandals', <String>['Gloves', 'Scarf', 'Cap'], rnd));
  }
  return QuizGame(code: GameCodes.orientation, difficulty: difficulty, questions: qs);
}
