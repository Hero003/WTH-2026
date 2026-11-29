import 'package:flutter_test/flutter_test.dart';
import 'package:night_shift/core/models.dart';
import 'package:night_shift/features/doctor/report_csv.dart';
import 'package:night_shift/features/feeding/feeding_stats.dart';
import 'package:night_shift/features/stats/range_data.dart';
import 'package:night_shift/features/stats/stats.dart';

Sample s(DateTime ts, double hr, [double temp = 36.8]) =>
    Sample(ts: ts, heartRate: hr, tempC: temp, breathingRate: 35);

void main() {
  final t0 = DateTime(2026, 11, 27, 22, 0);

  test('summarize returns avg/min/max and when the extremes happened', () {
    final samples = [s(t0, 130), s(t0.add(const Duration(minutes: 1)), 150), s(t0.add(const Duration(minutes: 2)), 120)];
    final m = summarize(samples, (x) => x.heartRate)!;
    expect(m.avg, closeTo(133.33, 0.01));
    expect(m.max, 150);
    expect(m.maxAt, t0.add(const Duration(minutes: 1)));
    expect(m.min, 120);
    expect(m.minAt, t0.add(const Duration(minutes: 2)));
    expect(summarize(const [], (x) => x.heartRate), isNull);
  });

  test('dailySummaries splits at midnight', () {
    final samples = [s(t0, 130), s(DateTime(2026, 11, 28, 1), 140)];
    final days = dailySummaries(samples, (x) => x.heartRate);
    expect(days.map((d) => d.$1), [DateTime(2026, 11, 27), DateTime(2026, 11, 28)]);
  });

  test('downsample caps point count and keeps the mean', () {
    final samples = [for (var i = 0; i < 1000; i++) s(t0.add(Duration(minutes: i)), i.isEven ? 120 : 140)];
    final d = downsample(samples, 100);
    expect(d.length, lessThanOrEqualTo(100));
    expect(d.first.heartRate, closeTo(130, 0.01));
  });

  test('feeding stats: per day, average gap, full-day average', () {
    final feeds = [
      Feeding(ts: DateTime(2026, 11, 26, 1)),
      Feeding(ts: DateTime(2026, 11, 26, 4)),
      Feeding(ts: DateTime(2026, 11, 27, 1)),
      Feeding(ts: DateTime(2026, 11, 28, 1)),
    ];
    expect(feedsPerDay(feeds).values, [2, 1, 1]);
    expect(averageGap(feeds), const Duration(hours: 16)); // 48 h over 3 gaps
    expect(averageFeedsPerDay(feeds, DateTime(2026, 11, 28, 9)), 1.5); // today excluded
    expect(averageGap(feeds.take(1).toList()), isNull);
  });

  test('csv quotes notes with commas and quotes', () {
    final d = RangeData(
      from: t0,
      to: t0.add(const Duration(hours: 2)),
      samples: [s(t0, 130)],
      alerts: const [],
      feedings: [Feeding(ts: t0, note: 'left, then "right"')],
    );
    expect(buildReportCsv(d, babyName: 'Aria'), contains('"left, then ""right"""'));
  });
}
