import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/db.dart';
import '../core/models.dart';
import 'monitor_repository.dart';

/// Adapter for the real monitor: polls the ESP32's HTTP endpoints. Not used by the demo.
///   GET /data.json -> {"finger_detected":true,"ir":52000,"red":48000,"bpm":131.5,"spo2":97.0,
///                      "temperature":{"state":"contact","core_est_c":36.8,...},
///                      "status":"...","uptime_ms":36033}   (ESP32 + MAX30102 oximeter firmware)
///   GET /events    -> [{"id":12,"type":"feeding"|"emergency"|"no_breathing"}, ...]
///                     (assumed, not in the firmware yet: a 404 here is ignored)
/// Event ids increase on the device; the app uses receive time as the timestamp
/// because the board may have no real-time clock.
class Esp32MonitorRepository implements MonitorRepository {
  Esp32MonitorRepository(this._db, String host, {http.Client? client})
      : _base = Uri.parse('http://$host'),
        _client = client ?? http.Client() {
    _liveTimer = Timer.periodic(const Duration(seconds: 1), (_) => _pollLive());
    _eventTimer = Timer.periodic(const Duration(seconds: 2), (_) => _pollEvents());
  }

  final AppDb _db;
  final Uri _base;
  final http.Client _client;
  final _live = StreamController<LiveReading>.broadcast();
  final _events = StreamController<DeviceEvent>.broadcast();
  late final Timer _liveTimer, _eventTimer;
  late final _demo = DemoOverlay((t) {
    if (!_events.isClosed) _events.add(DeviceEvent(t, DateTime.now()));
  });
  var _liveBusy = false, _eventsBusy = false;
  int? _lastEventId;

  static const _timeout = Duration(milliseconds: 900);
  static const _types = {
    'feeding': DeviceEventType.feeding,
    'emergency': DeviceEventType.emergency,
    'no_breathing': DeviceEventType.noBreathing,
  };

  @override
  Stream<LiveReading> liveStream() => _live.stream;

  @override
  Stream<DeviceEvent> eventStream() => _events.stream;

  @override
  Future<List<Sample>> history(DateTime from, DateTime to) => _db.samples(from, to);

  @override
  DemoControls get demo => _demo;

  @override
  void dispose() {
    _liveTimer.cancel();
    _eventTimer.cancel();
    _client.close();
    _live.close();
    _events.close();
  }

  Future<Object?> _get(String path) async {
    final res = await _client.get(_base.replace(path: path)).timeout(_timeout);
    if (res.statusCode != 200) throw http.ClientException('HTTP ${res.statusCode}', res.request?.url);
    return jsonDecode(res.body);
  }

  Future<void> _pollLive() async {
    if (_liveBusy) return;
    _liveBusy = true;
    try {
      final j = await _get('/data.json') as Map<String, Object?>;
      if (_live.isClosed) return;
      _live.add(_demo.apply(parseOximeter(j, DateTime.now())));
    } catch (e) {
      // Unreachable device or malformed payload: surface as a stream error ("Disconnected").
      if (!_live.isClosed) _live.addError(e);
    } finally {
      _liveBusy = false;
    }
  }

  /// The MAX30102 keeps reporting a stale SpO2 (e.g. 98.0) and bpm 0 while nothing is on the
  /// sensor, so both are only trusted with skin contact and inside physical bounds.
  static LiveReading parseOximeter(Map<String, Object?> j, DateTime ts) {
    final on = j['finger_detected'] == true;
    double? within(Object? v, double max) => on && v is num && v > 0 && v <= max ? v.toDouble() : null;
    // Temperature has its own contact check on the device (core_est_c is null without contact).
    final t = j['temperature'], c = t is Map ? t['core_est_c'] : null;
    final temp = c is num && c >= 30 && c <= 45 ? c.toDouble() : null;
    return LiveReading(
        ts: ts, sensorOn: on, heartRate: within(j['bpm'], 300), spo2: within(j['spo2'], 100), tempC: temp);
  }

  Future<void> _pollEvents() async {
    if (_eventsBusy) return;
    _eventsBusy = true;
    try {
      final list = await _get('/events') as List<Object?>;
      for (final item in list.whereType<Map<String, Object?>>()) {
        final id = item['id'], type = _types[item['type']];
        if (id is! int || type == null) continue;
        // First poll only sets the baseline, so old events on the device aren't replayed.
        final isNew = _lastEventId != null && id > _lastEventId!;
        if (_lastEventId == null || id > _lastEventId!) _lastEventId = id;
        if (isNew && !_events.isClosed) _events.add(DeviceEvent(type, DateTime.now()));
      }
      _lastEventId ??= 0;
    } catch (_) {
      // Live polling already reports connectivity; a failed event poll just retries.
    } finally {
      _eventsBusy = false;
    }
  }
}
