import 'package:daily_rhythm/features/meals/data/models/meal_entry.dart';
import 'package:daily_rhythm/shared/services/database/database_service.dart';
import 'package:daily_rhythm/shared/services/database/schema_v25.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

void main() {
  late DatabaseService db;
  setUp(() async => db = await openTestDatabase());
  tearDown(closeTestDatabase);

  test('a side marked free takes its meal\'s source; a free meal stays free', () async {
    final day = DateTime(2026, 10, 14);
    final chop = await db.createMealEntry(MealEntry(date: day, time: day, name: 'Chicken Chop', price: 9.5, foodSource: FoodSource.foodCourt));
    final slaw = await db.createMealEntry(MealEntry(date: day, time: day, name: 'Coleslaw', foodSource: FoodSource.free, sideOf: chop));
    final treat = await db.createMealEntry(MealEntry(date: day, time: day, name: 'Cake', foodSource: FoodSource.free));
    await SchemaV25.apply(await db.database);
    await SchemaV25.apply(await db.database); // safe twice
    expect((await db.getMealEntry(slaw))!.foodSource, FoodSource.foodCourt);
    expect((await db.getMealEntry(treat))!.foodSource, FoodSource.free);
  });
}
