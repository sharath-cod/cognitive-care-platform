import 'dart:async';

import 'package:flutter/material.dart';

import '../engine/difficulty.dart';
import '../engine/game_types.dart';
import '../engine/quiz.dart';

/// Shared screen for the five multiple-choice games.
class QuizView extends StatefulWidget {
  const QuizView({super.key, required this.game, required this.onFinished, required this.onQuit});
  final QuizGame game;
  final void Function(GameResultData result) onFinished;
  final VoidCallback onQuit;

  @override
  State<QuizView> createState() => _QuizViewState();
}

class _QuizViewState extends State<QuizView> {
  late final InactivityMonitor _monitor = InactivityMonitor(now: DateTime.now);
  late DateTime _shownAt = DateTime.now();
  Timer? _timer;
  bool _showHelp = false;
  bool _askedBreak = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _checkIdle());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _checkIdle() async {
    if (!mounted || _askedBreak) return;
    final HelpLevel level = _monitor.check();
    if (level == HelpLevel.hint) {
      setState(() => _showHelp = true);
    } else if (level == HelpLevel.suggestBreak) {
      _askedBreak = true;
      final bool? stop = await showDialog<bool>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
          title: const Text('Would you like a rest?'),
          content: const Text('There is no hurry. You can carry on, or stop for now.'),
          actions: <Widget>[
            TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: const Text('Carry on')),
            FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: const Text('Stop for now')),
          ],
        ),
      );
      _askedBreak = false;
      _monitor.interaction();
      if (stop == true) widget.onQuit();
    }
  }

  void _answer(int i) {
    _monitor.interaction();
    final int ms = DateTime.now().difference(_shownAt).inMilliseconds;
    widget.game.answer(i, ms);
    if (widget.game.isComplete) {
      widget.onFinished(widget.game.result());
      return;
    }
    setState(() {
      _shownAt = DateTime.now();
      _showHelp = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final QuizGame g = widget.game;
    final Question q = g.current;
    return Padding(
      padding: const EdgeInsets.all(20),
      child: ListView(
        children: <Widget>[
          Text('Question ${g.index + 1} of ${g.total}', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          LinearProgressIndicator(value: g.index / g.total, minHeight: 10),
          const SizedBox(height: 24),
          Text(q.prompt, style: Theme.of(context).textTheme.headlineSmall, textAlign: TextAlign.center),
          if (q.visual != null) ...<Widget>[
            const SizedBox(height: 16),
            Text(q.visual!, style: const TextStyle(fontSize: 56), textAlign: TextAlign.center),
          ],
          const SizedBox(height: 24),
          for (int i = 0; i < q.options.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Opacity(
                opacity: g.isHidden(i) ? 0.25 : 1,
                child: OutlinedButton(
                  key: Key('option-$i'),
                  onPressed: g.isHidden(i) ? null : () => _answer(i),
                  child: Text(q.options[i]),
                ),
              ),
            ),
          if (_showHelp)
            Card(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: <Widget>[
                    const Text('Take your time. Would you like a hint?', style: TextStyle(fontSize: 18)),
                    const SizedBox(height: 8),
                    FilledButton(
                      onPressed: () {
                        _monitor.interaction();
                        setState(() {
                          g.hint();
                          _showHelp = false;
                        });
                      },
                      child: const Text('Show a hint'),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: g.isComplete
                ? null
                : () {
                    _monitor.interaction();
                    setState(g.hint);
                  },
            icon: const Icon(Icons.lightbulb_outline),
            label: const Text('Hint'),
          ),
        ],
      ),
    );
  }
}
