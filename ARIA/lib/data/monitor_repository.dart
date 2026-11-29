import 'dart:math';

import '../core/models.dart';

/// The seam between the app and a baby monitor. The demo uses
/// [FakeMonitorRepository]; real hardware uses [Esp32MonitorRepository].
/// Both feed the same streams, so the rest of the app cannot tell them apart.
abstract class MonitorRepository {
  /// One reading per second while connected. Errors mean the device is unreachable.
  Stream<LiveReading> liveStream();

  /// Button gestures (double tap = feeding, long press = emergency) and device-side alerts.
  Stream<DeviceEvent> eventStream();

  /// Stored per-minute samples in [from, to].
  Future<List<Sample>> history(DateTime from, DateTime to);

  /// What the demo panel drives. Works on real hardware too, for showing alarms on stage.
  DemoControls get demo;

  /// Stops timers and closes streams.
  void dispose();
}

/// Demo panel actions. Each pushes onto the repository's own streams, so the app reacts
/// exactly as it would to the real event.
abstract class DemoControls {
  void simulateDoubleTap();
  void simulateLongPress();
  void simulateNoBreathing();
  void simulateFever();
  void simulateFastHeartRate();
}

/// Simulated episode: linear climb to [peak] over 10 s, hold for a minute,
/// then null so the caller returns to its normal value.
double? demoSpike(DateTime? start, DateTime now, double current, double peak) {
  if (start == null) return null;
  final s = now.difference(start).inMilliseconds / 1000;
  if (s < 10) return current + (peak - current) / max(1, 10 - s);
  if (s < 70) return peak;
  return null;
}

/// Demo episodes layered over a real device's readings: the real sensor keeps reporting,
/// and only the simulated vital is replaced while its episode runs. Nothing is sent to the device.
class DemoOverlay implements DemoControls {
  DemoOverlay(this._emit);

  final void Function(DeviceEventType) _emit;
  DateTime? _apneaUntil, _feverStart, _fastHeartStart;
  double? _hr, _temp;

  @override
  void simulateDoubleTap() => _emit(DeviceEventType.feeding);

  @override
  void simulateLongPress() => _emit(DeviceEventType.emergency);

  @override
  void simulateNoBreathing() {
    _apneaUntil = DateTime.now().add(const Duration(seconds: 20));
    _emit(DeviceEventType.noBreathing);
  }

  @override
  void simulateFever() => _feverStart = DateTime.now();

  @override
  void simulateFastHeartRate() => _fastHeartStart = DateTime.now();

  LiveReading apply(LiveReading r) {
    final apnea = _apneaUntil != null && r.ts.isBefore(_apneaUntil!);
    _hr = demoSpike(_fastHeartStart, r.ts, _hr ?? r.heartRate ?? 135, 185);
    _temp = demoSpike(_feverStart, r.ts, _temp ?? 36.85, 38.2);
    if (!apnea && _hr == null && _temp == null) return r;
    return LiveReading(
      ts: r.ts,
      breathing: apnea ? false : r.breathing,
      breathingRate: apnea ? 0 : r.breathingRate,
      heartRate: _hr ?? r.heartRate,
      tempC: _temp ?? r.tempC,
      battery: r.battery,
      rssi: r.rssi,
      spo2: r.spo2,
      sensorOn: r.sensorOn,
    );
  }
}
