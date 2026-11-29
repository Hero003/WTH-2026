import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/settings.dart';

class BreathingStatus {
  const BreathingStatus({this.stoppedAt, this.alarm = false});

  /// When the current pause started; null while breathing.
  final DateTime? stoppedAt;

  /// True once the pause has lasted longer than the configured threshold.
  final bool alarm;
}

final breathingWatchProvider = NotifierProvider<BreathingWatch, BreathingStatus>(BreathingWatch.new);

/// Turns breathing readings into pause tracking, the alarm flag, and logged alerts.
class BreathingWatch extends Notifier<BreathingStatus> {
  // shortcut: pauses under 5 s are treated as sensor noise and not logged; tune against real sensor data.
  static const minLoggedPauseSeconds = 5;

  @override
  BreathingStatus build() {
    // Devices without a breathing sensor report null: never a pause, and it ends a simulated one.
    ref.listen(liveReadingProvider, (_, next) => next.whenData((r) => report(r.breathing ?? true, r.ts)));
    return const BreathingStatus();
  }

  /// Called for every live reading and for device-side `noBreathing` events.
  void report(bool breathing, DateTime ts) {
    final stopped = state.stoppedAt;
    if (!breathing) {
      final since = stopped ?? ts;
      final limitMs = ref.read(settingsProvider).apneaSeconds * 1000;
      state = BreathingStatus(stoppedAt: since, alarm: ts.difference(since).inMilliseconds > limitMs);
    } else if (stopped != null) {
      final seconds = ts.difference(stopped).inSeconds;
      if (seconds >= minLoggedPauseSeconds) {
        ref.read(dbProvider).insertAlerts([BreathingAlert(start: stopped, seconds: seconds)]);
      }
      state = const BreathingStatus();
    }
  }
}
