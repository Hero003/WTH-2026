import '../../core/format.dart';
import '../../core/models.dart';

class MetricSummary {
  const MetricSummary({
    required this.avg,
    required this.min,
    required this.max,
    required this.minAt,
    required this.maxAt,
  });

  final double avg;
  final double min;
  final double max;
  final DateTime minAt;
  final DateTime maxAt;
}

/// Avg / min / max of one metric, with when the extremes happened. Null when no sample has it.
MetricSummary? summarize(List<Sample> samples, double? Function(Sample) value) {
  final has = [for (final s in samples) if (value(s) != null) s];
  if (has.isEmpty) return null;
  double v(Sample s) => value(s)!;
  var lo = has.first, hi = has.first;
  var sum = 0.0;
  for (final s in has) {
    sum += v(s);
    if (v(s) < v(lo)) lo = s;
    if (v(s) > v(hi)) hi = s;
  }
  return MetricSummary(
    avg: sum / has.length,
    min: v(lo),
    max: v(hi),
    minAt: lo.ts,
    maxAt: hi.ts,
  );
}

/// One summary per calendar day with data, oldest first.
List<(DateTime, MetricSummary)> dailySummaries(List<Sample> samples, double? Function(Sample) value) {
  final byDay = <DateTime, List<Sample>>{};
  for (final s in samples) {
    byDay.putIfAbsent(startOfDay(s.ts), () => []).add(s);
  }
  final days = byDay.keys.toList()..sort();
  return [
    for (final d in days)
      if (summarize(byDay[d]!, value) case final m?) (d, m),
  ];
}

/// Averages samples into at most [maxPoints] buckets so long ranges chart quickly.
List<Sample> downsample(List<Sample> samples, int maxPoints) {
  if (samples.length <= maxPoints) return samples;
  final size = (samples.length / maxPoints).ceil();
  return [
    for (var i = 0; i < samples.length; i += size)
      _mean(samples.sublist(i, (i + size).clamp(0, samples.length))),
  ];
}

Sample _mean(List<Sample> b) => Sample(
      ts: b[b.length ~/ 2].ts,
      heartRate: b.fold(0.0, (a, s) => a + s.heartRate) / b.length,
      tempC: summarize(b, (s) => s.tempC)?.avg,
      breathingRate: summarize(b, (s) => s.breathingRate)?.avg,
      breathing: b.every((s) => s.breathing),
    );
