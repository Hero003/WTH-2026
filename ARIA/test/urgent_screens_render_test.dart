// Renders the alarm and emergency screens at the demo phone's exact size, with real fonts,
// so they can be design-reviewed without triggering them on a phone (they call and text for real).
// Run: flutter test --update-goldens test/urgent_screens_render_test.dart
import 'dart:convert';
import 'dart:io';

import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:night_shift/core/clay/clay_theme.dart';
import 'package:night_shift/core/clay/clay_tokens.dart';
import 'package:night_shift/core/models.dart';
import 'package:night_shift/core/providers.dart';
import 'package:night_shift/core/settings.dart';
import 'package:night_shift/features/contacts/contacts_screen.dart';
import 'package:night_shift/features/contacts/emergency_screen.dart';
import 'package:night_shift/features/live/alarm_screen.dart';
import 'package:night_shift/features/live/vitals_alarm.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _robotoDir = 'C:/flutter/bin/cache/artifacts/material_fonts';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final p in paths) {
    loader.addFont(Future.value(ByteData.sublistView(File(p).readAsBytesSync())));
  }
  await loader.load();
}

String _packageDir(String name) {
  final config = jsonDecode(File('.dart_tool/package_config.json').readAsStringSync()) as Map<String, Object?>;
  final pkg = (config['packages'] as List).cast<Map<String, Object?>>().firstWhere((p) => p['name'] == name);
  return Uri.parse(pkg['rootUri'] as String).toFilePath();
}

// Fictional numbers: this test never dials or texts anyone.
const _contacts = [
  EmergencyContact(id: 1, name: 'Partner', number: '91234567', kind: 'Partner', isPrimary: true),
  EmergencyContact(id: 2, name: 'Doctor', number: '98765432', kind: 'Doctor'),
];

void main() {
  final fontsAvailable = File('$_robotoDir/roboto-regular.ttf').existsSync();

  setUpAll(() async {
    if (!fontsAvailable) return;
    await _loadFont('Roboto', [
      for (final w in ['regular', 'medium', 'bold']) '$_robotoDir/roboto-$w.ttf',
    ]);
    final phosphor = '${_packageDir('phosphor_flutter')}/lib/fonts';
    await _loadFont('packages/phosphor_flutter/PhosphorRegular', ['$phosphor/Phosphor.ttf']);
    await _loadFont('packages/phosphor_flutter/PhosphorFill', ['$phosphor/Phosphor-Fill.ttf']);
    for (final channel in ['flutter_ringtone_player', 'vibration']) {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(MethodChannel(channel), (_) async => null);
    }
  });

  Future<void> render(WidgetTester tester, Widget screen, String golden, Duration elapsed) async {
    // Samsung SM S731B: 1080x2340 px at 450 dpi, with its status and gesture bars.
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.8125;
    tester.view.padding = const FakeViewPadding(top: 97, bottom: 135);
    tester.view.viewPadding = const FakeViewPadding(top: 97, bottom: 135);
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final reading = LiveReading(
      ts: DateTime(2026, 11, 28, 3, 12, 8),
      breathing: true,
      breathingRate: 36,
      heartRate: 142,
      tempC: 38.2,
      battery: 86,
      rssi: -54,
    );

    final boundaryKey = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(key: boundaryKey, child: ProviderScope(
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        liveReadingProvider.overrideWith((_) => Stream.value(reading)),
        contactsProvider.overrideWith((_) async => _contacts),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: clayTheme(Clay.light, Brightness.light),
        home: screen,
      ),
    )));
    // Let the countdown run part-way (well short of auto-respond), so the ring shows progress.
    for (var i = 0; i < elapsed.inSeconds; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.pump(const Duration(milliseconds: 500));
    await expectLater(find.byWidget(screen), matchesGoldenFile('goldens/$golden'));
    // Full-density copy for design review (the golden above is at logical size).
    final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(boundaryKey));
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2.8125);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory('.impeccable/review').createSync(recursive: true);
      File('.impeccable/review/render-$golden').writeAsBytesSync(png!.buffer.asUint8List());
    });
    await tester.pumpWidget(const SizedBox()); // dispose: cancels countdown timers
  }

  testWidgets('alarm screen (high temperature, 7 s before auto-call)', (tester) async {
    await render(
      tester,
      AlarmScreen(kind: ValueNotifier(AlarmKind.highTemperature)),
      'alarm_high_temperature.png',
      const Duration(seconds: 3),
    );
  }, skip: !fontsAvailable);

  testWidgets('emergency screen (3 s before the call)', (tester) async {
    await render(
      tester,
      EmergencyScreen(triggeredAt: DateTime(2026, 11, 28, 3, 12, 5)),
      'emergency_countdown.png',
      const Duration(seconds: 2),
    );
  }, skip: !fontsAvailable);
}
