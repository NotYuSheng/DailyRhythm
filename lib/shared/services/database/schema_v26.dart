import 'package:sqflite/sqflite.dart';

/// Schema v26: a food entry can be flagged for tidying up later, with a
/// note on what's off; see SCHEMA.md. Safe to run more than once.
class SchemaV26 {
  SchemaV26._();

  static Future<void> apply(DatabaseExecutor db) async {
    final columns = await db.rawQuery("PRAGMA table_info('meal_entries')");
    if (!columns.any((c) => c['name'] == 'flag')) {
      await db.execute('ALTER TABLE meal_entries ADD COLUMN flag TEXT');
    }
  }
}
