import 'package:sqflite/sqflite.dart';

/// Schema v27: a meal can be only the place it was at ("Din Tai Fung"), with
/// no dish; see SCHEMA.md. Safe to run more than once.
class SchemaV27 {
  SchemaV27._();

  static Future<void> apply(DatabaseExecutor db) async {
    final columns = await db.rawQuery("PRAGMA table_info('meal_entries')");
    if (!columns.any((c) => c['name'] == 'place_only')) {
      await db.execute('ALTER TABLE meal_entries ADD COLUMN place_only INTEGER NOT NULL DEFAULT 0');
    }
  }
}
