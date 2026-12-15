import 'package:cognitive_care/games/engine/game_types.dart';
import 'package:cognitive_care/language/language_registry.dart';
import 'package:cognitive_care/language/pref_sync.dart';
import 'package:cognitive_care/language/strings.dart';
import 'package:cognitive_care/language/voice_commands.dart';
import 'package:cognitive_care/language/voice_replies.dart';
import 'package:flutter_test/flutter_test.dart';

VoiceIntent intent(String s) => parseVoiceCommand(s).intent;

void main() {
  group('language registry', () {
    test('has the required languages, with separate statuses', () {
      expect(kLanguages.map((LanguageInfo l) => l.code).toList(), equals(<String>['en', 'hi', 'as', 'mni', 'kha', 'brx', 'lus', 'grt', 'trp']));
      final LanguageInfo hi = languageByCode('hi')!;
      expect(hi.interface, Support.inProgress);
      expect(hi.stt, Support.planned);
      expect(hi.tts, Support.planned);
      expect(languageByCode('xx'), isNull);
    });

    test('nothing is claimed as tested, and anything tested must carry real evidence', () {
      for (final LanguageInfo l in kLanguages) {
        expect(l.interface == Support.tested || l.stt == Support.tested || l.tts == Support.tested, isFalse, reason: l.code);
        expect(l.speechRecognitionVerified, isFalse);
        expect(l.speechSynthesisVerified, isFalse);
      }
      // "tested" without evidence still does not count as verified
      const LanguageInfo sloppy = LanguageInfo(code: 'zz', name: 'Z', nativeName: 'Z', interface: Support.tested,
          stt: Support.tested, tts: Support.tested, sttLocale: 'zz', ttsLocale: 'zz');
      expect(sloppy.speechRecognitionVerified, isFalse);
      expect(sloppy.speechSynthesisVerified, isFalse);
    });

    test('registry-only languages are not usable for the interface', () {
      expect(languageByCode('en')!.interfaceUsable, isTrue);
      expect(languageByCode('hi')!.interfaceUsable, isTrue);
      expect(languageByCode('as')!.interfaceUsable, isFalse);
      expect(languageByCode('lus')!.interfaceUsable, isFalse);
    });

    test('JSON uses the backend shape', () {
      final Map<String, String> hi = languageRegistryJson().firstWhere((Map<String, String> m) => m['code'] == 'hi');
      expect(hi, equals(<String, String>{
        'code': 'hi', 'name': 'Hindi', 'interface_translation': 'in_progress',
        'speech_recognition': 'planned', 'speech_synthesis': 'planned',
      }));
    });
  });

  group('voice availability (honest gating)', () {
    test('untested speech is OFF by default', () {
      final VoiceAvailability v = voiceAvailability('en', experimentalOn: false);
      expect(v.canListen, isFalse);
      expect(v.canSpeak, isFalse);
      expect(v.reason, 'not_tested');
    });

    test('experimental mode switches it on but labels it experimental', () {
      final VoiceAvailability v = voiceAvailability('hi', experimentalOn: true);
      expect(v.canListen && v.canSpeak, isTrue);
      expect(v.experimental, isTrue);
      expect(v.reason, 'experimental');
    });

    test('languages without a platform locale or registry-only never get speech', () {
      expect(voiceAvailability('mni', experimentalOn: true).canListen, isFalse);
      expect(voiceAvailability('lus', experimentalOn: true).reason, 'unsupported');
      expect(voiceAvailability('xx', experimentalOn: true).reason, 'unsupported');
    });

    test('verified speech (with evidence) is offered normally and is not labelled experimental', () {
      const Evidence ev = Evidence(testedOn: '2027-01-15', device: 'Pixel 7', tester: 'Native speaker', examples: 25);
      const LanguageInfo verified = LanguageInfo(code: 'hi', name: 'Hindi', nativeName: 'hi', interface: Support.tested,
          stt: Support.tested, tts: Support.tested, sttLocale: 'hi-IN', ttsLocale: 'hi-IN',
          interfaceEvidence: ev, sttEvidence: ev, ttsEvidence: ev);
      final VoiceAvailability v = voiceAvailability('hi', experimentalOn: false, languages: <LanguageInfo>[verified]);
      expect(v.canListen && v.canSpeak, isTrue);
      expect(v.experimental, isFalse);
      expect(v.reason, 'verified');
    });

    test('listening and speaking are judged separately', () {
      const Evidence ev = Evidence(testedOn: '2027-01-15', device: 'Pixel 7', tester: 'T', examples: 25);
      const LanguageInfo onlyTts = LanguageInfo(code: 'en', name: 'E', nativeName: 'E', interface: Support.inProgress,
          stt: Support.planned, tts: Support.tested, sttLocale: 'en-IN', ttsLocale: 'en-IN', ttsEvidence: ev);
      final VoiceAvailability v = voiceAvailability('en', experimentalOn: false, languages: <LanguageInfo>[onlyTts]);
      expect(v.canSpeak, isTrue);
      expect(v.canListen, isFalse);
    });
  });

  group('strings', () {
    final Set<String> en = kStrings['en']!.keys.toSet();
    final Set<String> hi = kStrings['hi']!.keys.toSet();

    test('Hindi has exactly the same keys as English', () {
      expect(hi.difference(en), isEmpty, reason: 'extra Hindi keys');
      expect(en.difference(hi), isEmpty, reason: 'missing Hindi keys');
    });

    test('placeholders match between languages', () {
      for (final String k in en) {
        expect(placeholdersOf(kStrings['hi']![k]!), equals(placeholdersOf(kStrings['en']![k]!)), reason: k);
      }
    });

    test('no empty strings; Hindi text is written in Devanagari', () {
      final RegExp deva = RegExp(r'[\u0900-\u097F]');
      for (final String k in en) {
        expect(kStrings['en']![k]!.trim(), isNotEmpty);
        expect(kStrings['hi']![k]!.trim(), isNotEmpty);
        final String hiText = kStrings['hi']![k]!.replaceAll(RegExp(r'\{\w+\}'), '');
        expect(deva.hasMatch(hiText), isTrue, reason: 'Hindi string for $k has no Devanagari');
      }
    });

    test('every game and every emergency screen text has a Hindi version', () {
      for (final String code in GameCodes.all) {
        expect(kStrings['hi']!.containsKey('game.$code.title'), isTrue, reason: code);
      }
      for (final String k in en.where((String k) => k.startsWith('emergency.'))) {
        expect(hi.contains(k), isTrue);
      }
    });

    test('translate: lookup, fallback and arguments', () {
      expect(translate('hi', 'nav.home'), '\u0939\u094B\u092E');
      expect(translate('en', 'nav.home'), 'Home');
      expect(translate('as', 'nav.home'), 'Home'); // no Assamese yet: falls back to English
      expect(translate('hi', 'no.such.key'), 'no.such.key'); // a gap is visible, not blank
      expect(translate('en', 'pin.hello', args: <String, String>{'name': 'Asha'}), 'Hello Asha');
      expect(translate('hi', 'emergency.if_danger', args: <String, String>{'number': '112'}), contains('112'));
      expect(translate('en', 'pin.hello'), 'Hello {name}'); // a missing argument stays visible
    });
  });

  group('voice commands - English', () {
    test('navigation', () {
      expect(intent('go home'), VoiceIntent.goHome);
      expect(intent('Games please'), VoiceIntent.openGames);
      expect(intent('play a game'), VoiceIntent.openGames);
      expect(intent("let's play"), VoiceIntent.openGames);
      expect(intent('my memories'), VoiceIntent.openMemories);
      expect(intent('show my progress'), VoiceIntent.openProgress);
      expect(intent('open settings'), VoiceIntent.openSettings);
      expect(intent('reminders'), VoiceIntent.openReminders);
      expect(intent('show my reminders'), VoiceIntent.openReminders);
    });

    test('longer phrases beat shorter ones', () {
      expect(intent('read my reminders'), VoiceIntent.readReminders);
      expect(intent('what do I have today'), VoiceIntent.readReminders);
    });

    test('specific games', () {
      expect(parseVoiceCommand('play the memory game').gameCode, GameCodes.memoryMatching);
      expect(parseVoiceCommand('play the memory game').intent, VoiceIntent.playGame);
      expect(parseVoiceCommand('numbers').gameCode, GameCodes.numberSequence);
      expect(parseVoiceCommand('play pattern').gameCode, GameCodes.patternRecognition);
      expect(parseVoiceCommand('word game').gameCode, GameCodes.wordAssociation);
      expect(parseVoiceCommand('attention game').gameCode, GameCodes.attentionTraining);
      expect(parseVoiceCommand('pictures').gameCode, GameCodes.pictureRecognition);
      expect(intent('play memory game and number game'), VoiceIntent.unknown); // two different games: unclear
    });

    test('date and stop', () {
      expect(intent('What day is it?'), VoiceIntent.whatDay);
      expect(intent("what's today's date"), VoiceIntent.whatDay);
      expect(intent('stop'), VoiceIntent.cancel);
      expect(intent('never mind'), VoiceIntent.cancel);
      expect(intent('say again'), VoiceIntent.repeat);
    });

    test('help phrases', () {
      for (final String s in <String>['help', 'I need help!', 'help me', 'emergency', 'I am lost', 'I fell']) {
        expect(intent(s), VoiceIntent.needHelp, reason: s);
      }
      expect(intent('call my caregiver'), VoiceIntent.callCaregiver);
    });

    test('unclear or empty input is unknown', () {
      for (final String s in <String>['', '   ', 'blah blah', 'banana', '???']) {
        expect(intent(s), VoiceIntent.unknown, reason: s);
      }
      expect(parseVoiceCommand('').understood, isFalse);
    });
  });

  group('voice commands - Hindi', () {
    test('Devanagari', () {
      expect(intent('\u092E\u0941\u091D\u0947 \u092E\u0926\u0926 \u091A\u093E\u0939\u093F\u090F'), VoiceIntent.needHelp);
      expect(intent('\u092E\u0926\u0926'), VoiceIntent.needHelp);
      expect(intent('\u092C\u091A\u093E\u0913'), VoiceIntent.needHelp);
      expect(intent('\u0916\u0947\u0932'), VoiceIntent.openGames);
      expect(intent('\u0906\u091C \u0915\u094C\u0928 \u0938\u093E \u0926\u093F\u0928 \u0939\u0948'), VoiceIntent.whatDay);
      expect(intent('\u0906\u091C \u0915\u0940 \u0924\u093E\u0930\u0940\u0916 \u092C\u0924\u093E\u0913'), VoiceIntent.whatDay);
      expect(intent('\u0930\u093F\u092E\u093E\u0907\u0902\u0921\u0930 \u0938\u0941\u0928\u093E\u0913'), VoiceIntent.readReminders);
      expect(intent('\u092E\u0947\u0930\u0940 \u092F\u093E\u0926\u0947\u0902'), VoiceIntent.openMemories);
      expect(intent('\u0938\u0947\u091F\u093F\u0902\u0917\u094D\u0938'), VoiceIntent.openSettings); // keeps combining marks
      expect(intent('\u0930\u0941\u0915\u094B'), VoiceIntent.cancel);
    });

    test('specific games in Hindi', () {
      expect(parseVoiceCommand('\u0938\u0902\u0916\u094D\u092F\u093E \u0935\u093E\u0932\u093E \u0916\u0947\u0932').gameCode, GameCodes.numberSequence);
      expect(parseVoiceCommand('\u092F\u093E\u0926\u0926\u093E\u0936\u094D\u0924 \u0915\u093E \u0916\u0947\u0932').gameCode, GameCodes.memoryMatching);
    });

    test('romanised Hindi (what recognisers often return)', () {
      expect(intent('madad'), VoiceIntent.needHelp);
      expect(intent('mujhe madad chahiye'), VoiceIntent.needHelp);
      expect(intent('bachao'), VoiceIntent.needHelp);
      expect(intent('khel'), VoiceIntent.openGames);
    });
  });

  group('voice safety', () {
    test('negated help is never acted on', () {
      for (final String s in <String>[
        "I don't need help", 'I do not need help', 'no help', 'not an emergency', "don't call for help",
        '\u092E\u0941\u091D\u0947 \u092E\u0926\u0926 \u0928\u0939\u0940\u0902 \u091A\u093E\u0939\u093F\u090F',
        '\u092E\u0926\u0926 \u092E\u0924 \u092C\u0941\u0932\u093E\u0913', 'mujhe madad nahi chahiye',
      ]) {
        expect(intent(s), VoiceIntent.unknown, reason: s);
      }
    });

    test('similar words do not trigger help', () {
      for (final String s in <String>['that was helpful', 'helping hand', 'helicopter', 'I like the home garden']) {
        expect(intent(s) == VoiceIntent.needHelp, isFalse, reason: s);
      }
    });

    test('two different actions at the same strength are unclear, not guessed', () {
      expect(intent('call my caregiver I need help'), VoiceIntent.unknown);
    });

    test('stop still works even with a negation word', () {
      expect(intent('no stop'), VoiceIntent.cancel);
    });

    test('the emergency reply tells the user a confirmation follows (it never sends by itself)', () {
      expect(replyFor(const VoiceCommand(VoiceIntent.needHelp), 'en').toLowerCase(), contains('confirm'));
      expect(replyFor(const VoiceCommand(VoiceIntent.needHelp), 'hi'), isNotEmpty);
    });
  });

  group('spoken text', () {
    test('dates in both languages', () {
      final DateTime d = DateTime(2026, 12, 3);
      expect(speakDate(d, 'en'), 'Thursday, 3 December 2026');
      expect(speakDate(d, 'hi'), '\u0917\u0941\u0930\u0941\u0935\u093E\u0930, 3 \u0926\u093F\u0938\u0902\u092C\u0930 2026');
      expect(speakDate(DateTime(2026, 12, 7), 'en'), startsWith('Monday'));
      expect(speakDate(DateTime(2026, 12, 6), 'hi'), startsWith('\u0930\u0935\u093F\u0935\u093E\u0930'));
    });

    test('times', () {
      expect(speakTime(DateTime(2026, 1, 1, 8, 0), 'en'), '8:00 AM');
      expect(speakTime(DateTime(2026, 1, 1, 13, 5), 'en'), '1:05 PM');
      expect(speakTime(DateTime(2026, 1, 1, 0, 30), 'en'), '12:30 AM');
      expect(speakTime(DateTime(2026, 1, 1, 12, 0), 'en'), '12:00 PM');
      expect(speakTime(DateTime(2026, 1, 1, 8, 0), 'hi'), '\u0938\u0941\u092C\u0939 8:00 \u092C\u091C\u0947');
      expect(speakTime(DateTime(2026, 1, 1, 13, 5), 'hi'), '\u0926\u094B\u092A\u0939\u0930 1:05 \u092C\u091C\u0947');
      expect(speakTime(DateTime(2026, 1, 1, 18, 0), 'hi'), '\u0936\u093E\u092E 6:00 \u092C\u091C\u0947');
      expect(speakTime(DateTime(2026, 1, 1, 22, 0), 'hi'), '\u0930\u093E\u0924 10:00 \u092C\u091C\u0947');
    });

    test('reading reminders aloud', () {
      expect(speakReminders(<(String, DateTime)>[], 'en'), 'No reminders for today.');
      expect(speakReminders(<(String, DateTime)>[('Tablet', DateTime(2026, 12, 3, 8, 0))], 'en'),
          'You have 1 reminder today. At 8:00 AM, Tablet.');
      expect(
          speakReminders(<(String, DateTime)>[('Tablet', DateTime(2026, 12, 3, 8)), ('Lunch', DateTime(2026, 12, 3, 13))], 'en'),
          'You have 2 reminders today. At 8:00 AM, Tablet. At 1:00 PM, Lunch.');
      final String hi = speakReminders(<(String, DateTime)>[('Tablet', DateTime(2026, 12, 3, 8))], 'hi');
      expect(hi, contains('1'));
      expect(hi, contains('\u0938\u0941\u092C\u0939 8:00 \u092C\u091C\u0947'));
    });

    test('replies exist in both languages for every understood action', () {
      for (final VoiceIntent i in VoiceIntent.values) {
        for (final String lang in <String>['en', 'hi']) {
          final String r = replyFor(VoiceCommand(i), lang, gameTitle: 'X', now: DateTime(2026, 12, 3));
          expect(r.trim(), isNotEmpty);
          expect(r.contains('voice.'), isFalse, reason: 'untranslated key in $lang for $i');
        }
      }
      expect(replyFor(const VoiceCommand(VoiceIntent.playGame), 'en', gameTitle: 'Memory Matching'), 'Starting Memory Matching.');
      expect(replyFor(const VoiceCommand(VoiceIntent.whatDay), 'en', now: DateTime(2026, 12, 3)), 'Thursday, 3 December 2026');
    });
  });

  group('preference sync rule', () {
    final DateTime t0 = DateTime.utc(2026, 12, 1, 10);
    test('a waiting local change is never overwritten', () {
      expect(shouldApplyRemotePreference(localUpdatedAt: t0, remoteUpdatedAt: t0.add(const Duration(days: 1)), hasPendingLocalChange: true), isFalse);
    });
    test('newer server value wins, older does not', () {
      expect(shouldApplyRemotePreference(localUpdatedAt: t0, remoteUpdatedAt: t0.add(const Duration(minutes: 1)), hasPendingLocalChange: false), isTrue);
      expect(shouldApplyRemotePreference(localUpdatedAt: t0, remoteUpdatedAt: t0.subtract(const Duration(minutes: 1)), hasPendingLocalChange: false), isFalse);
      expect(shouldApplyRemotePreference(localUpdatedAt: t0, remoteUpdatedAt: t0, hasPendingLocalChange: false), isFalse);
    });
    test('a phone with no local value takes the server value', () {
      expect(shouldApplyRemotePreference(localUpdatedAt: null, remoteUpdatedAt: t0, hasPendingLocalChange: false), isTrue);
    });
  });
}
