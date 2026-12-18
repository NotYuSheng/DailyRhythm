import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../../utils/date_utils.dart';
import 'schema_v13.dart';
import 'schema_v14.dart';
import 'schema_v15.dart';
import 'schema_v16.dart';
import 'schema_v17.dart';
import 'schema_v18.dart';
import 'schema_v19.dart';
import 'schema_v20.dart';
import 'schema_v21.dart';
import 'schema_v22.dart';
import 'schema_v23.dart';
import 'schema_v24.dart';
import 'schema_v25.dart';
import 'schema_v26.dart';
import 'schema_v27.dart';
import 'schema_v28.dart';
import 'schema_v29.dart';
import 'schema_v30.dart';
import '../../../features/sleep/data/models/sleep_entry.dart';
import '../../models/nap_entry.dart';
import '../../../features/meals/data/models/meal_entry.dart';
import '../../models/mood_entry.dart';
import '../../../features/exercise/data/models/exercise_entry.dart';
import '../../models/task_entry.dart';
import '../../models/activity_entry.dart';
import '../../../features/tags/data/models/tag.dart';

class DatabaseService {
  static final DatabaseService instance = DatabaseService._init();
  static Database? _database;

  static const int schemaVersion = 30;

  /// Overrides the database file location (e.g. `inMemoryDatabasePath`).
  @visibleForTesting
  static String? databasePathOverride;

  DatabaseService._init();

  static const String _fileName = 'dailyrhythm.db';

  /// Location of the database file (used by backup and restore).
  static Future<String> databaseFilePath() async =>
      databasePathOverride ?? join(await getDatabasesPath(), _fileName);

  Future<Database> get database async {
    if (_database != null) return _database!;
    _database = await _initDB();
    return _database!;
  }

  Future<Database> _initDB() async {
    final path = await databaseFilePath();

    return await openDatabase(
      path,
      version: schemaVersion,
      onCreate: _createDB,
      onUpgrade: _upgradeDB,
    );
  }

