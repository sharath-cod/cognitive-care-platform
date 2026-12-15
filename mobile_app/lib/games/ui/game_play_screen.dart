import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/patient_session.dart';
import '../../data/sync_status.dart';
import '../engine/attention.dart';
import '../engine/game_factory.dart';
import '../engine/game_types.dart';
import '../engine/memory_match.dart';
import '../engine/quiz.dart';
import '../suggestion.dart';
import 'attention_view.dart';
import 'game_complete_screen.dart';
import 'memory_view.dart';
import 'quiz_view.dart';

class GamePlayScreen extends StatefulWidget {
  const GamePlayScreen({
    super.key,
    required this.info,
    required this.difficulty,
    required this.timeMultiplier,
  });
  final GameInfo info;
  final int difficulty;
  final double timeMultiplier;

  @override
  State<GamePlayScreen> createState() => _GamePlayScreenState();
}

class _GamePlayScreenState extends State<GamePlayScreen> {
  late final CognitiveGame _game = buildGame(
    widget.info.code,
    difficulty: widget.difficulty,
    timeMultiplier: widget.timeMultiplier,
  );
  final DateTime _startedAt = DateTime.now();
  bool _saved = false;

  /// Saves to the LOCAL database first (works offline). The sync queue sends it later.
  Future<void> _finish(GameResultData result, {required bool quit}) async {
    if (_saved) return;
    _saved = true;
    final PatientSession session = context.read<PatientSession>();
    final NavigatorState nav = Navigator.of(context);
    final SyncStatus status = context.read<SyncStatus>();
    GameSuggestion? next;
    final bool hasActivity = result.completed || result.metrics.values.any((dynamic v) => v is int && v > 0);
    if (hasActivity) {
      await session.repo.saveGameSession(
        gameCode: widget.info.code,
        difficulty: widget.difficulty,
        startedAt: _startedAt,
        result: result,
      );
      next = await afterSession(session.repo, widget.info.code);
    }
    if (quit || !mounted) {
      nav.pop();
      return;
    }
    nav.pushReplacement(MaterialPageRoute<void>(
      builder: (BuildContext _) => MultiProvider(
        providers: [
          Provider<PatientSession>.value(value: session),
          ChangeNotifierProvider<SyncStatus>.value(value: status),
        ],
        child: GameCompleteScreen(info: widget.info, result: result, next: next!),
      ),
    ));
  }

  Future<void> _confirmQuit() async {
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Stop this game?'),
        content: const Text('What you have done so far will be kept.'),
        actions: <Widget>[
          TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Keep playing')),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Stop')),
        ],
      ),
    );
    if (yes == true) {
      await _finish(_game.result(completed: false), quit: true);
    }
  }

  Widget _body() {
    final CognitiveGame g = _game;
    if (g is QuizGame) {
      return QuizView(
        game: g,
        onFinished: (GameResultData r) => _finish(r, quit: false),
        onQuit: () => _finish(g.result(completed: false), quit: true),
      );
    }
    if (g is MemoryMatchGame) {
      return MemoryView(
        game: g,
        timeMultiplier: widget.timeMultiplier,
        onFinished: (GameResultData r) => _finish(r, quit: false),
      );
    }
    return AttentionView(
      game: g as AttentionGame,
      onFinished: (GameResultData r) => _finish(r, quit: false),
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop) _confirmQuit();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.info.title),
          actions: <Widget>[
            IconButton(icon: const Icon(Icons.close), tooltip: 'Stop', onPressed: _confirmQuit),
          ],
        ),
        body: SafeArea(child: _body()),
      ),
    );
  }
}
