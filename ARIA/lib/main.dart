import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/db.dart';
import 'core/notifications.dart';
import 'core/providers.dart';
import 'core/settings.dart';
import 'data/seed.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Edge to edge with clear system bars, so the clay ground runs under them (no dark strip).
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.dark,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarContrastEnforced: false,
    systemNavigationBarIconBrightness: Brightness.dark,
  ));
  final prefs = await SharedPreferences.getInstance();
  final db = await AppDb.open();
  await Notifications.init();

  // Demo mode: make the fake history run right up to now (seed on first launch, backfill after).
  if (prefs.getString('source') != DataSource.esp32.name) {
    await ensureDemoData(db, DateTime.now());
  }

  // Every db write (add, edit, delete, demo reset) may change the last feed; unchanged ones are skipped.
  void remindFeeds() => db.lastFeeding().then((f) => Notifications.scheduleFeedReminders(f?.ts));
  db.addListener(remindFeeds);
  remindFeeds();

  runApp(ProviderScope(
    overrides: [
      prefsProvider.overrideWithValue(prefs),
      dbProvider.overrideWith((_) => db),
    ],
    child: const NightShiftApp(),
  ));
}
