import '../../core/format.dart';
import '../../core/models.dart';

/// Feed count per calendar day (local midnight keys), oldest first.
Map<DateTime, int> feedsPerDay(List<Feeding> feedings) {
  final days = <DateTime, int>{};
  for (final f in [...feedings]..sort((a, b) => a.ts.compareTo(b.ts))) {
    days.update(startOfDay(f.ts), (n) => n + 1, ifAbsent: () => 1);
  }
  return days;
}

/// Mean time between consecutive feeds; null with fewer than two.
Duration? averageGap(List<Feeding> feedings) {
  if (feedings.length < 2) return null;
  final ts = feedings.map((f) => f.ts).toList()..sort();
  return ts.last.difference(ts.first) ~/ (ts.length - 1);
}

/// Mean feeds per day over complete days only, so a half-finished today doesn't drag it down.
double? averageFeedsPerDay(List<Feeding> feedings, DateTime now) {
  final today = startOfDay(now);
  final full = feedsPerDay(feedings).entries.where((e) => e.key.isBefore(today)).map((e) => e.value).toList();
  if (full.isEmpty) return null;
  return full.reduce((a, b) => a + b) / full.length;
}
