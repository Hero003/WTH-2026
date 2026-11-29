import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' show ClientException;
import 'package:night_shift/core/clay/clay_theme.dart';
import 'package:night_shift/core/clay/clay_tokens.dart';
import 'package:night_shift/core/models.dart';
import 'package:night_shift/core/providers.dart';
import 'package:night_shift/core/settings.dart';
import 'package:night_shift/data/camera_client.dart';
import 'package:night_shift/data/esp32_monitor_repository.dart';
import 'package:night_shift/features/live/live_history.dart';
import 'package:night_shift/features/live/live_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoHistory extends LiveHistory {
  @override
  List<Sample> build() => const [];
}

Future<void> _pump(WidgetTester tester, Map<String, Object?> payload,
    {String cameraIp = '', Stream<CameraStatus>? camera}) async {
  SharedPreferences.setMockInitialValues({'source': 'esp32', 'cameraIp': cameraIp});
  final prefs = await SharedPreferences.getInstance();
  await tester.pumpWidget(ProviderScope(
    overrides: [
      prefsProvider.overrideWithValue(prefs),
      liveReadingProvider.overrideWith(
          (_) => Stream.value(Esp32MonitorRepository.parseOximeter(payload, DateTime(2026, 11, 28, 3)))),
      todaySamplesProvider.overrideWith((_) async => const []),
      lastFeedingProvider.overrideWith((_) async => null),
      liveHistoryProvider.overrideWith(_NoHistory.new),
      if (camera != null) cameraStatusProvider.overrideWith((_) => camera),
    ],
    child: MaterialApp(theme: clayTheme(Clay.light, Brightness.light), home: const Scaffold(body: LiveScreen())),
  ));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

void main() {
  testWidgets('oximeter off skin: sensor warning, dashes for all three vitals', (tester) async {
    await _pump(tester, {'finger_detected': false, 'bpm': 0.0, 'spo2': 98.0});
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Sensor not reading'), findsOneWidget);
    expect(find.text('SpO₂'), findsOneWidget);
    expect(find.text('–'), findsNWidgets(3));
    expect(find.text('Temperature'), findsWidgets); // tile + trend tab, even with no reading
    expect(find.text('98'), findsNothing); // the stale value never shows
  });

  testWidgets('unreachable monitor: error names the address and the reason', (tester) async {
    SharedPreferences.setMockInitialValues({'source': 'esp32', 'esp32Ip': '192.168.4.1'});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        liveReadingProvider.overrideWith((_) => Stream.error(ClientException('HTTP 404'))),
      ],
      child: MaterialApp(theme: clayTheme(Clay.light, Brightness.light), home: const Scaffold(body: LiveScreen())),
    ));
    await tester.pump();
    expect(find.textContaining("Can't reach the monitor at 192.168.4.1: HTTP 404."), findsOneWidget);
  });

  testWidgets('oximeter on skin: heart rate and SpO2 shown, all calm', (tester) async {
    await _pump(tester, {
      'finger_detected': true, 'bpm': 131.5, 'spo2': 97.0,
      'temperature': {'state': 'contact', 'core_est_c': 36.8},
    });
    expect(tester.takeException(), isNull);
    expect(find.text('All calm'), findsOneWidget);
    expect(find.text('132'), findsOneWidget);
    expect(find.text('97'), findsOneWidget);
    expect(find.text('36.8'), findsOneWidget);
  });

  testWidgets('camera: face hidden 12 s shows on the card and as a warning', (tester) async {
    await _pump(tester, {'finger_detected': true, 'bpm': 131.5, 'spo2': 97.0},
        cameraIp: '10.0.0.9',
        camera: Stream.value(const CameraStatus(faceVisible: false, faceHidden: Duration(seconds: 12), uptimeMs: 1)));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Face not visible on the crib camera'), findsOneWidget);
    expect(find.text('All calm'), findsNothing);
    await tester.scrollUntilVisible(find.text('Face hidden 12 s'), 300);
    expect(find.text('Crib camera'), findsOneWidget);
  });

  testWidgets('camera unreachable: warning names the address', (tester) async {
    await _pump(tester, {'finger_detected': true, 'bpm': 131.5, 'spo2': 97.0},
        cameraIp: '10.0.0.9', camera: Stream.error(ClientException('Connection refused')));
    expect(find.textContaining("Can't reach the crib camera at 10.0.0.9: Connection refused."), findsOneWidget);
  });
}
