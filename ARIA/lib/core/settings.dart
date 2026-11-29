import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum DataSource { demo, esp32 }

const defaultBabyName = 'Baby Aria';
DateTime defaultDob(DateTime now) => now.subtract(const Duration(days: 42));

class Settings {
  const Settings({
    required this.source,
    required this.esp32Ip,
    this.cameraIp = '',
    required this.babyName,
    required this.babyDob,
    required this.apneaSeconds,
    required this.tempLow,
    required this.tempHigh,
    required this.hrLow,
    required this.hrHigh,
    required this.demoPanel,
  });

  final DataSource source;
  final String esp32Ip;

  /// Crib camera phone's address; empty = no camera.
  final String cameraIp;
  final String babyName;
  final DateTime babyDob;

  /// Seconds without breathing before the full-screen alarm.
  final int apneaSeconds;
  final double tempLow;
  final double tempHigh;

  // Demo defaults, not clinical limits: a parent should set these with their doctor.
  final int hrLow;
  final int hrHigh;
  final bool demoPanel;

  bool get isDemo => source == DataSource.demo;

  Settings copyWith({
    DataSource? source,
    String? esp32Ip,
    String? cameraIp,
    String? babyName,
    DateTime? babyDob,
    int? apneaSeconds,
    double? tempLow,
    double? tempHigh,
    int? hrLow,
    int? hrHigh,
    bool? demoPanel,
  }) =>
      Settings(
        source: source ?? this.source,
        esp32Ip: esp32Ip ?? this.esp32Ip,
        cameraIp: cameraIp ?? this.cameraIp,
        babyName: babyName ?? this.babyName,
        babyDob: babyDob ?? this.babyDob,
        apneaSeconds: apneaSeconds ?? this.apneaSeconds,
        tempLow: tempLow ?? this.tempLow,
        tempHigh: tempHigh ?? this.tempHigh,
        hrLow: hrLow ?? this.hrLow,
        hrHigh: hrHigh ?? this.hrHigh,
        demoPanel: demoPanel ?? this.demoPanel,
      );
}

final prefsProvider = Provider<SharedPreferences>((_) => throw UnimplementedError('overridden in main'));

final settingsProvider = NotifierProvider<SettingsNotifier, Settings>(SettingsNotifier.new);

class SettingsNotifier extends Notifier<Settings> {
  SharedPreferences get _p => ref.read(prefsProvider);

  @override
  Settings build() => Settings(
        source: DataSource.values.asNameMap()[_p.getString('source')] ?? DataSource.demo,
        esp32Ip: _p.getString('esp32Ip') ?? '10.201.143.84',
        cameraIp: _p.getString('cameraIp') ?? '',
        babyName: _p.getString('babyName') ?? defaultBabyName,
        babyDob: DateTime.fromMillisecondsSinceEpoch(
            _p.getInt('babyDob') ?? defaultDob(DateTime.now()).millisecondsSinceEpoch),
        apneaSeconds: _p.getInt('apneaSeconds') ?? 10,
        tempLow: _p.getDouble('tempLow') ?? 36.0,
        tempHigh: _p.getDouble('tempHigh') ?? 37.5,
        hrLow: _p.getInt('hrLow') ?? 100,
        hrHigh: _p.getInt('hrHigh') ?? 170,
        demoPanel: _p.getBool('demoPanel') ?? true,
      );

  Future<void> save(Settings s) async {
    state = s;
    await Future.wait([
      _p.setString('source', s.source.name),
      _p.setString('esp32Ip', s.esp32Ip),
      _p.setString('cameraIp', s.cameraIp),
      _p.setString('babyName', s.babyName),
      _p.setInt('babyDob', s.babyDob.millisecondsSinceEpoch),
      _p.setInt('apneaSeconds', s.apneaSeconds),
      _p.setDouble('tempLow', s.tempLow),
      _p.setDouble('tempHigh', s.tempHigh),
      _p.setInt('hrLow', s.hrLow),
      _p.setInt('hrHigh', s.hrHigh),
      _p.setBool('demoPanel', s.demoPanel),
    ]);
  }

  /// Seeded profile: "Baby Aria", born 6 weeks before [now].
  Future<void> resetProfile(DateTime now) =>
      save(state.copyWith(babyName: defaultBabyName, babyDob: defaultDob(now)));
}
