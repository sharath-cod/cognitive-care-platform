import 'dart:async';

import 'package:flutter/material.dart';

import '../engine/game_types.dart';
import '../engine/memory_match.dart';

class MemoryView extends StatefulWidget {
  const MemoryView({
    super.key,
    required this.game,
    required this.timeMultiplier,
    required this.onFinished,
  });
  final MemoryMatchGame game;
  final double timeMultiplier;
  final void Function(GameResultData result) onFinished;

  @override
  State<MemoryView> createState() => _MemoryViewState();
}

class _MemoryViewState extends State<MemoryView> {
  bool _previewing = true;
  Timer? _timer;
  DateTime _lastFlip = DateTime.now();

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.game.previewDuration(timeMultiplier: widget.timeMultiplier), () {
      if (mounted) {
        setState(() {
          _previewing = false;
          _lastFlip = DateTime.now();
        });
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _tap(int i) {
    if (_previewing) return;
    final MemoryMatchGame g = widget.game;
    final DateTime now = DateTime.now();
    final FlipOutcome o = g.flip(i, now.difference(_lastFlip).inMilliseconds);
    if (o == FlipOutcome.ignored) return;
    _lastFlip = now;
    setState(() {});
    if (o == FlipOutcome.mismatch) {
      // Show the two cards long enough to read, longer when extra time is on.
      _timer = Timer(Duration(milliseconds: (1200 * widget.timeMultiplier).round()), () {
        if (!mounted) return;
        setState(g.resolveMismatch);
      });
    }
    if (g.isComplete) widget.onFinished(g.result());
  }

  @override
  Widget build(BuildContext context) {
    final MemoryMatchGame g = widget.game;
    final int columns = g.cards.length <= 6 ? 3 : 4;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: <Widget>[
          Text(
            _previewing ? 'Look at the cards...' : 'Pairs found: ${g.matches} of ${g.pairCount}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          Expanded(
            child: GridView.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: 10,
                crossAxisSpacing: 10,
              ),
              itemCount: g.cards.length,
              itemBuilder: (BuildContext context, int i) {
                final bool up = _previewing || g.isFaceUp(i);
                return InkWell(
                  key: Key('card-$i'),
                  onTap: () => _tap(i),
                  child: Container(
                    decoration: BoxDecoration(
                      color: g.isMatched(i)
                          ? Theme.of(context).colorScheme.primaryContainer
                          : (up ? Colors.white : Theme.of(context).colorScheme.primary),
                      border: Border.all(color: Theme.of(context).colorScheme.primary, width: 2),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    alignment: Alignment.center,
                    child: Text(up ? g.cards[i] : '?',
                        style: TextStyle(fontSize: 40, color: up ? Colors.black : Colors.white)),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
