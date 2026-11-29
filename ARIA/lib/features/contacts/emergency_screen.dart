import 'dart:async';

import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/clay/clay_tokens.dart';
import '../../core/clay/clay_widgets.dart';
import '../../core/format.dart';
import '../../core/urgent.dart';
import '../../core/models.dart';
import 'call_contact.dart';
import 'contacts_screen.dart';

/// Long press on the monitor: 5 s countdown with Cancel, then text every contact
/// and call the primary.
class EmergencyScreen extends ConsumerStatefulWidget {
  const EmergencyScreen({super.key, required this.triggeredAt});

  final DateTime triggeredAt;

  @override
  ConsumerState<EmergencyScreen> createState() => _EmergencyScreenState();
}

class _EmergencyScreenState extends ConsumerState<EmergencyScreen> {
  static const _countdown = 5;

  late final Future<List<EmergencyContact>> _contacts = ref.read(contactsProvider.future);
  late final Timer _timer;
  var _remaining = _countdown;
  var _responding = false;
  EmergencyOutcome? _outcome;

  @override
  void initState() {
    super.initState();
    HapticFeedback.heavyImpact();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      setState(() => _remaining--);
      if (_remaining == 0) _respond();
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    urgentOff();
    super.dispose();
  }

  Future<void> _respond() async {
    _timer.cancel();
    if (_responding) return;
    setState(() => _responding = true);
    final outcome = await respondToEmergency(ref, what: 'emergency button pressed', at: widget.triggeredAt);
    if (mounted) setState(() => _outcome = outcome);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const on = Colors.white;
    final outcome = _outcome;
    final c = Clay.of(context);
    final soft = Colors.white.withValues(alpha: 0.9);
    return PopScope(
      canPop: outcome != null,
      child: Scaffold(
        backgroundColor: c.alarm,
        body: SafeArea(
          child: FutureBuilder(
            future: _contacts,
            builder: (context, snap) {
              final primary = (snap.data ?? const <EmergencyContact>[]).where((c) => c.isPrimary).firstOrNull;
              return FillScroll(children: [
                const Spacer(),
                const Center(child: UrgentBadge(PhosphorIconsRegular.siren)),
                const SizedBox(height: 24),
                Text('Emergency button pressed',
                    textAlign: TextAlign.center, style: theme.textTheme.headlineMedium?.copyWith(color: on)),
                const SizedBox(height: 4),
                Text('at ${fmtTimeSec(widget.triggeredAt)}',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(color: soft, fontFeatures: tabular)),
                const Spacer(),
                const SizedBox(height: 24),
                if (outcome == null && !_responding) ...[
                  Center(
                    child: CountdownRing(
                      total: _countdown,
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
                    primary == null ? 'No contact to call' : 'Calling ${primary.name} and texting your contacts',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(color: soft),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(style: urgentFilled(c, theme.textTheme), onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
                  const SizedBox(height: 12),
                  OutlinedButton(style: urgentOutlined(), onPressed: _respond, child: const Text('Call now')),
                ] else if (outcome == null)
                  const Center(child: CircularProgressIndicator(color: Colors.white))
                else ...[
                  EmergencyOutcomeView(outcome: outcome, color: on),
                  const SizedBox(height: 20),
                  FilledButton(style: urgentFilled(c, theme.textTheme), onPressed: () => Navigator.pop(context), child: const Text('Done')),
                ],
              ]);
            },
          ),
        ),
      ),
    );
  }
}

/// What the emergency response did: call result, SMS result, and the exact text sent.
class EmergencyOutcomeView extends StatelessWidget {
  const EmergencyOutcomeView({super.key, required this.outcome, required this.color});

  final EmergencyOutcome outcome;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(outcome.call,
            textAlign: TextAlign.center, style: theme.textTheme.titleMedium?.copyWith(color: color)),
        if (outcome.sms.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(outcome.sms,
              textAlign: TextAlign.center, style: theme.textTheme.titleMedium?.copyWith(color: color)),
        ],
        if (outcome.message != null) ...[
          const SizedBox(height: 16),
          // Frosted clay on the alarm red, so the sent text reads as a message bubble.
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(Clay.rMd),
              border: Border.all(color: Colors.white.withValues(alpha: 0.3)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Text sent', style: theme.textTheme.labelLarge?.copyWith(color: color)),
              const SizedBox(height: 6),
              Text(outcome.message!, style: theme.textTheme.bodyMedium?.copyWith(color: color)),
            ]),
          ),
        ],
      ],
    );
  }
}