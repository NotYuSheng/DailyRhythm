import 'package:sqflite/sqflite.dart';

/// Schema v30: kinds of learning (technical, people…), which the user can
/// add to, rename, reorder and delete; see SCHEMA.md. Safe to run more than
/// once: the starting kinds go in only when the table is new.
class SchemaV30 {
  SchemaV30._();

  /// The kinds a new table starts with, in order.
  static const starting = ['Technical', 'People', 'Know-how', 'Life', 'Creative', 'Language'];

  static Future<void> apply(DatabaseExecutor db) async {
    final exists = (await db.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'learning_kinds'")).isNotEmpty;
    if (!exists) {
      await db.execute('''
        CREATE TABLE learning_kinds (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          name TEXT NOT NULL UNIQUE COLLATE NOCASE,
          position INTEGER NOT NULL DEFAULT 0
        )
      ''');
      for (final (i, name) in starting.indexed) {
        await db.insert('learning_kinds', {'name': name, 'position': i});
      }
    }
    final columns = await db.rawQuery("PRAGMA table_info('learning_entries')");
    if (!columns.any((c) => c['name'] == 'kind')) {
      await db.execute('ALTER TABLE learning_entries ADD COLUMN kind TEXT');
    }
  }
}
