import 'package:flutter/material.dart';

import '../engine/game_types.dart';
import '../suggestion.dart';

class GameCompleteScreen extends StatelessWidget {
  const GameCompleteScreen({super.key, required this.info, required this.result, required this.next});
  final GameInfo info;
  final GameResultData result;
  final GameSuggestion next;

  @override
  Widget build(BuildContext context) {
    final int pct = (result.accuracy * 100).round();
    return Scaffold(
      appBar: AppBar(title: const Text('All done'), automaticallyImplyLeading: false),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: <Widget>[
            Icon(Icons.emoji_events, size: 96, color: Theme.of(context).colorScheme.primary),
            const SizedBox(height: 12),
            Text('Well done for taking part!',
                textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineMedium),
            const SizedBox(height: 24),
            _Stat(label: 'Score', value: '${result.score}'),
            _Stat(label: 'Right answers', value: '$pct%'),
            if (result.avgResponseMs != null)
              _Stat(label: 'Usual time per answer', value: '${(result.avgResponseMs! / 1000).toStringAsFixed(1)} seconds'),
            const SizedBox(height: 16),
            Text(next.reason, textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              'Saved on this phone. It is shared with your caregiver when you are online. '
              'Scores show how a game went today. They are not a medical test.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 32),
            FilledButton(
              key: const Key('back-to-games'),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Back to games'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Text(label, style: Theme.of(context).textTheme.titleLarge),
          Text(value, style: Theme.of(context).textTheme.headlineSmall),
        ],
      ),
    );
  }
}
