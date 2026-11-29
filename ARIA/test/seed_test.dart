import 'package:flutter_test/flutter_test.dart';
import 'package:night_shift/core/format.dart';
import 'package:night_shift/data/seed.dart';
import 'package:night_shift/features/feeding/feeding_stats.dart';

void main() {
  final now = DateTime(2026, 11, 28, 3, 0);
  final data = generateDemoData(from: now.subtract(demoHistory), to: now, alertCount: 2);

  test('14 days of per-minute samples ending at now', () {
    expect(data.samples.length, 14 * 24 * 60);
    expect(now.difference(data.samples.last.ts).inMinutes, lessThanOrEqualTo(1));
  });

  test('vitals stay inside the demo ranges', () {
    for (final s in data.samples) {
      expect(s.heartRate, inInclusiveRange(115, 155));
      expect(s.tempC, inInclusiveRange(36.5, 37.2));
      expect(s.breathingRate, inInclusiveRange(30, 45));
    }
  });

  test('feeds are 2 to 3.5 hours apart and 7 to 9 per full day', () {
    final ts = data.feedings.map((f) => f.ts).toList();
    for (var i = 1; i < ts.length; i++) {
      expect(ts[i].difference(ts[i - 1]).inMinutes, inInclusiveRange(120, 210));
    }
    final perDay = feedsPerDay(data.feedings);
    final firstDay = startOfDay(data.samples.first.ts), today = startOfDay(now);
    for (final e in perDay.entries.where((e) => e.key != firstDay && e.key != today)) {
      expect(e.value, inInclusiveRange(7, 9), reason: '${e.key}');
    }
    expect(data.feedings.any((f) => f.ts.hour < 5), isTrue, reason: 'includes night feeds');
  });

  test('exactly two short breathing alerts', () {
    expect(data.alerts, hasLength(2));
    for (final a in data.alerts) {
      expect(a.seconds, inInclusiveRange(6, 12));
    }
  });

  test('same window gives identical data (reset is repeatable)', () {
    final again = generateDemoData(from: now.subtract(demoHistory), to: now, alertCount: 2);
    expect(again.feedings.map((f) => f.ts), data.feedings.map((f) => f.ts));
    expect(again.samples.last.heartRate, data.samples.last.heartRate);
  });

  test('backfill continues feeding rhythm from the last feed', () {
    final last = data.feedings.last.ts;
    final gap = generateDemoData(from: now, to: now.add(const Duration(hours: 10)), lastFeeding: last, seed: 7);
    final first = gap.feedings.first.ts.difference(last).inMinutes;
    expect(first, inInclusiveRange(120, 210));
    expect(gap.alerts, isEmpty);
  });
}
