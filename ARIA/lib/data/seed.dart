import 'dart:math';

import '../core/db.dart';
import '../core/models.dart';

/// Fixed seed so "Reset demo data" always produces the same history.
const demoSeed = 42;
const demoHistory = Duration(days: 14);

/// Mean-reverting random walk, clamped to [min, max].
double walk(Random rng, double x,
    {required double mean, required double step, required double min, required double max}) {
  final next = x + (mean - x) * 0.05 + (rng.nextDouble() * 2 - 1) * step;
  return next.clamp(min, max).toDouble();
}

/// Gap between feeds. 2.7–3.4 h always lands 7–9 feeds in any 24 h, and stays inside the 2–3.5 h brief.
Duration _feedGap(Random rng) => Duration(minutes: 162 + rng.nextInt(43));

class DemoData {
  const DemoData(this.samples, this.feedings, this.alerts);

  final List<Sample> samples;
  final List<Feeding> feedings;
  final List<BreathingAlert> alerts;
}

/// Deterministic fake history for [from, to): per-minute samples, device-logged
/// feedings continuing from [lastFeeding], and [alertCount] short breathing pauses.
DemoData generateDemoData({
  required DateTime from,
  required DateTime to,
  DateTime? lastFeeding,
  int alertCount = 0,
  int seed = demoSeed,
}) {
  final rng = Random(seed);
  final start = DateTime.fromMillisecondsSinceEpoch(from.millisecondsSinceEpoch ~/ 60000 * 60000);

  final samples = <Sample>[];
  var hr = 135.0, temp = 36.85, br = 37.0;
  for (var t = start; t.isBefore(to); t = t.add(const Duration(minutes: 1))) {
    hr = walk(rng, hr, mean: 135, step: 2.5, min: 115, max: 155);
    temp = walk(rng, temp, mean: 36.85, step: 0.03, min: 36.5, max: 37.2);
    br = walk(rng, br, mean: 37, step: 1.0, min: 30, max: 45);
    samples.add(Sample(ts: t, heartRate: hr, tempC: temp, breathingRate: br));
  }

  final feedings = <Feeding>[];
  var next = lastFeeding != null ? lastFeeding.add(_feedGap(rng)) : start.add(Duration(minutes: rng.nextInt(120)));
  while (next.isBefore(to)) {
    feedings.add(Feeding(ts: next, source: 'device'));
    next = next.add(_feedGap(rng));
  }

  final alerts = <BreathingAlert>[];
  final minutes = samples.length;
  for (var i = 0; i < alertCount && minutes > 0; i++) {
    // Spread across the window, away from "now" so the live screen starts calm.
    final index = (minutes * (0.2 + 0.5 * i / max(1, alertCount)) + rng.nextInt(max(1, minutes ~/ 10))).floor();
    final at = samples[index].ts.add(Duration(seconds: rng.nextInt(45)));
    alerts.add(BreathingAlert(start: at, seconds: 6 + rng.nextInt(7)));
    samples[index] = samples[index].copyWith(breathing: false);
  }

  return DemoData(samples, feedings, alerts);
}

/// Wipes demo data and seeds [demoHistory] ending at [now], plus a doctor visit 10 days ago.
Future<void> seedDemoData(AppDb db, DateTime now) async {
  await db.clearDemoData();
  final data = generateDemoData(from: now.subtract(demoHistory), to: now, alertCount: 2);
  await db.insertSamples(data.samples);
  await db.insertFeedings(data.feedings);
  await db.insertAlerts(data.alerts);
  await db.insertVisit(DoctorVisit(
    date: now.subtract(const Duration(days: 10)),
    notes: 'Routine check-up. Weight and feeding reviewed.',
  ));
}

/// Makes stored history reach [now]: seeds on first launch, otherwise backfills
/// the gap since the last sample when it is older than 2 minutes.
Future<void> ensureDemoData(AppDb db, DateTime now) async {
  final last = await db.lastSampleTs();
  if (last == null) return seedDemoData(db, now);
  if (now.difference(last) <= const Duration(minutes: 2)) return;

  final earliest = now.subtract(demoHistory);
  final from = last.isBefore(earliest) ? earliest : last.add(const Duration(minutes: 1));
  final data = generateDemoData(
    from: from,
    to: now,
    lastFeeding: (await db.lastFeeding())?.ts,
    seed: from.millisecondsSinceEpoch ~/ 60000,
  );
  await db.insertSamples(data.samples);
  await db.insertFeedings(data.feedings);
}
