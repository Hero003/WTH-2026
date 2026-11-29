import 'dart:io';

import 'package:flutter/services.dart';

/// Native bridge in android/.../MainActivity.kt: wakes the screen, shows the app over the
/// lock screen, raises a full-screen alarm notification and maximises alarm volume.
const _channel = MethodChannel('night_shift/alarm');

Future<void> _call(String method, [Map<String, Object?>? args]) async {
  if (!Platform.isAndroid) return;
  try {
    await _channel.invokeMethod<void>(method, args);
  } on PlatformException {
    // Best effort: the in-app alarm screen and sound still run.
  }
}

/// [loud] maximises the alarm stream until [urgentOff]; the emergency countdown stays silent.
Future<void> urgentOn(String title, String body, {required bool loud}) =>
    _call('alarmOn', {'title': title, 'body': body, 'loud': loud});

/// Restores the alarm volume, lets the screen sleep again and clears the alarm notification.
Future<void> urgentOff() => _call('alarmOff');

/// Opens the settings page for the first alarm permission still off: full-screen alerts, then
/// display over other apps. Both are needed for an alarm to take over the screen.
Future<void> ensureFullScreenAlerts() => _call('ensureFullScreenAlerts');

/// Keeps the screen on while the crib camera station is open.
Future<void> keepScreenOn(bool on) => _call('keepScreenOn', {'on': on});
