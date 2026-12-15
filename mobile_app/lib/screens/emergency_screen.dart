import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/api_client.dart';
import '../data/patient_session.dart';
import '../language/tr.dart';
import '../safety/emergency_flow.dart';
import '../safety/location_port.dart';

const String kEmergencyNumber = '112'; // India single emergency number

Future<void> callNumber(String number) async {
  final String cleaned = number.replaceAll(RegExp(r'[^\d+]'), '');
  await launchUrl(Uri(scheme: 'tel', path: cleaned));
}

Future<List<Map<String, dynamic>>> loadContacts(PatientSession s) async {
  final String? raw = await s.local.getMeta('caregiver_contacts_json');
  if (raw == null) return <Map<String, dynamic>>[];
  return (jsonDecode(raw) as List<dynamic>).cast<Map<String, dynamic>>();
}

class EmergencyScreen extends StatefulWidget {
  const EmergencyScreen({super.key});

  @override
  State<EmergencyScreen> createState() => _EmergencyScreenState();
}

class _EmergencyScreenState extends State<EmergencyScreen> {
  late final PatientSession _session = context.read<PatientSession>();
  late final EmergencyFlow _flow = EmergencyFlow(
    send: ({String? message, double? latitude, double? longitude}) async {
      if (!_session.api.hasToken) throw const EmergencyUnreachable(); // offline session
      try {
        final Map<String, dynamic> r = await _session.api
            .emergencyAlert(_session.patientId, message: message, latitude: latitude, longitude: longitude);
        return EmergencyOutcome(
          notified: (r['notified_caregivers'] as num?)?.toInt() ?? 0,
          locationShared: r['location_shared'] == true,
          note: (r['note'] as String?) ?? '',
        );
      } on NetworkException {
        throw const EmergencyUnreachable();
      } on ApiException catch (e) {
        if (e.status == 401) throw const EmergencyUnreachable(); // session expired: tell them to call
        rethrow;
      }
    },
    locationConsent: () async => (await _session.local.getMeta('consent_location_sharing')) == 'true',
    currentPosition: currentPositionOnce,
    onChange: () {
      if (mounted) setState(() {});
    },
  );
  Future<List<Map<String, dynamic>>>? _contacts;

  @override
  void initState() {
    super.initState();
    _contacts = loadContacts(_session);
  }

  Widget _callSection(BuildContext context) {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _contacts,
      builder: (BuildContext context, AsyncSnapshot<List<Map<String, dynamic>>> snap) {
        final List<Map<String, dynamic>> contacts = snap.data ?? <Map<String, dynamic>>[];
        return Column(
          children: <Widget>[
            FilledButton.icon(
              key: const Key('call-112'),
              style: FilledButton.styleFrom(backgroundColor: Colors.red.shade800, minimumSize: const Size(88, 72)),
              onPressed: () => callNumber(kEmergencyNumber),
              icon: const Icon(Icons.call),
              label: Text(context.tr('emergency.call_number', args: <String, String>{'number': kEmergencyNumber})),
            ),
            for (final Map<String, dynamic> c in contacts)
              if ((c['phone'] as String?)?.isNotEmpty ?? false)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: OutlinedButton.icon(
                    onPressed: () => callNumber(c['phone'] as String),
                    icon: const Icon(Icons.phone),
                    label: Text(context.tr('emergency.call_person', args: <String, String>{'name': '${c['display_name']}'})),
                  ),
                ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final EmergencyFlow f = _flow;
    final TextTheme tt = Theme.of(context).textTheme;
    Widget main;
    switch (f.stage) {
      case EmergencyStage.idle:
        main = Column(children: <Widget>[
          Text(context.tr('emergency.question'), style: tt.headlineMedium, textAlign: TextAlign.center),
          const SizedBox(height: 24),
          SizedBox(
            height: 120,
            width: double.infinity,
            child: FilledButton(
              key: const Key('emergency-begin'),
              style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
              onPressed: f.begin,
              child: Text(context.tr('emergency.button'), style: const TextStyle(fontSize: 32)),
            ),
          ),
        ]);
      case EmergencyStage.confirming:
        main = Column(children: <Widget>[
          Text(context.tr('emergency.confirm_question'), style: tt.headlineMedium, textAlign: TextAlign.center),
          const SizedBox(height: 24),
          FilledButton(
            key: const Key('emergency-confirm'),
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700, minimumSize: const Size(88, 80)),
            onPressed: () => f.confirm(),
            child: Text(context.tr('emergency.yes_send'), style: const TextStyle(fontSize: 24)),
          ),
          const SizedBox(height: 12),
          OutlinedButton(key: const Key('emergency-cancel'), onPressed: f.cancel, child: Text(context.tr('emergency.no_back'))),
        ]);
      case EmergencyStage.sending:
        main = Column(children: <Widget>[
          const CircularProgressIndicator(),
          const SizedBox(height: 16),
          Text(context.tr('emergency.sending', args: <String, String>{'n': '${f.attempts}'}), style: tt.titleLarge),
        ]);
      case EmergencyStage.sent:
        main = Column(children: <Widget>[
          const Icon(Icons.check_circle, size: 72, color: Colors.green),
          const SizedBox(height: 12),
          Text(
            f.outcome!.notified > 0 ? context.tr('emergency.sent') : context.tr('emergency.no_caregiver'),
            style: tt.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(context.tr('emergency.if_danger', args: <String, String>{'number': kEmergencyNumber}), style: tt.titleMedium, textAlign: TextAlign.center),
        ]);
      case EmergencyStage.failedOffline:
        main = Column(children: <Widget>[
          const Icon(Icons.wifi_off, size: 72, color: Colors.orange),
          const SizedBox(height: 12),
          Text(context.tr('emergency.failed_offline'), style: tt.headlineSmall, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(context.tr('emergency.call_now'), style: tt.titleMedium),
          const SizedBox(height: 8),
          TextButton(onPressed: f.begin, child: Text(context.tr('emergency.try_again'))),
        ]);
      case EmergencyStage.failed:
        main = Column(children: <Widget>[
          const Icon(Icons.error, size: 72, color: Colors.orange),
          const SizedBox(height: 12),
          Text(context.tr('emergency.failed'), style: tt.headlineSmall, textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(context.tr('emergency.call_now'), style: tt.titleMedium),
          TextButton(onPressed: f.begin, child: Text(context.tr('emergency.try_again'))),
        ]);
    }
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('emergency.title'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: <Widget>[
            main,
            const SizedBox(height: 32),
            _callSection(context),
            const SizedBox(height: 24),
            Text(
              context.tr('emergency.disclaimer'),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
