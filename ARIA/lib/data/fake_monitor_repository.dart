import 'dart:async';
import 'dart:math';

import '../core/db.dart';
import '../core/models.dart';
import 'monitor_repository.dart';
import 'seed.dart';

/// In-app stand-in for the monitor. The demo panel's `simulate*` methods push
/// onto the same streams a real device would, so they share the app's code path.
class FakeMonitorRepository implements MonitorRepository, DemoControls {
  FakeMonitorRepository(this._db, {Random? rng}) : _rng = rng ?? Random() {
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
  }

  final AppDb _db;
  final Random _rng;
  final _live = StreamController<LiveReading>.broadcast();
  final _events = StreamController<DeviceEvent>.broadcast();
  late final Timer _timer;

  double _hr = 138, _temp = 36.85, _br = 37, _battery = 87;
  DateTime? _apneaUntil, _feverStart, _fastHeartStart;

  @override
  Stream<LiveReading> liveStream() => _live.stream;

  @override
  Stream<DeviceEvent> eventStream() => _events.stream;

  @override
  Future<List<Sample>> history(DateTime from, DateTime to) => _db.samples(from, to);

  @override
  void dispose() {
    _timer.cancel();
    _live.close();
    _events.close();
  }

  @override
  DemoControls get demo => this;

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

  void _emit(DeviceEventType type) {
    if (!_events.isClosed) _events.add(DeviceEvent(type, DateTime.now()));
  }

  void _tick() {
    final now = DateTime.now();
    final apnea = _apneaUntil != null && now.isBefore(_apneaUntil!);
    _hr = demoSpike(_fastHeartStart, now, _hr, 185) ??
        (_hr > 155 ? _hr - 1 : walk(_rng, _hr, mean: 135, step: 1.2, min: 115, max: 155));
    _br = walk(_rng, _br, mean: 37, step: 0.6, min: 30, max: 45);
    _temp = demoSpike(_feverStart, now, _temp, 38.2) ??
        (_temp > 37.2 ? _temp - 0.02 : walk(_rng, _temp, mean: 36.85, step: 0.01, min: 36.5, max: 37.2));
    _battery = max(5, _battery - 0.0005);
    if (_live.isClosed) return;
    _live.add(LiveReading(
      ts: now,
      breathing: !apnea,
      breathingRate: apnea ? 0 : _br,
      heartRate: _hr,
      tempC: _temp,
      battery: _battery.round(),
      rssi: -55 + _rng.nextInt(7) - 3,
    ));
  }
}
