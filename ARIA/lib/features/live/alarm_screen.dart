import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';
import 'package:vibration/vibration.dart';

import '../../core/clay/clay_tokens.dart';
import '../../core/clay/clay_widgets.dart';
import '../../core/format.dart';
import '../../core/providers.dart';
import '../../core/settings.dart';
import '../../core/urgent.dart';
import '../../data/camera_client.dart';
import '../contacts/call_contact.dart';
import '../contacts/contacts_screen.dart';
import '../contacts/emergency_screen.dart';
import 'breathing_watch.dart';
import 'vitals_alarm.dart';

/// Full-screen alarm for any [AlarmKind]. Keeps sounding until a parent dismisses
/// it, even if the vital recovers, so nothing is missed while asleep.
class AlarmScreen extends ConsumerStatefulWidget {
  const AlarmScreen({super.key, required this.kind});

  /// Can escalate while showing, e.g. a fever alarm becomes a no-breathing alarm.
  final ValueListenable<AlarmKind> kind;

  @override
  ConsumerState<AlarmScreen> createState() => _AlarmScreenState();
}

class _AlarmScreenState extends ConsumerState<AlarmScreen> {
  /// Nobody dismissed the alarm in time: assume no one is awake and get help.
  static const autoRespondAfter = 10;

  final _player = FlutterRingtonePlayer();
  late final Timer _timer;
  var _remaining = autoRespondAfter;
  var _responding = false;
  String? _primaryName;
  DateTime? _resumedAt;
  EmergencyOutcome? _outcome;

