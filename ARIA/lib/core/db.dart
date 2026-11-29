import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'models.dart';

/// Local store for everything the app records. Notifies listeners after every
/// write so Riverpod providers that watch it refetch.
class AppDb extends ChangeNotifier {
  AppDb._(this._db);

  final Database _db;

  static Future<AppDb> open() async {
    final path = p.join(await getDatabasesPath(), 'night_shift.db');
    final db = await openDatabase(path, version: 1, onCreate: (db, _) async {
      await db.execute(
          'CREATE TABLE samples(ts INTEGER PRIMARY KEY, hr REAL, temp REAL, br REAL, breathing INTEGER)');
      await db.execute(
          'CREATE TABLE feedings(id INTEGER PRIMARY KEY AUTOINCREMENT, ts INTEGER, note TEXT, source TEXT)');
      await db.execute('CREATE INDEX feedings_ts ON feedings(ts)');
      await db.execute(
          'CREATE TABLE alerts(id INTEGER PRIMARY KEY AUTOINCREMENT, start INTEGER, seconds INTEGER)');
      await db.execute('CREATE TABLE visits(id INTEGER PRIMARY KEY AUTOINCREMENT, date INTEGER, notes TEXT)');
      await db.execute(
          'CREATE TABLE contacts(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, number TEXT, kind TEXT, is_primary INTEGER)');
    });
    return AppDb._(db);
  }

  static int _ms(DateTime t) => t.millisecondsSinceEpoch;

  Future<T> _write<T>(Future<T> Function() op) async {
    final result = await op();
    notifyListeners();
    return result;
  }

  // Samples

  Future<void> insertSamples(List<Sample> samples) => _write(() async {
        final batch = _db.batch();
        for (final s in samples) {
          batch.insert('samples', s.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
        }
        await batch.commit(noResult: true);
      });

  Future<List<Sample>> samples(DateTime from, DateTime to) async {
    final rows = await _db.query('samples',
        where: 'ts >= ? AND ts <= ?', whereArgs: [_ms(from), _ms(to)], orderBy: 'ts');
    return rows.map(Sample.fromMap).toList();
  }

  Future<DateTime?> lastSampleTs() async {
    final rows = await _db.rawQuery('SELECT MAX(ts) AS ts FROM samples');
    final v = rows.first['ts'] as int?;
    return v == null ? null : DateTime.fromMillisecondsSinceEpoch(v);
  }

  // Feedings

  Future<List<Feeding>> feedings({DateTime? from, DateTime? to}) async {
    final rows = await _db.query('feedings',
        where: 'ts >= ? AND ts <= ?',
        whereArgs: [_ms(from ?? DateTime(2000)), _ms(to ?? DateTime(2100))],
        orderBy: 'ts');
    return rows.map(Feeding.fromMap).toList();
  }

  Future<Feeding?> lastFeeding() async {
    final rows = await _db.query('feedings', orderBy: 'ts DESC', limit: 1);
    return rows.isEmpty ? null : Feeding.fromMap(rows.first);
  }

  Future<int> insertFeeding(Feeding f) => _write(() => _db.insert('feedings', f.toMap()));

  Future<void> insertFeedings(List<Feeding> list) => _write(() async {
        final batch = _db.batch();
        for (final f in list) {
          batch.insert('feedings', f.toMap());
        }
        await batch.commit(noResult: true);
      });

  Future<void> updateFeeding(Feeding f) =>
      _write(() => _db.update('feedings', f.toMap(), where: 'id = ?', whereArgs: [f.id]));

  Future<void> deleteFeeding(int id) => _write(() => _db.delete('feedings', where: 'id = ?', whereArgs: [id]));

  // Breathing alerts

  Future<List<BreathingAlert>> alerts({required DateTime from, required DateTime to}) async {
    final rows = await _db.query('alerts',
        where: 'start >= ? AND start <= ?', whereArgs: [_ms(from), _ms(to)], orderBy: 'start');
    return rows.map(BreathingAlert.fromMap).toList();
  }

  Future<void> insertAlerts(List<BreathingAlert> list) => _write(() async {
        final batch = _db.batch();
        for (final a in list) {
          batch.insert('alerts', a.toMap());
        }
        await batch.commit(noResult: true);
      });

  // Doctor visits

  Future<List<DoctorVisit>> visits() async =>
      (await _db.query('visits', orderBy: 'date DESC')).map(DoctorVisit.fromMap).toList();

  Future<void> insertVisit(DoctorVisit v) => _write(() => _db.insert('visits', v.toMap()));

  Future<void> deleteVisit(int id) => _write(() => _db.delete('visits', where: 'id = ?', whereArgs: [id]));

  // Emergency contacts

  Future<List<EmergencyContact>> contacts() async => (await _db.query('contacts', orderBy: 'is_primary DESC, id'))
      .map(EmergencyContact.fromMap)
      .toList();

  /// Adding a primary contact demotes the previous one; the first contact is always primary.
  Future<void> insertContact(EmergencyContact c) => _write(() => _db.transaction((txn) async {
        final count = Sqflite.firstIntValue(await txn.rawQuery('SELECT COUNT(*) FROM contacts')) ?? 0;
        final primary = c.isPrimary || count == 0;
        if (primary) await txn.update('contacts', {'is_primary': 0});
        await txn.insert('contacts', {...c.toMap(), 'is_primary': primary ? 1 : 0});
      }));

  Future<void> setPrimary(int id) => _write(() => _db.transaction((txn) async {
        await txn.update('contacts', {'is_primary': 0});
        await txn.update('contacts', {'is_primary': 1}, where: 'id = ?', whereArgs: [id]);
      }));

  /// Deleting the primary promotes the oldest backup so there is always one to call.
  Future<void> deleteContact(int id) => _write(() => _db.transaction((txn) async {
        await txn.delete('contacts', where: 'id = ?', whereArgs: [id]);
        final hasPrimary =
            (Sqflite.firstIntValue(await txn.rawQuery('SELECT COUNT(*) FROM contacts WHERE is_primary = 1')) ?? 0) >
                0;
        if (!hasPrimary) {
          await txn.rawUpdate('UPDATE contacts SET is_primary = 1 WHERE id = (SELECT MIN(id) FROM contacts)');
        }
      }));

  /// Wipes recorded and generated data. Contacts are kept: the user entered them.
  Future<void> clearDemoData() => _write(() => _db.transaction((txn) async {
        for (final t in ['samples', 'feedings', 'alerts', 'visits']) {
          await txn.delete(t);
        }
      }));
}
