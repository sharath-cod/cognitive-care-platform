import 'strings.dart';
import 'voice_commands.dart';

const List<String> _enDays = <String>['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const List<String> _enMonths = <String>[
  'January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December',
];
const List<String> _hiDays = <String>[
  '\u0938\u094B\u092E\u0935\u093E\u0930', '\u092E\u0902\u0917\u0932\u0935\u093E\u0930', '\u092C\u0941\u0927\u0935\u093E\u0930',
  '\u0917\u0941\u0930\u0941\u0935\u093E\u0930', '\u0936\u0941\u0915\u094D\u0930\u0935\u093E\u0930', '\u0936\u0928\u093F\u0935\u093E\u0930',
  '\u0930\u0935\u093F\u0935\u093E\u0930',
];
const List<String> _hiMonths = <String>[
  '\u091C\u0928\u0935\u0930\u0940', '\u092B\u093C\u0930\u0935\u0930\u0940', '\u092E\u093E\u0930\u094D\u091A', '\u0905\u092A\u094D\u0930\u0948\u0932',
  '\u092E\u0908', '\u091C\u0942\u0928', '\u091C\u0941\u0932\u093E\u0908', '\u0905\u0917\u0938\u094D\u0924',
  '\u0938\u093F\u0924\u0902\u092C\u0930', '\u0905\u0915\u094D\u0924\u0942\u092C\u0930', '\u0928\u0935\u0902\u092C\u0930', '\u0926\u093F\u0938\u0902\u092C\u0930',
];

bool _hi(String lang) => lang == 'hi';

/// "Thursday, 3 December 2026" / "गुरुवार, 3 दिसंबर 2026"
String speakDate(DateTime d, String lang) => _hi(lang)
    ? '${_hiDays[d.weekday - 1]}, ${d.day} ${_hiMonths[d.month - 1]} ${d.year}'
    : '${_enDays[d.weekday - 1]}, ${d.day} ${_enMonths[d.month - 1]} ${d.year}';

String _hindiPartOfDay(int hour) {
  if (hour >= 5 && hour < 12) return '\u0938\u0941\u092C\u0939'; // सुबह
  if (hour >= 12 && hour < 16) return '\u0926\u094B\u092A\u0939\u0930'; // दोपहर
  if (hour >= 16 && hour < 20) return '\u0936\u093E\u092E'; // शाम
  return '\u0930\u093E\u0924'; // रात
}

String _two(int n) => n.toString().padLeft(2, '0');

/// Time as it should be spoken: "8:00 AM" / "सुबह 8:00 बजे".
String speakTime(DateTime t, String lang) {
  final int h12 = t.hour % 12 == 0 ? 12 : t.hour % 12;
  if (_hi(lang)) return '${_hindiPartOfDay(t.hour)} $h12:${_two(t.minute)} \u092C\u091C\u0947';
  return '$h12:${_two(t.minute)} ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// "You have 2 reminders today. At 8:00 AM, Tablet. At 1:00 PM, Lunch."
String speakReminders(List<(String, DateTime)> items, String lang) {
  if (items.isEmpty) return translate(lang, 'home.no_reminders');
  final StringBuffer b = StringBuffer();
  if (_hi(lang)) {
    b.write('\u0906\u091C \u0906\u092A\u0915\u0947 ${items.length} \u0930\u093F\u092E\u093E\u0907\u0902\u0921\u0930 \u0939\u0948\u0902\u0964 ');
    for (final (String title, DateTime at) in items) {
      b.write('${speakTime(at, lang)}, $title\u0964 ');
    }
  } else {
    b.write('You have ${items.length} reminder${items.length == 1 ? '' : 's'} today. ');
    for (final (String title, DateTime at) in items) {
      b.write('At ${speakTime(at, lang)}, $title. ');
    }
  }
  return b.toString().trim();
}

/// Short spoken/written confirmation of what the app is about to do.
String replyFor(VoiceCommand c, String lang, {String? gameTitle, DateTime? now}) {
  String t(String key, [Map<String, String> args = const <String, String>{}]) => translate(lang, key, args: args);
  switch (c.intent) {
    case VoiceIntent.goHome:
      return t('voice.going_home');
    case VoiceIntent.openGames:
      return t('voice.opening_games');
    case VoiceIntent.playGame:
      return t('voice.starting_game', <String, String>{'game': gameTitle ?? ''});
    case VoiceIntent.openMemories:
      return t('voice.opening_memories');
    case VoiceIntent.openProgress:
      return t('voice.opening_progress');
    case VoiceIntent.openSettings:
      return t('voice.opening_settings');
    case VoiceIntent.openReminders:
      return t('voice.opening_reminders');
    case VoiceIntent.readReminders:
      return t('voice.opening_reminders');
    case VoiceIntent.whatDay:
      return speakDate(now ?? DateTime.now(), lang);
    case VoiceIntent.needHelp:
      return t('voice.opening_help');
    case VoiceIntent.callCaregiver:
      return t('voice.opening_calls');
    case VoiceIntent.cancel:
      return t('voice.stopped');
    case VoiceIntent.repeat:
      return t('voice.stopped');
    case VoiceIntent.unknown:
      return t('voice.not_understood');
  }
}
