import 'package:sqflite/sqflite.dart';

/// Schema v25: drinks with or without alcohol, and sides that came with
/// their meal; see SCHEMA.md. Safe to run more than once.
class SchemaV25 {
  SchemaV25._();

  static Future<void> apply(DatabaseExecutor db) async {
    final columns = await db.rawQuery("PRAGMA table_info('meal_entries')");
    if (!columns.any((c) => c['name'] == 'alcohol')) {
      await db.execute('ALTER TABLE meal_entries ADD COLUMN alcohol INTEGER NOT NULL DEFAULT 0');
    }
    // "Free" on a side meant it came with the meal; a side now has its
    // meal's source, and no price says it came with it.
    await db.execute('''
      UPDATE meal_entries SET food_source = (SELECT m.food_source FROM meal_entries m WHERE m.id = meal_entries.side_of)
      WHERE side_of IS NOT NULL AND food_source = 'free'
    ''');
  }
}
