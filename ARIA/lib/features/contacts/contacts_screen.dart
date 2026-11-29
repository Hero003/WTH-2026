import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter_native_contact_picker/flutter_native_contact_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/clay/clay_tokens.dart';
import '../../core/clay/clay_widgets.dart';
import '../../core/models.dart';
import '../../core/navigation.dart';
import '../../core/providers.dart';
import 'call_contact.dart';

final contactsProvider = FutureProvider<List<EmergencyContact>>((ref) => ref.watch(dbProvider).contacts());

/// Digits with optional leading +, spaces, dashes or brackets. Guards what reaches tel: links.
final _phonePattern = RegExp(r'^\+?[0-9 ()\-]{3,20}$');

String? validatePhone(String? v) {
  final s = v?.trim() ?? '';
  if (!_phonePattern.hasMatch(s)) return 'Enter a phone number';
  if (s.replaceAll(RegExp(r'\D'), '').length < 3) return 'Too short';
  return null;
}

IconData _iconFor(String kind) => switch (kind) {
      'Doctor' => PhosphorIconsRegular.stethoscope,
      'Partner' => PhosphorIconsRegular.heart,
      'Relative' => PhosphorIconsRegular.users,
      'Ambulance' => PhosphorIconsRegular.ambulance,
      'Police' => PhosphorIconsRegular.policeCar,
      _ => PhosphorIconsRegular.user,
    };

class ContactsScreen extends ConsumerWidget {
  const ContactsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final contacts = ref.watch(contactsProvider).valueOrNull ?? const <EmergencyContact>[];
    final primary = contacts.where((c) => c.isPrimary).firstOrNull;
    final backups = contacts.where((c) => !c.isPrimary).toList();
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: Clay.of(context).muted);

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 112),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
          child: Text(
            'In an emergency (long press on the monitor, or an alarm nobody answers within 10 s), '
            'Night Shift texts every contact below and calls the primary.',
            style: muted,
          ),
        ),
        SizedBox(
          width: double.infinity,
          child: PressScale(child: FilledButton.icon(
            onPressed: () => _add(context, ref),
            icon: const Icon(PhosphorIconsRegular.userPlus),
            label: const Text('Add contact'),
          )),
        ),
        const ClaySectionLabel('Primary · called first'),
        // The signature mint ring marks who gets called.
        ClayCard(
          ring: primary != null,
          padding: const EdgeInsets.all(8),
          child: primary == null
              ? ListTile(title: Text('No primary contact yet', style: muted))
              : _ContactTile(contact: primary, primary: true),
        ),
        const ClaySectionLabel('Backups · texted'),
        ClayCard(
          padding: const EdgeInsets.all(8),
          child: backups.isEmpty
              ? ListTile(title: Text('No backups yet. Backups get the emergency text too.', style: muted))
              : Column(children: [for (final c in backups) _ContactTile(contact: c)]),
        ),
      ],
    );
  }
  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final db = ref.read(dbProvider);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final kind in ['Doctor', 'Partner', 'Relative'])
            ListTile(leading: Icon(_iconFor(kind)), title: Text(kind), onTap: () => Navigator.pop(context, kind)),
          ListTile(
            leading: Icon(_iconFor('Ambulance')),
            title: const Text('995 Ambulance'),
            subtitle: const Text('Never dialled by the prototype'),
            onTap: () => Navigator.pop(context, 'Ambulance'),
          ),
          ListTile(
            leading: Icon(_iconFor('Police')),
            title: const Text('999 Police'),
            subtitle: const Text('Never dialled by the prototype'),
            onTap: () => Navigator.pop(context, 'Police'),
          ),
          ListTile(
            leading: const Icon(PhosphorIconsRegular.phoneCall),
            title: const Text('Custom number'),
            onTap: () => Navigator.pop(context, 'Custom'),
          ),
          ListTile(
            leading: const Icon(PhosphorIconsRegular.addressBook),
            title: const Text('Pick from phone contacts'),
            onTap: () => Navigator.pop(context, 'Contact'),
          ),
        ]),
      ),
    );
    if (choice == null || !context.mounted) return;

    EmergencyContact? contact;
    switch (choice) {
      case 'Ambulance':
        contact = const EmergencyContact(name: 'Ambulance', number: '995', kind: 'Ambulance');
      case 'Police':
        contact = const EmergencyContact(name: 'Police', number: '999', kind: 'Police');
      case 'Contact':
        try {
          final picked = await FlutterNativeContactPicker().selectPhoneNumber();
          final number = picked?.selectedPhoneNumber ?? picked?.phoneNumbers?.firstOrNull;
          if (picked == null || number == null || !context.mounted) return;
          contact = await showDialog<EmergencyContact>(
            context: context,
            builder: (_) => _ContactDialog(kind: 'Contact', name: picked.fullName ?? '', number: number),
          );
        } catch (_) {
          showSnack('Could not open phone contacts');
          return;
        }
      default:
        contact = await showDialog<EmergencyContact>(
          context: context,
          builder: (_) => _ContactDialog(kind: choice, name: choice == 'Custom' ? '' : choice),
        );
    }
    if (contact == null) return;
    await db.insertContact(contact);
    // Ask now, calmly, rather than during an emergency. Denied just means the dialler opens instead.
    if (!contact.isPublicEmergency) await requestEmergencyPermissions();
  }
}

