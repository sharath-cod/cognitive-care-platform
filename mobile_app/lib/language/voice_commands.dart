import '../games/engine/game_types.dart';

/// Turns a typed or transcribed sentence into an action. Pure Dart, no audio.
///
/// Safety rules:
///  * The emergency intent only OPENS the emergency screen. The two-step confirm there is still required,
///    so a mis-heard word can never send an alert by itself.
///  * Sentences with a negation ("I do not need help") are never acted on; the app asks again.
///  * If two different actions match equally well the sentence is treated as unclear.
///  * Speech recognisers often return Hindi in Latin letters ("madad"), so both scripts are understood.
enum VoiceIntent {
  goHome,
  openGames,
  playGame,
  openMemories,
  openProgress,
  openSettings,
  openReminders,
  readReminders,
  whatDay,
  needHelp,
  callCaregiver,
  cancel,
  repeat,
  unknown,
}

class VoiceCommand {
  const VoiceCommand(this.intent, {this.gameCode, this.matched = '', this.score = 0});
  final VoiceIntent intent;
  final String? gameCode;
  final String matched;
  final int score;
  bool get understood => intent != VoiceIntent.unknown;
}

class _Rule {
  const _Rule(this.intent, this.phrases, {this.gameCode});
  final VoiceIntent intent;
  final List<String> phrases;
  final String? gameCode;
}

const List<_Rule> _rules = <_Rule>[
  _Rule(VoiceIntent.needHelp, <String>[
    'help', 'help me', 'i need help', 'need help', 'emergency', 'call for help', 'i am lost', 'i am in danger', 'i fell',
    'मदद', 'मुझे मदद चाहिए', 'बचाओ', 'आपातकाल', 'मैं खो गया', 'मैं खो गई', 'मैं गिर गया', 'मैं गिर गई',
    'madad', 'mujhe madad chahiye', 'bachao',
  ]),
  _Rule(VoiceIntent.callCaregiver, <String>[
    'call my caregiver', 'call caregiver', 'phone my caregiver', 'call my family', 'call my son', 'call my daughter',
    'देखभालकर्ता को फोन करो', 'देखभालकर्ता को कॉल करो', 'परिवार को फोन करो', 'परिवार को कॉल करो',
  ]),
  _Rule(VoiceIntent.readReminders, <String>[
    'read my reminders', 'read reminders', 'what are my reminders', 'what do i have today', 'tell me my reminders',
    'मेरे रिमाइंडर सुनाओ', 'रिमाइंडर सुनाओ', 'रिमाइंडर पढ़ो', 'आज क्या करना है', 'mere reminder sunao',
  ]),
  _Rule(VoiceIntent.openReminders, <String>[
    'reminders', 'my reminders', 'show reminders', 'medicine', 'my medicine',
    'रिमाइंडर', 'याद दिलाना', 'दवा', 'reminder',
  ]),
  _Rule(VoiceIntent.whatDay, <String>[
    'what day is it', 'what day is today', 'what is the date', 'what is today', 'what is todays date', "what is today's date",
    'today\'s date', 'what date is it',
    'आज कौन सा दिन है', 'आज की तारीख', 'आज क्या तारीख है', 'आज कौन सी तारीख है', 'aaj kaun sa din hai',
  ]),
  _Rule(VoiceIntent.goHome, <String>[
    'home', 'go home', 'go to home', 'main screen', 'होम', 'मुख्य पृष्ठ', 'वापस जाओ', 'ghar',
  ]),
  _Rule(VoiceIntent.openGames, <String>[
    'games', 'game', 'play', 'play a game', 'lets play', "let's play", 'खेल', 'गेम', 'खेलें', 'खेलो', 'khel',
  ]),
  _Rule(VoiceIntent.openMemories, <String>[
    'memories', 'my memories', 'photos', 'family', 'my family', 'यादें', 'मेरी यादें', 'तस्वीरें', 'परिवार', 'yaadein',
  ]),
  _Rule(VoiceIntent.openProgress, <String>[
    'progress', 'my progress', 'how am i doing', 'प्रगति', 'मेरी प्रगति',
  ]),
  _Rule(VoiceIntent.openSettings, <String>[
    'settings', 'change language', 'language', 'सेटिंग', 'सेटिंग्स', 'भाषा बदलो', 'भाषा',
  ]),
  _Rule(VoiceIntent.cancel, <String>[
    'stop', 'cancel', 'never mind', 'nevermind', 'quiet', 'रुको', 'रुकिए', 'बंद करो', 'छोड़ो', 'ruko',
  ]),
  _Rule(VoiceIntent.repeat, <String>[
    'repeat', 'say again', 'say that again', 'again', 'फिर से बोलो', 'दोबारा', 'फिर से कहो',
  ]),
  // Specific games ("play the memory game"). Longer phrases win over plain "play"/"games".
  _Rule(VoiceIntent.playGame, <String>['memory game', 'memory matching', 'matching game', 'matching', 'cards', 'याददाश्त का खेल', 'याददाश्त'],
      gameCode: GameCodes.memoryMatching),
  _Rule(VoiceIntent.playGame, <String>['picture game', 'picture recognition', 'pictures', 'चित्र', 'तस्वीर पहचान', 'चित्र पहचान'],
      gameCode: GameCodes.pictureRecognition),
  _Rule(VoiceIntent.playGame, <String>['pattern game', 'pattern', 'patterns', 'shapes', 'पैटर्न'],
      gameCode: GameCodes.patternRecognition),
  _Rule(VoiceIntent.playGame, <String>['word game', 'word association', 'words', 'शब्द'],
      gameCode: GameCodes.wordAssociation),
  _Rule(VoiceIntent.playGame, <String>['number game', 'number sequence', 'numbers', 'संख्या', 'नंबर'],
      gameCode: GameCodes.numberSequence),
  _Rule(VoiceIntent.playGame, <String>['attention game', 'attention', 'star game', 'ध्यान'],
      gameCode: GameCodes.attentionTraining),
];

