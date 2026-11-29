import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/models.dart';
import '../../core/providers.dart';

/// Rolling 30-minute window for the live charts, plus the per-minute recorder
/// that writes one [Sample] to the database for every minute of live data.
final liveHistoryProvider = NotifierProvider<LiveHistory, List<Sample>>(LiveHistory.new);

class LiveHistory extends Notifier<List<Sample>> {
  static const window = Duration(minutes: 30);
  static const _resolution = Duration(seconds: 10);

  DateTime? _lastPoint;
  int? _lastMinute;

  @override
  List<Sample> build() {
    ref.listen(liveReadingProvider, (_, next) => next.whenData(_onReading));
    final now = DateTime.now();
    ref.read(dbProvider).samples(now.subtract(window), now).then((stored) {
      final firstLive = state.isEmpty ? null : state.first.ts;
      state = [...stored.where((s) => firstLive == null || s.ts.isBefore(firstLive)), ...state];
    });
    return const [];
  }

  void _onReading(LiveReading r) {
    final sample = Sample.fromReading(r);
    if (sample == null) return; // sensor off skin: leave a gap rather than record a fake value
    final minute = r.ts.millisecondsSinceEpoch ~/ 60000;
    if (minute != _lastMinute) {
      _lastMinute = minute;
      ref.read(dbProvider).insertSamples([sample]);
    }
    if (_lastPoint != null && r.ts.difference(_lastPoint!) < _resolution) return;
    _lastPoint = r.ts;
    final cutoff = r.ts.subtract(window);
    state = [...state.where((s) => s.ts.isAfter(cutoff)), sample];
  }
}
