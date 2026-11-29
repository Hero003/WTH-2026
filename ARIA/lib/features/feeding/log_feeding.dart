import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/models.dart';
import '../../core/navigation.dart';
import '../../core/providers.dart';

/// Records a feeding and confirms it with an undoable snackbar.
/// Used by the Live button and by double-tap events from the monitor.
Future<void> logFeeding(WidgetRef ref, DateTime ts, {required String source}) async {
  final db = ref.read(dbProvider);
  final id = await db.insertFeeding(Feeding(ts: ts, source: source));
  HapticFeedback.lightImpact(); // the logged moment, felt as well as seen
  showSnack(
    'Feeding logged at ${fmtTime(ts)}',
    action: SnackBarAction(label: 'Undo', onPressed: () => db.deleteFeeding(id)),
  );
}
