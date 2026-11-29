import 'package:flutter_test/flutter_test.dart';
import 'package:night_shift/core/models.dart';
import 'package:night_shift/core/settings.dart';
import 'package:night_shift/features/live/vitals_alarm.dart';

final settings = Settings(
  source: DataSource.demo,
  esp32Ip: '',
  babyName: 'Aria',
  babyDob: DateTime(2026, 10, 17),
  apneaSeconds: 10,
  tempLow: 36.0,
  tempHigh: 37.5,
  hrLow: 100,
  hrHigh: 170,
  demoPanel: true,
);

final t0 = DateTime(2026, 11, 28, 3);

LiveReading reading(int second, {double hr = 135, double temp = 36.8}) => LiveReading(
      ts: t0.add(Duration(seconds: second)),
      breathing: true,
      breathingRate: 37,
      heartRate: hr,
      tempC: temp,
      battery: 80,
      rssi: -55,
    );

void main() {
  test('alarms only after 5 s outside the limit', () {
    final check = VitalsCheck();
    expect(check.update(reading(0, temp: 38.0), settings), isNull);
    expect(check.update(reading(4, temp: 38.0), settings), isNull);
    expect(check.update(reading(5, temp: 38.0), settings), AlarmKind.highTemperature);
  });

  test('a single normal reading resets the 5 s clock', () {
    final check = VitalsCheck();
    check.update(reading(0, hr: 180), settings);
    check.update(reading(3, hr: 150), settings);
    expect(check.update(reading(6, hr: 180), settings), isNull);
    expect(check.update(reading(11, hr: 180), settings), AlarmKind.fastHeartRate);
  });

  test('heart rate outranks temperature', () {
    final check = VitalsCheck();
    check.update(reading(0, hr: 190, temp: 38.0), settings);
    expect(check.update(reading(6, hr: 190, temp: 38.0), settings), AlarmKind.fastHeartRate);
  });

  test('dismissed alarm stays quiet until the vital recovers, then can fire again', () {
    final check = VitalsCheck();
    check.update(reading(0, temp: 38.0), settings);
    check.update(reading(6, temp: 38.0), settings);
    check.dismiss();
    expect(check.update(reading(30, temp: 38.0), settings), isNull);
    check.update(reading(31), settings); // back to normal
    check.update(reading(40, temp: 38.0), settings);
    expect(check.update(reading(45, temp: 38.0), settings), AlarmKind.highTemperature);
  });

  test('low limits alarm too', () {
    final check = VitalsCheck();
    check.update(reading(0, hr: 90, temp: 35.5), settings);
    expect(check.update(reading(5, hr: 90, temp: 35.5), settings), AlarmKind.slowHeartRate);
  });
}