  @override
  void initState() {
    super.initState();
    // On Android the native side rings (AlarmSound.kt), so it survives screen-off and backgrounding.
    // Elsewhere the plugin plays the same bundled hospital-style pulse pattern.
    if (!Platform.isAndroid) {
      _player.play(fromAsset: 'assets/sounds/alarm.wav', looping: true, asAlarm: true);
      Vibration.vibrate(pattern: [0, 800, 400], repeat: 0);
    }
    ref.read(contactsProvider.future).then((all) {
      if (mounted) setState(() => _primaryName = all.where((c) => c.isPrimary).firstOrNull?.name);
    });
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _remaining--);
      if (_remaining == 0) _respond(unanswered: true);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    _player.stop();
    Vibration.cancel();
    urgentOff();
    super.dispose();
  }

  /// Texts every contact and calls the primary, same as the monitor's long press.
  /// [unanswered]: the countdown ran out, rather than a parent tapping "Call and text now".
  Future<void> _respond({bool unanswered = false}) async {
    _timer.cancel();
    if (_responding) return;
    setState(() => _responding = true);
    final reason = _smsReason(widget.kind.value);
    final outcome = await respondToEmergency(
      ref,
      what: unanswered ? '$reason, alarm not answered' : reason,
      at: DateTime.now(),
    );
    if (outcome.message != null) {
      // Help is being called; the alarm tone would only talk over the call.
      _player.stop();
      Vibration.cancel();
      urgentOff();
    }
    if (mounted) setState(() => _outcome = outcome);
  }

  void _dismiss() {
    ref.read(vitalsAlarmProvider.notifier).dismiss();
    ref.read(faceCoveredAlarmProvider.notifier).dismiss();
    Navigator.pop(context);
  }

  String _smsReason(AlarmKind kind) {
    final r = ref.read(liveReadingProvider).valueOrNull;
    final hr = r?.heartRate == null ? '' : ' (${r!.heartRate!.toStringAsFixed(0)} bpm)';
    final temp = r?.tempC == null ? '' : ' (${r!.tempC!.toStringAsFixed(1)} °C)';
    return switch (kind) {
      AlarmKind.noBreathing => 'no breathing detected',
      AlarmKind.faceCovered => 'face not visible on the crib camera',
      AlarmKind.fastHeartRate => 'heart rate too fast$hr',
      AlarmKind.slowHeartRate => 'heart rate too slow$hr',
      AlarmKind.highTemperature => 'high temperature$temp',
      AlarmKind.lowTemperature => 'low temperature$temp',
    };
  }

  String _status(AlarmKind kind, Settings s) {
    final r = ref.watch(liveReadingProvider).valueOrNull;
    final now = r?.ts ?? DateTime.now();
    final hr = r?.heartRate?.toStringAsFixed(0) ?? '–';
    final temp = r?.tempC?.toStringAsFixed(1) ?? '–';
    switch (kind) {
      case AlarmKind.noBreathing:
        final stopped = ref.watch(breathingWatchProvider).stoppedAt;
        if (stopped != null) return 'No breath for ${now.difference(stopped).inSeconds} s';
        return 'Breathing resumed${_resumedAt == null ? '' : ' at ${fmtTimeSec(_resumedAt!)}'}. Check on the baby.';
      case AlarmKind.faceCovered:
        final cam = ref.watch(cameraStatusProvider).valueOrNull;
        if (cam == null || cam.faceVisible) return 'Face visible again. Check on the baby.';
        return 'Face hidden for ${cam.faceHidden.inSeconds} s\nCheck for a pillow or blanket, or if baby rolled over';
      case AlarmKind.fastHeartRate:
        return 'Heart rate $hr bpm\nAlarm above ${s.hrHigh} bpm';
      case AlarmKind.slowHeartRate:
        return 'Heart rate $hr bpm\nAlarm below ${s.hrLow} bpm';
      case AlarmKind.highTemperature:
        return 'Temperature $temp °C\nAlarm above ${s.tempHigh.toStringAsFixed(1)} °C';
      case AlarmKind.lowTemperature:
        return 'Temperature $temp °C\nAlarm below ${s.tempLow.toStringAsFixed(1)} °C';
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(breathingWatchProvider, (prev, next) {
      if (prev?.stoppedAt != null && next.stoppedAt == null) setState(() => _resumedAt = DateTime.now());
    });
    final settings = ref.watch(settingsProvider);
    final theme = Theme.of(context);
    final c = Clay.of(context);
    const on = Colors.white;
    final soft = Colors.white.withValues(alpha: 0.9);

    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: c.alarm,
        body: SafeArea(
          child: ValueListenableBuilder(
            valueListenable: widget.kind,
            builder: (context, kind, _) => FillScroll(children: [
              const Spacer(),
              const Center(child: UrgentBadge(PhosphorIconsRegular.warning)),
              const SizedBox(height: 24),
              Text(kind.title,
                  textAlign: TextAlign.center, style: theme.textTheme.headlineMedium?.copyWith(color: on)),
              const SizedBox(height: 8),
              Text(
                _status(kind, settings),
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge?.copyWith(color: soft, fontFeatures: tabular),
              ),
              const Spacer(),
              const SizedBox(height: 24),
              if (_outcome != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: EmergencyOutcomeView(outcome: _outcome!, color: on),
                )
              else if (_responding)
                const Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: Center(child: CircularProgressIndicator(color: on)),
                )
              else ...[
                if (_primaryName != null)
                  Center(
                    child: CountdownRing(
                      total: autoRespondAfter,
                      remaining: _remaining,
                      color: on,
                      trackColor: Colors.white.withValues(alpha: 0.22),
                      size: 112,
                      child: Text('$_remaining',
                          style: theme.textTheme.displaySmall?.copyWith(color: on, fontFeatures: tabular)),
                    ),
                  ),
                const SizedBox(height: 14),
                Text(
                  _primaryName == null
                      ? 'No emergency contact set. Add one in Contacts.'
                      : 'Calling $_primaryName and texting contacts unless dismissed',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(color: soft),
                ),
                const SizedBox(height: 20),
                FilledButton.icon(
                  style: urgentFilled(c, theme.textTheme),
                  onPressed: _respond,
                  icon: const Icon(PhosphorIconsRegular.phoneCall),
                  label: const Text('Call and text now'),
                ),
              ],
              const SizedBox(height: 12),
              OutlinedButton(style: urgentOutlined(), onPressed: _dismiss, child: const Text('Dismiss alarm')),
            ]),
          ),
        ),
      ),
    );
  }
}