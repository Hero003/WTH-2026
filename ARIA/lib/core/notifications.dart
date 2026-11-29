import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import 'format.dart';

/// Thin wrapper over local notifications: init once, ask permission once, show.
class Notifications {
  static final _plugin = FlutterLocalNotificationsPlugin();
  static var _id = 0;

  static Future<void> init() => _plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          // Permission is requested explicitly on first launch, not at init.
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestSoundPermission: false,
            requestBadgePermission: false,
          ),
        ),
      );

  /// Android 13+ needs a runtime prompt for POST_NOTIFICATIONS; the manifest entry alone is not enough.
  static Future<void> requestPermissionOnce(SharedPreferences prefs) async {
    if (prefs.getBool('notificationsAsked') ?? false) return;
    await prefs.setBool('notificationsAsked', true);
    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    await _plugin
        .resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>()
        ?.requestPermissions(alert: true, sound: true, badge: true);
  }

  static Future<void> show(String title, String body) => _plugin.show(
        id: _id++,
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'monitor_events',
            'Monitor events',
            channelDescription: 'Feedings and alerts from the baby monitor',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
      );

  // Reminder ids live far above the counter used by show().
  static const _reminderBase = 100000;
  // shortcut: stops 12 h after the last feed (iOS keeps at most 64 pending), reopening the app reschedules.
  static const _reminderCount = 37;
  static DateTime? _remindedFor;
  static var _queue = Future<void>.value();

  /// Reminds at last feed + 3 h, then every 15 min, until a newer feed replaces the schedule.
  /// Scheduled with the OS, so it fires with the app closed. Calls run in order so overlapping ones can't mix.
  static Future<void> scheduleFeedReminders(DateTime? lastFeed) =>
      _queue = _queue.then((_) => _reschedule(lastFeed)).catchError((_) {});

  static Future<void> _reschedule(DateTime? lastFeed) async {
    if (lastFeed == _remindedFor) return;
    _remindedFor = lastFeed;
    for (var i = 0; i < _reminderCount; i++) {
      await _plugin.cancel(id: _reminderBase + i);
    }
    if (lastFeed == null) return;
    final now = DateTime.now();
    for (var i = 0; i < _reminderCount; i++) {
      final since = Duration(minutes: 180 + 15 * i);
      final at = lastFeed.add(since);
      if (at.isBefore(now)) continue;
      await _plugin.zonedSchedule(
        id: _reminderBase + i,
        title: 'Time to feed',
        body: 'Last feed was ${fmtDuration(since)} ago, at ${fmtTime(lastFeed)}',
        scheduledDate: tz.TZDateTime.from(at, tz.UTC),
        // Inexact: no exact-alarm permission needed, but Android may deliver a few minutes late.
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            'feed_reminders',
            'Feed reminders',
            channelDescription: 'Reminds you when the last feed was 3 hours ago',
            importance: Importance.high,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
      );
    }
  }
}
