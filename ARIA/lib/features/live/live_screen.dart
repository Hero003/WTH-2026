import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' show ClientException;
import 'package:phosphor_flutter/phosphor_flutter.dart';

import '../../core/clay/clay_tokens.dart';
import '../../core/clay/clay_widgets.dart';
import '../../core/format.dart';
import '../../core/metric_chart.dart';
import '../../core/models.dart';
import '../../core/motion.dart';
import '../../core/providers.dart';
import '../../core/settings.dart';
import '../../data/camera_client.dart';
import '../feeding/log_feeding.dart';
import '../stats/stats.dart';
import 'breathing_indicator.dart';
import 'breathing_watch.dart';
import 'live_history.dart';

enum _Trend { heartRate, temperature }

String _why(Object e) => switch (e) {
      TimeoutException() => 'no reply',
      ClientException(:final message) => message, // "HTTP 404", "Connection refused", "No route to host"…
      FormatException() || TypeError() => 'it sent data this app does not understand',
      _ => '$e',
    };

/// Home: one glance answers "is the baby OK?", then the two vitals, their trend, and feeding.
class LiveScreen extends ConsumerStatefulWidget {
  const LiveScreen({super.key});

  @override
  ConsumerState<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends ConsumerState<LiveScreen> {
  var _trend = _Trend.heartRate;

  @override
  Widget build(BuildContext context) {
    final reading = ref.watch(liveReadingProvider);
    final settings = ref.watch(settingsProvider);
    // Name the address and the failure, so "Disconnected" can be told apart:
    // wrong IP / other Wi-Fi (no reply), wrong firmware (HTTP 404), or a bad payload.
    final connError = reading.hasError
        ? "Can't reach the monitor at ${settings.esp32Ip}: ${_why(reading.error!)}."
        : null;
    final r = reading.valueOrNull;
    if (r == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: reading.hasError
              ? ClayAlert(
                  tone: ClayTone.error,
                  text: '$connError Check the phone is on the same Wi-Fi and the address in Settings.',
                )
              : const CircularProgressIndicator(),
        ),
      );
    }

    final breathing = ref.watch(breathingWatchProvider);
    final today = ref.watch(todaySamplesProvider).valueOrNull ?? const <Sample>[];
    final recent = ref.watch(liveHistoryProvider);
    final lastFeed = ref.watch(lastFeedingProvider).valueOrNull;
    final c = Clay.of(context);

    final hr = r.heartRate, temp = r.tempC;
    final trend = _trend;
    String? tempWarning, hrWarning;
    if (temp != null && temp > settings.tempHigh) tempWarning = 'Temperature above ${settings.tempHigh.toStringAsFixed(1)} °C';
    if (temp != null && temp < settings.tempLow) tempWarning = 'Temperature below ${settings.tempLow.toStringAsFixed(1)} °C';
    if (hr != null && hr > settings.hrHigh) hrWarning = 'Heart rate above ${settings.hrHigh} bpm';
    if (hr != null && hr < settings.hrLow) hrWarning = 'Heart rate below ${settings.hrLow} bpm';
    final sensorWarning = r.sensorOn ? null : 'Sensor not reading. Check it is snug on ${settings.babyName.split(' ').last}.';
    final hasCam = settings.cameraIp.isNotEmpty;
    final cam = ref.watch(cameraStatusProvider);
    final camStatus = cam.valueOrNull;
    final camWarning = !hasCam
        ? null
        : cam.hasError
            ? "Can't reach the crib camera at ${settings.cameraIp}: ${_why(cam.error!)}."
            : camStatus != null && camStatus.faceHidden >= faceHiddenAlarmAfter
                ? "Face not visible on the crib camera for ${camStatus.faceHidden.inSeconds} s"
                : null;
    final warnings = [?connError, ?sensorWarning, ?hrWarning, ?tempWarning, ?camWarning];

