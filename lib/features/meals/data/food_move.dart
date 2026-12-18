import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../../../shared/services/database/database_service.dart';
import '../domain/drinks.dart';
import '../domain/plate.dart';
import 'models/meal_entry.dart';

/// A line that came in its meal's price, going onto that meal's plate.
typedef ToPlate = ({MealEntry line, MealEntry meal, double? kcal, bool doubled});

/// A food whose being a drink is decided by the move.
typedef DrinkCall = ({int id, String name, bool drink, bool alcohol, int changed});

/// What moving to the new food model would do (see
/// docs/adr/0001-what-a-food-entry-is.rst). Nothing has changed yet.
class FoodMovePlan {
  FoodMovePlan({required this.toPlate, required this.bought, required this.orphans, required this.drinks, required this.kept});

  /// Lines with no price of their own, under a meal: onto its plate. A
  /// [ToPlate.doubled] one is already on the plate (the food comes with
  /// it), so it goes, and was counted twice before.
  final List<ToPlate> toPlate;

  /// Lines with a price, under a meal: they stay, bought with it.
  final int bought;

  /// Lines under a meal that's gone: they start their own sitting.
  final List<MealEntry> orphans;

  /// Foods not yet decided: a drink or not, and how many entries change.
  final List<DrinkCall> drinks;

  /// Lines with no price that stay lines, as they have a note or a flag
  /// that a plate can't keep.
  final List<MealEntry> kept;

  /// Each day whose calories go down, and by how much: what was counted
  /// twice.
  Map<DateTime, double> get lower {
    final days = <DateTime, double>{};
    for (final t in toPlate) {
      if (!t.doubled || t.kcal == null) continue;
      final day = DateTime(t.line.date.year, t.line.date.month, t.line.date.day);
      days[day] = (days[day] ?? 0) + t.kcal!;
    }
    return days;
  }

  bool get nothing => toPlate.isEmpty && orphans.isEmpty && drinks.isEmpty;
}

/// Moves food entries to the new model, once the user has seen what it
/// will do: a backup first, one transaction, and a check that every day's
/// money and calories are as before (but for what was counted twice).
class FoodMove {
  FoodMove(this._db);

  final DatabaseService _db;

  /// Set once the move is done; Tidy up stops offering it.
  static const doneKey = 'food_model_moved_v1';

  /// The copy saved before moving, to undo it with a restore.
  static Future<File> backupFile() async => File(p.join(p.dirname(await DatabaseService.databaseFilePath()), 'dailyrhythm_before_food_move.db'));

  static Future<bool> done() async => (await SharedPreferences.getInstance()).getBool(doneKey) ?? false;

  /// After an undo: offered again.
  static Future<void> forget() async => (await SharedPreferences.getInstance()).remove(doneKey);

  Future<FoodMovePlan> preview() async => _plan(await _db.database);

  Future<FoodMovePlan> _plan(DatabaseExecutor db) async {
    final meals = [for (final r in await db.query('meal_entries', orderBy: 'date, time, id')) MealEntry.fromMap(r)];
    final byId = {for (final m in meals) m.id: m};
    final foods = await db.query('food_items', columns: ['id', 'name', 'kcal', 'comes_with', 'is_drink']);
    final kcal = {
      for (final f in foods)
        if (f['kcal'] case final num k) f['id'] as int: k.toDouble(),
    };
    final comesWith = {for (final f in foods) f['id'] as int: Plate.decodeSides(f['comes_with']).map((s) => s.toLowerCase()).toSet()};

    final toPlate = <ToPlate>[];
    final orphans = <MealEntry>[];
    final kept = <MealEntry>[];
    var bought = 0;
    for (final m in meals) {
      if (m.sideOf == null) continue;
      final meal = byId[m.sideOf];
      if (meal == null || meal.sideOf != null) {
        orphans.add(m);
      } else if (m.price != null) {
        bought++;
      } else if (m.notes != null || m.flagged) {
        kept.add(m);
      } else {
        final doubled = comesWith[meal.foodItemId]?.contains(m.name.toLowerCase()) ?? false;
        toPlate.add((line: m, meal: meal, kcal: m.caloriesWith(kcal), doubled: doubled));
      }
    }

    // A food is a drink when most of its entries were, or its name says so.
    final drinks = <DrinkCall>[];
    final undecided = [
      for (final f in foods)
        if (f['is_drink'] == null) f,
    ];
    final entriesOf = <int, List<MealEntry>>{};
    for (final m in meals) {
      if (m.foodItemId case final id?) (entriesOf[id] ??= []).add(m);
    }
    final gone = {for (final t in toPlate) t.line.id};
    for (final f in undecided) {
      final id = f['id'] as int;
      final name = f['name'] as String;
      final entries = [
        for (final m in entriesOf[id] ?? const <MealEntry>[])
          if (!gone.contains(m.id)) m,
      ];
      final asDrink = entries.where((m) => m.isDrink).length;
      final drink = asDrink * 2 > entries.length || Drinks.isDrink(name);
      final alcohol = drink && (entries.any((m) => m.alcohol) || Drinks.isAlcohol(name));
      final changed = entries.where((m) => m.isDrink != drink).length;
      drinks.add((id: id, name: name, drink: drink, alcohol: alcohol, changed: changed));
    }
    return FoodMovePlan(toPlate: toPlate, bought: bought, orphans: orphans, drinks: drinks, kept: kept);
  }