class _ContactTile extends ConsumerWidget {
  const _ContactTile({required this.contact, this.primary = false});

  final EmergencyContact contact;
  final bool primary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final db = ref.read(dbProvider);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
      leading: ClayIcon(_iconFor(contact.kind), mint: primary),
      title: Text(contact.name, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(contact.kind == contact.name ? contact.number : '${contact.number}  ·  ${contact.kind}', style: const TextStyle(fontFeatures: [FontFeature.tabularFigures()])),
      trailing: PopupMenuButton<String>(
        tooltip: 'Options for ${contact.name}',
        onSelected: (action) async {
          if (action == 'primary') await db.setPrimary(contact.id!);
          if (action == 'delete') await db.deleteContact(contact.id!);
        },
        itemBuilder: (_) => [
          if (!contact.isPrimary) const PopupMenuItem(value: 'primary', child: Text('Make primary')),
          const PopupMenuItem(value: 'delete', child: Text('Remove')),
        ],
      ),
    );
  }
}

class _ContactDialog extends StatefulWidget {
  const _ContactDialog({required this.kind, this.name = '', this.number = ''});

  final String kind;
  final String name;
  final String number;

  @override
  State<_ContactDialog> createState() => _ContactDialogState();
}

class _ContactDialogState extends State<_ContactDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.name);
  late final _number = TextEditingController(text: widget.number);
  var _primary = false;

  @override
  void dispose() {
    _name.dispose();
    _number.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.kind == 'Custom' || widget.kind == 'Contact' ? 'Add contact' : 'Add ${widget.kind.toLowerCase()}'),
      content: Form(
        key: _form,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextFormField(
            controller: _name,
            decoration: const InputDecoration(labelText: 'Name', hintText: 'e.g. Mum, Dr Tan'),
            textCapitalization: TextCapitalization.words,
            validator: (v) => (v?.trim().isEmpty ?? true) ? 'Enter a name' : null,
          ),
          TextFormField(
            controller: _number,
            decoration: const InputDecoration(labelText: 'Phone number'),
            keyboardType: TextInputType.phone,
            validator: validatePhone,
          ),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            value: _primary,
            onChanged: (v) => setState(() => _primary = v ?? false),
            title: const Text('Primary contact'),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(
              context,
              EmergencyContact(
                name: _name.text.trim(),
                number: _number.text.trim(),
                kind: widget.kind,
                isPrimary: _primary,
              ),
            );
          },
          child: const Text('Add'),
        ),
      ],
    );
  }
}
