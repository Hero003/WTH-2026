/// Plain data types shared across features. Timestamps are stored as epoch ms.
library;

int _ms(DateTime t) => t.millisecondsSinceEpoch;
DateTime _dt(Object? v) => DateTime.fromMillisecondsSinceEpoch(v as int);

/// Null means the connected device doesn't measure it (or has no valid value right now):
/// the MAX30102 oximeter only gives heart rate and SpO2, and only while the sensor is on skin.
class LiveReading {
  const LiveReading({
    required this.ts,
    this.breathing,
    this.breathingRate,
    this.heartRate,
    this.tempC,
    this.battery,
    this.rssi,
    this.spo2,
    this.sensorOn = true,
  });

  final DateTime ts;
  final bool? breathing;
  final double? breathingRate;
  final double? heartRate;
  final double? tempC;
  final int? battery;
  final int? rssi;
  final double? spo2;

  /// False when the oximeter reports no skin contact.
  final bool sensorOn;
}

/// One stored per-minute reading. Temperature and breathing rate are null for devices without them.
class Sample {
  const Sample({
    required this.ts,
    required this.heartRate,
    required this.tempC,
    required this.breathingRate,
    this.breathing = true,
  });

  /// Null when the reading has no heart rate (e.g. oximeter off skin): nothing worth recording.
  static Sample? fromReading(LiveReading r) {
    final hr = r.heartRate;
    if (hr == null) return null;
    return Sample(
      ts: r.ts,
      heartRate: hr,
      tempC: r.tempC,
      breathingRate: r.breathingRate,
      breathing: r.breathing ?? true,
    );
  }

  factory Sample.fromMap(Map<String, Object?> m) => Sample(
        ts: _dt(m['ts']),
        heartRate: (m['hr'] as num).toDouble(),
        tempC: (m['temp'] as num?)?.toDouble(),
        breathingRate: (m['br'] as num?)?.toDouble(),
        breathing: m['breathing'] == 1,
      );

  final DateTime ts;
  final double heartRate;
  final double? tempC;
  final double? breathingRate;
  final bool breathing;

  Sample copyWith({bool? breathing}) => Sample(
        ts: ts,
        heartRate: heartRate,
        tempC: tempC,
        breathingRate: breathingRate,
        breathing: breathing ?? this.breathing,
      );

  Map<String, Object?> toMap() => {
        'ts': _ms(ts),
        'hr': heartRate,
        'temp': tempC,
        'br': breathingRate,
        'breathing': breathing ? 1 : 0,
      };
}

enum DeviceEventType { feeding, emergency, noBreathing }

/// A discrete event from the monitor: a button gesture or a device-side alert.
class DeviceEvent {
  const DeviceEvent(this.type, this.ts);

  final DeviceEventType type;
  final DateTime ts;
}

class Feeding {
  const Feeding({this.id, required this.ts, this.note = '', this.source = 'manual'});

  factory Feeding.fromMap(Map<String, Object?> m) => Feeding(
        id: m['id'] as int?,
        ts: _dt(m['ts']),
        note: m['note'] as String? ?? '',
        source: m['source'] as String? ?? 'manual',
      );

  final int? id;
  final DateTime ts;
  final String note;

  /// 'manual' (typed in the app) or 'device' (double tap on the monitor).
  final String source;

  Feeding copyWith({DateTime? ts, String? note}) =>
      Feeding(id: id, ts: ts ?? this.ts, note: note ?? this.note, source: source);

  Map<String, Object?> toMap() =>
      {if (id != null) 'id': id, 'ts': _ms(ts), 'note': note, 'source': source};
}

class BreathingAlert {
  const BreathingAlert({this.id, required this.start, required this.seconds});

  factory BreathingAlert.fromMap(Map<String, Object?> m) =>
      BreathingAlert(id: m['id'] as int?, start: _dt(m['start']), seconds: m['seconds'] as int);

  final int? id;
  final DateTime start;
  final int seconds;

  Map<String, Object?> toMap() => {if (id != null) 'id': id, 'start': _ms(start), 'seconds': seconds};
}

class DoctorVisit {
  const DoctorVisit({this.id, required this.date, this.notes = ''});

  factory DoctorVisit.fromMap(Map<String, Object?> m) =>
      DoctorVisit(id: m['id'] as int?, date: _dt(m['date']), notes: m['notes'] as String? ?? '');

  final int? id;
  final DateTime date;
  final String notes;

  Map<String, Object?> toMap() => {if (id != null) 'id': id, 'date': _ms(date), 'notes': notes};
}

class EmergencyContact {
  const EmergencyContact({
    this.id,
    required this.name,
    required this.number,
    required this.kind,
    this.isPrimary = false,
  });

  factory EmergencyContact.fromMap(Map<String, Object?> m) => EmergencyContact(
        id: m['id'] as int?,
        name: m['name'] as String,
        number: m['number'] as String,
        kind: m['kind'] as String,
        isPrimary: m['is_primary'] == 1,
      );

  final int? id;
  final String name;
  final String number;

  /// Preset label: Doctor, Partner, Relative, Ambulance, Police, Custom, Contact.
  final String kind;
  final bool isPrimary;

  /// 995 / 999 are never dialled from the demo.
  bool get isPublicEmergency => number == '995' || number == '999';

  Map<String, Object?> toMap() => {
        if (id != null) 'id': id,
        'name': name,
        'number': number,
        'kind': kind,
        'is_primary': isPrimary ? 1 : 0,
      };
}
