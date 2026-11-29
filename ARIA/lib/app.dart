import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/clay/clay_theme.dart';
import 'core/clay/clay_tokens.dart';
import 'core/navigation.dart';
import 'core/settings.dart';
import 'features/demo/demo_panel.dart';
import 'features/contacts/contacts_screen.dart';
import 'features/events/device_event_router.dart';
import 'features/feeding/feeding_screen.dart';
import 'features/live/live_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/stats/stats_screen.dart';

class NightShiftApp extends StatelessWidget {
  const NightShiftApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Night Shift',
      debugShowCheckedModeBanner: false,
      navigatorKey: navigatorKey,
      scaffoldMessengerKey: messengerKey,
      theme: clayTheme(Clay.light, Brightness.light),
      home: const DeviceEventRouter(child: Shell()),
    );
  }
}

class _Tab {
  const _Tab(this.label, this.icon, this.selectedIcon, this.screen);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget screen;
}

const _tabs = [
  _Tab('Live', PhosphorIconsRegular.heartbeat, PhosphorIconsFill.heartbeat, LiveScreen()),
  _Tab('Feeds', PhosphorIconsRegular.drop, PhosphorIconsFill.drop, FeedingScreen()),
  _Tab('Insights', PhosphorIconsRegular.chartLineUp, PhosphorIconsFill.chartLineUp, StatsScreen()),
  _Tab('Contacts', PhosphorIconsRegular.usersThree, PhosphorIconsFill.usersThree, ContactsScreen()),
];

class Shell extends ConsumerStatefulWidget {
  const Shell({super.key});

  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  var _index = 0;

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final c = Clay.of(context);
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 24,
        title: Text(_index == 0 ? settings.babyName : _tabs[_index].label,
            style: Theme.of(context).textTheme.headlineMedium),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: IconButton(
              tooltip: 'Settings',
              icon: const Icon(PhosphorIconsRegular.gearSix),
              onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const SettingsScreen())),
            ),
          ),
        ],
      ),
      body: IndexedStack(index: _index, children: [for (final t in _tabs) t.screen]),
      floatingActionButton: settings.demoPanel ? const DemoButton() : null,
      bottomNavigationBar: DecoratedBox(
        // Raised clay bar: shadow falls upward onto the page.
        decoration: BoxDecoration(
          color: c.surface,
          boxShadow: [BoxShadow(color: c.shadow.withValues(alpha: 0.18), blurRadius: 24, offset: const Offset(0, -6))],
        ),
        child: NavigationBar(
          selectedIndex: _index,
          onDestinationSelected: (i) => setState(() => _index = i),
          destinations: [
            for (final t in _tabs)
              NavigationDestination(icon: Icon(t.icon), selectedIcon: Icon(t.selectedIcon), label: t.label),
          ],
        ),
      ),
    );
  }
}
