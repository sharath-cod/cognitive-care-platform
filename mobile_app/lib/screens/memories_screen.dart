import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../data/patient_session.dart';
import '../data/sync_status.dart';

/// Copies a picked photo into the app's private folder and returns a file:// URI.
/// Photos stay on THIS phone. Only the URI text is synced; there is no photo upload service yet.
Future<String?> pickAndStorePhoto(ImageSource source) async {
  final XFile? picked = await ImagePicker().pickImage(source: source, maxWidth: 1280, imageQuality: 85);
  if (picked == null) return null;
  final Directory docs = await getApplicationDocumentsDirectory();
  final Directory dir = Directory(p.join(docs.path, 'photos'));
  await dir.create(recursive: true);
  final String dest = p.join(dir.path, '${const Uuid().v4()}.jpg');
  await File(picked.path).copy(dest);
  return 'file://$dest';
}

Widget photoWidget(String? uri, {double size = 72}) {
  if (uri != null && uri.startsWith('file://')) {
    final File f = File(uri.substring('file://'.length));
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Image.file(f, width: size, height: size, fit: BoxFit.cover,
          errorBuilder: (BuildContext c, Object e, StackTrace? s) => Icon(Icons.broken_image, size: size * 0.6)),
    );
  }
  return Icon(Icons.person, size: size * 0.7);
}

/// Memories tab: family members and personal memories, stored locally first.
class MemoriesScreen extends StatelessWidget {
  const MemoriesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Column(
        children: <Widget>[
          const TabBar(tabs: <Tab>[Tab(text: 'Family'), Tab(text: 'Memories')]),
          const Expanded(child: TabBarView(children: <Widget>[_EntityList(family: true), _EntityList(family: false)])),
        ],
      ),
    );
  }
}

class _EntityList extends StatefulWidget {
  const _EntityList({required this.family});
  final bool family;

  @override
  State<_EntityList> createState() => _EntityListState();
}

class _EntityListState extends State<_EntityList> with AutomaticKeepAliveClientMixin {
  Future<List<Map<String, Object?>>>? _future;
  int _revision = -1;

  String get _type => widget.family ? 'family_member' : 'memory_record';

  @override
  bool get wantKeepAlive => true;

  Future<void> _edit(Map<String, Object?>? row) async {
    final PatientSession s = context.read<PatientSession>();
    await showDialog<void>(
      context: context,
      builder: (BuildContext ctx) => _EditDialog(session: s, family: widget.family, existing: row),
    );
    if (mounted) setState(() => _future = s.repo.rows(_type, orderBy: 'updated_at DESC'));
  }

