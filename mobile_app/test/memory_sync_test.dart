import 'package:flutter_test/flutter_test.dart';

import 'support/sync_harness.dart';
import 'support/sync_suite.dart';

void main() {
  // Runs the REAL SyncService against in-memory storage (no SQLite needed).
  runSyncSuite('memory', (DateTime Function() now) async => MemoryHarness(now));
}
