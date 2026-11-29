import '../../core/format.dart';
import '../feeding/feeding_stats.dart';
import '../stats/range_data.dart';
import '../stats/stats.dart';
import 'report_pdf.dart';

String _cell(Object? v) {
  final s = '$v';
  return s.contains(RegExp(r'[",\n]')) ? '"${s.replaceAll('"', '""')}"' : s;
}

String _row(List<Object?> cells) => cells.map(_cell).join(',');

/// Same content as the PDF in sections a spreadsheet can open: daily summary, alerts, feedings.
String buildReportCsv(RangeData d, {required String babyName}) {
  final hr = {for (final (day, m) in dailySummaries(d.samples, (s) => s.heartRate)) day: m};
  final temp = {for (final (day, m) in dailySummaries(d.samples, (s) => s.tempC)) day: m};
  final feeds = feedsPerDay(d.feedings);
  final days = {...hr.keys, ...feeds.keys}.toList()..sort();
  String f(double? v, int dp) => v?.toStringAsFixed(dp) ?? '';

  return [
    _row(['Night Shift report', babyName, d.from.toIso8601String(), d.to.toIso8601String()]),
    _row([reportDisclaimer]),
    '',
    _row(['Daily summary']),
    _row(['date', 'hr_avg', 'hr_min', 'hr_max', 'temp_avg_c', 'temp_min_c', 'temp_max_c', 'feeds']),
    for (final day in days)
      _row([
        fmtDateIso(day),
        f(hr[day]?.avg, 0), f(hr[day]?.min, 0), f(hr[day]?.max, 0),
        f(temp[day]?.avg, 2), f(temp[day]?.min, 2), f(temp[day]?.max, 2),
        feeds[day] ?? 0,
      ]),
    '',
    _row(['Breathing alerts']),
    _row(['start', 'seconds']),
    for (final a in d.alerts) _row([a.start.toIso8601String(), a.seconds]),
    '',
    _row(['Feedings']),
    _row(['time', 'logged_by', 'note']),
    for (final x in d.feedings) _row([x.ts.toIso8601String(), x.source, x.note]),
  ].join('\n');
}
