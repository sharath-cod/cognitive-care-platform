import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/patient_session.dart';
import '../data/sync_status.dart';
import '../games/engine/game_types.dart';
import '../games/suggestion.dart';
import '../games/ui/game_intro_screen.dart';
import '../language/language_registry.dart';
import '../language/platform_speech.dart';
import '../language/tr.dart';
import '../language/voice_commands.dart';
import '../language/voice_replies.dart';
import '../reminders/reminder_scheduler.dart';
import '../settings/settings_controller.dart';
import 'emergency_screen.dart';
import 'reminders_screen.dart';
import 'session_route.dart';
import 'sync_banner.dart';
import 'voice_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.goTo});
  final void Function(int index) goTo;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Future<List<(ReminderItem, DateTime)>>? _reminders;
  int _loadedRevision = -1;

  String _greeting(BuildContext context, String name) {
    final int h = DateTime.now().hour;
    final String key = h < 12 ? 'home.greeting_morning' : (h < 17 ? 'home.greeting_afternoon' : 'home.greeting_evening');
    return context.tr(key, args: <String, String>{'name': name});
  }

  Future<void> _readAloud() async {
    final PatientSession session = context.read<PatientSession>();
    final SettingsController settings = context.read<SettingsController>();
    final String lang = settings.language;
    final VoiceAvailability avail = voiceAvailability(lang, experimentalOn: settings.voiceExperimental);
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    final String notReady = context.tr('voice.not_ready');
    if (!avail.canSpeak) {
      messenger.showSnackBar(SnackBar(content: Text(notReady)));
      return;
    }
    final List<(ReminderItem, DateTime)> today = todaysOccurrences(await session.reminders.items(), DateTime.now());
    final String text = speakReminders(<(String, DateTime)>[for (final (ReminderItem r, DateTime at) in today) (r.title, at)], lang);
    final bool ok = await PlatformSpeech.instance.speak(text, languageByCode(lang)?.ttsLocale ?? 'en-IN');
    if (!ok) messenger.showSnackBar(SnackBar(content: Text(notReady)));
  }

  Future<void> _talk() async {
    final VoiceCommand? cmd = await pushSession<VoiceCommand?>(context, (BuildContext _) => const VoiceScreen());
    if (cmd == null || !mounted) return;
    switch (cmd.intent) {
      case VoiceIntent.goHome:
        widget.goTo(0);
      case VoiceIntent.openGames:
        widget.goTo(1);
      case VoiceIntent.openMemories:
        widget.goTo(2);
      case VoiceIntent.openProgress:
        widget.goTo(3);
      case VoiceIntent.openSettings:
        widget.goTo(4);
      case VoiceIntent.openReminders:
        await pushSession<void>(context, (BuildContext _) => const RemindersScreen());
      case VoiceIntent.playGame:
        final PatientSession s = context.read<PatientSession>();
        final GameInfo info = gameInfo(cmd.gameCode!);
        final GameSuggestion sug = await suggestFor(s.repo, info.code);
        if (!mounted) return;
        await pushSession<void>(context, (BuildContext _) => GameIntroScreen(info: info, suggestion: sug));
      case VoiceIntent.needHelp:
      case VoiceIntent.callCaregiver:
        // Opens the emergency screen. Its confirm step is still required: voice never sends an alert.
        await pushSession<void>(context, (BuildContext _) => const EmergencyScreen());
      case VoiceIntent.readReminders:
      case VoiceIntent.whatDay:
      case VoiceIntent.cancel:
      case VoiceIntent.repeat:
      case VoiceIntent.unknown:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final PatientSession session = context.read<PatientSession>();
    final SyncStatus status = context.watch<SyncStatus>();
    if (_reminders == null || _loadedRevision != status.revision) {
      _loadedRevision = status.revision;
      _reminders = session.reminders.items().then((List<ReminderItem> i) => todaysOccurrences(i, DateTime.now()));
    }
    return ListView(
      padding: const EdgeInsets.all(20),
      children: <Widget>[
        Text(_greeting(context, session.patientName), style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 16),
        SizedBox(
          height: 72,
          child: FilledButton.icon(
            key: const Key('open-emergency'),
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            onPressed: () => pushSession<void>(context, (BuildContext _) => const EmergencyScreen()),
            icon: const Icon(Icons.warning_amber_rounded, size: 32),
            label: Text(context.tr('home.need_help')),
          ),
        ),
        const SizedBox(height: 16),
        const SyncBanner(),
        const SizedBox(height: 16),
        Text(context.tr('home.todays_reminders'), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        FutureBuilder<List<(ReminderItem, DateTime)>>(
          future: _reminders,
          builder: (BuildContext context, AsyncSnapshot<List<(ReminderItem, DateTime)>> snap) {
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final List<(ReminderItem, DateTime)> rows = snap.data!;
            if (rows.isEmpty) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(context.tr('home.no_reminders'), style: const TextStyle(fontSize: 18)),
              );
            }
            return Column(
              children: <Widget>[
                for (final (ReminderItem r, DateTime at) in rows)
                  Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.all(14),
                      leading: Icon(r.kind == 'medicine' ? Icons.medication : Icons.alarm, size: 36),
                      title: Text(r.title, style: const TextStyle(fontSize: 20)),
                      subtitle: Text(formatClock(at)),
                    ),
                  ),
              ],
            );
          },
        ),
        Row(
          children: <Widget>[
            Expanded(
              child: TextButton.icon(
                key: const Key('open-reminders'),
                onPressed: () => pushSession<void>(context, (BuildContext _) => const RemindersScreen()),
                icon: const Icon(Icons.list_alt),
                label: Text(context.tr('home.all_reminders')),
              ),
            ),
            Expanded(
              child: TextButton.icon(
                key: const Key('read-aloud'),
                onPressed: _readAloud,
                icon: const Icon(Icons.volume_up),
                label: Text(context.tr('home.read_aloud')),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: <Widget>[
            Expanded(child: _Tile(icon: Icons.extension, label: context.tr('home.play_game'), onTap: () => widget.goTo(1))),
            const SizedBox(width: 12),
            Expanded(child: _Tile(icon: Icons.photo_album, label: context.tr('home.my_memories'), onTap: () => widget.goTo(2))),
          ],
        ),
        const SizedBox(height: 12),
        _Tile(key: const Key('open-voice'), icon: Icons.record_voice_over, label: context.tr('home.talk'), onTap: _talk),
      ],
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile({super.key, required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: Theme.of(context).colorScheme.primaryContainer,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 8),
          child: Column(
            children: <Widget>[
              Icon(icon, size: 48),
              const SizedBox(height: 8),
              Text(label, textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      ),
    );
  }
}