const Set<String> _negations = <String>{'not', "don't", 'dont', 'no', "didn't", "doesn't", 'नहीं', 'मत', 'ना', 'nahi', 'mat'};

final RegExp _strip = RegExp(r"[^\p{L}\p{M}\p{N}' ]", unicode: true);

List<String> _tokens(String s) => s
    .toLowerCase()
    .replaceAll('\u2019', "'")
    .replaceAll(_strip, ' ')
    .split(RegExp(r'\s+'))
    .where((String t) => t.isNotEmpty)
    .toList();

bool _containsRun(List<String> tokens, List<String> phrase) {
  if (phrase.isEmpty || phrase.length > tokens.length) return false;
  for (int i = 0; i + phrase.length <= tokens.length; i++) {
    bool ok = true;
    for (int j = 0; j < phrase.length; j++) {
      if (tokens[i + j] != phrase[j]) {
        ok = false;
        break;
      }
    }
    if (ok) return true;
  }
  return false;
}

VoiceCommand parseVoiceCommand(String transcript) {
  final List<String> tokens = _tokens(transcript);
  if (tokens.isEmpty) return const VoiceCommand(VoiceIntent.unknown);

  // best score per (intent, game)
  final Map<String, VoiceCommand> best = <String, VoiceCommand>{};
  for (final _Rule rule in _rules) {
    for (final String phrase in rule.phrases) {
      final List<String> pt = _tokens(phrase);
      if (_containsRun(tokens, pt)) {
        final String key = '${rule.intent.name}:${rule.gameCode ?? ''}';
        final VoiceCommand c = VoiceCommand(rule.intent, gameCode: rule.gameCode, matched: phrase, score: pt.length);
        if (best[key] == null || best[key]!.score < c.score) best[key] = c;
      }
    }
  }
  if (best.isEmpty) return const VoiceCommand(VoiceIntent.unknown);

  final List<VoiceCommand> found = best.values.toList()..sort((VoiceCommand a, VoiceCommand b) => b.score.compareTo(a.score));

  // "play" + a specific game beats plain "play" / "games"
  VoiceCommand top = found.first;
  final Iterable<VoiceCommand> specific = found.where((VoiceCommand c) => c.intent == VoiceIntent.playGame);
  if (specific.isNotEmpty && found.every((VoiceCommand c) => c.intent == VoiceIntent.playGame || c.intent == VoiceIntent.openGames)) {
    final List<VoiceCommand> games = specific.toList();
    if (games.map((VoiceCommand c) => c.gameCode).toSet().length > 1) return const VoiceCommand(VoiceIntent.unknown);
    top = games.first;
  }

  // A negation anywhere cancels the command, except for an explicit stop/cancel.
  if (top.intent != VoiceIntent.cancel && tokens.any(_negations.contains)) {
    return const VoiceCommand(VoiceIntent.unknown);
  }

  // Ambiguity: a different action tied for the top score.
  final List<VoiceCommand> tied = found.where((VoiceCommand c) => c.score == top.score).toList();
  final bool sameAction = tied.every((VoiceCommand c) => c.intent == top.intent && c.gameCode == top.gameCode);
  if (!sameAction && !(top.intent == VoiceIntent.playGame)) return const VoiceCommand(VoiceIntent.unknown);
  return top;
}
