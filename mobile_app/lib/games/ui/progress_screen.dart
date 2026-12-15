import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/patient_session.dart';
import '../../data/sync_status.dart';
import '../engine/game_types.dart';
import 'game_icons.dart';

/// Progress tab: performance history from the local database (works offline).
class ProgressScreen extends StatefulWidget {
  const ProgressScreen({super.key});

  @override
  State<ProgressScreen> createState() => _ProgressScreenState();
}

class _ProgressScreenState extends State<ProgressScreen> {
  Future<List<Map<String, Object?>>>? _future;
  int _revision = -1;

  @override
  Widget build(BuildContext context) {
    final PatientSession session = context.read<PatientSession>();
    final SyncStatus status = context.watch<SyncStatus>();
    if (_future == null || _revision != status.revision) {
      _revision = status.revision;
      _future = session.repo.gameSessions(limit: 500);
    }
    return FutureBuilder<List<Map<String, Object?>>>(
      future: _future,
      builder: (BuildContext context, AsyncSnapshot<List<Map<String, Object?>>> snap) {
        if (!snap.hasData) return const Center(child: CircularProgressIndicator());
        final List<SessionOutcome> all = snap.data!.map(SessionOutcome.fromRow).toList();
        return ListView(
          padding: const EdgeInsets.all(20),
          children: <Widget>[
            Text('My progress', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 4),
            const Text('This shows how your games went. It is not a medical test.'),
            const SizedBox(height: 16),
            if (all.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 24),
                child: Text('No games played yet. Try one from the Games tab.', style: TextStyle(fontSize: 20)),
              ),
            for (final GameInfo g in kGameInfos)
              _GameCard(info: g, sessions: all.where((SessionOutcome s) => s.gameCode == g.code).toList()),
          ],
        );
      },
    );
  }
}

class _GameCard extends StatelessWidget {
  const _GameCard({required this.info, required this.sessions});
  final GameInfo info;
  final List<SessionOutcome> sessions; // newest first

  @override
  Widget build(BuildContext context) {
    if (sessions.isEmpty) return const SizedBox.shrink();
    final int best = sessions.map((SessionOutcome s) => s.score).reduce((int a, int b) => a > b ? a : b);
    final List<SessionOutcome> recent = sessions.take(10).toList().reversed.toList(); // oldest -> newest
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(children: <Widget>[
              Icon(gameIcon(info.icon), size: 32),
              const SizedBox(width: 12),
              Expanded(child: Text(info.title, style: Theme.of(context).textTheme.titleLarge)),
            ]),
            const SizedBox(height: 8),
            Text('Played ${sessions.length} time(s). Best score: $best.'),
            const SizedBox(height: 12),
            SizedBox(
              height: 64,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: <Widget>[
                  for (final SessionOutcome s in recent)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Semantics(
                          label: '${(s.accuracy * 100).round()} percent right',
                          child: Container(
                            height: 6 + 58 * s.accuracy.clamp(0.0, 1.0),
                            color: s.completed
                                ? Theme.of(context).colorScheme.primary
                                : Theme.of(context).colorScheme.outline,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            const Text('Bars show right answers for your last games.', style: TextStyle(fontSize: 13)),
          ],
        ),
      ),
    );
  }
}
