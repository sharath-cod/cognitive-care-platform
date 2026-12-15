import 'dart:math';

import 'attention.dart';
import 'game_types.dart';
import 'memory_match.dart';
import 'quiz.dart';

/// Creates the right game for a code. [timeMultiplier] comes from the adaptive engine.
CognitiveGame buildGame(
  String code, {
  required int difficulty,
  Random? random,
  DateTime Function()? now,
  double timeMultiplier = 1.0,
  OrientationContext? context,
}) {
  final int d = difficulty.clamp(kMinDifficulty, kMaxDifficulty);
  switch (code) {
    case GameCodes.memoryMatching:
      return MemoryMatchGame(difficulty: d, random: random);
    case GameCodes.pictureRecognition:
      return buildPictureRecognition(difficulty: d, random: random);
    case GameCodes.patternRecognition:
      return buildPatternRecognition(difficulty: d, random: random);
    case GameCodes.wordAssociation:
      return buildWordAssociation(difficulty: d, random: random);
    case GameCodes.numberSequence:
      return buildNumberSequence(difficulty: d, random: random);
    case GameCodes.attentionTraining:
      return AttentionGame(difficulty: d, random: random, timeMultiplier: timeMultiplier);
    case GameCodes.orientation:
      return buildOrientation(difficulty: d, random: random, now: now, context: context);
  }
  throw ArgumentError.value(code, 'code', 'Unknown game');
}
