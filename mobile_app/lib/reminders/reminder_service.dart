import 'package:flutter/foundation.dart';

import '../data/repository.dart';
import 'reminder_scheduler.dart';

/// Keeps the phone's scheduled notifications in line with the reminders in the local database.
/// Call [refresh] after sign-in, after every change and after a sync brings new reminders.
class ReminderService {
  ReminderService(this.repo, this.scheduler, {DateTime Function()? now}) : _now = now ?? DateTime.now;
  final Repository repo;
  final ReminderScheduler scheduler;
  final DateTime Function() _now;

  Future<List<ReminderItem>> items() async {
    final List<Map<String, Object?>> rows = await repo.local.listRows('reminders', where: 'deleted_at IS NULL');
    return rows.map(ReminderItem.fromRow).toList();
  }

  /// Returns the number of alerts scheduled, or -1 if scheduling failed (reminders stay saved).
  Future<int> refresh() async {
    try {
      return await scheduler.reschedule(await items(), _now());
    } catch (e) {
      debugPrint('Could not schedule reminders: $e');
      return -1;
    }
  }
}