    final hrChart = MetricChart(
      samples: recent,
      value: (s) => s.heartRate,
      color: c.mintStrong,
      minY: 80,
      maxY: 200,
      thresholds: [settings.hrLow.toDouble(), settings.hrHigh.toDouble()],
    );
    final tempChart = MetricChart(
      samples: recent,
      value: (s) => s.tempC,
      color: c.amber,
      minY: 35.5,
      maxY: 38.5,
      decimals: 1,
      thresholds: [settings.tempLow, settings.tempHigh],
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 112),
      children: [
        _StatusCard(
          reading: r,
          stoppedAt: breathing.stoppedAt,
          calm: r.breathing != false && warnings.isEmpty,
          babyName: settings.babyName,
          age: fmtAge(settings.babyDob, r.ts),
          connected: !reading.hasError,
          isDemo: settings.isDemo,
          warnings: warnings,
        ),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(
            child: _VitalTile(
              label: 'Heart rate',
              icon: PhosphorIconsFill.heartbeat,
              value: hr?.toStringAsFixed(0) ?? '–',
              unit: 'bpm',
              today: summarize(today, (s) => s.heartRate),
              decimals: 0,
              warn: hrWarning != null,
              selected: trend == _Trend.heartRate,
              onTap: () => setState(() => _trend = _Trend.heartRate),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _VitalTile(
              label: 'SpO₂',
              icon: PhosphorIconsFill.wind,
              value: r.spo2?.toStringAsFixed(0) ?? '–',
              unit: '%',
              today: null,
              note: 'Live only',
              decimals: 0,
              warn: false,
              selected: false,
            ),
          ),
        ]),
        const SizedBox(height: 12),
        _VitalTile(
          label: 'Temperature',
          icon: PhosphorIconsFill.thermometerSimple,
          value: temp?.toStringAsFixed(1) ?? '–',
          unit: '°C',
          today: summarize(today, (s) => s.tempC),
          decimals: 1,
          warn: tempWarning != null,
          selected: trend == _Trend.temperature,
          onTap: () => setState(() => _trend = _Trend.temperature),
        ),
        const SizedBox(height: 16),
        ClayCard(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClayTabs<_Trend>(
              options: const [(_Trend.heartRate, 'Heart rate'), (_Trend.temperature, 'Temperature')],
              selected: trend,
              onChanged: (t) => setState(() => _trend = t),
            ),
            const SizedBox(height: 18),
            SizedBox(height: 150, child: trend == _Trend.heartRate ? hrChart : tempChart),
            const SizedBox(height: 6),
            Text('Last 30 minutes · dashed lines are your alarm limits',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(color: c.muted)),
          ]),
        ),
        if (hasCam) ...[
          const SizedBox(height: 16),
          _CameraCard(base: cameraBase(settings.cameraIp), status: camStatus),
        ],
        const SizedBox(height: 16),
        _FeedingCard(now: r.ts, lastFeed: lastFeed, onLog: () => logFeeding(ref, DateTime.now(), source: 'manual')),
      ],
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.reading,
    required this.stoppedAt,
    required this.calm,
    required this.babyName,
    required this.age,
    required this.connected,
    required this.isDemo,
    required this.warnings,
  });

  final List<String> warnings;
  final LiveReading reading;
  final DateTime? stoppedAt;
  final bool calm;
  final String babyName;
  final String age;
  final bool connected;
  final bool isDemo;

  @override
  Widget build(BuildContext context) {
    final c = Clay.of(context);
    final text = Theme.of(context).textTheme;
    final paused = stoppedAt;
    final b = reading.battery, rssi = reading.rssi, rate = reading.breathingRate;
    final stopped = reading.breathing == false;
    final batteryIcon = b == null || b > 80
        ? PhosphorIconsRegular.batteryFull
        : b > 50
            ? PhosphorIconsRegular.batteryHigh
            : b > 20
                ? PhosphorIconsRegular.batteryMedium
                : PhosphorIconsRegular.batteryWarning;
    final firstName = babyName.split(' ').last;
    final headline = stopped
        ? 'No breathing detected'
        : calm
            ? 'All calm'
            : 'Check on $firstName';

    return ClayCard(
      ring: calm,
      level: 3,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(gradient: c.well(), shape: BoxShape.circle),
              alignment: Alignment.center,
              // No breathing sensor: a still icon, not a pulse that would imply one.
              child: reading.breathing == null
                  ? Icon(PhosphorIconsFill.heartbeat, size: 30, color: reading.sensorOn ? c.mintStrong : c.muted)
                  : BreathingIndicator(breathing: !stopped, rate: rate ?? 0),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  headline,
                  style: text.headlineSmall?.copyWith(color: stopped ? c.alarm : c.ink),
                ),
                const SizedBox(height: 2),
                Text(
                  paused != null
                      ? 'Paused for ${reading.ts.difference(paused).inSeconds} s'
                      : rate != null
                          ? 'Breathing ${rate.toStringAsFixed(0)} / min  ·  $age old'
                          : '$age old',
                  style: text.bodyMedium?.copyWith(color: c.muted, fontFeatures: tabular),
                ),
              ]),
            ),
          ]),
          // Over-limit readings slide in under the headline that announced them.
          AnimatedSize(
            duration: motion(context, uiDuration),
            curve: easeOutStrong,
            alignment: Alignment.topCenter,
            child: Column(children: [
              for (final w in warnings)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: ClayAlert(tone: ClayTone.warning, text: w),
                ),
            ]),
          ),
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: [
            _InfoChip(
              icon: connected ? PhosphorIconsRegular.wifiHigh : PhosphorIconsRegular.wifiSlash,
              label: connected ? (isDemo ? 'Live · demo' : 'Live') : 'Disconnected',
              mint: connected,
            ),
            if (b != null) _InfoChip(icon: batteryIcon, label: '$b%'),
            if (rssi != null) _InfoChip(icon: PhosphorIconsRegular.cellSignalHigh, label: '$rssi dBm'),
          ]),
        ],
      ),
    );
  }
}

