import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';

import 'sync_service.dart';

/// Triggers [SyncService.syncNow] when connectivity returns and every minute.
/// (A network-up signal does not mean the server is reachable; the service handles that.)
class SyncScheduler {
  SyncScheduler(this.service);
  final SyncService service;
  StreamSubscription<List<ConnectivityResult>>? _connSub;
  Timer? _timer;

  void start() {
    _connSub = Connectivity().onConnectivityChanged.listen((List<ConnectivityResult> r) {
      if (r.any((ConnectivityResult c) => c != ConnectivityResult.none)) service.syncNow();
    });
    _timer = Timer.periodic(const Duration(seconds: 60), (_) => service.syncNow());
    service.syncNow();
  }

  Future<void> dispose() async {
    await _connSub?.cancel();
    _timer?.cancel();
  }
}
