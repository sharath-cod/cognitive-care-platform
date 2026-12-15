import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'dart:convert';

import '../language/pref_sync.dart';
import '../reminders/local_notification_port.dart';
import '../settings/settings_controller.dart';
import '../reminders/reminder_scheduler.dart';
import '../reminders/reminder_service.dart';
import 'api_client.dart';
import 'local_db.dart';
import 'repository.dart';
import 'sync_scheduler.dart';
import 'sync_service.dart';
import 'sync_status.dart';

/// Everything that exists while a patient is signed in. One database file PER patient,
/// so data from different patients can never mix on a shared device.
class PatientSession {
  PatientSession._(this.patientId, this.patientName, this.api, this.local, this.status, this.repo, this.sync,
      this.reminders)
      : scheduler = SyncScheduler(sync);

  final String patientId;
  final String patientName;
  final ApiClient api;
  final LocalDb local;
  final SyncStatus status;
  final Repository repo;
  final SyncService sync;
  final ReminderService reminders;
  final SyncScheduler scheduler;

  /// Starts automatic syncing (on reconnect and every minute).
  void start() => scheduler.start();

  static Future<PatientSession> open({
    required String patientId,
    required String patientName,
    required ApiClient api,
    NotificationPort? notifications,
    SettingsController? settings,
  }) async {
    final String path = p.join(await getDatabasesPath(), 'cognitive_$patientId.db');
    final LocalDb local = await LocalDb.open(path);
    final SyncStatus status = SyncStatus();
    late final SyncService sync;
    late final ReminderService reminders;
    final Repository repo = Repository(local, onChanged: () {
      sync.refreshCounts(dataChanged: true);
      reminders.refresh();
      sync.syncNow();
    });
    sync = SyncService(local: local, api: api, status: status);
    reminders = ReminderService(repo, ReminderScheduler(notifications ?? LocalNotificationPort.instance));

    // New reminders may arrive from the caregiver through sync: reschedule when data changes.
    Future<void> applyRemotePrefs() async {
      if (settings == null) return;
      final String? raw = await local.getMeta('language_pref_json');
      if (raw == null) return;
      final Map<String, dynamic> r = jsonDecode(raw) as Map<String, dynamic>;
      final DateTime remoteAt = DateTime.parse(r['updated_at'] as String).toUtc();
      final bool pending = await local.pendingForEntity('language_preference', patientId) > 0;
      if (shouldApplyRemotePreference(
          localUpdatedAt: settings.languageUpdatedAt, remoteUpdatedAt: remoteAt, hasPendingLocalChange: pending)) {
        await settings.applyRemote(
          language: r['interface_language'] as String,
          fontScale: (r['font_scale'] as num).toDouble(),
          highContrast: r['high_contrast'] == true,
          updatedAt: remoteAt,
        );
      }
    }

    int lastRevision = status.revision;
    status.addListener(() {
      if (status.revision != lastRevision) {
        lastRevision = status.revision;
        reminders.refresh();
        applyRemotePrefs();
      }
    });

    await sync.refreshCounts();
    reminders.refresh();
    return PatientSession._(patientId, patientName, api, local, status, repo, sync, reminders);
  }

  Future<void> dispose() async {
    await scheduler.dispose();
    await local.close();
  }
}
