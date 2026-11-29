import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

import 'clay/clay_tokens.dart';
import 'format.dart';
import 'models.dart';

/// Single-series line chart over time. Shared by Live and Stats.
class MetricChart extends StatelessWidget {
  const MetricChart({
    super.key,
    required this.samples,
    required this.value,
    required this.color,
    this.minY,
    this.maxY,
    this.thresholds = const [],
    this.decimals = 0,
  });

  final List<Sample> samples;

  /// Samples where this returns null are skipped.
  final double? Function(Sample) value;
  final Color color;
  final double? minY;
  final double? maxY;

  /// Dashed horizontal guide lines, e.g. temperature warning limits.
  final List<double> thresholds;
  final int decimals;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final labelStyle = theme.textTheme.labelSmall?.copyWith(color: muted, fontFeatures: tabular);
    final pts = [for (final s in samples) if (value(s) case final v?) (s.ts.millisecondsSinceEpoch.toDouble(), v)];
    if (pts.length < 2) {
      return Center(child: Text('Collecting data', style: labelStyle));
    }
    final minX = pts.first.$1;
    final maxX = pts.last.$1;
    final multiDay = maxX - minX > const Duration(hours: 24).inMilliseconds;
    // fl_chart puts ticks on multiples of the interval and always labels both axis ends,
    // so both ends are snapped to a round step: otherwise an end label overprints its neighbour.
    final values = pts.map((p) => p.$2);
    final rawLo = minY ?? values.reduce((a, b) => a < b ? a : b);
    final rawHi = maxY ?? values.reduce((a, b) => a > b ? a : b);
    final yInterval = _niceStep((rawHi - rawLo) / 3);
    final lo = (rawLo / yInterval).floorToDouble() * yInterval;
    var hi = (rawHi / yInterval).ceilToDouble() * yInterval;
    if (hi <= lo) hi = lo + yInterval;

    String xLabel(double v) {
      final t = DateTime.fromMillisecondsSinceEpoch(v.round());
      return multiDay ? fmtDateShort(t) : fmtTime(t);
    }

    return LineChart(
      duration: Duration.zero,
      LineChartData(
        minX: minX,
        maxX: maxX,
        minY: lo,
        maxY: hi,
        clipData: const FlClipData.all(),
        lineTouchData: const LineTouchData(enabled: false),
        borderData: FlBorderData(show: false),
        gridData: FlGridData(
          drawVerticalLine: false,
          horizontalInterval: yInterval,
          getDrawingHorizontalLine: (_) => FlLine(color: theme.colorScheme.outlineVariant, strokeWidth: 1),
        ),
        extraLinesData: ExtraLinesData(horizontalLines: [
          for (final t in thresholds)
            HorizontalLine(y: t, color: Clay.of(context).limit, strokeWidth: 1.5, dashArray: [5, 4]),
        ]),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(),
          rightTitles: const AxisTitles(),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 40,
              interval: yInterval,
              getTitlesWidget: (v, meta) => SideTitleWidget(
                meta: meta,
                child: Text(v.toStringAsFixed(decimals), style: labelStyle),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 22,
              interval: maxX - minX,
              // Only the two ends: in-between ticks land at arbitrary times and collide with them.
              getTitlesWidget: (v, meta) => v != meta.min && v != meta.max
                  ? const SizedBox.shrink()
                  : SideTitleWidget(
                      meta: meta,
                      fitInside: SideTitleFitInsideData.fromTitleMeta(meta),
                      child: Text(xLabel(v), style: labelStyle),
                    ),
            ),
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: [for (final (x, y) in pts) FlSpot(x, y)],
            color: color,
            barWidth: pts.length > 150 ? 1.5 : 2.5,
            isStrokeCapRound: true,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(show: true, color: color.withValues(alpha: 0.10)),
          ),
        ],
      ),
    );
  }
}

/// Smallest "round" step (1, 2, 2.5, 4 or 5 × 10ⁿ) at least [raw].
double _niceStep(double raw) {
  if (raw <= 0) return 1;
  var magnitude = 1.0;
  while (magnitude * 10 <= raw) {
    magnitude *= 10;
  }
  while (magnitude > raw) {
    magnitude /= 10;
  }
  for (final m in const [1.0, 2.0, 2.5, 4.0, 5.0, 10.0]) {
    if (m * magnitude >= raw) return m * magnitude;
  }
  return 10 * magnitude;
}
