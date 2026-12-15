import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/patient_session.dart';
import '../../data/sync_status.dart';
import '../engine/game_types.dart';
import '../suggestion.dart';
import '../../language/tr.dart';
import 'game_icons.dart';
import 'game_intro_screen.dart';

/// Games tab: the seven games, each with the level the app suggests next.
class GamesScreen extends StatefulWidget {
  const GamesScreen({super.key});

  @override
  State<GamesScreen> createState() => _GamesScreenState();
}

class _GamesScreenState extends State<GamesScreen> {
  Future<Map<String, GameSuggestion>>? _future;
  int _revision = -1;

  Future<Map<String, GameSuggestion>> _load(PatientSession s) async {
    final Map<String, GameSuggestion> out = <String, GameSuggestion>{};
    for (final GameInfo g in kGameInfos) {
      out[g.code] = await suggestFor(s.repo, g.code);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final PatientSession session = context.read<PatientSession>();
    final SyncStatus status = context.watch<SyncStatus>();
    if (_future == null || _revision != status.revision) {
      _revision = status.revision;
      _future = _load(session);
    }
    return FutureBuilder<Map<String, GameSuggestion>>(
      future: _future,
      builder: (BuildContext context, AsyncSnapshot<Map<String, GameSuggestion>> snap) {
        final Map<String, GameSuggestion>? data = snap.data;
        return ListView(
          padding: const EdgeInsets.all(20),
          children: <Widget>[
            Text('Games', style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 4),
            Text('Pick a game. There is no rush and no wrong choice.',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 16),
            for (final GameInfo g in kGameInfos)
              Card(
                child: ListTile(
                  key: Key('game-${g.code}'),
                  contentPadding: const EdgeInsets.all(16),
                  leading: Icon(gameIcon(g.icon), size: 40),
                  title: Text(context.tr('game.${g.code}.title'), style: const TextStyle(fontSize: 22)),
                  subtitle: Text(
                    data == null
                        ? ''
                        : (data[g.code]!.last == null
                            ? 'Not played yet'
                            : 'Suggested level: ${kLevelNames[data[g.code]!.difficulty]}'),
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: data == null
                      ? null
                      : () async {
                          await Navigator.of(context).push<void>(MaterialPageRoute<void>(
                            builder: (BuildContext ctx) => MultiProvider(
                              providers: [
                                Provider<PatientSession>.value(value: session),
                                ChangeNotifierProvider<SyncStatus>.value(value: status),
                              ],
                              child: GameIntroScreen(info: g, suggestion: data[g.code]!),
                            ),
                          ));
                          if (mounted) {
                            setState(() => _future = _load(session));
                          }
                        },
                ),
              ),
          ],
        );
      },
    );
  }
}
