import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/settings.dart';

/// Native bridge in android/.../MainActivity.kt: direct call (ACTION_CALL) and SMS (SmsManager).
const _channel = MethodChannel('night_shift/emergency');

/// Android only: asks for call + SMS permissions in one prompt. Called when a contact
/// is added and at startup, so the prompt never appears in the middle of an emergency.
Future<({bool call, bool sms})> requestEmergencyPermissions() async {
  if (!Platform.isAndroid) return (call: false, sms: false);
  try {
    final m = await _channel.invokeMapMethod<String, bool>('requestPermissions') ?? const {};
    return (call: m['call'] ?? false, sms: m['sms'] ?? false);
  } on PlatformException {
    return (call: false, sms: false);
  }
}

/// Calls [c] and returns a line describing what happened.
/// Android with permission: places the call directly. Otherwise (iOS, or permission
/// denied): opens the dialler with the number filled in.
/// 995 / 999 are never dialled: the demo shows what it would have done instead.
Future<String> callContact(EmergencyContact c) async {
  if (c.isPublicEmergency) {
    return 'Would call ${c.number}. The prototype never dials emergency services.';
  }
  if ((await requestEmergencyPermissions()).call) {
    try {
      if (await _channel.invokeMethod<bool>('call', {'number': c.number}) ?? false) {
        return 'Calling ${c.name} (${c.number}).';
      }
    } on PlatformException {
      // fall through to the dialler
    }
  }
  try {
    final opened = await launchUrl(Uri(scheme: 'tel', path: c.number));
    return opened ? 'Dialler opened for ${c.name}. Tap Call.' : 'Could not open the dialler for ${c.number}.';
  } catch (_) {
    return 'Could not open the dialler for ${c.number}.';
  }
}

/// Texts [to] and returns a line describing what happened. Android only:
/// iOS never lets an app send SMS without the user tapping Send.
Future<String> textContacts(List<EmergencyContact> to, String text) async {
  if (to.isEmpty) return 'No contacts to text.';
  if (!Platform.isAndroid) return "iOS can't send texts automatically. No texts sent.";
  if (!(await requestEmergencyPermissions()).sms) return 'SMS permission not granted. No texts sent.';
  try {
    final sent = await _channel.invokeListMethod<String>('sendSms', {
          'numbers': [for (final c in to) c.number],
          'text': text,
        }) ??
        const [];
    final names = [for (final c in to) if (sent.contains(c.number)) c.name];
    final failed = [for (final c in to) if (!sent.contains(c.number)) c.name];
    return [
      if (names.isNotEmpty) 'Texted ${names.join(', ')}.',
      if (failed.isNotEmpty) 'Could not text ${failed.join(', ')}.',
    ].join(' ');
  } on PlatformException {
    return 'Could not send texts.';
  }
}

class EmergencyOutcome {
  const EmergencyOutcome({required this.call, required this.sms, this.message});

  final String call;
  final String sms;

  /// The SMS body, shown so the parent knows exactly what contacts received.
  final String? message;
}

/// The whole emergency response, shared by the long press and an unanswered alarm:
/// text every contact (995/999 excluded), then call the primary.
Future<EmergencyOutcome> respondToEmergency(WidgetRef ref, {required String what, required DateTime at}) async {
  final contacts = await ref.read(dbProvider).contacts();
  final primary = contacts.where((c) => c.isPrimary).firstOrNull;
  if (primary == null) {
    return const EmergencyOutcome(call: 'No emergency contact set. Add one in Contacts.', sms: '');
  }
  final message = "Night Shift alert from ${ref.read(settingsProvider).babyName}'s monitor "
      'at ${fmtTime(at)}: $what. Calling ${primary.name} now.';
  // Texts first: placing the call sends the app to the background.
  final sms = await textContacts(contacts.where((c) => !c.isPublicEmergency).toList(), message);
  final call = await callContact(primary);
  return EmergencyOutcome(call: call, sms: sms, message: message);
}
