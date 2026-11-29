import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/clay/clay_tokens.dart';
import '../../core/clay/clay_widgets.dart';
import '../../core/db.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/navigation.dart';
import '../../core/providers.dart';
import 'feeding_stats.dart';
import 'log_feeding.dart';

final allFeedingsProvider = FutureProvider<List<Feeding>>((ref) => ref.watch(dbProvider).feedings());

class FeedingScreen extends ConsumerWidget {
  const FeedingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feedings = ref.watch(allFeedingsProvider).valueOrNull;
    if (feedings == null) return const Center(child: CircularProgressIndicator());

    final now = DateTime.now();
    final weekAgo = now.subtract(const Duration(days: 7));
    final lastWeek = feedings.where((f) => f.ts.isAfter(weekAgo)).toList();
    final perDay = feedsPerDay(feedings);
    final avgPerDay = averageFeedsPerDay(lastWeek, now);
    final gap = averageGap(lastWeek);
    final newestFirst = feedings.reversed.toList();
    final theme = Theme.of(context);
    final c = Clay.of(context);

    // One clay card per day; indices point into newestFirst so each row knows its previous feed.
    final days = <(DateTime, List<int>)>[];
    for (var i = 0; i < newestFirst.length; i++) {
      final d = startOfDay(newestFirst[i].ts);
      if (days.isEmpty || days.last.$1 != d) days.add((d, []));
      days.last.$2.add(i);
    }

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 112),
      itemCount: days.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return ClayCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text('${perDay[startOfDay(now)] ?? 0}',
                        style: theme.textTheme.displayMedium?.copyWith(fontFeatures: tabular)),
                    const SizedBox(width: 8),
                    Text('feeds today', style: theme.textTheme.titleLarge?.copyWith(color: c.muted)),
                  ],
                ),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(
                    child: ClayStat(label: 'Daily average, 7 days', value: avgPerDay?.toStringAsFixed(1) ?? '–'),
                  ),
                  Expanded(child: ClayStat(label: 'Average gap', value: gap == null ? '–' : fmtDuration(gap))),
                ]),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: PressScale(child: FilledButton.icon(
                    onPressed: () => _addFeeding(context, ref),
                    icon: const Icon(PhosphorIconsRegular.plus),
                    label: const Text('Add feeding'),
                  )),
                ),
              ],
            ),
          );
        }
        final (day, rows) = days[index - 1];
        return Padding(
          padding: const EdgeInsets.only(top: 16),
          child: ClayCard(
            padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(children: [
                    Expanded(child: Text(fmtDate(day), style: theme.textTheme.titleMedium)),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(gradient: c.well(), borderRadius: BorderRadius.circular(Clay.pill)),
                      child: Text('${perDay[day]} feeds',
                          style: theme.textTheme.labelMedium?.copyWith(fontFeatures: tabular)),
                    ),
                  ]),
                ),
                const SizedBox(height: 4),
                for (final i in rows)
                  _FeedingTile(
                    feeding: newestFirst[i],
                    previous: i + 1 < newestFirst.length ? newestFirst[i + 1] : null,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _addFeeding(BuildContext context, WidgetRef ref) async {
    final picked = await showTimePicker(context: context, initialTime: TimeOfDay.now(), helpText: 'Feeding time');
    if (picked == null) return;
    final now = DateTime.now();
    var ts = DateTime(now.year, now.month, now.day, picked.hour, picked.minute);
    if (ts.isAfter(now)) ts = ts.subtract(const Duration(days: 1)); // a future time means last night
    await logFeeding(ref, ts, source: 'manual');
  }
}

class _FeedingTile extends ConsumerWidget {
  const _FeedingTile({required this.feeding, required this.previous});

  final Feeding feeding;
  final Feeding? previous;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.read(dbProvider);
    final p = previous;
    final detail = [
      if (p != null) '${fmtDuration(feeding.ts.difference(p.ts))} after previous',
      feeding.source == 'device' ? 'from monitor' : 'added in app',
    ].join('  ·  ');
    return Dismissible(
      key: ValueKey(feeding.id),
      direction: DismissDirection.endToStart,
      background: Container(
        decoration: BoxDecoration(
          color: Clay.of(context).error,
          borderRadius: BorderRadius.circular(Clay.rMd),
        ),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Icon(PhosphorIconsRegular.trash, color: Clay.of(context).onError),
      ),
      onDismissed: (_) async {
        await db.deleteFeeding(feeding.id!);
        showSnack('Feeding at ${fmtTime(feeding.ts)} deleted',
            action: SnackBarAction(label: 'Undo', onPressed: () => db.insertFeeding(feeding)));
      },
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        leading: ClayIcon(
          feeding.source == 'device' ? PhosphorIconsRegular.handTap : PhosphorIconsRegular.deviceMobile,
          size: 40,
          mint: feeding.source == 'device',
        ),
        title: Text(fmtTime(feeding.ts),
            style: const TextStyle(fontFeatures: tabular, fontWeight: FontWeight.w700)),
        subtitle: Text(
          feeding.note.isEmpty ? detail : '${feeding.note}\n$detail',
          style: const TextStyle(fontFeatures: tabular),
        ),
        isThreeLine: feeding.note.isNotEmpty,
        trailing: IconButton(
          tooltip: 'Edit note',
          icon: const Icon(PhosphorIconsRegular.notePencil),
          onPressed: () => _editNote(context, db),
        ),
      ),
    );
  }

  Future<void> _editNote(BuildContext context, AppDb db) async {
    final controller = TextEditingController(text: feeding.note);
    final note = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Feeding at ${fmtTime(feeding.ts)}'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Note', hintText: 'e.g. 90 ml, left side'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Save')),
        ],
      ),
    );
    controller.dispose();
    if (note != null) await db.updateFeeding(feeding.copyWith(note: note.trim()));
  }
}
