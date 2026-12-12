import 'package:sqflite/sqflite.dart';

/// Schema v29: an exercise's time of day is optional; see SCHEMA.md. Safe
/// to run more than once.
class SchemaV29 {
  SchemaV29._();

  static Future<void> apply(DatabaseExecutor db) async {
    final columns = await db.rawQuery("PRAGMA table_info('exercise_entries')");
    if (!columns.any((c) => c['name'] == 'time_known')) {
      await db.execute('ALTER TABLE exercise_entries ADD COLUMN time_known INTEGER NOT NULL DEFAULT 1');
    }
  }
}
