import 'dart:ui' show FontFeature;

import 'package:intl/intl.dart';

/// Digits that don't jitter when live values change.
const tabular = [FontFeature.tabularFigures()];

final _time = DateFormat('h:mm a');
final _timeSec = DateFormat('h:mm:ss a');
final _date = DateFormat('EEE d MMM');
final _dateShort = DateFormat('d MMM');

String fmtTime(DateTime t) => _time.format(t);
String fmtTimeSec(DateTime t) => _timeSec.format(t);
String fmtDate(DateTime t) => _date.format(t);
String fmtDateShort(DateTime t) => _dateShort.format(t);
String fmtDateTime(DateTime t) => '${_date.format(t)}, ${_time.format(t)}';
String fmtDateIso(DateTime t) => DateFormat('yyyy-MM-dd').format(t);

DateTime startOfDay(DateTime t) => DateTime(t.year, t.month, t.day);

String fmtDuration(Duration d) {
  if (d.inMinutes < 1) return '${d.inSeconds} s';
  final h = d.inHours, m = d.inMinutes % 60;
  return h == 0 ? '$m min' : '$h h $m min';
}

String fmtAge(DateTime dob, DateTime now) {
  final days = now.difference(dob).inDays;
  if (days < 14) return '$days days';
  if (days < 91) return '${days ~/ 7} weeks';
  return '${days ~/ 30} months';
}