  Future<void> _delete(Map<String, Object?> row) async {
    final PatientSession s = context.read<PatientSession>();
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Remove this?'),
        content: Text((row[widget.family ? 'name' : 'title'] ?? '') as String),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Keep')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Remove')),
        ],
      ),
    );
    if (yes == true) {
      await s.repo.deleteEntity(_type, row['id']! as String);
      if (mounted) setState(() => _future = s.repo.rows(_type, orderBy: 'updated_at DESC'));
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final PatientSession s = context.read<PatientSession>();
    final SyncStatus status = context.watch<SyncStatus>();
    if (_future == null || _revision != status.revision) {
      _revision = status.revision;
      _future = s.repo.rows(_type, orderBy: 'updated_at DESC');
    }
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        key: Key(widget.family ? 'add-family' : 'add-memory'),
        onPressed: () => _edit(null),
        icon: const Icon(Icons.add),
        label: Text(widget.family ? 'Add person' : 'Add memory'),
      ),
      body: FutureBuilder<List<Map<String, Object?>>>(
        future: _future,
        builder: (BuildContext context, AsyncSnapshot<List<Map<String, Object?>>> snap) {
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final List<Map<String, Object?>> rows = snap.data!;
          if (rows.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Text(
                  widget.family ? 'Add the people who matter to you, with their photo.' : 'Add a favourite memory, with a photo if you like.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 20),
                ),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: <Widget>[
              for (final Map<String, Object?> r in rows)
                Card(
                  child: ListTile(
                    contentPadding: const EdgeInsets.all(12),
                    leading: photoWidget((r[widget.family ? 'photo_uri' : 'media_uri']) as String?),
                    title: Text((r[widget.family ? 'name' : 'title'] ?? '') as String, style: const TextStyle(fontSize: 22)),
                    subtitle: Text(widget.family
                        ? '${r['relationship_label']}${(r['description'] ?? '') == '' ? '' : '\n${r['description']}'}'
                        : '${(r['occurred_on'] ?? '') == '' ? '' : '${r['occurred_on']}\n'}${r['description'] ?? ''}'),
                    isThreeLine: true,
                    onTap: () => _edit(r),
                    trailing: IconButton(tooltip: 'Remove', icon: const Icon(Icons.delete_outline), onPressed: () => _delete(r)),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _EditDialog extends StatefulWidget {
  const _EditDialog({required this.session, required this.family, this.existing});
  final PatientSession session;
  final bool family;
  final Map<String, Object?>? existing;

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  late final TextEditingController _name = TextEditingController(
      text: (widget.existing?[widget.family ? 'name' : 'title'] as String?) ?? '');
  late final TextEditingController _relation =
      TextEditingController(text: (widget.existing?['relationship_label'] as String?) ?? '');
  late final TextEditingController _desc =
      TextEditingController(text: (widget.existing?['description'] as String?) ?? '');
  late String? _photo = widget.existing?[widget.family ? 'photo_uri' : 'media_uri'] as String?;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _relation.dispose();
    _desc.dispose();
    super.dispose();
  }

  Future<void> _pick(ImageSource source) async {
    try {
      final String? uri = await pickAndStorePhoto(source);
      if (uri != null && mounted) setState(() => _photo = uri);
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not get the photo.');
    }
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty || (widget.family && _relation.text.trim().isEmpty)) {
      setState(() => _error = widget.family ? 'Please add a name and who they are to you.' : 'Please add a title.');
      return;
    }
    final NavigatorState nav = Navigator.of(context);
    final String? desc = _desc.text.trim().isEmpty ? null : _desc.text.trim();
    if (widget.family) {
      await widget.session.repo.saveEntity(
        'family_member',
        <String, dynamic>{
          'name': _name.text.trim(),
          'relationship_label': _relation.text.trim(),
          'description': desc,
          'photo_uri': _photo,
          'face_consent_id': widget.existing?['face_consent_id'],
        },
        id: widget.existing?['id'] as String?,
      );
    } else {
      await widget.session.repo.saveEntity(
        'memory_record',
        <String, dynamic>{
          'title': _name.text.trim(),
          'description': desc,
          'media_uri': _photo,
          'occurred_on': widget.existing?['occurred_on'],
        },
        id: widget.existing?['id'] as String?,
      );
    }
    nav.pop();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.family ? 'Family member' : 'Memory'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            photoWidget(_photo, size: 96),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: <Widget>[
              TextButton.icon(onPressed: () => _pick(ImageSource.camera), icon: const Icon(Icons.photo_camera), label: const Text('Camera')),
              TextButton.icon(onPressed: () => _pick(ImageSource.gallery), icon: const Icon(Icons.photo_library), label: const Text('Gallery')),
            ]),
            TextField(key: const Key('entity-name'), controller: _name, decoration: InputDecoration(labelText: widget.family ? 'Name' : 'Title')),
            if (widget.family) ...<Widget>[
              const SizedBox(height: 12),
              TextField(controller: _relation, decoration: const InputDecoration(labelText: 'Who are they to you? (for example Son)')),
            ],
            const SizedBox(height: 12),
            TextField(controller: _desc, maxLines: 3, decoration: const InputDecoration(labelText: 'A few words (optional)')),
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
        FilledButton(key: const Key('save-entity'), onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}
