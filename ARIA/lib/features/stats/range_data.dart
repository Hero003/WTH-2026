import '../../core/db.dart';
import '../../core/models.dart';
import 'stats.dart';

/// Everything recorded in [from, to]. Shared by the Stats screen and the doctor report.
class RangeData {
  RangeData({
    required this.from,
    required this.to,
    required this.samples,
    required this.alerts,
    required this.feedings,
  });

  final DateTime from;
  final DateTime to;
  final List<Sample> samples;
  final List<BreathingAlert> alerts;
  final List<Feeding> feedings;

  late final MetricSummary? heartRate = summarize(samples, (s) => s.heartRate);
  late final MetricSummary? temperature = summarize(samples, (s) => s.tempC);
  late final List<Sample> chartSamples = downsample(samples, 120);
  int get alertSeconds => alerts.fold(0, (sum, a) => sum + a.seconds);
}

Future<RangeData> loadRange(AppDb db, DateTime from, DateTime to) async {
  final results = await Future.wait([
    db.samples(from, to),
    db.alerts(from: from, to: to),
    db.feedings(from: from, to: to),
  ]);
  return RangeData(
    from: from,
    to: to,
    samples: results[0] as List<Sample>,
    alerts: results[1] as List<BreathingAlert>,
    feedings: results[2] as List<Feeding>,
  );
}