class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.label, this.mint = false});

  final IconData icon;
  final String label;
  final bool mint;

  @override
  Widget build(BuildContext context) {
    final c = Clay.of(context);
    final fg = mint ? c.onSoftMint : c.ink;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: mint ? c.softMint : null,
        gradient: mint ? null : c.well(),
        borderRadius: BorderRadius.circular(Clay.pill),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16, color: mint ? c.onSoftMint : c.muted),
        const SizedBox(width: 6),
        Text(label, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: fg, fontFeatures: tabular)),
      ]),
    );
  }
}

/// One vital at a glance; tapping it shows its trend below. The mint ring marks the charted one.
/// Latest crib-camera frame (refetched on every status reply) and whether the face is in view.
class _CameraCard extends StatelessWidget {
  const _CameraCard({required this.base, required this.status});

  final Uri base;
  final CameraStatus? status;

  @override
  Widget build(BuildContext context) {
    final c = Clay.of(context);
    final text = Theme.of(context).textTheme;
    final s = status;
    final line = s == null
        ? 'Connecting…'
        : s.faceVisible
            ? 'Face visible'
            : 'Face hidden ${s.faceHidden.inSeconds} s';
    return ClayCard(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(PhosphorIconsFill.videoCamera, size: 18, color: c.mintStrong),
          const SizedBox(width: 6),
          Expanded(child: Text('Crib camera', style: text.titleMedium)),
          Text(line, style: text.labelLarge?.copyWith(color: c.muted, fontFeatures: tabular)),
        ]),
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: AspectRatio(
            aspectRatio: 3 / 4,
            child: s == null
                ? ColoredBox(color: c.muted.withValues(alpha: 0.15))
                : Image.network(
                    base.replace(path: '/snapshot.jpg', queryParameters: {'t': '${s.uptimeMs}'}).toString(),
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    semanticLabel: 'Crib camera picture',
                    errorBuilder: (_, _, _) => Center(
                        child: Text('No picture yet', style: text.bodySmall?.copyWith(color: c.muted))),
                  ),
          ),
        ),
      ]),
    );
  }
}

class _VitalTile extends StatelessWidget {
  const _VitalTile({
    required this.label,
    required this.icon,
    required this.value,
    required this.unit,
    required this.today,
    required this.decimals,
    required this.warn,
    required this.selected,
    this.onTap,
    this.note,
  });

  final String label;
  final IconData icon;
  final String value;
  final String unit;
  final MetricSummary? today;
  final int decimals;
  final bool warn;
  final bool selected;
  final VoidCallback? onTap;

  /// Replaces the "Today" range line, for metrics that aren't recorded.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final c = Clay.of(context);
    final text = Theme.of(context).textTheme;
    final t = today;
    return Semantics(
      selected: selected,
      child: ClayCard(
        ring: selected,
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(18, 16, 14, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(icon, size: 18, color: warn ? c.amber : c.mintStrong),
              const SizedBox(width: 6),
              Expanded(
                child: Text(label,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: text.labelLarge?.copyWith(color: c.muted)),
              ),
            ]),
            const SizedBox(height: 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(value, style: text.displaySmall?.copyWith(fontFeatures: tabular)),
                  const SizedBox(width: 4),
                  Text(unit, style: text.titleMedium?.copyWith(color: c.muted)),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Text(
              note ?? (t == null ? 'Today: no data' : 'Today ${t.min.toStringAsFixed(decimals)}–${t.max.toStringAsFixed(decimals)}'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: text.bodySmall?.copyWith(color: c.muted, fontFeatures: tabular),
            ),
          ],
        ),
      ),
    );
  }
}

class _FeedingCard extends StatelessWidget {
  const _FeedingCard({required this.now, required this.lastFeed, required this.onLog});

  final DateTime now;
  final Feeding? lastFeed;
  final VoidCallback onLog;

  @override
  Widget build(BuildContext context) {
    final c = Clay.of(context);
    final text = Theme.of(context).textTheme;
    final f = lastFeed;
    return ClayCard(
      child: Column(children: [
        Row(children: [
          const ClayIcon(PhosphorIconsFill.drop, mint: true, size: 48),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                f == null ? 'No feeding logged yet' : '${fmtDuration(now.difference(f.ts))} since last feed',
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700, fontFeatures: tabular),
              ),
              if (f != null)
                Text('Last feed at ${fmtTime(f.ts)}',
                    style: text.bodyMedium?.copyWith(color: c.muted, fontFeatures: tabular)),
            ]),
          ),
        ]),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: PressScale(
            child: FilledButton.icon(
              onPressed: onLog,
              icon: const Icon(PhosphorIconsBold.plus),
              label: const Text('Log feeding'),
            ),
          ),
        ),
      ]),
    );
  }
}
