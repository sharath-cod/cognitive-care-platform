import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/sync_status.dart';

String formatClock(DateTime t) {
  final DateTime l = t.toLocal();
  final String hh = l.hour.toString().padLeft(2, '0');
  final String mm = l.minute.toString().padLeft(2, '0');
  return '$hh:$mm';
}

/// Tells the user, in plain words, whether data is only on this phone or confirmed by the server.
String describeSync(SyncStatus s) {
  switch (s.state) {
    case SyncState.syncing:
      return 'Syncing...';
    case SyncState.needsSignIn:
      return s.pending > 0
          ? '${s.pending} change(s) saved on this phone. Sign in while online to share them.'
          : 'Sign in while online to sync.';
    case SyncState.offline:
      return s.pending > 0
          ? 'Offline. ${s.pending} change(s) saved on this phone, waiting to sync.'
          : 'Offline. Everything you do is saved on this phone.';
    case SyncState.error:
      return s.message ?? 'Sync problem. Your data is safe on this phone.';
    case SyncState.idle:
      if (s.pending > 0) return '${s.pending} change(s) saved on this phone, waiting to sync.';
      return s.lastSyncAt == null
          ? 'Saved on this phone.'
          : 'All changes confirmed by the server at ${formatClock(s.lastSyncAt!)}.';
  }
}

IconData syncIcon(SyncStatus s) {
  switch (s.state) {
    case SyncState.syncing:
      return Icons.sync;
    case SyncState.offline:
      return Icons.cloud_off;
    case SyncState.needsSignIn:
    case SyncState.error:
      return Icons.error_outline;
    case SyncState.idle:
      return s.pending > 0 ? Icons.cloud_upload_outlined : Icons.cloud_done;
  }
}

class SyncBanner extends StatelessWidget {
  const SyncBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final SyncStatus s = context.watch<SyncStatus>();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: <Widget>[
            Icon(syncIcon(s), size: 32),
            const SizedBox(width: 12),
            Expanded(child: Text(describeSync(s), key: const Key('sync-text'), style: const TextStyle(fontSize: 16))),
          ],
        ),
      ),
    );
  }
}
