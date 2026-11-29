import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/clay/clay_tokens.dart';
import '../../core/clay/clay_widgets.dart';
import '../../core/format.dart';
import '../../core/motion.dart';
import '../../core/settings.dart';
import '../camera/camera_station_screen.dart';
import '../doctor/report_pdf.dart';

final _hostPattern = RegExp(r'^[A-Za-z0-9.\-]+(:\d{1,5})?$');

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  late final Settings _initial = ref.read(settingsProvider);
  late final _ip = TextEditingController(text: _initial.esp32Ip);
  late final _name = TextEditingController(text: _initial.babyName);
  late final _camIp = TextEditingController(text: _initial.cameraIp);
  String? _ipError, _camIpError;

  @override
  void dispose() {
    _ip.dispose();
    _camIp.dispose();
    _name.dispose();
    super.dispose();
  }

  SettingsNotifier get _n => ref.read(settingsProvider.notifier);

  void _saveIp(Settings s) {
    final v = _ip.text.trim();
    setState(() => _ipError = _hostPattern.hasMatch(v) ? null : 'Enter an IP address like 192.168.4.1');
    if (_ipError == null && v != s.esp32Ip) _n.save(s.copyWith(esp32Ip: v));
  }

  void _saveCamIp(Settings s) {
    final v = _camIp.text.trim();
    setState(() => _camIpError = v.isEmpty || _hostPattern.hasMatch(v) ? null : 'Enter the IP the camera phone shows');
    if (_camIpError == null && v != s.cameraIp) _n.save(s.copyWith(cameraIp: v));
  }

  void _saveName(Settings s) {
    final v = _name.text.trim();
    if (v.isNotEmpty && v != s.babyName) _n.save(s.copyWith(babyName: v));
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(settingsProvider);
    final theme = Theme.of(context);
    final c = Clay.of(context);

    return Scaffold(
      appBar: AppBar(titleSpacing: 4, title: Text('Settings', style: theme.textTheme.headlineMedium)),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 40 + MediaQuery.viewPaddingOf(context).bottom),
        children: [
          const ClaySectionLabel('Data source'),
          ClayCard(
            child: Column(children: [
              ClayTabs<DataSource>(
                options: const [(DataSource.demo, 'Demo'), (DataSource.esp32, 'ESP32 monitor')],
                selected: s.source,
                onChanged: (v) => _n.save(s.copyWith(source: v)),
              ),
              AnimatedSize(
                duration: motion(context, uiDuration),
                curve: easeOutStrong,
                alignment: Alignment.topCenter,
                child: s.source == DataSource.esp32
                    ? Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: TextField(
                          controller: _ip,
                          keyboardType: TextInputType.url,
                          decoration: InputDecoration(
                            labelText: 'Monitor IP address',
                            helperText: 'Reads http://<ip>/data.json. Phone must be on the same Wi-Fi',
                            errorText: _ipError,
                          ),
                          onSubmitted: (_) => _saveIp(s),
                          onTapOutside: (_) => _saveIp(s),
                        ),
                      )
                    : const SizedBox(width: double.infinity),
              ),
            ]),
          ),
          const ClaySectionLabel('Crib camera'),
          ClayCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(
                controller: _camIp,
                keyboardType: TextInputType.url,
                decoration: InputDecoration(
                  labelText: 'Camera phone IP address',
                  helperText: 'Leave empty for no camera. Alarms if the face is hidden 10 s',
                  errorText: _camIpError,
                ),
                onSubmitted: (_) => _saveCamIp(s),
                onTapOutside: (_) => _saveCamIp(s),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                icon: const Icon(PhosphorIconsRegular.videoCamera),
                label: const Text('Use this phone as the crib camera'),
                onPressed: () => Navigator.push(
                    context, MaterialPageRoute<void>(builder: (_) => const CameraStationScreen())),
              ),
            ]),
          ),
          const ClaySectionLabel('Baby'),
          ClayCard(
            child: Column(children: [
              TextField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Name'),
                onSubmitted: (_) => _saveName(s),
                onTapOutside: (_) => _saveName(s),
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                leading: const ClayIcon(PhosphorIconsRegular.cake, size: 40),
                title: const Text('Date of birth', style: TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text('${fmtDate(s.babyDob)}  ·  ${fmtAge(s.babyDob, DateTime.now())} old'),
                trailing: const Icon(PhosphorIconsRegular.calendarBlank),
                onTap: () async {
                  final now = DateTime.now();
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: s.babyDob,
                    firstDate: now.subtract(const Duration(days: 365 * 3)),
                    lastDate: now,
                  );
                  if (picked != null) _n.save(s.copyWith(babyDob: picked));
                },
              ),
            ]),
          ),
          const ClaySectionLabel('Alarm limits'),
          ClayCard(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 16),
            child: Column(children: [
              _SliderTile(
                label: 'No-breathing alarm after',
                value: s.apneaSeconds.toDouble(),
                min: 5,
                max: 30,
                divisions: 25,
                format: (v) => '${v.round()} s',
                onChanged: (v) => _n.save(s.copyWith(apneaSeconds: v.round())),
              ),
              _SliderTile(
                label: 'Slow heart rate below',
                value: s.hrLow.toDouble(),
                min: 70,
                max: 120,
                divisions: 10,
                format: (v) => '${v.round()} bpm',
                onChanged: (v) => _n.save(s.copyWith(hrLow: v.round())),
              ),
              _SliderTile(
                label: 'Fast heart rate above',
                value: s.hrHigh.toDouble(),
                min: 150,
                max: 220,
                divisions: 14,
                format: (v) => '${v.round()} bpm',
                onChanged: (v) => _n.save(s.copyWith(hrHigh: v.round())),
              ),
              _SliderTile(
                label: 'Low temperature below',
                value: s.tempLow,
                min: 35.0,
                max: 36.5,
                divisions: 15,
                format: (v) => '${v.toStringAsFixed(1)} °C',
                onChanged: (v) => _n.save(s.copyWith(tempLow: v)),
              ),
              _SliderTile(
                label: 'High temperature above',
                value: s.tempHigh,
                min: 37.0,
                max: 38.5,
                divisions: 15,
                format: (v) => '${v.toStringAsFixed(1)} °C',
                onChanged: (v) => _n.save(s.copyWith(tempHigh: v)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: ClayAlert(
                  tone: ClayTone.warning,
                  text: 'Alarms sound after 5 s outside these limits. Demo defaults: agree real limits with your doctor.',
                ),
              ),
            ]),
          ),
          const ClaySectionLabel('Demo'),
          ClayCard(
            padding: const EdgeInsets.all(8),
            child: SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              title: const Text('Show demo panel', style: TextStyle(fontWeight: FontWeight.w600)),
              subtitle: const Text('Floating button that simulates the monitor'),
              value: s.demoPanel,
              onChanged: (v) => _n.save(s.copyWith(demoPanel: v)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 24, 8, 0),
            child: Text(reportDisclaimer, style: theme.textTheme.bodySmall?.copyWith(color: c.muted)),
          ),
        ],
      ),
    );
  }
}
/// Slider that previews while dragging and saves once on release.
class _SliderTile extends StatefulWidget {
  const _SliderTile({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.format,
    required this.onChanged,
  });

  final String label;
  final double value, min, max;
  final int divisions;
  final String Function(double) format;
  final ValueChanged<double> onChanged;

  @override
  State<_SliderTile> createState() => _SliderTileState();
}

class _SliderTileState extends State<_SliderTile> {
  double? _drag;

  @override
  Widget build(BuildContext context) {
    final v = _drag ?? widget.value;
    final c = Clay.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Column(children: [
        Row(children: [
          Expanded(child: Text(widget.label, style: text.titleMedium)),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(gradient: c.well(), borderRadius: BorderRadius.circular(Clay.pill)),
            child: Text(widget.format(v),
                style: text.labelLarge?.copyWith(color: c.ink, fontFeatures: tabular)),
          ),
        ]),
        Slider(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
          value: v.clamp(widget.min, widget.max),
          min: widget.min,
          max: widget.max,
          divisions: widget.divisions,
          label: widget.format(v),
          onChanged: (x) => setState(() => _drag = x),
          onChangeEnd: (x) {
            setState(() => _drag = null);
            widget.onChanged(x);
          },
        ),
      ]),
    );
  }
}
