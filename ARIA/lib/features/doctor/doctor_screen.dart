import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/clay/clay_tokens.dart';
import '../../core/clay/clay_widgets.dart';
import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/navigation.dart';
import '../../core/providers.dart';
import '../../core/settings.dart';
import '../stats/range_data.dart';
import 'report_csv.dart';
import 'report_pdf.dart';

final visitsProvider = FutureProvider<List<DoctorVisit>>((ref) => ref.watch(dbProvider).visits());

/// The doctor-report action on the Insights tab: defaults to everything since the last visit.
class DoctorReportCard extends ConsumerWidget {
  const DoctorReportCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visits = ref.watch(visitsProvider).valueOrNull ?? const <DoctorVisit>[];
    final now = DateTime.now();
    final previous = visits.where((v) => v.date.isBefore(now)).firstOrNull;
    final from = previous?.date ?? now.subtract(const Duration(days: 14));
    final theme = Theme.of(context);
    final c = Clay.of(context);

    return ClayCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            const ClayIcon(PhosphorIconsFill.stethoscope, mint: true, size: 52),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Doctor report', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text(
                  previous == null ? 'Last 14 days' : 'Since the visit on ${fmtDate(previous.date)}',
                  style: theme.textTheme.bodyMedium?.copyWith(color: c.muted),
                ),
              ]),
            ),
          ]),
          const SizedBox(height: 18),
          Row(children: [
            Expanded(
              child: PressScale(
                child: FilledButton.icon(
                  onPressed: () => _openReport(context, DateTimeRange(start: from, end: now)),
                  icon: const Icon(PhosphorIconsRegular.filePdf),
                  label: const Text('Export'),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton(
                onPressed: () async {
                  final picked = await showDateRangePicker(
                    context: context,
                    firstDate: now.subtract(const Duration(days: 365)),
                    lastDate: now,
                  );
                  if (picked == null || !context.mounted) return;
                  final end = picked.end.add(const Duration(days: 1));
                  _openReport(context, DateTimeRange(start: picked.start, end: end.isAfter(now) ? now : end));
                },
                child: const Text('Other dates'),
              ),
            ),
          ]),
        ],
      ),
    );
  }
}

/// Past and upcoming doctor visits; the latest past one anchors the default report range.
class VisitsSection extends ConsumerWidget {
  const VisitsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visits = ref.watch(visitsProvider).valueOrNull ?? const <DoctorVisit>[];
    final theme = Theme.of(context);
    final c = Clay.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 24, 0, 6),
          child: Row(children: [
            Expanded(child: Text('Doctor visits', style: theme.textTheme.titleSmall?.copyWith(color: c.muted))),
            TextButton.icon(
              onPressed: () => _addVisit(context, ref),
              icon: const Icon(PhosphorIconsRegular.plus),
              label: const Text('Add visit'),
            ),
          ]),
        ),
        ClayCard(
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
          child: visits.isEmpty
              ? const ListTile(title: Text('No visits recorded yet'))
              : Column(children: [
                  for (final v in visits)
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                      leading: const ClayIcon(PhosphorIconsRegular.calendarCheck, size: 40),
                      title: Text(fmtDate(v.date)),
                      subtitle: v.notes.isEmpty ? null : Text(v.notes),
                      trailing: IconButton(
                        tooltip: 'Delete visit',
                        icon: const Icon(PhosphorIconsRegular.trash),
                        onPressed: () async {
                          final db = ref.read(dbProvider);
                          await db.deleteVisit(v.id!);
                          showSnack('Visit on ${fmtDate(v.date)} deleted',
                              action: SnackBarAction(label: 'Undo', onPressed: () => db.insertVisit(v)));
                        },
                      ),
                    ),
                ]),
        ),
      ],
    );
  }
}

void _openReport(BuildContext context, DateTimeRange range) {
  Navigator.push(context, MaterialPageRoute<void>(builder: (_) => ReportPreviewScreen(range: range)));
}

Future<void> _addVisit(BuildContext context, WidgetRef ref) async {
  final now = DateTime.now();
  final date = await showDatePicker(
    context: context,
    firstDate: now.subtract(const Duration(days: 365)),
    lastDate: now.add(const Duration(days: 365)),
    initialDate: now,
    helpText: 'Visit date',
  );
  if (date == null || !context.mounted) return;
  final notes = TextEditingController();
  final save = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Visit on ${fmtDate(date)}'),
      content: TextField(
        controller: notes,
        autofocus: true,
        maxLines: 3,
        decoration: const InputDecoration(labelText: 'Notes', hintText: 'What the doctor said, next steps'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Save')),
      ],
    ),
  );
  // A visit today means "now", so the next report starts from this moment.
  final when = startOfDay(date) == startOfDay(now) ? now : date;
  if (save == true) await ref.read(dbProvider).insertVisit(DoctorVisit(date: when, notes: notes.text.trim()));
  notes.dispose();
}

class ReportPreviewScreen extends ConsumerStatefulWidget {
  const ReportPreviewScreen({super.key, required this.range});

  final DateTimeRange range;

  @override
  ConsumerState<ReportPreviewScreen> createState() => _ReportPreviewScreenState();
}

class _ReportPreviewScreenState extends ConsumerState<ReportPreviewScreen> {
  late final Future<RangeData> data = loadRange(ref.read(dbProvider), widget.range.start, widget.range.end);

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(settingsProvider);
    final stamp = fmtDateIso(widget.range.end);
    final name = 'night-shift-report-$stamp';

    Future<void> shareFile(String filename, List<int> bytes, String mime) async {
      final file = File('${(await getTemporaryDirectory()).path}/$filename');
      await file.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(ShareParams(
        files: [XFile(file.path, mimeType: mime)],
        subject: '${settings.babyName}: monitoring report',
      ));
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Report preview'),
        actions: [
          TextButton(
            onPressed: () async {
              final csv = buildReportCsv(await data, babyName: settings.babyName);
              await shareFile('$name.csv', utf8.encode(csv), 'text/csv');
            },
            child: const Text('Share CSV'),
          ),
        ],
      ),
      body: PdfPreview(
        pdfFileName: '$name.pdf',
        canChangePageFormat: false,
        canChangeOrientation: false,
        canDebug: false,
        allowSharing: false,
        scrollViewDecoration: BoxDecoration(color: Clay.of(context).ground),
        pdfPreviewPageDecoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(Clay.rSm),
          boxShadow: Clay.of(context).raised(2),
        ),
        actions: [
          PdfPreviewAction(
            icon: const Icon(PhosphorIconsRegular.shareNetwork),
            onPressed: (context, build, format) async =>
                shareFile('$name.pdf', await build(format), 'application/pdf'),
          ),
        ],
        build: (format) async =>
            buildReportPdf(await data, babyName: settings.babyName, dob: settings.babyDob, format: format),
      ),
    );
  }
}
