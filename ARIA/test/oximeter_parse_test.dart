import 'package:flutter_test/flutter_test.dart';
import 'package:night_shift/data/esp32_monitor_repository.dart';

final ts = DateTime(2026, 11, 28, 3);

void main() {
  test('no finger: stale spo2 and zero bpm are dropped', () {
    // Real payload captured from the device with nothing on the sensor.
    final r = Esp32MonitorRepository.parseOximeter(
        {'finger_detected': false, 'ir': 718, 'red': 347, 'bpm': 0.0, 'spo2': 98.0, 'status': 'No finger detected'}, ts);
    expect(r.sensorOn, isFalse);
    expect(r.heartRate, isNull);
    expect(r.spo2, isNull);
    expect(r.tempC, isNull);
    expect(r.breathing, isNull);
  });

  test('finger on: values pass through', () {
    final r = Esp32MonitorRepository.parseOximeter({'finger_detected': true, 'bpm': 131.5, 'spo2': 97.0}, ts);
    expect(r.sensorOn, isTrue);
    expect(r.heartRate, 131.5);
    expect(r.spo2, 97.0);
  });

  test('finger on but still settling or out of bounds: null, not garbage', () {
    final r = Esp32MonitorRepository.parseOximeter({'finger_detected': true, 'bpm': 0, 'spo2': -999}, ts);
    expect(r.heartRate, isNull);
    expect(r.spo2, isNull);
    final junk = Esp32MonitorRepository.parseOximeter({'finger_detected': 'yes', 'bpm': '130', 'spo2': 120}, ts);
    expect(junk.sensorOn, isFalse);
    expect(junk.heartRate, isNull);
    expect(junk.spo2, isNull);
  });

  test('temperature: core estimate read independently, null/garbage dropped', () {
    final r = Esp32MonitorRepository.parseOximeter(
        {'finger_detected': false, 'temperature': {'state': 'contact', 'core_est_c': 36.8, 'raw_c': 33.9}}, ts);
    expect(r.tempC, 36.8);
    expect(Esp32MonitorRepository.parseOximeter(
        {'temperature': {'state': 'no_contact', 'core_est_c': null, 'raw_c': 33.94}}, ts).tempC, isNull);
    expect(Esp32MonitorRepository.parseOximeter({'temperature': {'core_est_c': 85.0}}, ts).tempC, isNull);
    expect(Esp32MonitorRepository.parseOximeter({'temperature': 36.8}, ts).tempC, isNull);
  });
}
