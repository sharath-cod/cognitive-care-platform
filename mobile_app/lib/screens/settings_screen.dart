import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_controller.dart';
import '../data/patient_session.dart';
import '../data/sync_status.dart';
import '../language/language_registry.dart';
import '../language/tr.dart';
import '../settings/settings_controller.dart';
import 'consent_screen.dart';
import 'session_route.dart';
import 'sync_banner.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  /// Display/language preferences are shared with the caregiver through the sync queue.
  Future<void> _share(PatientSession session, SettingsController s) => session.repo.queueLanguagePreference(
        session.patientId,
        language: s.language,
        fontScale: s.fontScale,
        highContrast: s.highContrast,
      );

  String _statusLabel(BuildContext context, Support s) => context.tr('status.${supportName(s)}');

  @override
  Widget build(BuildContext context) {
    final SettingsController settings = context.watch<SettingsController>();
    final SyncStatus status = context.watch<SyncStatus>();
    final PatientSession session = context.read<PatientSession>();
    final AuthController auth = context.read<AuthController>();
    final LanguageInfo? lang = languageByCode(settings.language);

    return ListView(
      padding: const EdgeInsets.all(20),
      children: <Widget>[
        Text(context.tr('settings.title'), style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 16),
        Text(context.tr('settings.text_size'), style: Theme.of(context).textTheme.titleLarge),
        Slider(
          value: settings.fontScale,
          min: 0.8,
          max: 2.0,
          divisions: 12,
          label: '${(settings.fontScale * 100).round()}%',
          onChanged: settings.setFontScale,
          onChangeEnd: (_) => _share(session, settings),
        ),
        SwitchListTile(
          title: Text(context.tr('settings.high_contrast')),
          subtitle: Text(context.tr('settings.high_contrast_sub')),
          value: settings.highContrast,
          onChanged: (bool v) async {
            await settings.setHighContrast(v);
            await _share(session, settings);
          },
        ),
        ListTile(
          title: Text(context.tr('settings.language')),
          subtitle: Text(context.tr('settings.language_note')),
          trailing: DropdownButton<String>(
            key: const Key('language-dropdown'),
            value: settings.language,
            items: <DropdownMenuItem<String>>[
              for (final LanguageInfo l in kLanguages.where((LanguageInfo l) => l.interfaceUsable))
                DropdownMenuItem<String>(value: l.code, child: Text(l.nativeName)),
            ],
            onChanged: (String? v) async {
              if (v == null) return;
              await settings.setLanguage(v);
              await _share(session, settings);
            },
          ),
        ),
        if (lang != null)
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(context.tr('settings.language_status'), style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text('${context.tr('status.interface')}: ${_statusLabel(context, lang.interface)}'),
                  Text('${context.tr('status.listening')}: ${_statusLabel(context, lang.stt)}'),
                  Text('${context.tr('status.speaking')}: ${_statusLabel(context, lang.tts)}'),
                ],
              ),
            ),
          ),
        SwitchListTile(
          key: const Key('voice-experimental'),
          title: Text(context.tr('settings.voice')),
          subtitle: Text(context.tr('settings.voice_sub')),
          value: settings.voiceExperimental,
          onChanged: settings.setVoiceExperimental,
        ),
        const Divider(),
        Text(context.tr('settings.sync'), style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        const SyncBanner(),
        if (status.conflicts > 0 || status.rejected > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '${status.conflicts} change(s) replaced by a newer server version, '
              '${status.rejected} change(s) refused by the server (kept on this phone).',
            ),
          ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: status.state == SyncState.syncing ? null : session.sync.syncNow,
          icon: const Icon(Icons.sync),
          label: Text(context.tr('settings.sync_now')),
        ),
        const Divider(height: 32),
        Text(context.tr('settings.privacy'), style: Theme.of(context).textTheme.titleLarge),
        ListTile(
          key: const Key('open-consent'),
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.privacy_tip_outlined),
          title: Text(context.tr('settings.privacy_consent')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => pushSession<void>(context, (BuildContext _) => const ConsentScreen()),
        ),
        const SizedBox(height: 8),
        const Text(
          'Your games, reminders and memories are stored on this phone. When you are online they are shared '
          'with the caregiver(s) you agreed to. This app supports daily routines and does not diagnose or '
          'treat any condition. You can ask your caregiver to change what is shared.',
          style: TextStyle(fontSize: 16),
        ),
        const Divider(height: 32),
        OutlinedButton.icon(
          onPressed: auth.signOut,
          icon: const Icon(Icons.lock),
          label: Text(context.tr('settings.lock')),
        ),
      ],
    );
  }
}
