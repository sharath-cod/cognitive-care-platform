/// Pure Dart. Supports the RFC 5545 subset the backend accepts for reminders:
///   FREQ=DAILY|WEEKLY|MONTHLY|YEARLY ; INTERVAL=n ; BYDAY=MO,TU,... (weekly) ; COUNT=n ; UNTIL=...
/// All DateTimes here are LOCAL wall-clock times, so "8:00 every day" stays at 8:00.
enum Freq { daily, weekly, monthly, yearly }

const Map<String, int> _dayCodes = <String, int>{'MO': 1, 'TU': 2, 'WE': 3, 'TH': 4, 'FR': 5, 'SA': 6, 'SU': 7};

class RecurrenceRule {
  const RecurrenceRule({
    required this.freq,
    this.interval = 1,
    this.byWeekday = const <int>{},
    this.count,
    this.until,
  });

  final Freq freq;
  final int interval;

  /// 1 = Monday ... 7 = Sunday (weekly rules only).
  final Set<int> byWeekday;
  final int? count;
  final DateTime? until;

  /// Throws [FormatException] for anything it does not understand.
  factory RecurrenceRule.parse(String rule) {
    final Map<String, String> parts = <String, String>{};
    for (final String piece in rule.split(';')) {
      final int eq = piece.indexOf('=');
      if (eq <= 0) throw FormatException('Bad recurrence part "$piece"');
      parts[piece.substring(0, eq).toUpperCase()] = piece.substring(eq + 1);
    }
    final Freq freq;
    switch (parts['FREQ']) {
      case 'DAILY':
        freq = Freq.daily;
      case 'WEEKLY':
        freq = Freq.weekly;
      case 'MONTHLY':
        freq = Freq.monthly;
      case 'YEARLY':
        freq = Freq.yearly;
      default:
        throw FormatException('Unsupported FREQ in "$rule"');
    }
    final int interval = int.tryParse(parts['INTERVAL'] ?? '1') ?? 0;
    if (interval < 1 || interval > 366) throw FormatException('Bad INTERVAL in "$rule"');
    final Set<int> days = <int>{};
    if (parts['BYDAY'] != null) {
      for (final String d in parts['BYDAY']!.split(',')) {
        final int? n = _dayCodes[d.toUpperCase()];
        if (n == null) throw FormatException('Bad BYDAY "$d"');
        days.add(n);
      }
    }
    final int? count = parts['COUNT'] == null ? null : int.tryParse(parts['COUNT']!);
    if (parts['COUNT'] != null && (count == null || count < 1)) throw FormatException('Bad COUNT');
    DateTime? until;
    if (parts['UNTIL'] != null) {
      until = _parseUntil(parts['UNTIL']!);
    }
    return RecurrenceRule(freq: freq, interval: interval, byWeekday: days, count: count, until: until);
  }

  static RecurrenceRule? tryParse(String? rule) {
    if (rule == null || rule.trim().isEmpty) return null;
    try {
      return RecurrenceRule.parse(rule.trim());
    } on FormatException {
      return null;
    }
  }

  static DateTime _parseUntil(String s) {
    final RegExpMatch? m = RegExp(r'^(\d{4})(\d{2})(\d{2})(?:T(\d{2})(\d{2})(\d{2})(Z)?)?$').firstMatch(s);
    if (m == null) throw FormatException('Bad UNTIL "$s"');
    final int y = int.parse(m.group(1)!), mo = int.parse(m.group(2)!), d = int.parse(m.group(3)!);
    final int h = int.parse(m.group(4) ?? '23'), mi = int.parse(m.group(5) ?? '59'), se = int.parse(m.group(6) ?? '59');
    return m.group(7) == null ? DateTime(y, mo, d, h, mi, se) : DateTime.utc(y, mo, d, h, mi, se).toLocal();
  }

  /// Occurrences t with from <= t < to, starting from [start] (the first occurrence). At most [limit].
  /// COUNT is counted from [start], not from [from].
  List<DateTime> occurrences(DateTime start, DateTime from, DateTime to, {int limit = 100}) {
    final List<DateTime> out = <DateTime>[];
    int produced = 0;
    for (final DateTime t in _generate(start)) {
      if (count != null && produced >= count!) break;
      if (until != null && t.isAfter(until!)) break;
      if (!t.isBefore(to)) break;
      produced++;
      if (!t.isBefore(from)) {
        out.add(t);
        if (out.length >= limit) break;
      }
    }
    return out;
  }

  /// Infinite, in-order stream of candidate times (guarded by a step cap).
  Iterable<DateTime> _generate(DateTime start) sync* {
    const int maxSteps = 20000;
    DateTime at(int y, int m, int d) => DateTime(y, m, d, start.hour, start.minute, start.second);
    switch (freq) {
      case Freq.daily:
        for (int k = 0; k < maxSteps; k++) {
          yield at(start.year, start.month, start.day + k * interval);
        }
      case Freq.weekly:
        final List<int> days = (byWeekday.isEmpty ? <int>{start.weekday} : byWeekday).toList()..sort();
        final DateTime weekStart = DateTime(start.year, start.month, start.day - (start.weekday - 1));
        for (int w = 0; w < maxSteps; w++) {
          for (final int wd in days) {
            final DateTime t = at(weekStart.year, weekStart.month, weekStart.day + w * 7 * interval + (wd - 1));
            if (!t.isBefore(start)) yield t;
          }
        }
      case Freq.monthly:
        for (int k = 0; k < maxSteps; k++) {
          final int monthIndex = start.month - 1 + k * interval;
          final int y = start.year + monthIndex ~/ 12;
          final int m = monthIndex % 12 + 1;
          final DateTime t = at(y, m, start.day);
          if (t.month == m) yield t; // skip months without that day (e.g. the 31st)
        }
      case Freq.yearly:
        for (int k = 0; k < 2000; k++) {
          final DateTime t = at(start.year + k * interval, start.month, start.day);
          if (t.month == start.month) yield t; // skip Feb 29 in non-leap years
        }
    }
  }
}

/// Occurrences of a (possibly repeating) reminder in [from, to).
List<DateTime> expandReminder(DateTime start, String? ruleText, DateTime from, DateTime to, {int limit = 100}) {
  final RecurrenceRule? rule = RecurrenceRule.tryParse(ruleText);
  if (rule == null) {
    return (!start.isBefore(from) && start.isBefore(to)) ? <DateTime>[start] : <DateTime>[];
  }
  return rule.occurrences(start, from, to, limit: limit);
}
