import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../data/camera_client.dart';
import '../../core/models.dart';
import '../../core/navigation.dart';
import '../../core/notifications.dart';
import '../../core/providers.dart';
import '../../core/settings.dart';
import '../../core/urgent.dart';
import '../contacts/call_contact.dart';
import '../contacts/emergency_screen.dart';
import '../feeding/log_feeding.dart';
import '../live/alarm_screen.dart';
import '../live/breathing_watch.dart';
import '../live/live_history.dart';
import '../live/vitals_alarm.dart';

/// The one place device events become app behaviour. Real hardware and the demo
/// panel both arrive here through [deviceEventProvider].
class DeviceEventRouter extends ConsumerStatefulWidget {
  const DeviceEventRouter({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<DeviceEventRouter> createState() => _DeviceEventRouterState();
}

class _DeviceEventRouterState extends ConsumerState<DeviceEventRouter> {
  // The routes themselves, not bool flags: a flag can get stuck "open" if a route
  // leaves the stack without its future completing, silently swallowing every later alert.
  Route<void>? _alarmRoute, _emergencyRoute;

  /// One alarm screen at a time; a more urgent alarm takes over the one already ringing.
  final _alarmKind = ValueNotifier(AlarmKind.noBreathing);

  static bool _showing(Route<void>? r) => r?.isActive ?? false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Notifications.requestPermissionOnce(ref.read(prefsProvider));
      // Contacts set up before call/SMS existed: ask now, not mid-emergency. Android stops re-asking after two denials.
      if ((await ref.read(dbProvider).contacts()).isNotEmpty) await requestEmergencyPermissions();
      await ensureFullScreenAlerts();
    });
  }

  void _onEvent(DeviceEvent e) {
    switch (e.type) {
      case DeviceEventType.feeding:
        logFeeding(ref, e.ts, source: 'device');
        Notifications.show('Feeding logged', 'Double tap on the monitor at ${fmtTime(e.ts)}');
      case DeviceEventType.emergency:
        if (_showing(_emergencyRoute)) return;
        urgentOn('Emergency button pressed', 'Calling your emergency contact. Open to cancel.', loud: false);
        _emergencyRoute = _push(EmergencyScreen(triggeredAt: e.ts));
      case DeviceEventType.noBreathing:
        ref.read(breathingWatchProvider.notifier).report(false, e.ts);
    }
  }

  void _raise(AlarmKind kind) {
    if (_showing(_alarmRoute) && kind.index >= _alarmKind.value.index) return;
    _alarmKind.value = kind;
    // Wakes the screen over the lock screen and maximises alarm volume, even with the phone asleep.
    urgentOn(kind.title, 'Check on the baby now.', loud: true);
    if (!_showing(_alarmRoute)) _alarmRoute = _push(AlarmScreen(kind: _alarmKind));
  }

  @override
  void dispose() {
    _alarmKind.dispose();
    super.dispose();
  }

  /// Alerts appear instantly: an entrance animation would only delay them.
  Route<void> _push(Widget screen) {
    final route = PageRouteBuilder<void>(
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
      pageBuilder: (_, _, _) => screen,
    );
    navigatorKey.currentState?.push(route);
    return route;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(deviceEventProvider, (_, next) => next.whenData(_onEvent));
    ref.listen(breathingWatchProvider.select((s) => s.alarm), (_, alarm) {
      if (alarm) _raise(AlarmKind.noBreathing);
    });
    ref.listen(faceCoveredAlarmProvider, (_, on) {
      if (on) _raise(AlarmKind.faceCovered);
    });
    ref.listen(vitalsAlarmProvider, (_, kind) {
      if (kind != null) _raise(kind);
    });
    // Keeps the per-minute recorder running whichever tab is open.
    ref.listen(liveHistoryProvider, (_, _) {});
    return widget.child;
  }
}
