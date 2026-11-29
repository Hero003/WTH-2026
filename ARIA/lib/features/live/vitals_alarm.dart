import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/settings.dart';

/// Everything that can sound the full-screen alarm, most urgent first.
enum AlarmKind {
  noBreathing('No breathing detected'),
  faceCovered("Baby's face not visible"),
  fastHeartRate('Heart rate too fast'),
  slowHeartRate('Heart rate too slow'),
  highTemperature('High temperature'),
  lowTemperature('Low temperature');

  const AlarmKind(this.title);
  final String title;
}

/// Pure rules for heart-rate and temperature alarms:
/// a limit must be crossed for [sustain] (so one noisy reading can't wake a parent),
/// and a dismissed alarm stays quiet until that vital returns to normal.
class VitalsCheck {
  static const sustain = Duration(seconds: 5);

  final _since = <AlarmKind, DateTime>{};
  final _dismissed = <AlarmKind>{};
  var _due = <AlarmKind>[];

  /// The most urgent alarm due after [r], or null.
  AlarmKind? update(LiveReading r, Settings s) {
    // A vital the device doesn't report (null) counts as in range.
    final hr = r.heartRate, t = r.tempC;
    final outOfRange = {
      AlarmKind.fastHeartRate: hr != null && hr > s.hrHigh,
      AlarmKind.slowHeartRate: hr != null && hr < s.hrLow,
      AlarmKind.highTemperature: t != null && t > s.tempHigh,
      AlarmKind.lowTemperature: t != null && t < s.tempLow,
    };
    outOfRange.forEach((kind, out) {
      if (out) {
        _since.putIfAbsent(kind, () => r.ts);
      } else {
        _since.remove(kind);
        _dismissed.remove(kind);
      }
    });
    // Map literal order is priority order.
    _due = [
      for (final kind in outOfRange.keys)
        if (_since[kind] != null && !_dismissed.contains(kind) && r.ts.difference(_since[kind]!) >= sustain) kind,
    ];
    return _due.firstOrNull;
  }

  /// Silences every alarm that was due until its vital is back in range.
  void dismiss() {
    _dismissed.addAll(_due);
    _due = [];
  }
}

final vitalsAlarmProvider = NotifierProvider<VitalsAlarm, AlarmKind?>(VitalsAlarm.new);

class VitalsAlarm extends Notifier<AlarmKind?> {
  final _check = VitalsCheck();

  @override
  AlarmKind? build() {
    ref.listen(liveReadingProvider, (_, next) {
      next.whenData((r) => state = _check.update(r, ref.read(settingsProvider)));
    });
    return null;
  }

  void dismiss() {
    _check.dismiss();
    state = null;
  }
}
