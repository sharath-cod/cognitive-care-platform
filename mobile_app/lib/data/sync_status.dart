import 'package:flutter/foundation.dart';

enum SyncState { idle, syncing, offline, error, needsSignIn }

class SyncStatus extends ChangeNotifier {
  SyncState state = SyncState.idle;
  int pending = 0;
  int conflicts = 0;
  int rejected = 0;
  DateTime? lastSyncAt;
  String? message;

  /// Bumped whenever local data may have changed (screens reload on change).
  int revision = 0;

  void update({
    SyncState? state,
    int? pending,
    int? conflicts,
    int? rejected,
    DateTime? lastSyncAt,
    String? message,
    bool clearMessage = false,
    bool dataChanged = false,
  }) {
    this.state = state ?? this.state;
    this.pending = pending ?? this.pending;
    this.conflicts = conflicts ?? this.conflicts;
    this.rejected = rejected ?? this.rejected;
    this.lastSyncAt = lastSyncAt ?? this.lastSyncAt;
    this.message = clearMessage ? null : (message ?? this.message);
    if (dataChanged) revision++;
    notifyListeners();
  }
}
