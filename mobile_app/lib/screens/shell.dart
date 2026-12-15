import 'package:flutter/material.dart';

import '../language/tr.dart';

/// Bottom navigation: Home, Games, Memories, Progress, Settings.
/// Pages are injected so the navigation can be tested without a database.
class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.pagesBuilder});
  final List<Widget> Function(BuildContext context, void Function(int index) goTo) pagesBuilder;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  void _goTo(int i) => setState(() => _index = i);

  @override
  Widget build(BuildContext context) {
    final List<Widget> pages = widget.pagesBuilder(context, _goTo);
    return Scaffold(
      body: SafeArea(child: IndexedStack(index: _index, children: pages)),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: _goTo,
        destinations: <NavigationDestination>[
          NavigationDestination(icon: const Icon(Icons.home_outlined), selectedIcon: const Icon(Icons.home), label: context.tr('nav.home')),
          NavigationDestination(icon: const Icon(Icons.extension_outlined), selectedIcon: const Icon(Icons.extension), label: context.tr('nav.games')),
          NavigationDestination(icon: const Icon(Icons.photo_album_outlined), selectedIcon: const Icon(Icons.photo_album), label: context.tr('nav.memories')),
          NavigationDestination(icon: const Icon(Icons.show_chart), selectedIcon: const Icon(Icons.show_chart), label: context.tr('nav.progress')),
          NavigationDestination(icon: const Icon(Icons.settings_outlined), selectedIcon: const Icon(Icons.settings), label: context.tr('nav.settings')),
        ],
      ),
    );
  }
}
