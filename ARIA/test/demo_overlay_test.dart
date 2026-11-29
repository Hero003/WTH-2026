import 'package:flutter_test/flutter_test.dart';
import 'package:night_shift/core/models.dart';
import 'package:night_shift/data/monitor_repository.dart';

LiveReading oxi(DateTime ts) => LiveReading(ts: ts, heartRate: 130, spo2: 97);

void main() {
  test('no episode: the real reading passes through untouched', () {
    final r = oxi(DateTime.now());
    expect(DemoOverlay((_) {}).apply(r), same(r));
  });

  test('fever on the oximeter: temperature appears, climbs to 38.2, then goes away', () {
    final o = DemoOverlay((_) {})..simulateFever();
    final t0 = DateTime.now();
    final mid = o.apply(oxi(t0.add(const Duration(seconds: 3))));
    expect(mid.tempC, inExclusiveRange(36.85, 38.2));
    expect(mid.heartRate, 130); // real vitals untouched
    expect(mid.spo2, 97);
    expect(o.apply(oxi(t0.add(const Duration(seconds: 20)))).tempC, 38.2);
    expect(o.apply(oxi(t0.add(const Duration(seconds: 71)))).tempC, isNull);
  });

  test('fast heart rate climbs from the real value', () {
    final o = DemoOverlay((_) {})..simulateFastHeartRate();
    final t0 = DateTime.now();
    final first = o.apply(oxi(t0)).heartRate!;
    expect(first, inExclusiveRange(130, 185));
    expect(o.apply(oxi(t0.add(const Duration(seconds: 15)))).heartRate, 185);
  });

  test('no breathing: emits the device event and reports a pause for 20 s', () {
    final events = <DeviceEventType>[];
    final o = DemoOverlay(events.add)..simulateNoBreathing();
    expect(events, [DeviceEventType.noBreathing]);
    expect(o.apply(oxi(DateTime.now())).breathing, isFalse);
    expect(o.apply(oxi(DateTime.now().add(const Duration(seconds: 21)))).breathing, isNull);
  });
}
