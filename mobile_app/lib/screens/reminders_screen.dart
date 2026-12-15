import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/patient_session.dart';
import '../data/sync_status.dart';
import '../reminders/reminder_scheduler.dart';
import 'sync_banner.dart';

const Map<String, String> kKinds = <String, String>{
  'medicine': 'Medicine',
  'appointment': 'Appointment',
  'meal': 'Meal',
  'event': 'Important event',
  'custom': 'Other',
};

const Map<String, String> kRepeats = <String, String>{
  '': 'Does not repeat',
  'FREQ=DAILY': 'Every day',
  'FREQ=WEEKLY': 'Every week',
};

String formatDateTime(DateTime t) {
  final DateTime l = t.toLocal();
  return '${l.day}/${l.month}/${l.year}  ${formatClock(l)}';
}

class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key});

  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  Future<List<Map<String, Object?>>>? _future;
  int _revision = -1;

  void _reload() {
    final PatientSession s = context.read<PatientSession>();
    setState(() => _future = s.repo.rows('reminder', orderBy: 'scheduled_at'));
  }

  Future<void> _edit(Map<String, Object?>? row) async {
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => Provider<PatientSession>.value(
        value: context.read<PatientSession>(),
        child: _ReminderDialog(existing: row),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _delete(Map<String, Object?> row) async {
    final PatientSession s = context.read<PatientSession>();
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Delete this reminder?'),
        content: Text(row['title']! as String),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Keep')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Delete')),
        ],
      ),
    );
    if (yes == true) {
      await s.repo.deleteEntity('reminder', row['id']! as String);
      if (mounted) _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final SyncStatus status = context.watch<SyncStatus>();
    if (_future == null || _revision != status.revision) {
      _revision = status.revision;
      final PatientSession s = context.read<PatientSession>();
      _future = s.repo.rows('reminder', orderBy: 'scheduled_at');
    }
    return Scaffold(
      appBar: AppBar(title: const Text('My reminders')),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('add-reminder'),
        onPressed: () => _edit(null),
        icon: const Icon(Icons.add),
        label: const Text('Add'),
      ),
      body: SafeArea(
        child: FutureBuilder<List<Map<String, Object?>>>(
          future: _future,
          builder: (BuildContext context, AsyncSnapshot<List<Map<String, Object?>>> snap) {
            if (!snap.hasData) return const Center(child: CircularProgressIndicator());
            final List<Map<String, Object?>> rows = snap.data!;
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: <Widget>[
                const SyncBanner(),
                const SizedBox(height: 8),
                if (rows.isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('No reminders yet. Tap Add.', style: TextStyle(fontSize: 20)),
                  ),
                for (final Map<String, Object?> r in rows)
                  Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.all(14),
                      leading: Icon(r['kind'] == 'medicine' ? Icons.medication : Icons.alarm, size: 36),
                      title: Text(r['title']! as String, style: const TextStyle(fontSize: 20)),
                      subtitle: Text(
                        '${formatDateTime(DateTime.parse(r['scheduled_at']! as String))}\n'
                        '${kRepeats[(r['recurrence_rule'] as String?) ?? ''] ?? 'Repeats'}'
                        '${r['is_active'] == 1 ? '' : '  (off)'}',
                      ),
                      isThreeLine: true,
                      onTap: () => _edit(r),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: <Widget>[
                        Icon(r['sync_state'] == 'synced' ? Icons.cloud_done : Icons.smartphone,
                            semanticLabel: r['sync_state'] == 'synced' ? 'Confirmed by server' : 'Saved on this phone only'),
                        IconButton(
                          tooltip: 'Delete',
                          icon: const Icon(Icons.delete_outline),
                          onPressed: () => _delete(r),
                        ),
                      ]),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ReminderDialog extends StatefulWidget {
  const _ReminderDialog({this.existing});
  final Map<String, Object?>? existing;

  @override
  State<_ReminderDialog> createState() => _ReminderDialogState();
}

class _ReminderDialogState extends State<_ReminderDialog> {
  late final TextEditingController _title =
      TextEditingController(text: (widget.existing?['title'] as String?) ?? '');
  late final TextEditingController _notes =
      TextEditingController(text: (widget.existing?['notes'] as String?) ?? '');
  late String _kind = (widget.existing?['kind'] as String?) ?? 'medicine';
  late String _repeat = (widget.existing?['recurrence_rule'] as String?) ?? '';
  late bool _active = widget.existing == null ? true : widget.existing!['is_active'] == 1;
  late DateTime _when = widget.existing == null
      ? DateTime.now().add(const Duration(hours: 1))
      : DateTime.parse(widget.existing!['scheduled_at']! as String).toLocal();
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final DateTime? d = await showDatePicker(
      context: context,
      initialDate: _when,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 365 * 5)),
    );
    if (d != null) setState(() => _when = DateTime(d.year, d.month, d.day, _when.hour, _when.minute));
  }

  Future<void> _pickTime() async {
    final TimeOfDay? t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_when));
    if (t != null) setState(() => _when = DateTime(_when.year, _when.month, _when.day, t.hour, t.minute));
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) {
      setState(() => _error = 'Please write what the reminder is for.');
      return;
    }
    final PatientSession s = context.read<PatientSession>();
    final NavigatorState nav = Navigator.of(context);
    await s.repo.saveEntity(
      'reminder',
      <String, dynamic>{
        'kind': _kind,
        'title': _title.text.trim(),
        'notes': _notes.text.trim().isEmpty ? null : _notes.text.trim(),
        'scheduled_at': _when.toUtc().toIso8601String(),
        'recurrence_rule': _repeat.isEmpty ? null : _repeat,
        'is_active': _active,
      },
      id: widget.existing?['id'] as String?,
    );
    nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? 'New reminder' : 'Change reminder'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextField(
              key: const Key('reminder-title'),
              controller: _title,
              decoration: const InputDecoration(labelText: 'What is it for?'),
              textCapitalization: TextCapitalization.sentences,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _kind,
              decoration: const InputDecoration(labelText: 'Type'),
              items: <DropdownMenuItem<String>>[
                for (final MapEntry<String, String> e in kKinds.entries)
                  DropdownMenuItem<String>(value: e.key, child: Text(e.value)),
              ],
              onChanged: (String? v) => setState(() => _kind = v ?? _kind),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(onPressed: _pickDate, icon: const Icon(Icons.calendar_today), label: Text('${_when.day}/${_when.month}/${_when.year}')),
            const SizedBox(height: 8),
            OutlinedButton.icon(onPressed: _pickTime, icon: const Icon(Icons.access_time), label: Text(formatClock(_when))),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: kRepeats.containsKey(_repeat) ? _repeat : '',
              decoration: const InputDecoration(labelText: 'Repeat'),
              items: <DropdownMenuItem<String>>[
                for (final MapEntry<String, String> e in kRepeats.entries)
                  DropdownMenuItem<String>(value: e.key, child: Text(e.value)),
              ],
              onChanged: (String? v) => setState(() => _repeat = v ?? ''),
            ),
            const SizedBox(height: 12),
            TextField(controller: _notes, decoration: const InputDecoration(labelText: 'Note (optional)')),
            SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Reminder is on'), value: _active, onChanged: (bool v) => setState(() => _active = v)),
            if (_error != null) Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const Key('save-reminder'), onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
