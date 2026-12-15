import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/patient_session.dart';
import '../data/sync_status.dart';

/// Pushed routes are NOT inside the signed-in provider scope, so re-provide the session.
MaterialPageRoute<T> sessionRoute<T>(BuildContext context, Widget Function(BuildContext) builder) {
  final PatientSession s = context.read<PatientSession>();
  final SyncStatus st = context.read<SyncStatus>();
  return MaterialPageRoute<T>(
    builder: (BuildContext _) => MultiProvider(
      providers: [
        Provider<PatientSession>.value(value: s),
        ChangeNotifierProvider<SyncStatus>.value(value: st),
      ],
      child: Builder(builder: builder),
    ),
  );
}

Future<T?> pushSession<T>(BuildContext context, Widget Function(BuildContext) builder) =>
    Navigator.of(context).push<T>(sessionRoute<T>(context, builder));
