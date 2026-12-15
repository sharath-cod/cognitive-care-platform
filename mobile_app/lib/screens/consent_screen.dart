import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/config.dart';
import '../data/api_client.dart';
import '../data/patient_session.dart';

const List<(String, String, String)> kPurposes = <(String, String, String)>[
  ('caregiver_sharing', 'Share my activity with my caregivers',
      'Caregivers can see your games, reminders and settings. If you switch this off they lose access.'),
  ('location_sharing', 'Share my location when I ask for help',
      'Only used when you press the emergency button. The app does not track you.'),
  ('face_recognition', 'Face recognition (not available yet)',
      'Needed before anyone\'s face can be added. The feature itself is not built yet.'),
  ('data_sync', 'Back up my data to the server', 'Lets your data be copied to the server when you are online.'),
  ('analytics', 'Activity summaries', 'Lets the app prepare simple activity summaries for your caregivers.'),
];

/// Privacy and consent. Changing consent needs internet and a PIN sign-in because the server keeps
/// the official record. The last known answers are cached so the screen still opens offline.
class ConsentScreen extends StatefulWidget {
  const ConsentScreen({super.key});

  @override
  State<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends State<ConsentScreen> {
  late final PatientSession _s = context.read<PatientSession>();
  final Map<String, bool> _state = <String, bool>{};
  String? _message;
  bool _online = false;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    for (final (String key, _, _) in kPurposes) {
      final String? cached = await _s.local.getMeta('consent_$key');
      if (cached != null) _state[key] = cached == 'true';
    }
    if (_s.api.hasToken) {
      try {
        final Map<String, dynamic> r = await _s.api.getConsents(_s.patientId);
        for (final dynamic c in r['current'] as List<dynamic>) {
          final Map<String, dynamic> m = c as Map<String, dynamic>;
          _state[m['purpose'] as String] = m['granted'] as bool;
          await _s.local.setMeta('consent_${m['purpose']}', '${m['granted']}');
        }
        _online = true;
      } on NetworkException {
        _message = 'You are offline. Showing what was saved on this phone.';
      } on ApiException catch (e) {
        _message = e.message;
      }
    } else {
      _message = 'To change these choices, connect to the internet and sign in with your PIN.';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _toggle(String purpose, bool value) async {
    if (purpose == 'caregiver_sharing' && !value) {
      final bool? yes = await showDialog<bool>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
          title: const Text('Stop sharing with caregivers?'),
          content: const Text('Your caregivers will no longer be able to see your activity or help with your settings.'),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Keep sharing')),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Stop sharing')),
          ],
        ),
      );
      if (yes != true) return;
    }
    setState(() => _busy = true);
    try {
      await _s.api.setConsent(_s.patientId, purpose, value, kPolicyVersion);
      await _s.local.setMeta('consent_$purpose', '$value');
      _state[purpose] = value;
      _message = null;
    } on NetworkException {
      _message = 'Could not reach the server. Nothing was changed.';
    } on ApiException catch (e) {
      _message = e.message;
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Privacy and consent')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: <Widget>[
            const Text(
              'You decide what is shared. This app supports daily routines. It does not diagnose or treat any condition.',
              style: TextStyle(fontSize: 18),
            ),
            if (_message != null)
              Padding(padding: const EdgeInsets.only(top: 12), child: Text(_message!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 16))),
            if (_busy) const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator()),
            for (final (String key, String title, String text) in kPurposes)
              SwitchListTile(
                key: Key('consent-$key'),
                title: Text(title, style: const TextStyle(fontSize: 18)),
                subtitle: Text(text),
                value: _state[key] ?? false,
                onChanged: (_online && !_busy) ? (bool v) => _toggle(key, v) : null,
              ),
          ],
        ),
      ),
    );
  }
}
