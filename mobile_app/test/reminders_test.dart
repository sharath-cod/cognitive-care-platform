import 'package:cognitive_care/reminders/recurrence.dart';
import 'package:cognitive_care/reminders/reminder_scheduler.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int day, [int h = 8, int min = 0]) => DateTime(y, m, day, h, min);

class FakePort implements NotificationPort {
  int cancels = 0;
  final List<ScheduledAlert> scheduled = <ScheduledAlert>[];
  @override
  Future<void> cancelAll() async {
    cancels++;
    scheduled.clear();
  }

  @override
  Future<void> schedule(ScheduledAlert alert) async => scheduled.add(alert);
}

ReminderItem item(String id, DateTime at,
        {String kind = 'medicine', String? rule, bool active = true, String? notes, String title = 'Tablet'}) =>
    ReminderItem(id: id, kind: kind, title: title, scheduledAt: at, recurrenceRule: rule, isActive: active, notes: notes);

void main() {
  group('recurrence parsing', () {
    test('valid rules', () {
      final RecurrenceRule r = RecurrenceRule.parse('FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,WE;COUNT=10');
      expect(r.freq, Freq.weekly);
      expect(r.interval, 2);
      expect(r.byWeekday, equals(<int>{1, 3}));
      expect(r.count, 10);
    });

    test('invalid rules are rejected', () {
      for (final String bad in <String>[
        'EVERY DAY', 'FREQ=SECONDLY', 'FREQ=DAILY;INTERVAL=0', 'FREQ=WEEKLY;BYDAY=XX', 'FREQ=DAILY;COUNT=0', 'FREQ=DAILY;UNTIL=soon',
      ]) {
        expect(RecurrenceRule.tryParse(bad), isNull, reason: bad);
      }
      expect(RecurrenceRule.tryParse(null), isNull);
      expect(RecurrenceRule.tryParse('  '), isNull);
    });

    test('UNTIL accepts date-only and date-time forms', () {
      expect(RecurrenceRule.parse('FREQ=DAILY;UNTIL=20261203').until, isNotNull);
      expect(RecurrenceRule.parse('FREQ=DAILY;UNTIL=20261203T235959Z').until, isNotNull);
    });
  });

  group('recurrence expansion', () {
    test('daily', () {
      final List<DateTime> r = expandReminder(d(2026, 12, 1), 'FREQ=DAILY', d(2026, 12, 3, 0), d(2026, 12, 6, 0));
      expect(r, equals(<DateTime>[d(2026, 12, 3), d(2026, 12, 4), d(2026, 12, 5)]));
    });

    test('daily keeps the same clock time every day', () {
      final List<DateTime> r = expandReminder(d(2026, 12, 1, 8, 30), 'FREQ=DAILY', d(2026, 12, 1, 0), d(2027, 2, 1, 0), limit: 500);
      expect(r.length, 62);
      expect(r.every((DateTime t) => t.hour == 8 && t.minute == 30), isTrue);
    });

    test('daily with interval 2', () {
      final List<DateTime> r = expandReminder(d(2026, 12, 1), 'FREQ=DAILY;INTERVAL=2', d(2026, 12, 1, 0), d(2026, 12, 8, 0));
      expect(r.map((DateTime t) => t.day).toList(), equals(<int>[1, 3, 5, 7]));
    });

    test('weekly without BYDAY repeats on the start weekday (Dec 1 2026 is a Tuesday)', () {
      final List<DateTime> r = expandReminder(d(2026, 12, 1), 'FREQ=WEEKLY', d(2026, 12, 1, 0), d(2026, 12, 20, 0));
      expect(r.map((DateTime t) => t.day).toList(), equals(<int>[1, 8, 15]));
    });

    test('weekly BYDAY never produces times before the start', () {
      final List<DateTime> r = expandReminder(d(2026, 12, 1), 'FREQ=WEEKLY;BYDAY=MO,WE,FR', d(2026, 12, 1, 0), d(2026, 12, 10, 0));
      expect(r.map((DateTime t) => t.day).toList(), equals(<int>[2, 4, 7, 9]));
    });

    test('weekly interval 2', () {
      final List<DateTime> r = expandReminder(d(2026, 12, 1), 'FREQ=WEEKLY;INTERVAL=2;BYDAY=TU', d(2026, 12, 1, 0), d(2027, 1, 5, 0));
      expect(r.map((DateTime t) => t.day).toList(), equals(<int>[1, 15, 29]));
    });

    test('monthly on the 31st skips short months', () {
      final List<DateTime> r = expandReminder(d(2027, 1, 31), 'FREQ=MONTHLY', d(2027, 1, 1, 0), d(2027, 6, 30, 0));
      expect(r.map((DateTime t) => t.month).toList(), equals(<int>[1, 3, 5]));
    });

    test('yearly on Feb 29 only in leap years', () {
      final List<DateTime> r = expandReminder(d(2028, 2, 29), 'FREQ=YEARLY', d(2028, 1, 1, 0), d(2033, 1, 1, 0));
      expect(r.map((DateTime t) => t.year).toList(), equals(<int>[2028, 2032]));
    });

    test('COUNT counts from the start, not from the window', () {
      expect(expandReminder(d(2026, 12, 1), 'FREQ=DAILY;COUNT=3', d(2026, 12, 1, 0), d(2026, 12, 31, 0)).length, 3);
      expect(expandReminder(d(2026, 12, 1), 'FREQ=DAILY;COUNT=3', d(2026, 12, 10, 0), d(2026, 12, 31, 0)), isEmpty);
    });

    test('UNTIL ends the series (inclusive)', () {
      final List<DateTime> r = expandReminder(d(2026, 12, 1), 'FREQ=DAILY;UNTIL=20261203T235959', d(2026, 12, 1, 0), d(2026, 12, 31, 0));
      expect(r.map((DateTime t) => t.day).toList(), equals(<int>[1, 2, 3]));
    });

    test('one-off reminders appear only inside the window', () {
      expect(expandReminder(d(2026, 12, 5), null, d(2026, 12, 1, 0), d(2026, 12, 10, 0)), equals(<DateTime>[d(2026, 12, 5)]));
      expect(expandReminder(d(2026, 12, 5), null, d(2026, 12, 6, 0), d(2026, 12, 10, 0)), isEmpty);
      expect(expandReminder(d(2026, 12, 5), 'garbage', d(2026, 12, 1, 0), d(2026, 12, 10, 0)).length, 1);
    });

    test('limit is respected', () {
      expect(expandReminder(d(2026, 12, 1), 'FREQ=DAILY', d(2026, 12, 1, 0), d(2030, 1, 1, 0), limit: 5).length, 5);
    });
  });

  group('alerts', () {
    final DateTime now = d(2026, 12, 3, 9, 0);

    test('only future alerts, strictly after now', () {
      final List<ScheduledAlert> a = upcomingAlerts(<ReminderItem>[item('r1', d(2026, 12, 1), rule: 'FREQ=DAILY')], now,
          horizon: const Duration(days: 3));
      expect(a.map((ScheduledAlert x) => x.at).toList(), equals(<DateTime>[d(2026, 12, 4), d(2026, 12, 5), d(2026, 12, 6)]));
    });

    test('past one-off reminders and inactive reminders are skipped', () {
      final List<ScheduledAlert> a = upcomingAlerts(<ReminderItem>[
        item('old', d(2026, 12, 2)),
        item('off', d(2026, 12, 4), active: false),
        item('ok', d(2026, 12, 4)),
      ], now);
      expect(a.map((ScheduledAlert x) => x.reminderId).toList(), equals(<String>['ok']));
    });

    test('sorted by time and capped to the earliest maxAlerts', () {
      final List<ScheduledAlert> a = upcomingAlerts(<ReminderItem>[
        item('daily', d(2026, 12, 1), rule: 'FREQ=DAILY'),
        item('late', d(2026, 12, 20)),
      ], now, maxAlerts: 5);
      expect(a.length, 5);
      expect(a.every((ScheduledAlert x) => x.reminderId == 'daily'), isTrue);
      for (int i = 1; i < a.length; i++) {
        expect(a[i].at.isAfter(a[i - 1].at), isTrue);
      }
    });

    test('body uses notes, otherwise a kind-specific default', () {
      final List<ScheduledAlert> a = upcomingAlerts(<ReminderItem>[
        item('m', d(2026, 12, 4), kind: 'medicine'),
        item('p', d(2026, 12, 5), kind: 'meal'),
        item('n', d(2026, 12, 6), notes: 'With water'),
      ], now);
      expect(a[0].body, 'Time for your medicine.');
      expect(a[1].body, 'It is time to eat.');
      expect(a[2].body, 'With water');
    });

    test('notification ids are stable, distinct per time and within 31 bits', () {
      final ScheduledAlert x = ScheduledAlert(reminderId: 'r1', at: d(2026, 12, 4), title: 't', body: 'b', kind: 'custom');
      final ScheduledAlert same = ScheduledAlert(reminderId: 'r1', at: d(2026, 12, 4), title: 'other', body: 'b', kind: 'custom');
      final ScheduledAlert later = ScheduledAlert(reminderId: 'r1', at: d(2026, 12, 5), title: 't', body: 'b', kind: 'custom');
      final ScheduledAlert otherReminder = ScheduledAlert(reminderId: 'r2', at: d(2026, 12, 4), title: 't', body: 'b', kind: 'custom');
      expect(x.notificationId, same.notificationId);
      expect(x.notificationId == later.notificationId, isFalse);
      expect(x.notificationId == otherReminder.notificationId, isFalse);
      expect(x.notificationId >= 0 && x.notificationId <= 0x7FFFFFFF, isTrue);
    });

    test('todaysOccurrences includes repeating reminders, excludes tomorrow and inactive, sorted', () {
      final List<(ReminderItem, DateTime)> t = todaysOccurrences(<ReminderItem>[
        item('lunch', d(2026, 12, 3, 13), kind: 'meal'),
        item('daily', d(2026, 12, 1, 8), rule: 'FREQ=DAILY'),
        item('tomorrow', d(2026, 12, 4, 8)),
        item('off', d(2026, 12, 3, 10), active: false),
      ], now);
      expect(t.map(((ReminderItem, DateTime) x) => x.$1.id).toList(), equals(<String>['daily', 'lunch']));
    });

    test('fromRow reads a database row', () {
      final ReminderItem r = ReminderItem.fromRow(<String, Object?>{
        'id': 'a',
        'kind': 'meal',
        'title': 'Lunch',
        'notes': null,
        'scheduled_at': '2030-01-01T13:00:00+05:30',
        'recurrence_rule': 'FREQ=DAILY',
        'is_active': 1,
      });
      expect(r.scheduledAt.toUtc(), DateTime.utc(2030, 1, 1, 7, 30));
      expect(r.isActive, isTrue);
      expect(r.recurrenceRule, 'FREQ=DAILY');
    });
  });

  group('scheduler', () {
    test('reschedule replaces everything and never duplicates', () async {
      final FakePort port = FakePort();
      final ReminderScheduler s = ReminderScheduler(port);
      final DateTime now = d(2026, 12, 3, 9);
      final List<ReminderItem> items = <ReminderItem>[item('r1', d(2026, 12, 1), rule: 'FREQ=DAILY')];
      final int first = await s.reschedule(items, now);
      final int second = await s.reschedule(items, now);
      expect(first, second);
      expect(port.cancels, 2);
      expect(port.scheduled.length, first);
      expect(port.scheduled.map((ScheduledAlert a) => a.notificationId).toSet().length, first);
    });

    test('deleting a reminder removes its alerts on the next reschedule', () async {
      final FakePort port = FakePort();
      final ReminderScheduler s = ReminderScheduler(port);
      final DateTime now = d(2026, 12, 3, 9);
      await s.reschedule(<ReminderItem>[item('r1', d(2026, 12, 5)), item('r2', d(2026, 12, 6))], now);
      expect(port.scheduled.length, 2);
      await s.reschedule(<ReminderItem>[item('r2', d(2026, 12, 6))], now);
      expect(port.scheduled.map((ScheduledAlert a) => a.reminderId).toList(), equals(<String>['r2']));
    });
  });
}
