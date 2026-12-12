import 'package:sqflite/sqflite.dart';

/// Schema v28: cab rides, as spending with why they were taken; see
/// SCHEMA.md. Safe to run more than once.
class SchemaV28 {
  SchemaV28._();

  static Future<void> apply(DatabaseExecutor db) async {
    final columns = await db.rawQuery("PRAGMA table_info('spending_entries')");
    if (!columns.any((c) => c['name'] == 'reasons')) {
      await db.execute('ALTER TABLE spending_entries ADD COLUMN reasons TEXT');
    }
  }
}
