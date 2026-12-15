import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/patient_session.dart';
import '../language/language_registry.dart';
import '../language/platform_speech.dart';
import '../language/strings.dart';
import '../language/tr.dart';
import '../language/voice_commands.dart';
import '../language/voice_replies.dart';
import '../reminders/reminder_scheduler.dart';
import '../settings/settings_controller.dart';

const Set<VoiceIntent> _staysOnScreen = <VoiceIntent>{
  VoiceIntent.whatDay,
  VoiceIntent.readReminders,
  VoiceIntent.cancel,
  VoiceIntent.repeat,
  VoiceIntent.unknown,
};

/// "Talk to me". Typing always works. Listening/speaking is offered ONLY as allowed by `voiceAvailability`:
/// verified speech normally, unverified speech only in experimental mode (and labelled as such).
/// Returns the understood command to the caller (Home), which performs the navigation. A help request only
/// OPENS the emergency screen: the confirm step there is still required.
class VoiceScreen extends StatefulWidget {
  const VoiceScreen({super.key});

  @override
  State<VoiceScreen> createState() => _VoiceScreenState();
}

class _VoiceScreenState extends State<VoiceScreen> {
  final TextEditingController _text = TextEditingController();
  String? _heard;
  String? _reply;
  bool _listening = false;
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    PlatformSpeech.instance.stopSpeaking();
    PlatformSpeech.instance.stopListening();
    super.dispose();
  }

  Future<void> _run(String input) async {
    final SettingsController settings = context.read<SettingsController>();
    final PatientSession session = context.read<PatientSession>();
    final String lang = settings.language;
    final VoiceAvailability avail = voiceAvailability(lang, experimentalOn: settings.voiceExperimental);
    final NavigatorState nav = Navigator.of(context);

    final VoiceCommand cmd = parseVoiceCommand(input);
    final String? title = cmd.gameCode == null ? null : translate(lang, 'game.${cmd.gameCode}.title');
    String reply = replyFor(cmd, lang, gameTitle: title);
    if (cmd.intent == VoiceIntent.readReminders) {
      final List<(ReminderItem, DateTime)> today = todaysOccurrences(await session.reminders.items(), DateTime.now());
      reply = speakReminders(<(String, DateTime)>[for (final (ReminderItem r, DateTime at) in today) (r.title, at)], lang);
    }
    if (!mounted) return;
    setState(() {
      _reply = reply;
      _error = null;
    });
    if (avail.canSpeak) {
      final String locale = languageByCode(lang)?.ttsLocale ?? 'en-IN';
      final bool ok = await PlatformSpeech.instance.speak(reply, locale);
      if (!ok && mounted) setState(() => _error = context.tr('voice.not_ready'));
    }
    if (cmd.intent == VoiceIntent.repeat && _reply != null) return;
    if (!_staysOnScreen.contains(cmd.intent)) nav.pop(cmd);
  }

  Future<void> _listen(String lang) async {
    final String locale = languageByCode(lang)?.sttLocale ?? 'en-IN';
    setState(() {
      _listening = true;
      _heard = null;
      _error = null;
    });
    final bool started = await PlatformSpeech.instance.listen(locale, (String text, bool isFinal) {
      if (!mounted) return;
      setState(() => _heard = text);
      if (isFinal) {
        setState(() => _listening = false);
        if (text.trim().isNotEmpty) _run(text);
      }
    });
    if (!started && mounted) {
      setState(() {
        _listening = false;
        _error = context.tr('voice.not_ready');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final SettingsController settings = context.watch<SettingsController>();
    final String lang = settings.language;
    final VoiceAvailability avail = voiceAvailability(lang, experimentalOn: settings.voiceExperimental);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('voice.title'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: <Widget>[
            if (!avail.canListen && !avail.canSpeak)
              Card(color: Theme.of(context).colorScheme.secondaryContainer, child: Padding(padding: const EdgeInsets.all(14), child: Text(context.tr('voice.not_ready'), style: const TextStyle(fontSize: 18))))
            else if (avail.experimental)
              Card(color: Theme.of(context).colorScheme.tertiaryContainer, child: Padding(padding: const EdgeInsets.all(14), child: Text(context.tr('voice.experimental'), style: const TextStyle(fontSize: 18)))),
            const SizedBox(height: 12),
            Text(context.tr('voice.examples'), style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 16),
            if (avail.canListen)
              SizedBox(
                height: 88,
                child: FilledButton.icon(
                  key: const Key('voice-listen'),
                  onPressed: _listening ? null : () => _listen(lang),
                  icon: Icon(_listening ? Icons.hearing : Icons.mic, size: 36),
                  label: Text(_listening ? context.tr('voice.listening') : context.tr('voice.tap_to_speak')),
                ),
              ),
            if (_heard != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text('\u201C$_heard\u201D', style: Theme.of(context).textTheme.titleLarge)),
            const SizedBox(height: 16),
            TextField(
              key: const Key('voice-text'),
              controller: _text,
              decoration: InputDecoration(labelText: context.tr('voice.type_hint')),
              textInputAction: TextInputAction.go,
              onSubmitted: (String v) {
                if (v.trim().isNotEmpty) _run(v);
              },
            ),
            const SizedBox(height: 12),
            OutlinedButton(
              key: const Key('voice-go'),
              onPressed: () {
                if (_text.text.trim().isNotEmpty) _run(_text.text);
              },
              child: Text(context.tr('voice.go')),
            ),
            if (_reply != null) Padding(padding: const EdgeInsets.only(top: 20), child: Text(_reply!, key: const Key('voice-reply'), style: Theme.of(context).textTheme.headlineSmall)),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 18))),
          ],
        ),
      ),
    );
  }
}
