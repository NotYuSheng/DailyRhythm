import 'package:sqflite/sqflite.dart';

/// Schema v31: whether a food is a drink, and has alcohol, belongs to the
/// food (docs/adr/0001-what-a-food-entry-is.rst); see SCHEMA.md. Null
/// `is_drink` is not decided yet: its entries' kind still says. Safe to run
/// more than once.
class SchemaV31 {
  SchemaV31._();

  static Future<void> apply(DatabaseExecutor db) async {
    final columns = await db.rawQuery("PRAGMA table_info('food_items')");
    if (!columns.any((c) => c['name'] == 'is_drink')) {
      await db.execute('ALTER TABLE food_items ADD COLUMN is_drink INTEGER');
    }
    if (!columns.any((c) => c['name'] == 'alcohol')) {
      await db.execute('ALTER TABLE food_items ADD COLUMN alcohol INTEGER NOT NULL DEFAULT 0');
    }
  }
}
