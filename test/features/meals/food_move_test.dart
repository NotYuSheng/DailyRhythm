import 'package:daily_rhythm/features/meals/data/food_move.dart';
import 'package:daily_rhythm/features/meals/data/models/food_item.dart';
import 'package:daily_rhythm/features/meals/data/models/meal_entry.dart';
import 'package:daily_rhythm/features/meals/domain/sitting.dart';
import 'package:daily_rhythm/shared/services/database/database_service.dart';
import 'package:daily_rhythm/shared/services/database/repositories/catalog_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/test_database.dart';

void main() {
  late DatabaseService db;
  final day = DateTime(2026, 10, 14);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await openTestDatabase();
  });
  tearDown(closeTestDatabase);

  Future<int> food(String name, {double? kcal, List<String> comesWith = const []}) async {
    final id = await CatalogRepository(db).saveFood(FoodItem(name: name, kcal: kcal));
    if (comesWith.isNotEmpty) await CatalogRepository(db).setComesWith(id, comesWith);
    return id;
  }

  Future<int> line(String name, int foodId, {int hour = 12, double? price, int? sideOf, String kind = MealKind.meal, String? notes}) => db.createMealEntry(
    MealEntry(date: day, time: DateTime(2026, 10, 14, hour), name: name, foodItemId: foodId, price: price, sideOf: sideOf, kind: kind, notes: notes),
  );

  test('the move: priceless lines onto the plate, priced ones stay, doubles go, drinks decided per food; money kept', () async {
    final spicy = await food('McSpicy', kcal: 500, comesWith: ['Fries']);
    final fries = await food('Fries', kcal: 300);
    final coke = await food('Coke', kcal: 140);
    final wings = await food('McWings', kcal: 250);
    final kopi = await food('Kopi', kcal: 90);
    final lunch = await line('McSpicy', spicy, price: 8.9);
    await line('Fries', fries, sideOf: lunch);
    await line('Coke', coke, sideOf: lunch, kind: MealKind.drink);
    final bought = await line('McWings', wings, sideOf: lunch, price: 4.2);
    final noted = await line('Fries', fries, sideOf: lunch, notes: 'cold');
    await line('Kopi', kopi, hour: 15, kind: MealKind.drink, price: 1.4);
    await line('Kopi', kopi, hour: 16, kind: MealKind.drink);
    final odd = await line('Kopi', kopi, hour: 17, kind: MealKind.snack);
    final orphan = await line('Coke', coke, hour: 18, sideOf: 999, price: 1.5);

    final plan = await FoodMove(db).preview();
    expect([for (final t in plan.toPlate) (t.line.name, t.doubled)], [('Fries', true), ('Coke', false)]);
    expect(plan.bought, 1);
    expect([for (final m in plan.kept) m.id], [noted]);
    expect([for (final m in plan.orphans) m.id], [orphan]);
    final kopiCall = plan.drinks.firstWhere((d) => d.id == kopi);
    expect((kopiCall.drink, kopiCall.changed), (true, 1));
    expect(plan.lower, {day: 300});

    expect(await FoodMove(db).run(), isNull);
    expect(await FoodMove.done(), isTrue);
    expect(await FoodMove.backupFile().then((f) => f.exists()), isTrue);

    final meals = await db.getMealEntriesByDate(day);
    final main = meals.firstWhere((m) => m.id == lunch);
    expect([for (final c in main.added) (c.side, c.kcal)], [('Coke', 140.0)]);
    expect(meals.firstWhere((m) => m.id == bought).sideOf, lunch);
    expect(meals.firstWhere((m) => m.id == orphan).sideOf, isNull);
    expect(meals.firstWhere((m) => m.id == odd).kind, MealKind.drink);
    expect(meals.where((m) => m.price != null).fold<double>(0, (s, m) => s + m.price!), closeTo(8.9 + 4.2 + 1.4 + 1.5, 0.001));
    expect((await CatalogRepository(db).findFood('Kopi'))!.isDrink, isTrue);
    expect((await CatalogRepository(db).findFood('McSpicy'))!.isDrink, isFalse);

    // Lunch is one sitting: the set with its Coke, and the wings and the noted fries bought with it.
    final sittings = Sitting.of(meals);
    final at = sittings.firstWhere((s) => s.first.id == lunch);
    expect((at.lines.length, at.kind, at.drinks), (3, MealKind.meal, 1));
    expect(sittings.where((s) => s.kind == MealKind.drink).length, 4, reason: 'each kopi and the coke on its own');

    // Run again: nothing left to move.
    expect((await FoodMove(db).preview()).nothing, isTrue);
  });
}
