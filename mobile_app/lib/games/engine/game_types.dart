/// Pure Dart (no Flutter imports) so the game rules can be unit-tested without a device.
///
/// IMPORTANT: scores describe how one activity went on one day. They are never a
/// diagnosis, and a single score must never be read as evidence of any condition.

class GameCodes {
  static const String memoryMatching = 'memory_matching';
  static const String pictureRecognition = 'picture_recognition';
  static const String patternRecognition = 'pattern_recognition';
  static const String wordAssociation = 'word_association';
  static const String numberSequence = 'number_sequence';
  static const String attentionTraining = 'attention_training';
  static const String orientation = 'orientation';

  static const List<String> all = <String>[
    memoryMatching,
    pictureRecognition,
    patternRecognition,
    wordAssociation,
    numberSequence,
    attentionTraining,
    orientation,
  ];
}

/// Same limits as the backend (difficulty 1-5).
const int kMinDifficulty = 1;
const int kMaxDifficulty = 5;

class GameInfo {
  const GameInfo(this.code, this.title, this.instructions, this.icon);
  final String code;
  final String title;
  final String instructions;
  final String icon; // name resolved to an IconData by the UI
}

const List<GameInfo> kGameInfos = <GameInfo>[
  GameInfo(GameCodes.memoryMatching, 'Memory Matching',
      'Turn over two cards at a time. Find the cards that match. Take your time.', 'grid'),
  GameInfo(GameCodes.pictureRecognition, 'Picture Recognition',
      'Look at the picture. Choose the right name for it.', 'image'),
  GameInfo(GameCodes.patternRecognition, 'Pattern Recognition',
      'Look at the shapes in a row. Choose the shape that comes next.', 'pattern'),
  GameInfo(GameCodes.wordAssociation, 'Word Association',
      'Choose the word that goes best with the word shown.', 'words'),
  GameInfo(GameCodes.numberSequence, 'Number Sequence',
      'Look at the numbers. Choose the number that comes next.', 'numbers'),
  GameInfo(GameCodes.attentionTraining, 'Attention Training',
      'Shapes appear one by one. Tap the screen only when you see the star.', 'attention'),
  GameInfo(GameCodes.orientation, 'Today and Around Me',
      'Questions about today and the things around you.', 'orientation'),
];

GameInfo gameInfo(String code) => kGameInfos.firstWhere((GameInfo g) => g.code == code);

class GameResultData {
  const GameResultData({
    required this.score,
    required this.accuracy,
    required this.avgResponseMs,
    required this.errorCount,
    required this.completed,
    this.metrics = const <String, dynamic>{},
  });

  final int score;
  final double accuracy; // 0..1
  final double? avgResponseMs;
  final int errorCount;
  final bool completed;
  final Map<String, dynamic> metrics;

  /// Matches the backend `ResultIn` schema.
  Map<String, dynamic> toJson(DateTime endedAt) => <String, dynamic>{
        'score': score,
        'accuracy': accuracy,
        'avg_response_ms': avgResponseMs,
        'error_count': errorCount,
        'completed': completed,
        'ended_at': endedAt.toUtc().toIso8601String(),
        'metrics': metrics,
      };
}

abstract class CognitiveGame {
  String get code;
  int get difficulty;
  bool get isComplete;
  GameResultData result({bool? completed});
}

double? meanOrNull(List<int> values) =>
    values.isEmpty ? null : values.reduce((int a, int b) => a + b) / values.length;

double clampAccuracy(double v) => v < 0 ? 0 : (v > 1 ? 1 : v);

/// One finished session, as read back from local storage.
class SessionOutcome {
  const SessionOutcome({
    required this.gameCode,
    required this.difficulty,
    required this.accuracy,
    required this.avgResponseMs,
    required this.completed,
    required this.errorCount,
    required this.startedAt,
    this.score = 0,
  });

  final String gameCode;
  final int difficulty;
  final double accuracy;
  final double? avgResponseMs;
  final bool completed;
  final int errorCount;
  final DateTime startedAt;
  final int score;

  factory SessionOutcome.fromRow(Map<String, Object?> r) => SessionOutcome(
        gameCode: r['game_code']! as String,
        difficulty: (r['difficulty']! as num).toInt(),
        accuracy: (r['accuracy'] as num?)?.toDouble() ?? 0,
        avgResponseMs: (r['avg_response_ms'] as num?)?.toDouble(),
        completed: r['completed'] == 1 || r['completed'] == true,
        errorCount: (r['error_count'] as num?)?.toInt() ?? 0,
        startedAt: DateTime.parse(r['started_at']! as String),
        score: (r['score'] as num?)?.toInt() ?? 0,
      );
}
