import 'recurrence.dart';

class ReminderItem {
  const ReminderItem({
    required this.id,
    required this.kind,
    required this.title,
    required this.scheduledAt,
    this.notes,
    this.recurrenceRule,
    this.isActive = true,
  });

  final String id;
  final String kind; // medicine | appointment | meal | event | custom
  final String title;
  final String? notes;
  final DateTime scheduledAt; // local wall-clock time of the first occurrence
  final String? recurrenceRule;
  final bool isActive;

  /// From a local database row (scheduled_at is stored as an ISO string with offset).
  factory ReminderItem.fromRow(Map<String, Object?> r) => ReminderItem(
        id: r['id']! as String,
        kind: r['kind']! as String,
        title: r['title']! as String,
        notes: r['notes'] as String?,
        scheduledAt: DateTime.parse(r['scheduled_at']! as String).toLocal(),
        recurrenceRule: r['recurrence_rule'] as String?,
        isActive: r['is_active'] == 1 || r['is_active'] == true,
      );
}

class ScheduledAlert {
  const ScheduledAlert({
    required this.reminderId,
    required this.at,
    required this.title,
    required this.body,
    required this.kind,
  });

  final String reminderId;
  final DateTime at;
  final String title;
  final String body;
  final String kind;

  /// Stable 31-bit id so the same alert always maps to the same notification.
  int get notificationId {
    int h = 0x811C9DC5;
    for (final int c in '$reminderId|${at.millisecondsSinceEpoch}'.codeUnits) {
      h = ((h ^ c) * 0x01000193) & 0x7FFFFFFF;
    }
    return h;
  }
}

String _defaultBody(String kind) {
  switch (kind) {
    case 'medicine':
      return 'Time for your medicine.';
    case 'appointment':
      return 'You have an appointment.';
    case 'meal':
      return 'It is time to eat.';
    case 'event':
      return 'An important event.';
    default:
      return 'A reminder for you.';
  }
}

/// The next alerts to schedule: active reminders only, strictly in the future, at most [maxAlerts]
/// (the earliest ones), looking [horizon] ahead. Re-run after every change and when the app opens.
List<ScheduledAlert> upcomingAlerts(
  List<ReminderItem> items,
  DateTime now, {
  Duration horizon = const Duration(days: 14),
  int maxAlerts = 40,
}) {
  final List<ScheduledAlert> out = <ScheduledAlert>[];
  for (final ReminderItem r in items.where((ReminderItem r) => r.isActive)) {
    for (final DateTime t in expandReminder(r.scheduledAt, r.recurrenceRule, now, now.add(horizon), limit: maxAlerts)) {
      if (t.isAfter(now)) {
        out.add(ScheduledAlert(
          reminderId: r.id,
          at: t,
          title: r.title,
          body: (r.notes != null && r.notes!.trim().isNotEmpty) ? r.notes! : _defaultBody(r.kind),
          kind: r.kind,
        ));
      }
    }
  }
  out.sort((ScheduledAlert a, ScheduledAlert b) => a.at.compareTo(b.at));
  return out.length > maxAlerts ? out.sublist(0, maxAlerts) : out;
}

/// Today's occurrences (for the Home screen), including repeating reminders.
List<(ReminderItem, DateTime)> todaysOccurrences(List<ReminderItem> items, DateTime now) {
  final DateTime start = DateTime(now.year, now.month, now.day);
  final DateTime end = DateTime(now.year, now.month, now.day + 1);
  final List<(ReminderItem, DateTime)> out = <(ReminderItem, DateTime)>[];
  for (final ReminderItem r in items.where((ReminderItem r) => r.isActive)) {
    for (final DateTime t in expandReminder(r.scheduledAt, r.recurrenceRule, start, end)) {
      out.add((r, t));
    }
  }
  out.sort(((ReminderItem, DateTime) a, (ReminderItem, DateTime) b) => a.$2.compareTo(b.$2));
  return out;
}

/// Platform adapter (flutter_local_notifications in the app, a fake in tests).
abstract class NotificationPort {
  Future<void> cancelAll();
  Future<void> schedule(ScheduledAlert alert);
}

class ReminderScheduler {
  ReminderScheduler(this.port);
  final NotificationPort port;

  /// Replaces everything that was scheduled. Returns how many alerts were scheduled.
  Future<int> reschedule(List<ReminderItem> items, DateTime now) async {
    final List<ScheduledAlert> alerts = upcomingAlerts(items, now);
    await port.cancelAll();
    for (final ScheduledAlert a in alerts) {
      await port.schedule(a);
    }
    return alerts.length;
  }
}
