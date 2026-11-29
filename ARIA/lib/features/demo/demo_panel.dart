import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/clay/clay_tokens.dart';
import '../../core/clay/clay_widgets.dart';
import '../../core/navigation.dart';
import '../../core/providers.dart';
import '../../core/settings.dart';
import '../../data/seed.dart';

/// Floating "Demo" button, shown whenever the panel is enabled (also on real hardware).
class DemoButton extends ConsumerWidget {
  const DemoButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PressScale(child: FloatingActionButton.extended(
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => const DemoPanel(),
      ),
      icon: Icon(PhosphorIconsRegular.flask, color: Clay.of(context).mintInk),
      label: const Text('Demo'),
    ));
  }
}

class DemoPanel extends ConsumerWidget {
  const DemoPanel({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(repositoryProvider).demo;
    final live = !ref.watch(settingsProvider).isDemo;

    // Close the sheet first so alarms and snackbars aren't hidden behind it.
    void run(void Function() action) {
      Navigator.pop(context);
      action();
    }

    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Demo controls', style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 4),
              Text(
                  live
                      ? 'Layered on the live sensor: the real readings keep coming, only the simulated vital is replaced.'
                      : 'Each one acts like the monitor itself, through the same code path as real hardware.',
                  style: TextStyle(color: Clay.of(context).muted)),
            ]),
          ),
          ListTile(leading: const ClayIcon(PhosphorIconsRegular.handTap),
            title: const Text('Simulate double tap'),
            subtitle: const Text('Logs a feeding'),
            onTap: () => run(repo.simulateDoubleTap),
          ),
          ListTile(leading: const ClayIcon(PhosphorIconsRegular.siren),
            title: const Text('Simulate long press'),
            subtitle: const Text('Starts the emergency call countdown'),
            onTap: () => run(repo.simulateLongPress),
          ),
          ListTile(leading: const ClayIcon(PhosphorIconsRegular.wind),
            title: const Text('Simulate no breathing'),
            subtitle: Text('Stops breathing for 20 s; alarm after ${ref.watch(settingsProvider).apneaSeconds} s'),
            onTap: () => run(repo.simulateNoBreathing),
          ),
          ListTile(leading: const ClayIcon(PhosphorIconsRegular.thermometerSimple),
            title: const Text('Simulate fever'),
            subtitle: const Text('Temperature climbs to 38.2 °C over 10 s'),
            onTap: () => run(repo.simulateFever),
          ),
          ListTile(leading: const ClayIcon(PhosphorIconsRegular.heartbeat),
            title: const Text('Simulate fast heart rate'),
            subtitle: const Text('Heart rate climbs to 185 bpm over 10 s'),
            onTap: () => run(repo.simulateFastHeartRate),
          ),
          const Padding(padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8), child: Divider()),
          ListTile(leading: const ClayIcon(PhosphorIconsRegular.arrowCounterClockwise),
            title: const Text('Reset demo data'),
            subtitle: const Text('Rebuilds 14 days of history. Contacts are kept.'),
            onTap: () => _reset(context, ref),
          ),
        ],
      ),
    );
  }

  Future<void> _reset(BuildContext context, WidgetRef ref) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset demo data?'),
        content: const Text('Feedings, doctor visits and history you added will be replaced with the demo set.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Reset')),
        ],
      ),
    );
    if (ok != true) return;
    if (context.mounted) Navigator.pop(context);
    final now = DateTime.now();
    await seedDemoData(ref.read(dbProvider), now);
    await ref.read(settingsProvider.notifier).resetProfile(now);
    showSnack('Demo data reset');
  }
}
