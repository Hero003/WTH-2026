import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/esp32_monitor_repository.dart';
import '../data/fake_monitor_repository.dart';
import '../data/monitor_repository.dart';
import 'db.dart';
import 'format.dart';
import 'models.dart';
import 'settings.dart';

/// Overridden in main with the opened database. Watching it refetches after every write.
final dbProvider = ChangeNotifierProvider<AppDb>((_) => throw UnimplementedError('overridden in main'));

final repositoryProvider = Provider<MonitorRepository>((ref) {
  final (source, ip) = ref.watch(settingsProvider.select((s) => (s.source, s.esp32Ip)));
  // read, not watch: the repository must not be rebuilt on every db write.
  final db = ref.read(dbProvider);
  final MonitorRepository repo =
      source == DataSource.esp32 ? Esp32MonitorRepository(db, ip) : FakeMonitorRepository(db);
  ref.onDispose(repo.dispose);
  return repo;
});

final liveReadingProvider =
    StreamProvider<LiveReading>((ref) => ref.watch(repositoryProvider).liveStream());

final deviceEventProvider =
    StreamProvider<DeviceEvent>((ref) => ref.watch(repositoryProvider).eventStream());

final todaySamplesProvider = FutureProvider<List<Sample>>((ref) {
  final now = DateTime.now();
  return ref.watch(dbProvider).samples(startOfDay(now), now);
});

final lastFeedingProvider = FutureProvider<Feeding?>((ref) => ref.watch(dbProvider).lastFeeding());
