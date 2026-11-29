import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/format.dart';
import '../../core/models.dart';
import '../feeding/feeding_stats.dart';
import '../stats/range_data.dart';
import '../stats/stats.dart';

const reportDisclaimer = 'Prototype consumer device. Not a medical device. Not for diagnosis.';

/// Doctor-visit report. Charts are drawn with pdf's own vector chart widgets
/// from the same samples the app charts use.
// shortcut: built-in Helvetica only covers Latin-1; embed a TTF if names need other scripts.
Future<Uint8List> buildReportPdf(
  RangeData d, {
  required String babyName,
  required DateTime dob,
  required PdfPageFormat format,
}) {
  final doc = pw.Document(title: 'Night Shift report: $babyName', author: 'Night Shift');
  final small = const pw.TextStyle(fontSize: 8, color: PdfColors.grey700);
  final perDay = feedsPerDay(d.feedings);
  final gap = averageGap(d.feedings);
  final avgPerDay = averageFeedsPerDay(d.feedings, d.to);

  doc.addPage(pw.MultiPage(
    pageFormat: format,
    margin: const pw.EdgeInsets.all(36),
    footer: (ctx) => pw.Container(
      padding: const pw.EdgeInsets.only(top: 8),
      decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: PdfColors.grey400))),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(reportDisclaimer, style: small),
          pw.Text('Page ${ctx.pageNumber} of ${ctx.pagesCount}', style: small),
        ],
      ),
    ),
    build: (ctx) => [
      pw.Header(level: 0, text: 'Night Shift monitoring report'),
      pw.Text('$babyName, ${fmtAge(dob, d.to)} old (born ${fmtDate(dob)})',
          style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 2),
      pw.Text('Period: ${fmtDateTime(d.from)} to ${fmtDateTime(d.to)}'),
      pw.SizedBox(height: 16),
      ..._metric('Heart rate', 'bpm', 0, d.heartRate, d, (s) => s.heartRate, PdfColors.indigo),
      ..._metric('Temperature', '°C', 1, d.temperature, d, (s) => s.tempC, PdfColors.deepOrange),
      pw.Header(level: 1, text: 'Breathing alerts'),
      pw.Text(d.alerts.isEmpty
          ? 'No breathing alerts in this period.'
          : '${d.alerts.length} alerts, ${d.alertSeconds} s in total.'),
      if (d.alerts.isNotEmpty) ...[
        pw.SizedBox(height: 6),
        _table(['Started', 'Duration'], [
          for (final a in d.alerts) [fmtDateTime(a.start), '${a.seconds} s'],
        ]),
      ],
      pw.SizedBox(height: 16),
      pw.Header(level: 1, text: 'Feeding'),
      pw.Text('${d.feedings.length} feeds. '
          'Average ${avgPerDay?.toStringAsFixed(1) ?? '-'} per day (full days), '
          'one every ${gap == null ? '-' : fmtDuration(gap)}.'),
      pw.SizedBox(height: 6),
      _table(['Day', 'Feeds'], [
        for (final e in perDay.entries) [fmtDate(e.key), '${e.value}'],
      ]),
      pw.SizedBox(height: 10),
      pw.Text('Full feeding log', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 6),
      _table(['Date', 'Time', 'Logged by', 'Note'], [
        for (final f in d.feedings)
          [fmtDate(f.ts), fmtTime(f.ts), f.source == 'device' ? 'Monitor' : 'Parent', f.note],
      ]),
    ],
  ));
  return doc.save();
}

List<pw.Widget> _metric(String title, String unit, int decimals, MetricSummary? s, RangeData d,
    double? Function(Sample) value, PdfColor color) {
  String v(double x) => '${x.toStringAsFixed(decimals)} $unit';
  return [
    pw.Header(level: 1, text: title),
    if (s == null)
      pw.Text('No data in this period.')
    else ...[
      pw.Text('Average ${v(s.avg)}.  Highest ${v(s.max)} (${fmtDateTime(s.maxAt)}).  '
          'Lowest ${v(s.min)} (${fmtDateTime(s.minAt)}).'),
      pw.SizedBox(height: 8),
      pw.SizedBox(height: 130, child: _chart(d, value, decimals, color)),
      pw.SizedBox(height: 8),
      _table(['Day', 'Average', 'Lowest', 'Highest'], [
        for (final (day, m) in dailySummaries(d.samples, value))
          [fmtDate(day), v(m.avg), v(m.min), v(m.max)],
      ]),
    ],
    pw.SizedBox(height: 16),
  ];
}

pw.Widget _chart(RangeData d, double? Function(Sample) value, int decimals, PdfColor color) {
  final points = [for (final p in downsample(d.samples, 200)) if (value(p) != null) p];
  final hours = d.to.difference(d.from).inMinutes / 60;
  double x(DateTime t) => t.difference(d.from).inMinutes / 60;
  final ys = points.map((p) => value(p)!);
  final lo = ys.reduce((a, b) => a < b ? a : b), hi = ys.reduce((a, b) => a > b ? a : b);
  final pad = (hi - lo) * 0.1 + (decimals == 0 ? 1 : 0.1);
  final yTicks = [for (var i = 0; i <= 4; i++) lo - pad + (hi - lo + 2 * pad) * i / 4];
  final xTicks = [for (var i = 0; i <= 4; i++) hours * i / 4];
  final label = const pw.TextStyle(fontSize: 7, color: PdfColors.grey700);

  return pw.Chart(
    grid: pw.CartesianGrid(
      xAxis: pw.FixedAxis(
        xTicks,
        textStyle: label,
        format: (h) {
          final t = d.from.add(Duration(minutes: (h * 60).round()));
          return hours > 36 ? fmtDateShort(t) : fmtTime(t);
        },
      ),
      yAxis: pw.FixedAxis(
        yTicks,
        textStyle: label,
        format: (v) => v.toStringAsFixed(decimals),
        divisions: true,
        divisionsColor: PdfColors.grey300,
      ),
    ),
    datasets: [
      pw.LineDataSet(
        data: [for (final p in points) pw.PointChartValue(x(p.ts), value(p)!)],
        drawPoints: false,
        lineWidth: 1,
        color: color,
      ),
    ],
  );
}

pw.Widget _table(List<String> headers, List<List<String>> rows) => pw.TableHelper.fromTextArray(
      headers: headers,
      data: rows,
      border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: PdfColors.grey300, width: 0.5)),
      headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
      cellStyle: const pw.TextStyle(fontSize: 9),
      headerAlignment: pw.Alignment.centerLeft,
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
    );
