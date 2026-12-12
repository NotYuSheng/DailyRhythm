import 'package:sqflite/sqflite.dart';

import '../../../shared/services/database/database_service.dart';
import '../../../shared/utils/date_utils.dart';
import 'learning_entry.dart';

/// What was learnt, by day.
class LearningRepository {
  LearningRepository([DatabaseService? db]) : _db = db ?? DatabaseService.instance;

  final DatabaseService _db;

  /// Inserts [entry], or updates it when it has an id. Returns its id.
  Future<int> save(LearningEntry entry) async {
    final db = await _db.database;
    final map = entry.toMap()..['date'] = dayOf(entry.date).toIso8601String();
    if (entry.id == null) {
      map.remove('id');
      return db.insert('learning_entries', map);
    }
    await db.update('learning_entries', map, where: 'id = ?', whereArgs: [entry.id]);
    return entry.id!;
  }

  Future<void> delete(int id) async {
    final db = await _db.database;
    await db.delete('learning_entries', where: 'id = ?', whereArgs: [id]);
  }

  Future<List<LearningEntry>> forDay(DateTime day) => inRange(day, day);

  Future<List<LearningEntry>> inRange(DateTime start, DateTime end) async {
    final db = await _db.database;
    final last = dayOf(end);
    final rows = await db.query(
      'learning_entries',
      where: 'date >= ? AND date < ?',
      whereArgs: [dayOf(start).toIso8601String(), DateTime(last.year, last.month, last.day + 1).toIso8601String()],
      orderBy: 'date, time, id',
    );
    return rows.map(LearningEntry.fromMap).toList();
  }

  Future<List<LearningEntry>> all() async {
    final db = await _db.database;
    return (await db.query('learning_entries', orderBy: 'date, time, id')).map(LearningEntry.fromMap).toList();
  }

  /// Topics used so far, the most used first.
  Future<List<String>> topics() async {
    final db = await _db.database;
    final rows = await db.rawQuery(
      "SELECT topic FROM learning_entries WHERE topic IS NOT NULL AND topic != '' GROUP BY topic ORDER BY COUNT(*) DESC, MAX(date) DESC",
    );
    return [for (final r in rows) r['topic'] as String];
  }
}

/// The kinds of learning to pick from, in the user's order. Entries keep a
/// kind by name, so renaming one renames it on its entries too.
class LearningKindRepository {
  LearningKindRepository([DatabaseService? db]) : _db = db ?? DatabaseService.instance;

  final DatabaseService _db;

  Future<List<String>> all() async {
    final db = await _db.database;
    return [for (final r in await db.query('learning_kinds', orderBy: 'position, id')) r['name'] as String];
  }

  /// Adds [name] at the end; false when there is one by that name already
  /// (any case).
  Future<bool> add(String name) async {
    final db = await _db.database;
    final last = (await db.rawQuery('SELECT MAX(position) AS p FROM learning_kinds')).first['p'] as int?;
    final id = await db.insert('learning_kinds', {'name': name.trim(), 'position': (last ?? -1) + 1}, conflictAlgorithm: ConflictAlgorithm.ignore);
    return id > 0;
  }

  /// Renames [from] to [to], on its entries too. False when another kind
  /// is already called [to].
  Future<bool> rename(String from, String to) async {
    final db = await _db.database;
    final name = to.trim();
    return db.transaction((txn) async {
      final clash = await txn.query('learning_kinds', where: 'name = ? AND name != ?', whereArgs: [name, from]);
      if (clash.isNotEmpty) return false;
      await txn.update('learning_kinds', {'name': name}, where: 'name = ?', whereArgs: [from]);
      await txn.update('learning_entries', {'kind': name}, where: 'kind = ? COLLATE NOCASE', whereArgs: [from]);
      return true;
    });
  }

  /// Deletes [name]; its entries keep everything but the kind.
  Future<void> delete(String name) async {
    final db = await _db.database;
    await db.transaction((txn) async {
      await txn.delete('learning_kinds', where: 'name = ?', whereArgs: [name]);
      await txn.update('learning_entries', {'kind': null}, where: 'kind = ? COLLATE NOCASE', whereArgs: [name]);
    });
  }

  /// Puts the kinds in [names]' order.
  Future<void> reorder(List<String> names) async {
    final db = await _db.database;
    await db.transaction((txn) async {
      for (final (i, name) in names.indexed) {
        await txn.update('learning_kinds', {'position': i}, where: 'name = ?', whereArgs: [name]);
      }
    });
  }

  /// How many entries have each kind.
  Future<Map<String, int>> counts() async {
    final db = await _db.database;
    final rows = await db.rawQuery('SELECT kind, COUNT(*) AS n FROM learning_entries WHERE kind IS NOT NULL GROUP BY kind COLLATE NOCASE');
    return {for (final r in rows) (r['kind'] as String).toLowerCase(): r['n'] as int};
  }
}
