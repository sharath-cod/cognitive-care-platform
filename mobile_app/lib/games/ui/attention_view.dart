import 'dart:async';

import 'package:flutter/material.dart';

import '../engine/attention.dart';
import '../engine/game_types.dart';

class AttentionView extends StatefulWidget {
  const AttentionView({super.key, required this.game, required this.onFinished});
  final AttentionGame game;
  final void Function(GameResultData result) onFinished;

  @override
  State<AttentionView> createState() => _AttentionViewState();
}

class _AttentionViewState extends State<AttentionView> {
  Timer? _timer;
  int _countdown = 3;
  int _index = -1; // -1 = get ready
  bool _tapped = false;
  int? _reactionMs;
  late DateTime _shownAt;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (Timer t) {
      if (!mounted) return;
      if (_countdown > 1) {
        setState(() => _countdown--);
      } else {
        t.cancel();
        _showNext();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _showNext() {
    if (!mounted) return;
    setState(() {
      _index++;
      _tapped = false;
      _reactionMs = null;
      _shownAt = DateTime.now();
    });
    _timer = Timer(Duration(milliseconds: widget.game.displayMs), _endStimulus);
  }

  void _endStimulus() {
    if (!mounted) return;
    widget.game.record(_index, tapped: _tapped, reactionMs: _reactionMs);
    if (widget.game.isComplete) {
      widget.onFinished(widget.game.result());
    } else {
      _showNext();
    }
  }

  void _tap() {
    if (_index < 0 || _tapped) return;
    setState(() {
      _tapped = true;
      _reactionMs = DateTime.now().difference(_shownAt).inMilliseconds;
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool ready = _index < 0;
    return GestureDetector(
      key: const Key('attention-area'),
      behavior: HitTestBehavior.opaque,
      onTap: _tap,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Text(
              ready ? 'Get ready... $_countdown' : 'Tap the screen only when you see the star',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 32),
            SizedBox(
              height: 140,
              child: Center(
                child: Text(ready ? '' : widget.game.stimuli[_index], style: const TextStyle(fontSize: 100)),
              ),
            ),
            const SizedBox(height: 24),
            if (!ready)
              Text(
                _tapped ? 'Tapped' : '${_index + 1} of ${widget.game.stimuli.length}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
          ],
        ),
      ),
    );
  }
}
