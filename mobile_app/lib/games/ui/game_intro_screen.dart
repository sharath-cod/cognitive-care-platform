import 'package:flutter/material.dart';

import '../engine/game_types.dart';
import '../suggestion.dart';
import '../../screens/session_route.dart';
import '../../language/tr.dart';
import 'game_icons.dart';
import 'game_play_screen.dart';

class GameIntroScreen extends StatefulWidget {
  const GameIntroScreen({super.key, required this.info, required this.suggestion});
  final GameInfo info;
  final GameSuggestion suggestion;

  @override
  State<GameIntroScreen> createState() => _GameIntroScreenState();
}

class _GameIntroScreenState extends State<GameIntroScreen> {
  late int _difficulty = widget.suggestion.difficulty;

  @override
  Widget build(BuildContext context) {
    final GameInfo info = widget.info;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('game.${info.code}.title'))),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: <Widget>[
            Icon(gameIcon(info.icon), size: 72, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 16),
            Text('How to play', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(info.instructions, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 24),
            Text('Level', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: <Widget>[
                for (int d = kMinDifficulty; d <= kMaxDifficulty; d++)
                  ChoiceChip(
                    key: Key('level-$d'),
                    label: Text('$d  ${kLevelNames[d]}${d == widget.suggestion.difficulty ? '  (suggested)' : ''}',
                        style: const TextStyle(fontSize: 18)),
                    selected: _difficulty == d,
                    onSelected: (_) => setState(() => _difficulty = d),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(widget.suggestion.reason),
            if (widget.suggestion.timeMultiplier > 1.0)
              const Padding(
                padding: EdgeInsets.only(top: 4),
                child: Text('Extra time is switched on for you.'),
              ),
            const SizedBox(height: 32),
            FilledButton(
              key: const Key('start-game'),
              onPressed: () => Navigator.of(context).pushReplacement(sessionRoute<void>(
                context,
                (BuildContext _) => GamePlayScreen(
                  info: info,
                  difficulty: _difficulty,
                  timeMultiplier: widget.suggestion.timeMultiplier,
                ),
              )),
              child: const Text('Start'),
            ),
          ],
        ),
      ),
    );
  }
}
