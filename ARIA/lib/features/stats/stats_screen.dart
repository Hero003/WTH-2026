import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/clay/clay_tokens.dart';
import '../../core/clay/clay_widgets.dart';
import '../../core/format.dart';
import '../../core/metric_chart.dart';
import '../../core/motion.dart';
import '../../core/providers.dart';
import '../../core/settings.dart';
import '../doctor/doctor_screen.dart';
import 'range_data.dart';
import 'stats.dart';

enum StatsRange { today, week, sinceVisit, custom }

/// Ranges ending "now" are resolved inside the provider so they include fresh data on every refetch.
final statsProvider = FutureProvider.autoDispose.family<RangeData?, (StatsRange, DateTimeRange?)>((ref, query) async {
  final db = ref.watch(dbProvider);
  final now = DateTime.now();
  final (range, custom) = query;
  switch (range) {
    case StatsRange.today:
      return loadRange(db, startOfDay(now), now);
    case StatsRange.week:
      return loadRange(db, now.subtract(const Duration(days: 7)), now);
    case StatsRange.sinceVisit:
      final visits = await db.visits();
      final last = visits.where((v) => v.date.isBefore(now)).firstOrNull;
      return last == null ? null : loadRange(db, last.date, now);
    case StatsRange.custom:
      return custom == null ? null : loadRange(db, custom.start, custom.end);
  }
});

class StatsScreen extends ConsumerStatefulWidget {
  const StatsScreen({super.key});

  @override
  ConsumerState<StatsScreen> createState() => _StatsScreenState();
}

class _StatsScreenState extends ConsumerState<StatsScreen> {
  var _range = StatsRange.today;
  DateTimeRange? _custom;

  Future<void> _select(StatsRange r) async {
    if (r == StatsRange.custom) {
      final now = DateTime.now();
      final picked = await showDateRangePicker(
        context: context,
        firstDate: now.subtract(const Duration(days: 90)),
        lastDate: now,
        initialDateRange: _custom,
      );
      if (picked == null) return;
      // Include the whole last day, but never past now.
      final end = picked.end.add(const Duration(days: 1)).subtract(const Duration(milliseconds: 1));
      _custom = DateTimeRange(start: picked.start, end: end.isAfter(now) ? now : end);
    }
    setState(() => _range = r);
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(statsProvider((_range, _custom)));
    final settings = ref.watch(settingsProvider);
    final theme = Theme.of(context);
    final d = data.valueOrNull;

    final c = Clay.of(context);
    final Widget body;
    if (d == null && data.isLoading) {
      body = const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()));
    } else if (d == null) {
      body = Padding(
        padding: const EdgeInsets.only(top: 16),
        child: ClayAlert(
          tone: ClayTone.warning,
          text: _range == StatsRange.sinceVisit
              ? 'No doctor visit recorded yet. Add one on the Doctor tab.'
              : 'Pick a date range.',
        ),
      );
    } else {
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 14, 8, 14),
            child: Text(
              '${fmtDateTime(d.from)} to ${fmtDateTime(d.to)}',
              style: theme.textTheme.bodyMedium?.copyWith(color: c.muted, fontFeatures: tabular),
            ),
          ),
          _MetricStats(
            title: 'Heart rate',
            icon: PhosphorIconsRegular.heartbeat,
            unit: 'bpm',
            decimals: 0,
            summary: d.heartRate,
            chart: MetricChart(samples: d.chartSamples, value: (s) => s.heartRate, color: c.mintStrong),
          ),
          const SizedBox(height: 16),
          _MetricStats(
            title: 'Temperature',
            icon: PhosphorIconsRegular.thermometerSimple,
            unit: '°C',
            decimals: 1,
            summary: d.temperature,
            chart: MetricChart(
              samples: d.chartSamples,
              value: (s) => s.tempC,
              color: c.amber,
              decimals: 1,
              thresholds: [settings.tempLow, settings.tempHigh],
            ),
          ),
          const SizedBox(height: 16),
          ClayCard(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(children: [
                  Icon(PhosphorIconsRegular.wind, size: 24, color: c.muted),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      d.alerts.isEmpty
                          ? 'No breathing alerts'
                          : '${d.alerts.length} breathing ${d.alerts.length == 1 ? 'alert' : 'alerts'} · ${d.alertSeconds} s total',
                      style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, fontFeatures: tabular),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                for (final a in d.alerts.reversed)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(color: c.alarm, shape: BoxShape.circle),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(fmtDateTime(a.start),
                            style: theme.textTheme.bodyLarge?.copyWith(fontFeatures: tabular)),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(color: c.error, borderRadius: BorderRadius.circular(Clay.pill)),
                        child: Text('${a.seconds} s',
                            style: theme.textTheme.labelLarge?.copyWith(color: c.onError, fontFeatures: tabular)),
                      ),
                    ]),
                  ),
              ],
            ),
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 112),
      children: [
        const DoctorReportCard(),
        const ClaySectionLabel('Trends'),
        ClayTabs<StatsRange>(
          options: const [
            (StatsRange.today, 'Today'),
            (StatsRange.week, '7 days'),
            (StatsRange.sinceVisit, 'Since visit'),
            (StatsRange.custom, 'Custom'),
          ],
          selected: _range,
          onChanged: _select,
        ),
        // Range changes cross-fade instead of the cards snapping to new numbers.
        AnimatedSwitcher(
          duration: motion(context, const Duration(milliseconds: 180)),
          switchInCurve: easeOutStrong,
          switchOutCurve: easeOutStrong,
          child: KeyedSubtree(key: ValueKey((_range, _custom, d == null)), child: body),
        ),
        const VisitsSection(),
      ],
    );
  }
}

class _MetricStats extends StatelessWidget {
  const _MetricStats({
    required this.title,
    required this.icon,
    required this.unit,
    required this.decimals,
    required this.summary,
    required this.chart,
  });

  final String title;
  final IconData icon;
  final String unit;
  final int decimals;
  final MetricSummary? summary;
  final Widget chart;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = Clay.of(context);
    final s = summary;
    String v(double x) => x.toStringAsFixed(decimals);

    Widget extreme(String label, double value, DateTime at) => Expanded(
          child: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(label, style: theme.textTheme.labelMedium?.copyWith(color: c.muted)),
              const SizedBox(height: 2),
              Text('${v(value)} $unit',
                  style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700, fontFeatures: tabular)),
              const SizedBox(height: 2),
              Text('${fmtDateShort(at)}, ${fmtTime(at)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: c.muted, fontFeatures: tabular)),
            ]),
          ),
        );

    return ClayCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(icon, size: 20, color: c.muted),
            const SizedBox(width: 8),
            Text(title, style: theme.textTheme.titleMedium?.copyWith(color: c.muted)),
          ]),
          if (s == null)
            const Padding(padding: EdgeInsets.only(top: 12), child: Text('No data in this range'))
          else ...[
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(v(s.avg), style: theme.textTheme.displaySmall?.copyWith(fontFeatures: tabular)),
                const SizedBox(width: 6),
                Text('$unit average', style: theme.textTheme.titleMedium?.copyWith(color: c.muted)),
              ],
            ),
            const SizedBox(height: 16),
            Row(children: [
              extreme('Highest', s.max, s.maxAt),
              const SizedBox(width: 10),
              extreme('Lowest', s.min, s.minAt),
            ]),
            const SizedBox(height: 16),
            SizedBox(height: 160, child: chart),
          ],
        ],
      ),
    );
  }
}