  /// Each day's money and calories.
  static Future<Map<DateTime, (double, double)>> _totals(DatabaseExecutor db) async {
    final foods = await db.query('food_items', columns: ['id', 'kcal'], where: 'kcal IS NOT NULL');
    final kcal = {for (final f in foods) f['id'] as int: (f['kcal'] as num).toDouble()};
    final days = <DateTime, (double, double)>{};
    for (final r in await db.query('meal_entries')) {
      final m = MealEntry.fromMap(r);
      final day = DateTime(m.date.year, m.date.month, m.date.day);
      final (money, cal) = days[day] ?? (0.0, 0.0);
      days[day] = (money + (m.price ?? 0), cal + (m.caloriesWith(kcal) ?? 0));
    }
    return days;
  }

  /// Backs up, moves, and checks. Returns what's wrong, or null when done.
  Future<String?> run() async {
    final db = await _db.database;
    final backup = await backupFile();
    if (await backup.exists()) await backup.delete();
    await db.execute('VACUUM INTO ?', [backup.path]);

    String? problem;
    try {
      await db.transaction((txn) async {
        final before = await _totals(txn);
        final plan = await _plan(txn);

        // Onto the plate: each meal gains what came in its price.
        final adds = <int, List<PlateChange>>{};
        for (final t in plan.toPlate) {
          if (!t.doubled) (adds[t.meal.id!] ??= []).add(PlateChange.added(t.line.name, count: t.line.quantity, kcal: t.kcal));
          await txn.delete('meal_entries', where: 'id = ?', whereArgs: [t.line.id]);
        }
        for (final MapEntry(key: id, value: added) in adds.entries) {
          final meal = MealEntry.fromMap((await txn.query('meal_entries', where: 'id = ?', whereArgs: [id])).single);
          await txn.update(
            'meal_entries',
            {
              'changes': Plate.encodeChanges([...meal.changes, ...added], meal.mods),
            },
            where: 'id = ?',
            whereArgs: [id],
          );
        }
        for (final m in plan.orphans) {
          await txn.update('meal_entries', {'side_of': null}, where: 'id = ?', whereArgs: [m.id]);
        }
        for (final d in plan.drinks) {
          await applyDrink(txn, d.id, drink: d.drink, alcohol: d.alcohol);
        }

        // Money the same every day; calories too, but for what was
        // counted twice.
        final after = await _totals(txn);
        final lower = plan.lower;
        for (final day in {...before.keys, ...after.keys}) {
          final (m0, k0) = before[day] ?? (0.0, 0.0);
          final (m1, k1) = after[day] ?? (0.0, 0.0);
          final expected = k0 - (lower[day] ?? 0);
          if ((m0 - m1).abs() > 0.005 || (expected - k1).abs() > 0.5) {
            final d = '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';
            throw _Mismatch('$d would change: \$${m0.toStringAsFixed(2)} → \$${m1.toStringAsFixed(2)}, ${k0.round()} → ${k1.round()} kcal');
          }
        }
      });
    } on _Mismatch catch (e) {
      problem = 'Nothing was changed. ${e.message}';
    }
    if (problem == null) await (await SharedPreferences.getInstance()).setBool(doneKey, true);
    return problem;
  }

  /// Makes food [foodId] a drink or not, and its entries with it (see
  /// `CatalogRepository.setDrink`).
  static Future<void> applyDrink(DatabaseExecutor txn, int foodId, {required bool drink, bool alcohol = false}) async {
    await txn.update('food_items', {'is_drink': drink ? 1 : 0, 'alcohol': drink && alcohol ? 1 : 0}, where: 'id = ?', whereArgs: [foodId]);
    if (drink) {
      await txn.update('meal_entries', {'kind': MealKind.drink, 'alcohol': alcohol ? 1 : 0}, where: 'food_item_id = ?', whereArgs: [foodId]);
      return;
    }
    await txn.rawUpdate(
      '''
      UPDATE meal_entries SET alcohol = 0, kind = COALESCE(
        (SELECT m.kind FROM meal_entries m WHERE m.id = meal_entries.side_of AND m.kind != 'drink'),
        CASE WHEN side_of IS NULL THEN 'snack' ELSE 'meal' END)
      WHERE food_item_id = ? AND kind = 'drink'
    ''',
      [foodId],
    );
  }
}

class _Mismatch implements Exception {
  _Mismatch(this.message);
  final String message;
}