  Future<void> _upgradeDB(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      // Add mood_entries table for version 2
      await db.execute('''
        CREATE TABLE mood_entries (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          date TEXT NOT NULL,
          timestamp TEXT NOT NULL,
          moodLevel INTEGER NOT NULL,
          emoji TEXT NOT NULL,
          notes TEXT
        )
      ''');
    }
    if (oldVersion < 3) {
      // Add napHours column to sleep_entries for version 3
      await db.execute('''
        ALTER TABLE sleep_entries ADD COLUMN napHours REAL
      ''');
    }
    if (oldVersion < 4) {
      // Add calories column to meal_entries for version 4
      await db.execute('''
        ALTER TABLE meal_entries ADD COLUMN calories INTEGER
      ''');
    }
    if (oldVersion < 5) {
      // Add quantity column to meal_entries for version 5
      await db.execute('''
        ALTER TABLE meal_entries ADD COLUMN quantity INTEGER DEFAULT 1
      ''');
    }
    if (oldVersion < 6) {
      // Add exercise_entries table for version 6
      await db.execute('''
        CREATE TABLE exercise_entries (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          date TEXT NOT NULL,
          timestamp TEXT NOT NULL,
          type TEXT NOT NULL,
          runType TEXT,
          distance REAL,
          duration INTEGER,
          pace INTEGER,
          intervalDistance INTEGER,
          intervalTime INTEGER,
          restTime INTEGER,
          intervalCount INTEGER,
          exerciseName TEXT,
          reps INTEGER,
          weight REAL,
          sets INTEGER,
          notes TEXT
        )
      ''');
    }
    if (oldVersion < 7) {
      // Add task_entries table for version 7
      await db.execute('''
        CREATE TABLE task_entries (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          date TEXT NOT NULL,
          timestamp TEXT NOT NULL,
          taskType TEXT NOT NULL,
          notes TEXT
        )
      ''');
    }
    if (oldVersion < 8) {
      // Add equipmentType column to exercise_entries for version 8
      await db.execute('''
        ALTER TABLE exercise_entries ADD COLUMN equipmentType TEXT
      ''');
    }
    if (oldVersion < 9) {
      // Add activity_entries table for version 9
      await db.execute('''
        CREATE TABLE activity_entries (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          date TEXT NOT NULL,
          timestamp TEXT NOT NULL,
          tagId INTEGER NOT NULL,
          notes TEXT,
          FOREIGN KEY (tagId) REFERENCES tags (id)
        )
      ''');

      // Add default tags for version 9
      // Using Unicons - storing icon names instead of unicode
      final defaultTags = [
        // Health Issues
        {'name': 'Sore Throat', 'emoji': 'sick', 'category': 'Health'},
        {'name': 'Nausea', 'emoji': 'annoyed', 'category': 'Health'},
        {'name': 'Cough', 'emoji': 'virus_slash', 'category': 'Health'},
        {'name': 'Runny Nose', 'emoji': 'tear', 'category': 'Health'},
        {'name': 'Congestion', 'emoji': 'ban', 'category': 'Health'},
        {'name': 'Neck Pain', 'emoji': 'arrow_up', 'category': 'Health'},
        {'name': 'Rash', 'emoji': 'exclamation_triangle', 'category': 'Health'},
        {'name': 'Back Pain', 'emoji': 'user_arrows', 'category': 'Health'},
        {'name': 'Muscle Ache', 'emoji': 'dumbbell', 'category': 'Health'},
        {'name': 'Headache', 'emoji': 'head_side', 'category': 'Health'},
        {'name': 'Migraine', 'emoji': 'head_side_cough', 'category': 'Health'},
        {'name': 'Gastric Pain', 'emoji': 'hospital', 'category': 'Health'},
        {'name': 'Stomach Ache', 'emoji': 'hospital', 'category': 'Health'},
        {'name': 'Anxiety', 'emoji': 'sad', 'category': 'Health'},
        {'name': 'Drowsiness', 'emoji': 'moon', 'category': 'Health'},
        {'name': 'Constipation', 'emoji': 'ban', 'category': 'Health'},
        {'name': 'Toothache', 'emoji': 'clinic_medical', 'category': 'Health'},
        {'name': 'Fever', 'emoji': 'temperature', 'category': 'Health'},
        {'name': 'Diarrhea', 'emoji': 'hospital', 'category': 'Health'},

        // Common (Work/Study/Entertainment)
        {'name': 'Study', 'emoji': 'book', 'category': 'General'},
        {'name': 'Watch Videos', 'emoji': 'play_circle', 'category': 'General'},
        {'name': 'Class', 'emoji': 'graduation_cap', 'category': 'General'},
        {'name': 'Test', 'emoji': 'file_alt', 'category': 'General'},
        {'name': 'Work', 'emoji': 'briefcase', 'category': 'General'},
        {'name': 'Video Games', 'emoji': 'game_structure', 'category': 'General'},
        {'name': 'Draw', 'emoji': 'brush_alt', 'category': 'General'},
        {'name': 'Intense Exercise', 'emoji': 'dumbbell', 'category': 'General'},
        {'name': 'Social Event', 'emoji': 'glass_martini', 'category': 'General'},
        {'name': 'Family Time', 'emoji': 'home', 'category': 'General'},
        {'name': 'Family Issues', 'emoji': 'exclamation_triangle', 'category': 'General'},
        {'name': 'Change Bedsheets', 'emoji': 'bed', 'category': 'General'},
        {'name': 'Haircut', 'emoji': 'scissors', 'category': 'General'},
      ];

      for (final tag in defaultTags) {
        await db.insert('tags', tag);
      }
    }
    if (oldVersion < 10) {
      // Add sort_order to tags for version 10
      await db.execute('''
        ALTER TABLE tags ADD COLUMN sort_order INTEGER
      ''');
      // Initialize sort_order within each category by name ordering
      final tags = await db.query('tags', orderBy: 'category, name');
      String? currentCat;
      int order = 0;
      for (final t in tags) {
        final cat = t['category'] as String?;
        if (cat != currentCat) {
          currentCat = cat;
          order = 0;
        }
        await db.update('tags', {'sort_order': order}, where: 'id = ?', whereArgs: [t['id']]);
        order++;
      }
    }
    if (oldVersion < 12) {
      // Version 11 shipped without an upgrade step, so databases upgraded from
      // version 10 or earlier never received these tables.
      final hadCategories = (await db.rawQuery(
        "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'tag_categories'",
      )).isNotEmpty;
      await db.execute(_napEntriesSql(ifNotExists: true));
      await db.execute(_tagCategoriesSql(ifNotExists: true));
      // Defaults only for a new table: on a working v11 database they may
      // have been deleted on purpose. Categories in use are always added.
      await _seedTagCategories(db, includeDefaults: !hadCategories);

      // Price becomes optional (fruit, snacks and free food often have none).
      // SQLite cannot drop NOT NULL in place, so rebuild the table.
      await db.execute(_mealEntriesSql(table: 'meal_entries_new'));
      await db.execute('''
        INSERT INTO meal_entries_new (id, date, time, name, quantity, price, calories, tags, notes)
        SELECT id, date, time, name, quantity, price, calories, tags, notes FROM meal_entries
      ''');
      await db.execute('DROP TABLE meal_entries');
      await db.execute('ALTER TABLE meal_entries_new RENAME TO meal_entries');

      // Some screens stored the save time in `date`, which hid those entries
      // from exact-date lookups. Every `date` is a calendar day.
      for (final table in _datedTables) {
        await db.execute(
          "UPDATE $table SET date = substr(date, 1, 10) || 'T00:00:00.000' "
          "WHERE date NOT LIKE '%T00:00:00.000'",
        );
      }
      await _mergeDuplicateDays(db);
    }
    if (oldVersion < 13) {
      await SchemaV13.apply(db);
    }
    if (oldVersion < 14) {
      await SchemaV14.apply(db);
    }
    if (oldVersion < 15) {
      await SchemaV15.apply(db);
    }
    if (oldVersion < 16) {
      await SchemaV16.apply(db);
    }
    if (oldVersion < 17) {
      await SchemaV17.apply(db);
    }
    if (oldVersion < 18) {
      await SchemaV18.apply(db);
    }
    if (oldVersion < 19) {
      await SchemaV19.apply(db);
    }
    if (oldVersion < 20) {
      await SchemaV20.apply(db);
    }
    if (oldVersion < 21) {
      await SchemaV21.apply(db);
    }
    if (oldVersion < 22) {
      await SchemaV22.apply(db);
    }
    if (oldVersion < 23) {
      await SchemaV23.apply(db);
    }
    if (oldVersion < 24) {
      await SchemaV24.apply(db);
    }
    if (oldVersion < 25) {
      await SchemaV25.apply(db);
    }
    if (oldVersion < 26) {
      await SchemaV26.apply(db);
    }
    if (oldVersion < 27) {
      await SchemaV27.apply(db);
    }
    if (oldVersion < 28) {
      await SchemaV28.apply(db);
    }
    if (oldVersion < 29) {
      await SchemaV29.apply(db);
    }
    if (oldVersion < 30) {
      await SchemaV30.apply(db);
    }
  }

  static const List<String> _datedTables = [
    'sleep_entries',
    'nap_entries',
    'meal_entries',
    'mood_entries',
    'exercise_entries',
    'task_entries',
    'activity_entries',
  ];

  static String _napEntriesSql({bool ifNotExists = false}) => '''
    CREATE TABLE ${ifNotExists ? 'IF NOT EXISTS ' : ''}nap_entries (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      date TEXT NOT NULL,
      startTime TEXT NOT NULL,
      durationHours REAL NOT NULL,
      tags TEXT
    )
  ''';

  static String _tagCategoriesSql({bool ifNotExists = false}) => '''
    CREATE TABLE ${ifNotExists ? 'IF NOT EXISTS ' : ''}tag_categories (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL UNIQUE,
      color TEXT,
      sort_order INTEGER
    )
  ''';

  static String _mealEntriesSql({String table = 'meal_entries'}) => '''
    CREATE TABLE $table (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      date TEXT NOT NULL,
      time TEXT NOT NULL,
      name TEXT NOT NULL,
      quantity INTEGER DEFAULT 1,
      price REAL,
      calories INTEGER,
      tags TEXT,
      notes TEXT
    )
  ''';

  /// Sleep and mood are one row per day. Before dates were normalized a day
  /// could get a second row; keep the latest, filling its gaps from the
  /// others, and drop the rest.
  static Future<void> _mergeDuplicateDays(DatabaseExecutor db) async {
    final sleepDays = [
      for (final r in await db.rawQuery('SELECT date FROM sleep_entries GROUP BY date HAVING COUNT(*) > 1')) r['date'] as String,
    ];
    for (final (table, columns) in [
      ('sleep_entries', ['wakeUpTime', 'sleepTime', 'napHours', 'tags']),
      ('mood_entries', ['notes', 'emoji']),
    ]) {
      for (final column in columns) {
        await db.execute('''
          UPDATE $table SET $column = (
            SELECT o.$column FROM $table o
            WHERE o.date = $table.date AND o.$column IS NOT NULL AND o.$column != '' ORDER BY o.id DESC LIMIT 1)
          WHERE ($column IS NULL OR $column = '')
            AND date IN (SELECT date FROM $table GROUP BY date HAVING COUNT(*) > 1)
        ''');
      }
      await db.execute('DELETE FROM $table WHERE id NOT IN (SELECT MAX(id) FROM $table GROUP BY date)');
    }
    // The kept row's wake time may have come from another row, so work out
    // the merged days' totals, and the next days', again.
    for (final iso in sleepDays) {
      final day = DateTime.parse(iso);
      for (final d in [day, DateTime(day.year, day.month, day.day + 1)]) {
        final rows = await db.query('sleep_entries', where: 'date = ?', whereArgs: [d.toIso8601String()]);
        if (rows.isEmpty) continue;
        final previous = await db.query(
          'sleep_entries',
          where: 'date = ?',
          whereArgs: [DateTime(d.year, d.month, d.day - 1).toIso8601String()],
        );
        final bed = previous.isEmpty ? null : previous.first['sleepTime'] as String?;
        final wake = rows.first['wakeUpTime'] as String?;
        await db.update(
          'sleep_entries',
          {'totalHours': bed == null || wake == null ? null : sleepDurationHours(DateTime.parse(bed), DateTime.parse(wake))},
          where: 'id = ?',
          whereArgs: [rows.first['id']],
        );
      }
    }
  }

  /// Ensures the default categories (unless [includeDefaults] is false),
  /// plus any category already referenced by a tag, exist in `tag_categories`.
  static Future<void> _seedTagCategories(DatabaseExecutor db, {bool includeDefaults = true}) async {
    final defaults = includeDefaults ? const ['General', 'Health', 'Work', 'Hobby', 'Activity'] : const <String>[];
    final existing = (await db.query('tag_categories', columns: ['name']))
        .map((row) => row['name'] as String)
        .toSet();
    final used = (await db.rawQuery('SELECT DISTINCT category FROM tags ORDER BY category'))
        .map((row) => row['category'] as String);

    var order = existing.length;
    for (final name in {...defaults, ...used}) {
      if (existing.add(name)) {
        await db.insert('tag_categories', {'name': name, 'color': null, 'sort_order': order++});
      }
    }
  }

  /// Returns [map] with its `date` normalized to the start of that day.
  static Map<String, dynamic> _withDay(Map<String, dynamic> map) {
    final date = map['date'];
    if (date is String) {
      map['date'] = dayOf(DateTime.parse(date)).toIso8601String();
    }
    return map;
  }

  static List<String> _dayRangeArgs(DateTime date) {
    final start = dayOf(date);
    final end = DateTime(start.year, start.month, start.day + 1);
    return [start.toIso8601String(), end.toIso8601String()];
  }

  Future<void> _createDB(Database db, int version) async {
    // Sleep entries table
    await db.execute('''
      CREATE TABLE sleep_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date TEXT NOT NULL,
        wakeUpTime TEXT,
        sleepTime TEXT,
        totalHours REAL,
        napHours REAL,
        tags TEXT
      )
    ''');

    // Nap entries table
    await db.execute(_napEntriesSql());

    // Meal entries table
    await db.execute(_mealEntriesSql());

    // Mood entries table
    await db.execute('''
      CREATE TABLE mood_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date TEXT NOT NULL,
        timestamp TEXT NOT NULL,
        moodLevel INTEGER NOT NULL,
        emoji TEXT NOT NULL,
        notes TEXT
      )
    ''');

    // Exercise entries table
    await db.execute('''
      CREATE TABLE exercise_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date TEXT NOT NULL,
        timestamp TEXT NOT NULL,
        type TEXT NOT NULL,
        runType TEXT,
        distance REAL,
        duration INTEGER,
        pace INTEGER,
        intervalDistance INTEGER,
        intervalTime INTEGER,
        restTime INTEGER,
        intervalCount INTEGER,
        exerciseName TEXT,
        equipmentType TEXT,
        reps INTEGER,
        weight REAL,
        sets INTEGER,
        notes TEXT
      )
    ''');

    // Task entries table
    await db.execute('''
      CREATE TABLE task_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date TEXT NOT NULL,
        timestamp TEXT NOT NULL,
        taskType TEXT NOT NULL,
        notes TEXT
      )
    ''');

    // Activity entries table
    await db.execute('''
      CREATE TABLE activity_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        date TEXT NOT NULL,
        timestamp TEXT NOT NULL,
        tagId INTEGER NOT NULL,
        notes TEXT,
        FOREIGN KEY (tagId) REFERENCES tags (id)
      )
    ''');

    // Tags table
    await db.execute('''
      CREATE TABLE tags (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL UNIQUE,
        emoji TEXT NOT NULL,
        category TEXT NOT NULL,
        color TEXT,
        sort_order INTEGER
      )
    ''');

    // Tag categories table
    await db.execute(_tagCategoriesSql());

    // Create default categories with sort order
    await _seedTagCategories(db);

    // Create default tags
    // Using Unicons - storing icon names instead of unicode
    final defaultTags = [
      // Health Issues
      {'name': 'Sore Throat', 'emoji': 'sick', 'category': 'Health'},
      {'name': 'Nausea', 'emoji': 'annoyed', 'category': 'Health'},
      {'name': 'Cough', 'emoji': 'virus_slash', 'category': 'Health'},
      {'name': 'Runny Nose', 'emoji': 'tear', 'category': 'Health'},
      {'name': 'Congestion', 'emoji': 'ban', 'category': 'Health'},
      {'name': 'Neck Pain', 'emoji': 'arrow_up', 'category': 'Health'},
      {'name': 'Rash', 'emoji': 'exclamation_triangle', 'category': 'Health'},
      {'name': 'Back Pain', 'emoji': 'user_arrows', 'category': 'Health'},
      {'name': 'Muscle Ache', 'emoji': 'dumbbell', 'category': 'Health'},
      {'name': 'Headache', 'emoji': 'head_side', 'category': 'Health'},
      {'name': 'Migraine', 'emoji': 'head_side_cough', 'category': 'Health'},
      {'name': 'Gastric Pain', 'emoji': 'hospital', 'category': 'Health'},
      {'name': 'Stomach Ache', 'emoji': 'hospital', 'category': 'Health'},
      {'name': 'Anxiety', 'emoji': 'sad', 'category': 'Health'},
      {'name': 'Drowsiness', 'emoji': 'moon', 'category': 'Health'},
      {'name': 'Constipation', 'emoji': 'ban', 'category': 'Health'},
      {'name': 'Toothache', 'emoji': 'clinic_medical', 'category': 'Health'},
      {'name': 'Fever', 'emoji': 'temperature', 'category': 'Health'},
      {'name': 'Diarrhea', 'emoji': 'hospital', 'category': 'Health'},

      // Work & Study
      {'name': 'Study', 'emoji': 'book', 'category': 'Work'},
      {'name': 'Class', 'emoji': 'graduation_cap', 'category': 'Work'},
      {'name': 'Test', 'emoji': 'file_alt', 'category': 'Work'},
      {'name': 'Work', 'emoji': 'briefcase', 'category': 'Work'},

      // Leisure & Entertainment
      {'name': 'Watch Videos', 'emoji': 'play_circle', 'category': 'Hobby'},
      {'name': 'Video Games', 'emoji': 'game_structure', 'category': 'Hobby'},
      {'name': 'Draw', 'emoji': 'brush_alt', 'category': 'Hobby'},

      // Social & Family
      {'name': 'Social Event', 'emoji': 'glass_martini', 'category': 'Activity'},
      {'name': 'Family Time', 'emoji': 'home', 'category': 'Activity'},
      {'name': 'Family Issues', 'emoji': 'exclamation_triangle', 'category': 'Activity'},

      // Household & Personal Care
      {'name': 'Change Bedsheets', 'emoji': 'bed', 'category': 'General'},
      {'name': 'Haircut', 'emoji': 'scissors', 'category': 'General'},
    ];

    for (final tag in defaultTags) {
      await db.insert('tags', tag);
    }

    await SchemaV13.apply(db);
    await SchemaV14.apply(db);
    await SchemaV15.apply(db);
    await SchemaV16.apply(db);
    await SchemaV17.apply(db);
    await SchemaV19.apply(db);
    await SchemaV20.apply(db);
    await SchemaV21.apply(db);
    await SchemaV22.apply(db);
    await SchemaV23.apply(db);
    await SchemaV24.apply(db);
    await SchemaV25.apply(db);
    await SchemaV26.apply(db);
    await SchemaV27.apply(db);
    await SchemaV28.apply(db);
    await SchemaV29.apply(db);
    await SchemaV30.apply(db);
  }

  // ==================== Sleep Entry CRUD ====================

  Future<int> createSleepEntry(SleepEntry entry) async {
    final db = await database;
    return await db.insert('sleep_entries', _withDay(entry.toMap()));
  }

  Future<SleepEntry?> getSleepEntry(int id) async {
    final db = await database;
    final maps = await db.query(
      'sleep_entries',
      where: 'id = ?',
      whereArgs: [id],
    );

    if (maps.isNotEmpty) {
      return SleepEntry.fromMap(maps.first);
    }
    return null;
  }

  Future<List<SleepEntry>> getSleepEntriesByDate(DateTime date) async {
    final db = await database;
    final startOfDay = DateTime(date.year, date.month, date.day);
    final endOfDay = startOfDay.add(const Duration(days: 1));
    final maps = await db.query(
      'sleep_entries',
      where: 'date >= ? AND date < ?',
      whereArgs: [startOfDay.toIso8601String(), endOfDay.toIso8601String()],
      orderBy: 'wakeUpTime DESC',
    );

    return maps.map((map) => SleepEntry.fromMap(map)).toList();
  }

  Future<List<SleepEntry>> getAllSleepEntries() async {
    final db = await database;
    final maps = await db.query('sleep_entries', orderBy: 'date DESC, id DESC');
    return maps.map((map) => SleepEntry.fromMap(map)).toList();
  }

  Future<SleepEntry?> getSleepEntryByDate(DateTime date) async {
    final db = await database;
    final startOfDay = DateTime(date.year, date.month, date.day);
    final endOfDay = startOfDay.add(const Duration(days: 1));

    final maps = await db.query(
      'sleep_entries',
      where: 'date >= ? AND date < ?',
      whereArgs: [startOfDay.toIso8601String(), endOfDay.toIso8601String()],
      orderBy: 'wakeUpTime DESC',
      limit: 1,
    );

    if (maps.isNotEmpty) {
      return SleepEntry.fromMap(maps.first);
    }
    return null;
  }

  Future<int> upsertSleepEntry(SleepEntry entry) async {
    final db = await database;
    final existing = await getSleepEntryByDate(entry.date);
    if (existing != null) {
      // Update existing entry, preserving the original ID
      return await updateSleepEntry(entry.copyWith(id: existing.id));
    } else {
      // Create new entry
      return await db.insert('sleep_entries', _withDay(entry.toMap()));
    }
  }

  /// Saves the sleep entry for its day and keeps day totals consistent.
  ///
  /// A day's total runs from the previous day's bedtime to that day's wake
  /// time, so saving day N computes N's total and recomputes N+1's.
  /// Returns the saved total for day N, or null if it cannot be computed.
  Future<double?> saveSleepEntry(SleepEntry entry) async {
    final db = await database;
    final day = dayOf(entry.date);
    // One transaction, so day N and N+1 can't end up with mismatched totals.
    return db.transaction((txn) async {
      Future<SleepEntry?> onDay(DateTime d) async {
        final rows = await txn.query('sleep_entries', where: 'date = ?', whereArgs: [d.toIso8601String()], limit: 1);
        return rows.isEmpty ? null : SleepEntry.fromMap(rows.first);
      }

      final previous = await onDay(DateTime(day.year, day.month, day.day - 1));
      final totalHours = previous?.sleepTime != null && entry.wakeUpTime != null
          ? sleepDurationHours(previous!.sleepTime!, entry.wakeUpTime!)
          : null;

      final existing = await onDay(day);
      final map = SleepEntry(
        id: existing?.id ?? entry.id,
        date: day,
        wakeUpTime: entry.wakeUpTime,
        sleepTime: entry.sleepTime,
        totalHours: totalHours,
        napHours: entry.napHours,
        tags: entry.tags,
      ).toMap();
      if (existing == null) {
        map.remove('id');
        await txn.insert('sleep_entries', map);
      } else {
        await txn.update('sleep_entries', map, where: 'id = ?', whereArgs: [existing.id]);
      }

      final next = await onDay(DateTime(day.year, day.month, day.day + 1));
      if (next != null && next.wakeUpTime != null) {
        await txn.update(
          'sleep_entries',
          {'totalHours': entry.sleepTime == null ? null : sleepDurationHours(entry.sleepTime!, next.wakeUpTime!)},
          where: 'id = ?',
          whereArgs: [next.id],
        );
      }
      return totalHours;
    });
  }

  Future<int> updateSleepEntry(SleepEntry entry) async {
    final db = await database;
    return await db.update(
      'sleep_entries',
      _withDay(entry.toMap()),
      where: 'id = ?',
      whereArgs: [entry.id],
    );
  }

  /// Deletes a day's sleep. The next day's total came from this day's
  /// bedtime, so it becomes unknown.
  Future<int> deleteSleepEntry(int id) async {
    final db = await database;
    return db.transaction((txn) async {
      final rows = await txn.query('sleep_entries', columns: ['date'], where: 'id = ?', whereArgs: [id]);
      final deleted = await txn.delete('sleep_entries', where: 'id = ?', whereArgs: [id]);
      if (rows.isNotEmpty) {
        final day = dayOf(DateTime.parse(rows.first['date'] as String));
        await txn.update(
          'sleep_entries',
          {'totalHours': null},
          where: 'date = ?',
          whereArgs: [DateTime(day.year, day.month, day.day + 1).toIso8601String()],
        );
      }
      return deleted;
    });
  }

  // ==================== Nap Entry CRUD ====================

  Future<int> createNapEntry(NapEntry entry) async {
    final db = await database;
    return await db.insert('nap_entries', _withDay(entry.toMap()));
  }

  Future<NapEntry?> getNapEntry(int id) async {
    final db = await database;
    final maps = await db.query(
      'nap_entries',
      where: 'id = ?',
      whereArgs: [id],
    );

    if (maps.isNotEmpty) {
      return NapEntry.fromMap(maps.first);
    }
    return null;
  }

  Future<List<NapEntry>> getNapEntriesByDate(DateTime date) async {
    final db = await database;
    final startOfDay = DateTime(date.year, date.month, date.day);
    final endOfDay = startOfDay.add(const Duration(days: 1));
    final maps = await db.query(
      'nap_entries',
      where: 'date >= ? AND date < ?',
      whereArgs: [startOfDay.toIso8601String(), endOfDay.toIso8601String()],
      orderBy: 'startTime DESC',
    );

    return maps.map((map) => NapEntry.fromMap(map)).toList();
  }

  Future<List<NapEntry>> getAllNapEntries() async {
    final db = await database;
    final maps = await db.query('nap_entries', orderBy: 'date DESC, startTime DESC, id DESC');
    return maps.map((map) => NapEntry.fromMap(map)).toList();
  }

  Future<int> updateNapEntry(NapEntry entry) async {
    final db = await database;
    return await db.update(
      'nap_entries',
      _withDay(entry.toMap()),
      where: 'id = ?',
      whereArgs: [entry.id],
    );
  }

  Future<int> deleteNapEntry(int id) async {
    final db = await database;
    return await db.delete(
      'nap_entries',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ==================== Meal Entry CRUD ====================

  Future<int> createMealEntry(MealEntry entry) async {
    final db = await database;
    return await db.insert('meal_entries', _withDay(entry.toMap()));
  }

  Future<MealEntry?> getMealEntry(int id) async {
    final db = await database;
    final maps = await db.query(
      'meal_entries',
      where: 'id = ?',
      whereArgs: [id],
    );

    if (maps.isNotEmpty) {
      return MealEntry.fromMap(maps.first);
    }
    return null;
  }

  Future<List<MealEntry>> getMealEntriesByDate(DateTime date) async {
    final db = await database;
    final startOfDay = DateTime(date.year, date.month, date.day);
    final endOfDay = startOfDay.add(const Duration(days: 1));
    final maps = await db.query(
      'meal_entries',
      where: 'date >= ? AND date < ?',
      whereArgs: [startOfDay.toIso8601String(), endOfDay.toIso8601String()],
      // In the user's order when they set one, then as added.
      orderBy: 'sort_order IS NULL, sort_order ASC, time ASC, id ASC',
    );

    return maps.map((map) => MealEntry.fromMap(map)).toList();
  }

  Future<List<MealEntry>> getAllMealEntries() async {
    final db = await database;
    final maps = await db.query('meal_entries', orderBy: 'date DESC, time DESC, id DESC');
    return maps.map((map) => MealEntry.fromMap(map)).toList();
  }

  /// Every food entry named one of [names], any case, newest first.
  Future<List<MealEntry>> mealsNamed(Iterable<String> names) async {
    final lower = {for (final n in names) n.toLowerCase()}.toList();
    if (lower.isEmpty) return const [];
    final db = await database;
    final maps = await db.query(
      'meal_entries',
      where: 'LOWER(name) IN (${List.filled(lower.length, '?').join(', ')})',
      whereArgs: lower,
      orderBy: 'date DESC, time DESC, id DESC',
    );
    return maps.map(MealEntry.fromMap).toList();
  }

  /// Puts a day's meals in the order of [mealIds], first at the top.
  Future<void> reorderMeals(List<int> mealIds) async {
    final db = await database;
    await db.transaction((txn) async {
      for (final (i, id) in mealIds.indexed) {
        await txn.update('meal_entries', {'sort_order': i}, where: 'id = ?', whereArgs: [id]);
      }
    });
  }

  /// Saves a changed meal. A food it no longer uses that nothing else
  /// does (a rename) folds into the new one: its name becomes an alias.
  /// Its sides move with it, and are a meal or a snack as it is (a drink
  /// stays a drink).
  Future<int> updateMealEntry(MealEntry entry) async {
    final db = await database;
    return db.transaction((txn) async {
      final before = await txn.query('meal_entries', columns: ['food_item_id'], where: 'id = ?', whereArgs: [entry.id]);
      final map = _withDay(entry.toMap());
      final count = await txn.update('meal_entries', map, where: 'id = ?', whereArgs: [entry.id]);
      await txn.update(
        'meal_entries',
        {for (final c in ['date', 'time', 'time_known']) c: map[c]},
        where: 'side_of = ?',
        whereArgs: [entry.id],
      );
      // A drink with a meal stays a drink; other sides are what the meal is.
      await txn.update('meal_entries', {'kind': map['kind']}, where: "side_of = ? AND kind != 'drink'", whereArgs: [entry.id]);
      final old = before.isEmpty ? null : before.first['food_item_id'] as int?;
      await _dropUnused(txn, 'food_items', 'meal_entries', 'food_item_id', old, into: entry.foodItemId);
      return count;
    });
  }

  /// Flags a food entry for tidying up, with what's off; null clears it.
  Future<void> setMealFlag(int id, String? flag) async {
    final db = await database;
    await db.update('meal_entries', {'flag': flag}, where: 'id = ?', whereArgs: [id]);
  }

  /// Every flagged food entry, oldest first.
  Future<List<MealEntry>> flaggedMeals() async {
    final db = await database;
    final rows = await db.query('meal_entries', where: 'flag IS NOT NULL', orderBy: 'date, time, id');
    return rows.map(MealEntry.fromMap).toList();
  }

  /// Deletes a meal with its sides, and their foods if nothing else uses
  /// them.
  Future<int> deleteMealEntry(int id) async {
    final db = await database;
    return db.transaction((txn) async {
      final before = await txn.query('meal_entries', columns: ['food_item_id'], where: 'id = ? OR side_of = ?', whereArgs: [id, id]);
      final count = await txn.delete('meal_entries', where: 'id = ? OR side_of = ?', whereArgs: [id, id]);
      for (final food in {for (final r in before) r['food_item_id'] as int?}) {
        await _dropUnused(txn, 'food_items', 'meal_entries', 'food_item_id', food);
      }
      return count;
    });
  }

  // ==================== Tag CRUD ====================

  Future<int> createTag(Tag tag) async {
    final db = await database;
    return await db.insert('tags', tag.toMap());
  }

  Future<Tag?> getTag(int id) async {
    final db = await database;
    final maps = await db.query(
      'tags',
      where: 'id = ?',
      whereArgs: [id],
    );

    if (maps.isNotEmpty) {
      return Tag.fromMap(maps.first);
    }
    return null;
  }

  Future<List<Tag>> getAllTags() async {
    final db = await database;
    final maps = await db.query('tags', orderBy: 'category, sort_order ASC, name ASC');
    return maps.map((map) => Tag.fromMap(map)).toList();
  }

  Future<List<Tag>> getTagsByCategory(String category) async {
    final db = await database;
    final maps = await db.query(
      'tags',
      where: 'category = ?',
      whereArgs: [category],
      orderBy: 'sort_order ASC, name ASC',
    );
    return maps.map((map) => Tag.fromMap(map)).toList();
  }

  Future<int> updateTag(Tag tag) async {
    final db = await database;
    return await db.update(
      'tags',
      tag.toMap(),
      where: 'id = ?',
      whereArgs: [tag.id],
    );
  }

  Future<void> updateTagOrders(String category, List<int> orderedTagIds) async {
    final db = await database;
    await db.transaction((txn) async {
      for (int i = 0; i < orderedTagIds.length; i++) {
        await txn.update(
          'tags',
          {'sort_order': i, 'category': category},
          where: 'id = ?',
          whereArgs: [orderedTagIds[i]],
        );
      }
    });
  }

  Future<int> getActivityCountForTag(int tagId) async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM activity_entries WHERE tagId = ?',
      [tagId],
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }

  /// The first day anything was logged, or null for an empty database.
  Future<DateTime?> firstLoggedDay() async {
    final db = await database;
    final row = (await db.rawQuery('''
      SELECT MIN(d) AS first FROM (
        SELECT MIN(date) AS d FROM sleep_entries UNION ALL SELECT MIN(date) FROM nap_entries
        UNION ALL SELECT MIN(date) FROM meal_entries UNION ALL SELECT MIN(date) FROM mood_entries
        UNION ALL SELECT MIN(date) FROM exercise_entries UNION ALL SELECT MIN(date) FROM task_entries
        UNION ALL SELECT MIN(date) FROM activity_entries UNION ALL SELECT MIN(date) FROM journal_entries
        UNION ALL SELECT MIN(date) FROM health_metrics UNION ALL SELECT MIN(start) FROM health_workouts
      )
    ''')).first;
    return row['first'] == null ? null : dayOf(DateTime.parse(row['first'] as String));
  }

  /// How often each tag is used, by tag id: activity entries plus moments.
  Future<Map<int, int>> getTagUseCounts() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT tag_id, COUNT(*) AS n FROM (
        SELECT tagId AS tag_id FROM activity_entries
        UNION ALL SELECT tag_id FROM journal_entry_tags
      ) GROUP BY tag_id
    ''');
    return {for (final r in rows) r['tag_id'] as int: r['n'] as int};
  }

  /// Moves tags [tagIds] into the group [group], creating it if needed,
  /// and removes groups no tag uses any more.
  Future<void> moveTagsToGroup(List<int> tagIds, String group) async {
    final db = await database;
    await db.transaction((txn) async {
      for (final id in tagIds) {
        await txn.update('tags', {'category': group}, where: 'id = ?', whereArgs: [id]);
      }
      final order = Sqflite.firstIntValue(await txn.rawQuery('SELECT COALESCE(MAX(sort_order) + 1, 0) FROM tag_categories'));
      await txn.rawInsert('INSERT OR IGNORE INTO tag_categories (name, sort_order) VALUES (?, ?)', [group, order]);
      await txn.delete('tag_categories', where: 'name NOT IN (SELECT category FROM tags)');
    });
  }

  /// The group tags go to when theirs is deleted.
  static const defaultGroup = 'General';

  /// Deletes group [group] for [kind]'s tags: they move to [defaultGroup].
  /// The group's other kinds keep it. Returns how many tags moved.
  Future<int> deleteGroup(String group, String kind) async {
    final db = await database;
    final ids = [
      for (final r in await db.query('tags', columns: ['id'], where: 'category = ? AND kind = ?', whereArgs: [group, kind])) r['id'] as int,
    ];
    if (group != defaultGroup) await moveTagsToGroup(ids, defaultGroup);
    return ids.length;
  }

  /// Moves [group] one place earlier ([step] -1) or later (+1) among
  /// [shown], the groups in the order a kind shows them. Groups are
  /// ordered once for all kinds, so the two swap places in that order.
  Future<void> moveGroup(String group, int step, List<String> shown) async {
    final at = shown.indexOf(group);
    final to = at + step;
    if (at < 0 || to < 0 || to >= shown.length) return;
    final other = shown[to];
    // Every group shown has an order row to swap (older data may lack one).
    final db = await database;
    for (final name in shown) {
      final order = Sqflite.firstIntValue(await db.rawQuery('SELECT COALESCE(MAX(sort_order) + 1, 0) FROM tag_categories'));
      await db.rawInsert('INSERT OR IGNORE INTO tag_categories (name, sort_order) VALUES (?, ?)', [name, order]);
    }
    final all = await getAllTagCategories();
    final names = [for (final c in all) c.name];
    final i = names.indexOf(group), j = names.indexOf(other);
    if (i < 0 || j < 0) return;
    final ordered = [...all]
      ..[i] = all[j]
      ..[j] = all[i];
    await updateTagCategoryOrders([for (final c in ordered) c.id!]);
  }

  /// Merges tag [fromId] into [intoId]: its activity entries and moment
  /// links move over (a day or moment that already has both keeps one,
  /// with both notes), then [fromId] is deleted.
  Future<void> mergeTags(int fromId, int intoId) async {
    if (fromId == intoId) return;
    final db = await database;
    await db.transaction((txn) async {
      final both = await txn.rawQuery('''
        SELECT f.id AS from_id, f.notes AS from_notes, i.id AS into_id, i.notes AS into_notes
        FROM activity_entries f JOIN activity_entries i ON i.date = f.date AND i.tagId = ?
        WHERE f.tagId = ?
      ''', [intoId, fromId]);
      for (final r in both) {
        final notes = [r['into_notes'], r['from_notes']].whereType<String>().where((n) => n.trim().isNotEmpty);
        if (r['from_notes'] case final String n when n.trim().isNotEmpty) {
          await txn.update('activity_entries', {'notes': notes.toSet().join('; ')}, where: 'id = ?', whereArgs: [r['into_id']]);
        }
        await txn.delete('activity_entries', where: 'id = ?', whereArgs: [r['from_id']]);
      }
      await txn.update('activity_entries', {'tagId': intoId}, where: 'tagId = ?', whereArgs: [fromId]);
      await txn.rawInsert(
        'INSERT OR IGNORE INTO journal_entry_tags (entry_id, tag_id) SELECT entry_id, ? FROM journal_entry_tags WHERE tag_id = ?',
        [intoId, fromId],
      );
      await txn.delete('journal_entry_tags', where: 'tag_id = ?', whereArgs: [fromId]);
      await txn.delete('tags', where: 'id = ?', whereArgs: [fromId]);
    });
  }

  /// Deletes a tag with its activity entries and its links to moments
  /// (foreign keys aren't enforced, so nothing cascades on its own).
  Future<int> deleteTag(int id) async {
    final db = await database;
    return db.transaction((txn) async {
      await txn.delete('activity_entries', where: 'tagId = ?', whereArgs: [id]);
      await txn.delete('journal_entry_tags', where: 'tag_id = ?', whereArgs: [id]);
      return txn.delete('tags', where: 'id = ?', whereArgs: [id]);
    });
  }

  // ==================== Mood Entry CRUD ====================

  Future<int> createMoodEntry(MoodEntry entry) async {
    final db = await database;
    return await db.insert('mood_entries', _withDay(entry.toMap()));
  }

  Future<int> upsertMoodEntry(MoodEntry entry) async {
    final db = await database;
    final existing = await getMoodEntryByDate(entry.date);
    if (existing != null) {
      // Preserve the original ID when updating
      return await updateMoodEntry(entry.copyWith(id: existing.id));
    } else {
      return await db.insert('mood_entries', _withDay(entry.toMap()));
    }
  }

  Future<MoodEntry?> getMoodEntryByDate(DateTime date) async {
    final db = await database;
    final startOfDay = DateTime(date.year, date.month, date.day);
    final endOfDay = startOfDay.add(const Duration(days: 1));

    final maps = await db.query(
      'mood_entries',
      where: 'date >= ? AND date < ?',
      whereArgs: [startOfDay.toIso8601String(), endOfDay.toIso8601String()],
      orderBy: 'timestamp DESC',
      limit: 1,
    );

    if (maps.isNotEmpty) {
      return MoodEntry.fromMap(maps.first);
    }
    return null;
  }

  Future<List<MoodEntry>> getMoodEntriesByDateRange(DateTime start, DateTime end) async {
    final db = await database;
    final maps = await db.query(
      'mood_entries',
      where: 'date >= ? AND date < ?',
      whereArgs: [start.toIso8601String(), end.toIso8601String()],
      orderBy: 'timestamp DESC',
    );
    return maps.map((map) => MoodEntry.fromMap(map)).toList();
  }

  Future<int> updateMoodEntry(MoodEntry entry) async {
    final db = await database;
    return await db.update(
      'mood_entries',
      _withDay(entry.toMap()),
      where: 'id = ?',
      whereArgs: [entry.id],
    );
  }

  Future<int> deleteMoodEntry(int id) async {
    final db = await database;
    return await db.delete(
      'mood_entries',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ==================== Tag Category CRUD ====================

  Future<int> createTagCategory(TagCategory category) async {
    final db = await database;
    return await db.insert('tag_categories', category.toMap());
  }

  Future<List<TagCategory>> getAllTagCategories() async {
    final db = await database;
    final maps = await db.query('tag_categories', orderBy: 'sort_order, name');
    return maps.map((map) => TagCategory.fromMap(map)).toList();
  }

  /// Updates a category. Tags reference categories by name, so a rename is
  /// applied to its tags in the same transaction.
  Future<int> updateTagCategory(TagCategory category) async {
    final db = await database;
    return await db.transaction((txn) async {
      final previous = await txn.query(
        'tag_categories',
        columns: ['name'],
        where: 'id = ?',
        whereArgs: [category.id],
      );
      final count = await txn.update(
        'tag_categories',
        category.toMap(),
        where: 'id = ?',
        whereArgs: [category.id],
      );
      if (previous.isNotEmpty) {
        final oldName = previous.first['name'] as String;
        if (oldName != category.name) {
          await txn.update(
            'tags',
            {'category': category.name},
            where: 'category = ?',
            whereArgs: [oldName],
          );
        }
      }
      return count;
    });
  }

  Future<int> deleteTagCategory(int id) async {
    final db = await database;
    return await db.delete(
      'tag_categories',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> updateTagCategoryOrders(List<int> orderedCategoryIds) async {
    final db = await database;
    await db.transaction((txn) async {
      for (int i = 0; i < orderedCategoryIds.length; i++) {
        await txn.update(
          'tag_categories',
          {'sort_order': i},
          where: 'id = ?',
          whereArgs: [orderedCategoryIds[i]],
        );
      }
    });
  }

  // ==================== Exercise Entry CRUD ====================

  Future<int> createExerciseEntry(ExerciseEntry entry) async {
    final db = await database;
    return await db.insert('exercise_entries', _withDay(entry.toMap()));
  }

  Future<List<ExerciseEntry>> getExerciseEntriesByDate(DateTime date) async {
    final db = await database;
    final maps = await db.query(
      'exercise_entries',
      where: 'date >= ? AND date < ?',
      whereArgs: _dayRangeArgs(date),
      orderBy: 'timestamp DESC',
    );
    return maps.map((map) => ExerciseEntry.fromMap(map)).toList();
  }

  /// Saves a changed exercise; an exercise item it no longer uses that
  /// nothing else does folds into the new one, as for foods.
  Future<int> updateExerciseEntry(ExerciseEntry entry) async {
    final db = await database;
    return db.transaction((txn) async {
      final before = await txn.query('exercise_entries', columns: ['exercise_item_id'], where: 'id = ?', whereArgs: [entry.id]);
      final count = await txn.update('exercise_entries', _withDay(entry.toMap()), where: 'id = ?', whereArgs: [entry.id]);
      final old = before.isEmpty ? null : before.first['exercise_item_id'] as int?;
      await _dropUnused(txn, 'exercise_items', 'exercise_entries', 'exercise_item_id', old, into: entry.exerciseItemId);
      return count;
    });
  }

  /// Deletes an exercise entry, and its exercise item if nothing else
  /// uses it.
  Future<int> deleteExerciseEntry(int id) async {
    final db = await database;
    return db.transaction((txn) async {
      final before = await txn.query('exercise_entries', columns: ['exercise_item_id'], where: 'id = ?', whereArgs: [id]);
      final count = await txn.delete('exercise_entries', where: 'id = ?', whereArgs: [id]);
      await _dropUnused(txn, 'exercise_items', 'exercise_entries', 'exercise_item_id', before.isEmpty ? null : before.first['exercise_item_id'] as int?);
      return count;
    });
  }

  /// Removes catalog item [id] from [items] when no row of [entries] uses
  /// it any more. With [into] (the item an entry moved to), its name and
  /// aliases become aliases of that item, and what it knew that the new one
  /// doesn't (calories, health tags) carries over: a renamed food keeps its
  /// old spelling as "Did you mean".
  static Future<void> _dropUnused(DatabaseExecutor txn, String items, String entries, String column, int? id, {int? into}) async {
    if (id == null || id == into) return;
    final used = Sqflite.firstIntValue(await txn.rawQuery('SELECT COUNT(*) FROM $entries WHERE $column = ?', [id]))!;
    if (used > 0) return;
    final rows = await txn.query(items, where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return;
    final old = rows.first;
    if (into != null) {
      final target = await txn.query(items, where: 'id = ?', whereArgs: [into]);
      if (target.isNotEmpty) {
        final t = target.first;
        final aliases = <String>{
          ...(jsonDecode(t['aliases'] as String? ?? '[]') as List).cast<String>(),
          ...(jsonDecode(old['aliases'] as String? ?? '[]') as List).cast<String>(),
          old['name'] as String,
        }..removeWhere((a) => a.toLowerCase() == (t['name'] as String).toLowerCase());
        final update = <String, Object?>{'aliases': jsonEncode(aliases.toList()..sort())};
        for (final field in ['kcal', 'kcal_source', 'health_tags']) {
          if (old.containsKey(field) && t[field] == null && old[field] != null) update[field] = old[field];
        }
        await txn.update(items, update, where: 'id = ?', whereArgs: [into]);
      }
    }
    await txn.delete(items, where: 'id = ?', whereArgs: [id]);
  }

  // ==================== Task Entry CRUD ====================

  Future<int> createTaskEntry(TaskEntry entry) async {
    final db = await database;
    return await db.insert('task_entries', _withDay(entry.toMap()));
  }

  Future<List<TaskEntry>> getTaskEntriesByDate(DateTime date) async {
    final db = await database;
    final maps = await db.query(
      'task_entries',
      where: 'date >= ? AND date < ?',
      whereArgs: _dayRangeArgs(date),
      orderBy: 'timestamp DESC',
    );
    return maps.map((map) => TaskEntry.fromMap(map)).toList();
  }

  Future<int> deleteTaskEntry(int id) async {
    final db = await database;
    return await db.delete(
      'task_entries',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ==================== Activity Entry CRUD ====================

  Future<int> createActivityEntry(ActivityEntry entry) async {
    final db = await database;
    return await db.insert('activity_entries', _withDay(entry.toMap()));
  }

  Future<List<ActivityEntry>> getActivityEntriesByDate(DateTime date) async {
    final db = await database;
    final maps = await db.query(
      'activity_entries',
      where: 'date >= ? AND date < ?',
      whereArgs: _dayRangeArgs(date),
      orderBy: 'timestamp DESC',
    );
    return maps.map((map) => ActivityEntry.fromMap(map)).toList();
  }

  Future<int> deleteActivityEntry(int id) async {
    final db = await database;
    return await db.delete(
      'activity_entries',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  // ==================== Date Range Queries (for Metrics) ====================

  Future<List<SleepEntry>> getSleepEntriesInRange(DateTime start, DateTime end) async {
    final db = await database;
    final startOfDay = DateTime(start.year, start.month, start.day);
    final endOfDay = DateTime(end.year, end.month, end.day).add(const Duration(days: 1));
    final maps = await db.query(
      'sleep_entries',
      where: 'date >= ? AND date < ?',
      whereArgs: [startOfDay.toIso8601String(), endOfDay.toIso8601String()],
      orderBy: 'date ASC',
    );
    return maps.map((map) => SleepEntry.fromMap(map)).toList();
  }

  Future<List<MoodEntry>> getMoodEntriesInRange(DateTime start, DateTime end) async {
    final db = await database;
    final startOfDay = DateTime(start.year, start.month, start.day);
    final endOfDay = DateTime(end.year, end.month, end.day).add(const Duration(days: 1));
    final maps = await db.query(
      'mood_entries',
      where: 'date >= ? AND date < ?',
      whereArgs: [startOfDay.toIso8601String(), endOfDay.toIso8601String()],
      orderBy: 'date ASC',
    );
    return maps.map((map) => MoodEntry.fromMap(map)).toList();
  }

  Future<List<ExerciseEntry>> getExerciseEntriesInRange(DateTime start, DateTime end) async {
    final db = await database;
    final startOfDay = DateTime(start.year, start.month, start.day);
    final endOfDay = DateTime(end.year, end.month, end.day).add(const Duration(days: 1));
    final maps = await db.query(
      'exercise_entries',
      where: 'date >= ? AND date < ?',
      whereArgs: [startOfDay.toIso8601String(), endOfDay.toIso8601String()],
      orderBy: 'date ASC',
    );
    return maps.map((map) => ExerciseEntry.fromMap(map)).toList();
  }

  Future<List<ActivityEntry>> getActivityEntriesInRange(DateTime start, DateTime end) async {
    final db = await database;
    final startOfDay = DateTime(start.year, start.month, start.day);
    final endOfDay = DateTime(end.year, end.month, end.day).add(const Duration(days: 1));
    final maps = await db.query(
      'activity_entries',
      where: 'date >= ? AND date < ?',
      whereArgs: [startOfDay.toIso8601String(), endOfDay.toIso8601String()],
      orderBy: 'date ASC',
    );
    return maps.map((map) => ActivityEntry.fromMap(map)).toList();
  }

  Future<List<MealEntry>> getMealEntriesInRange(DateTime start, DateTime end) async {
    final db = await database;
    final startOfDay = DateTime(start.year, start.month, start.day);
    final endOfDay = DateTime(end.year, end.month, end.day).add(const Duration(days: 1));
    final maps = await db.query(
      'meal_entries',
      where: 'date >= ? AND date < ?',
      whereArgs: [startOfDay.toIso8601String(), endOfDay.toIso8601String()],
      orderBy: 'date ASC',
    );
    return maps.map((map) => MealEntry.fromMap(map)).toList();
  }

  // ==================== Full-table Queries (for Export) ====================

  Future<List<MoodEntry>> getAllMoodEntries() async {
    final db = await database;
    final maps = await db.query('mood_entries', orderBy: 'date ASC, id ASC');
    return maps.map((map) => MoodEntry.fromMap(map)).toList();
  }

  Future<List<ExerciseEntry>> getAllExerciseEntries() async {
    final db = await database;
    final maps = await db.query('exercise_entries', orderBy: 'date ASC, timestamp ASC');
    return maps.map((map) => ExerciseEntry.fromMap(map)).toList();
  }

  Future<List<TaskEntry>> getAllTaskEntries() async {
    final db = await database;
    final maps = await db.query('task_entries', orderBy: 'date ASC, timestamp ASC');
    return maps.map((map) => TaskEntry.fromMap(map)).toList();
  }

  Future<List<ActivityEntry>> getAllActivityEntries() async {
    final db = await database;
    final maps = await db.query('activity_entries', orderBy: 'date ASC, timestamp ASC');
    return maps.map((map) => ActivityEntry.fromMap(map)).toList();
  }

  /// Whether [table] has a row whose columns equal [values].
  /// Used by import to skip rows that already exist.
  Future<bool> rowExists(String table, Map<String, Object?> values) async {
    final db = await database;
    final where = values.keys.map((k) => values[k] == null ? '$k IS NULL' : '$k = ?').join(' AND ');
    final args = values.values.where((v) => v != null).toList();
    final result = await db.query(table, columns: ['id'], where: where, whereArgs: args, limit: 1);
    return result.isNotEmpty;
  }

  /// Checks that the file at [path] is a DailyRhythm database this version
  /// of the app can open. Returns a reason it cannot be restored, or null.
  static Future<String?> checkRestorable(String path) async {
    Database? db;
    try {
      db = await openDatabase(path, readOnly: true, singleInstance: false);
      final version = await db.getVersion();
      if (version > schemaVersion) {
        return 'This backup was made by a newer version of DailyRhythm. Update the app first.';
      }
      final tables = (await db.rawQuery("SELECT name FROM sqlite_master WHERE type = 'table'"))
          .map((row) => row['name'])
          .toSet();
      // Version 1's tables, plus moods from version 2 on: opening a
      // backup only creates that table when upgrading from version 1.
      final required = ['sleep_entries', 'meal_entries', 'tags', if (version >= 2) 'mood_entries'];
      if (version < 1 || !required.every(tables.contains)) {
        return 'This file is not a DailyRhythm backup.';
      }
      return null;
    } catch (_) {
      return 'The backup file is damaged or not a database.';
    } finally {
      await db?.close();
    }
  }

  // ==================== Utility ====================

  /// Writes a consistent copy of the database to [path] without closing it.
  Future<void> snapshotTo(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
    final db = await database;
    try {
      await db.execute('VACUUM INTO ?', [path]);
    } on DatabaseException {
      // SQLite before 3.27 (Android 9 and 10).
      if (await file.exists()) await file.delete();
      await snapshotByCopying(db, path);
    }
  }

  /// Builds a copy in [path] table by table through ATTACH, inside one
  /// transaction. Copying the file instead could miss writes still in the
  /// write-ahead log.
  @visibleForTesting
  static Future<void> snapshotByCopying(Database db, String path) async {
    await db.execute('ATTACH DATABASE ? AS snap', [path]);
    try {
      await db.transaction((txn) async {
        final objects = await txn.rawQuery(
          "SELECT type, name, sql FROM main.sqlite_master WHERE sql IS NOT NULL AND name NOT LIKE 'sqlite_%' "
          "AND type IN ('table', 'index') ORDER BY type = 'index'",
        );
        for (final o in objects) {
          final sql = o['sql'] as String;
          if (o['type'] == 'table') {
            await txn.execute(sql.replaceFirst(RegExp(r'^CREATE TABLE\s+(IF NOT EXISTS\s+)?', caseSensitive: false), 'CREATE TABLE snap.'));
            await txn.execute('INSERT INTO snap."${o['name']}" SELECT * FROM main."${o['name']}"');
          } else {
            await txn.execute(
              sql.replaceFirstMapped(
                RegExp(r'^CREATE\s+(UNIQUE\s+)?INDEX\s+(IF NOT EXISTS\s+)?', caseSensitive: false),
                (m) => 'CREATE ${m[1] ?? ''}INDEX snap.',
              ),
            );
          }
        }
        final version = (await txn.rawQuery('PRAGMA main.user_version')).first.values.first as int;
        await txn.execute('PRAGMA snap.user_version = $version');
      });
    } finally {
      await db.execute('DETACH DATABASE snap');
    }
  }

  Future<void> close() async {
    if (_database != null) {
      await _database!.close();
      _database = null;
    }
  }
}
