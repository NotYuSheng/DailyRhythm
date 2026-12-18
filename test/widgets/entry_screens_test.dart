import 'package:daily_rhythm/features/exercise/data/models/exercise_entry.dart';
import 'package:daily_rhythm/features/exercise/data/models/exercise_item.dart';
import 'package:daily_rhythm/features/exercise/presentation/screens/add_exercise_screen.dart';
import 'package:daily_rhythm/features/meals/data/models/food_item.dart';
import 'package:daily_rhythm/features/meals/data/models/meal_entry.dart';
import 'package:daily_rhythm/features/meals/domain/plate.dart';
import 'package:daily_rhythm/features/meals/data/providers/meal_providers.dart';
import 'package:daily_rhythm/features/meals/data/services/calorie_lookup.dart';
import 'package:daily_rhythm/features/meals/domain/food_spelling.dart';
import 'package:daily_rhythm/shared/services/database/repositories/catalog_repository.dart';
import 'package:daily_rhythm/features/meals/presentation/screens/add_meal_screen.dart';
import 'package:daily_rhythm/features/sleep/data/models/sleep_entry.dart';
import 'package:daily_rhythm/features/sleep/presentation/screens/add_sleep_screen.dart';
import 'package:daily_rhythm/shared/models/spending_entry.dart';
import 'package:daily_rhythm/shared/services/database/database_service.dart';
import 'package:daily_rhythm/shared/services/database/repositories/spending_repository.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_database.dart';

Widget _app(Widget screen) => ProviderScope(child: MaterialApp(home: screen));

Finder _field(String label) => find.widgetWithText(TextField, label);

void main() {
  late DatabaseService db;
  final pastDay = DateTime(2026, 10, 20);

  setUp(() async => db = await openTestDatabase());
  tearDown(closeTestDatabase);

  group('AddSleepScreen', () {
    test('a bedtime can still be logged as now in the small hours', () {
      final day = DateTime(2026, 11, 11);
      expect(stillNightOf(day, DateTime(2026, 11, 11, 22)), isTrue);
      expect(stillNightOf(day, DateTime(2026, 11, 12, 0, 40)), isTrue, reason: 'just past midnight');
      expect(stillNightOf(day, DateTime(2026, 11, 12, 7)), isFalse, reason: 'morning is the next day');
      expect(stillNightOf(day, DateTime(2026, 11, 13, 1)), isFalse);
    });

    testWidgets('saves a wake time on its own, picked from usual times', (tester) async {
      for (final d in [17, 18, 19]) {
        await db.saveSleepEntry(SleepEntry(date: DateTime(2026, 10, d), wakeUpTime: DateTime(2026, 10, d, 7, 32)));
      }
      await db.saveSleepEntry(SleepEntry(date: DateTime(2026, 10, 19), sleepTime: DateTime(2026, 10, 19, 23, 50)));
      await tester.pumpWidget(_app(AddSleepScreen(date: pastDay)));
      await tester.pumpAndSettle();

      await tester.tap(find.text('07:30'));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final entry = (await db.getSleepEntryByDate(pastDay))!;
      expect(entry.wakeUpTime, DateTime(2026, 10, 20, 7, 30));
      expect(entry.sleepTime, isNull);
      expect(entry.totalHours, closeTo(7.67, 0.01), reason: 'from the previous night\u2019s bedtime');
    });

    testWidgets('another time is picked by spinning the hour and minute wheels', (tester) async {
      await tester.pumpWidget(_app(AddSleepScreen(date: pastDay)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other\u2026').first);
      await tester.pumpAndSettle();
      expect(find.byType(ListWheelScrollView), findsNWidgets(2));

      // Spin the hours down two rows and the minutes up one.
      final wheels = find.byType(ListWheelScrollView);
      await tester.drag(wheels.first, const Offset(0, -96));
      await tester.pumpAndSettle();
      await tester.drag(wheels.last, const Offset(0, 48));
      await tester.pumpAndSettle();
      final set = find.textContaining('Set ');
      final label = tester.widget<Text>(set).data!;
      await tester.tap(set);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final entry = (await db.getSleepEntryByDate(pastDay))!;
      final picked = entry.wakeUpTime ?? entry.sleepTime;
      expect(label, 'Set ${picked!.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}');
    });

    testWidgets('Now shows as picked once tapped, until another time is', (tester) async {
      AddSleepScreen.clock = () => DateTime(2026, 10, 20, 22, 41);
      addTearDown(() => AddSleepScreen.clock = DateTime.now);
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(AddSleepScreen(date: pastDay)));
      await tester.pumpAndSettle();
      ChoiceChip chip(String text) => tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, text).last);
      expect(chip('Now').selected, isFalse);
      await tester.tap(find.text('Now').last);
      await tester.pump();
      expect(chip('Now').selected, isTrue);
      await tester.tap(find.text('Other\u2026').last);
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListWheelScrollView).first, const Offset(0, -96));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Set '));
      await tester.pumpAndSettle();
      expect(chip('Now').selected, isFalse);
    });

    testWidgets('asks for at least one time', (tester) async {
      await tester.pumpWidget(_app(AddSleepScreen(date: pastDay)));
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(find.text('Set when you went to bed or woke up'), findsOneWidget);
    });

    testWidgets('last night: bedtime is kept on the day before, its length shown, naps by chip', (tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final d in [12, 13, 14, 15, 16]) {
        await db.saveSleepEntry(SleepEntry(date: DateTime(2026, 10, d), wakeUpTime: DateTime(2026, 10, d, 7), sleepTime: DateTime(2026, 10, d, 23)));
      }
      await db.saveSleepEntry(SleepEntry(date: DateTime(2026, 10, 19), wakeUpTime: DateTime(2026, 10, 19, 6, 40), napHours: .5, tags: const ['sick']));
      await tester.pumpWidget(_app(AddSleepScreen(date: pastDay)));
      await tester.pumpAndSettle();
      expect(find.text('When you woke up'), findsOneWidget, reason: 'waking first');
      await tester.tap(find.text('07:00'));
      await tester.pump();
      expect(find.text('When you went to bed'), findsOneWidget, reason: 'then on to the bedtime');
      await tester.tap(find.text('23:00').first);
      await tester.pump();
      expect(find.text('8h'), findsWidgets);
      await tester.tap(find.text('45m'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final before = (await db.getSleepEntryByDate(DateTime(2026, 10, 19)))!;
      expect(
        (before.sleepTime, before.wakeUpTime, before.napHours, before.tags.join()),
        (DateTime(2026, 10, 19, 23), DateTime(2026, 10, 19, 6, 40), .5, 'sick'),
        reason: 'the day before keeps the rest',
      );
      final entry = (await db.getSleepEntryByDate(pastDay))!;
      expect((entry.wakeUpTime, entry.sleepTime, entry.napHours, entry.totalHours), (DateTime(2026, 10, 20, 7), null, .75, 8.0));
    });

    testWidgets('Now is offered for waking on the day, and for tonight\'s bedtime in the evening', (tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      AddSleepScreen.clock = () => DateTime(2026, 10, 20, 6, 52);
      addTearDown(() => AddSleepScreen.clock = DateTime.now);
      await tester.pumpWidget(_app(AddSleepScreen(date: pastDay)));
      await tester.pumpAndSettle();
      expect(find.text('Now'), findsOneWidget, reason: 'in the morning, only for waking');
      await tester.tap(find.text('Now'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect((await db.getSleepEntryByDate(pastDay))!.wakeUpTime, DateTime(2026, 10, 20, 6, 52));

      // In the evening, Now is for tonight's bedtime too.
      AddSleepScreen.clock = () => DateTime(2026, 10, 20, 22, 41);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(AddSleepScreen(date: pastDay)));
      await tester.pumpAndSettle();
      expect(find.text('Now'), findsNWidgets(2));
      expect(find.text('22:45'), findsOneWidget, reason: 'and the next few times');
    });

    test('usual times follow the kind of day: weekday mornings, weekend mornings', () {
      final entries = [
        for (var d = 1; d <= 28; d++)
          SleepEntry(
            date: DateTime(2026, 11, d),
            wakeUpTime: DateTime(2026, 11, d, DateTime(2026, 11, d).weekday >= 6 ? 9 : 7),
            sleepTime: DateTime(2026, 11, d, DateTime(2026, 11, d).weekday >= 5 && DateTime(2026, 11, d).weekday <= 6 ? 1 : 23),
          ),
      ];
      String hours(List<TimeOfDay> ts) => ts.map((t) => t.hour).join(',');
      expect(hours(sameKindTimes(entries, DateTime(2026, 12, 1), (e) => e.wakeUpTime)), '7', reason: 'a Tuesday');
      expect(hours(sameKindTimes(entries, DateTime(2026, 12, 5), (e) => e.wakeUpTime)), '9', reason: 'a Saturday');
      expect(hours(sameKindTimes(entries, DateTime(2026, 12, 4), (e) => e.sleepTime, after: true)), '1', reason: 'Friday night');
      expect(hours(sameKindTimes(entries, DateTime(2026, 12, 6), (e) => e.sleepTime, after: true)), '23', reason: 'Sunday night');
      expect(hours(sameKindTimes(entries.take(3).toList(), DateTime(2026, 12, 5), (e) => e.wakeUpTime)), '7,9', reason: 'too few alike: all');
    });

    test('bedtime offers rounded times just after now', () {
      String fmt(TimeOfDay t) => '${t.hour}:${t.minute.toString().padLeft(2, '0')}';
      expect(laterTimes(DateTime(2026, 1, 1, 23, 7)).map(fmt), ['23:10', '23:15', '23:30', '23:45']);
      expect(laterTimes(DateTime(2026, 1, 1, 23, 10)).map(fmt), ['23:15', '23:30', '23:45', '0:00'], reason: 'strictly after now, wrapping past midnight');
      expect(laterTimes(DateTime(2026, 1, 1, 22, 58)).map(fmt), ['23:00', '23:15', '23:30', '23:45']);
    });

    test('usual times are the most frequent, rounded, evening before night', () {
      final times = [
        for (final (h, m) in [(23, 50), (0, 5), (23, 55), (1, 10), (0, 2), (23, 46)]) DateTime(2026, 1, 1, h, m),
      ];
      expect(usualTimes(times, count: 3).map((t) => (t.hour, t.minute)), [(23, 45), (0, 0), (1, 15)]);
    });
  });

  group('AddMealScreen', () {
    Future<void> seedFoods(DatabaseService db) async {
      final catalog = CatalogRepository(db);
      final maggi = await catalog.saveFood(FoodItem(name: 'Maggi', aliases: ['Maggie'], lastPrice: 1.2));
      final rice = await catalog.saveFood(FoodItem(name: 'Mixed Rice', aliases: ['Cai peng'], lastPrice: 4.5));
      for (final (d, id, name) in [(18, rice, 'Mixed Rice'), (19, rice, 'Mixed Rice'), (19, maggi, 'Maggi')]) {
        await db.createMealEntry(MealEntry(date: DateTime(2026, 10, d), time: DateTime(2026, 10, d, 12), name: name, foodItemId: id));
      }
    }

    testWidgets('a snack is saved as one, and something bought with a meal goes with it', (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fillet = await db.createMealEntry(
        MealEntry(date: pastDay, time: DateTime(2026, 10, 20, 19, 5), name: 'McFillet', price: 6.4, foodSource: FoodSource.fastFood),
      );
      await tester.pumpWidget(_app(AddMealScreen(sideOf: (await db.getMealEntry(fillet))!)));
      await tester.pumpAndSettle();
      expect(find.text('Bought With It'), findsOneWidget);
      expect(find.text('Bought with McFillet'), findsOneWidget);
      await tester.enterText(_field('Meal Name'), 'McWings');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final wings = (await db.getMealEntriesByDate(pastDay)).firstWhere((m) => m.name == 'McWings');
      expect((wings.sideOf, wings.time, wings.foodSource, wings.kind), (fillet, DateTime(2026, 10, 20, 19, 5), FoodSource.fastFood, MealKind.meal));

      await tester.pumpWidget(const SizedBox()); // Save popped the last screen
      await tester.pumpWidget(_app(AddMealScreen(date: pastDay)));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Meal Name'), 'Kaya Toast');
      await tester.tap(find.widgetWithText(ChoiceChip, 'A snack'));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final toast = (await db.getMealEntriesByDate(pastDay)).firstWhere((m) => m.name == 'Kaya Toast');
      expect((toast.kind, toast.sideOf), (MealKind.snack, null));
    });

    testWidgets('bought with a meal has its own price; what came in the price goes on its plate', (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final chop = await db.createMealEntry(
        MealEntry(date: pastDay, time: DateTime(2026, 10, 20, 19), name: 'Chicken Chop', price: 9.5, foodSource: FoodSource.foodCourt),
      );
      await tester.pumpWidget(_app(AddMealScreen(sideOf: (await db.getMealEntry(chop))!)));
      await tester.pumpAndSettle();
      expect(find.text('From'), findsNothing, reason: 'it is from where its meal was');
      expect(find.text('Came in the meal’s price? Add it to that meal’s plate instead.'), findsOneWidget);
      await tester.enterText(_field('Meal Name'), 'Extra Egg');
      await tester.enterText(_field('Price (optional)'), '1');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final egg = (await db.getMealEntriesByDate(pastDay)).firstWhere((m) => m.name == 'Extra Egg');
      expect((egg.sideOf, egg.price, egg.foodSource), (chop, 1.0, FoodSource.foodCourt));

      // Coleslaw came in the chop's price: on its plate, not an entry.
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(AddMealScreen(entry: (await db.getMealEntry(chop))!)));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Add to the plate'));
      await tester.tap(find.text('Add to the plate'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'What else was on it'), 'coleslaw');
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(InputChip, 'Coleslaw'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final meal = (await db.getMealEntry(chop))!;
      expect([for (final c in meal.added) c.side], ['Coleslaw']);
      expect((await db.getMealEntriesByDate(pastDay)).length, 2);
    });

    testWidgets('a drink is guessed from its name, alcohol too, and can go with a meal', (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(AddMealScreen(date: pastDay)));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Meal Name'), 'Tiger Beer');
      await tester.pump();
      expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'A drink')).selected, isTrue);
      expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Alcoholic')).selected, isTrue);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final beer = (await db.getMealEntriesByDate(pastDay)).single;
      expect((beer.kind, beer.alcohol), (MealKind.drink, true));

      final toast = await db.createMealEntry(MealEntry(date: pastDay, time: DateTime(2026, 10, 20, 8), name: 'Kaya Toast', price: 2.5));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(AddMealScreen(sideOf: (await db.getMealEntry(toast))!)));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Meal Name'), 'Kopi C');
      await tester.pump();
      expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'No alcohol')).selected, isTrue);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final kopi = (await db.getMealEntriesByDate(pastDay)).firstWhere((m) => m.name == 'Kopi C');
      expect((kopi.kind, kopi.alcohol, kopi.sideOf), (MealKind.drink, false, toast));

      // Editing the toast keeps its drink a drink.
      await db.updateMealEntry((await db.getMealEntry(toast))!.copyWith(kind: MealKind.snack));
      expect((await db.getMealEntry(kopi.id!))!.kind, MealKind.drink);
    });

    testWidgets('a brand is saved on the food and comes back with it', (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(AddMealScreen(date: pastDay)));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Meal Name'), 'McSpicy');
      await tester.enterText(_field('Brand or chain (optional)'), 'McDonald’s');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect((await CatalogRepository(db).findFood('McSpicy'))!.brand, 'McDonald’s');

      await tester.pumpWidget(const SizedBox()); // Save popped the last screen
      await tester.pumpWidget(_app(AddMealScreen(date: pastDay)));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Meal Name'), 'McSpicy');
      await tester.pump();
      expect(find.widgetWithText(TextField, 'McDonald’s'), findsOneWidget);
    });

    testWidgets('a side it comes with can be swapped, changing calories and health', (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final catalog = CatalogRepository(db);
      final chop = await catalog.saveFood(FoodItem(name: 'Chicken chop', kcal: 900, kcalSource: 'user'));
      await catalog.saveFood(FoodItem(name: 'Fries', kcal: 330, kcalSource: 'user'));
      await catalog.saveFood(FoodItem(name: 'Corn', kcal: 90, kcalSource: 'user'));
      await catalog.setComesWith(chop, ['Fries', 'Coleslaw']);
      expect((await catalog.findFood('Chicken chop'))!.healthTags, ['fried'], reason: 'as usual it comes with fries');
      await catalog.saveFood(FoodItem(name: 'Mixed rice'));
      await catalog.setComesWith((await catalog.findFood('Mixed rice'))!.id!, ['Corn']);

      await tester.pumpWidget(_app(AddMealScreen(date: pastDay)));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Meal Name'), 'Chicken chop');
      await tester.pumpAndSettle();
      expect(find.text('Comes with'), findsOneWidget);
      await tester.tap(find.widgetWithText(InputChip, 'Fries'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Corn instead'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(InputChip, 'Corn instead of Fries'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final meal = (await db.getMealEntriesByDate(pastDay)).single;
      expect(meal.changes, const [PlateChange('Fries', swapFor: 'Corn')]);
      expect(meal.calories, 660, reason: '900 − 330 fries + 90 corn');
      expect(meal.healthTags, isEmpty, reason: 'corn isn\'t fried');
    });

    testWidgets('how it was made moves calories and health, and is kept for next time', (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await CatalogRepository(db).saveFood(FoodItem(name: 'Kopi', kcal: 120, kcalSource: 'user'));
      await tester.pumpWidget(_app(AddMealScreen(date: pastDay)));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Meal Name'), 'Kopi');
      await tester.pumpAndSettle();
      await tester.tap(find.text('How it was made'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, 'Less sugar'));
      await tester.pump();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(InputChip, 'Less sugar'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final kopi = (await db.getMealEntriesByDate(pastDay)).single;
      expect((kopi.calories, kopi.mods.join(), kopi.healthTags?.join()), (100, 'less_sugar', 'made_lighter'));

      await tester.pumpWidget(const SizedBox()); // Save popped the last screen
      await tester.pumpWidget(_app(AddMealScreen(date: pastDay)));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Meal Name'), 'Kopi');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(InputChip, 'Less sugar'), findsOneWidget, reason: 'as last time');
    });

    testWidgets('a food logged apart can be put with another bought with it that day', (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final fillet = await db.createMealEntry(MealEntry(date: pastDay, time: DateTime(2026, 10, 20, 19), name: 'McFillet', price: 6.4));
      final wings = await db.createMealEntry(MealEntry(date: pastDay, time: DateTime(2026, 10, 20, 19, 2), name: 'McWings', price: 3.6));
      await db.createMealEntry(MealEntry(date: pastDay, time: DateTime(2026, 10, 20, 8), name: 'Kaya Toast'));
      await tester.pumpWidget(_app(AddMealScreen(entry: (await db.getMealEntry(wings))!)));
      await tester.pumpAndSettle();
      // Its meal at that time first, with times to tell them apart.
      final fillet7pm = find.ancestor(of: find.textContaining('McFillet · 7:00'), matching: find.byType(ChoiceChip));
      final toast = find.ancestor(of: find.textContaining('Kaya Toast · 8:00'), matching: find.byType(ChoiceChip));
      expect(tester.getTopLeft(fillet7pm).dx, lessThan(tester.getTopLeft(toast).dx));
      // Near the top: above quantity and price.
      expect(tester.getTopLeft(fillet7pm).dy, lessThan(tester.getTopLeft(_field('Qty')).dy));
      await tester.tap(fillet7pm);
      await tester.pump();
      expect(find.text('Bought with McFillet. Pick A meal or A snack above to make it its own again.'), findsOneWidget);
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final saved = (await db.getMealEntry(wings))!;
      expect((saved.sideOf, saved.time), (fillet, DateTime(2026, 10, 20, 19)), reason: 'at its meal\'s time');

      // The meal can't become a side now that it has one.
      await tester.pumpWidget(const SizedBox()); // Save popped the last screen
      await tester.pumpWidget(_app(AddMealScreen(entry: (await db.getMealEntry(fillet))!)));
      await tester.pumpAndSettle();
      expect(find.text('Or bought with'), findsNothing);
      expect(find.text('Other things were bought with it, so it starts its own sitting.'), findsOneWidget);
    });

    testWidgets('a new meal has no time unless one is added; a time can be taken off', (tester) async {
      await tester.pumpWidget(_app(AddMealScreen(date: pastDay)));
      await tester.pumpAndSettle();
      expect(find.text('Add time'), findsOneWidget);
      await tester.enterText(_field('Meal Name'), 'Laksa');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final laksa = (await db.getMealEntriesByDate(pastDay)).single;
      expect(laksa.timeKnown, isFalse);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(AddMealScreen(entry: laksa)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add time'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Set '));
      await tester.pumpAndSettle();
      expect(find.text('Add time'), findsNothing);
      await tester.tap(find.byTooltip('No time'));
      await tester.pump();
      expect(find.text('Add time'), findsOneWidget);
    });

    testWidgets('its time and day can be changed, and its sides go with it', (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final rice = await db.createMealEntry(MealEntry(date: pastDay, time: DateTime(2026, 10, 20, 12, 30), name: 'Chicken Rice', price: 5.5));
      final soup = await db.createMealEntry(MealEntry(date: pastDay, time: DateTime(2026, 10, 20, 12, 30), name: 'Soup', sideOf: rice));
      await tester.pumpWidget(_app(AddMealScreen(entry: (await db.getMealEntry(rice))!)));
      await tester.pumpAndSettle();
      expect(find.text('Tue 20 Oct'), findsOneWidget);
      expect(tester.widget<TextField>(_field('Price (optional)')).controller!.text, '5.50');

      await tester.tap(find.text('12:30'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListWheelScrollView).first, const Offset(0, -96));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Set '));
      await tester.pumpAndSettle();
      expect(find.text('14:30'), findsOneWidget);

      await tester.tap(find.text('Tue 20 Oct'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('19'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final saved = (await db.getMealEntry(rice))!;
      expect((saved.date, saved.time), (DateTime(2026, 10, 19), DateTime(2026, 10, 19, 14, 30)));
      final side = (await db.getMealEntry(soup))!;
      expect((side.date, side.time, side.sideOf), (DateTime(2026, 10, 19), DateTime(2026, 10, 19, 14, 30), rice), reason: 'its side goes with it');
    });

    testWidgets('offers usual foods and fills the last price', (tester) async {
      await seedFoods(db);
      await tester.pumpWidget(_app(AddMealScreen(date: pastDay)));
      await tester.pumpAndSettle();
      expect(find.text('Your usual'), findsOneWidget);
      expect(find.widgetWithText(ActionChip, 'Mixed Rice'), findsOneWidget);

      await tester.tap(find.widgetWithText(ActionChip, 'Mixed Rice'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_field('Meal Name')).controller!.text, 'Mixed Rice');
      expect(tester.widget<TextField>(_field('Price (optional)')).controller!.text, '4.50');
    });

    testWidgets('shows how healthy a meal is while typing it', (tester) async {
      await tester.pumpWidget(_app(AddMealScreen(date: pastDay)));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Meal Name'), 'Fried Rice');
      await tester.pumpAndSettle();
      expect(find.text('Health 2/5'), findsOneWidget, reason: 'right under the name');
      await tester.scrollUntilVisible(find.text('Health 2/5 · fried'), 200, scrollable: find.byType(Scrollable).first);
      expect(find.text('Health 2/5 · fried'), findsOneWidget, reason: 'and below, to change');
    });

    testWidgets('suggests foods while typing and offers the agreed spelling', (tester) async {
      await seedFoods(db);
      await tester.pumpWidget(_app(AddMealScreen(date: pastDay)));
      await tester.pumpAndSettle();

      await tester.enterText(_field('Meal Name'), 'cai');
      await tester.pump();
      expect(find.widgetWithText(ListTile, 'Mixed Rice'), findsOneWidget);

      await tester.enterText(_field('Meal Name'), 'maggie');
      await tester.pump();
      expect(find.text('Did you mean Maggi?', findRichText: true), findsOneWidget);
      await tester.tap(find.text('Use it'));
      await tester.pump();
      expect(tester.widget<TextField>(_field('Meal Name')).controller!.text, 'Maggi');
    });

    testWidgets('saves a typed alias under the agreed name, linked to the food', (tester) async {
      await seedFoods(db);
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(AddMealScreen(date: pastDay)));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Meal Name'), 'cai peng');
      await tester.tap(find.widgetWithText(ChoiceChip, 'Food court'));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final meal = (await db.getMealEntriesByDate(pastDay)).single;
      final rice = await CatalogRepository(db).findFood('Mixed Rice');
      expect((meal.name, meal.foodItemId, meal.foodSource), ('Mixed Rice', rice!.id, FoodSource.foodCourt));
    });

    testWidgets('what\'s in a meal can be ticked, for the food or just this meal', (tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(AddMealScreen(date: pastDay)));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Meal Name'), 'Mixed Rice');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Health 3/5 · a typical plate'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, 'vegetables'));
      await tester.pumpAndSettle();
      expect(find.text('Health 4/5 · vegetables'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final rice = (await CatalogRepository(db).findFood('Mixed Rice'))!;
      expect(rice.healthTags, ['vegetables'], reason: 'remembered for the food');
      expect((await db.getMealEntriesByDate(pastDay)).single.healthTags, isNull);

      // Another day, just that meal: fried.
      final other = DateTime(pastDay.year, pastDay.month, pastDay.day - 1);
      await tester.pumpWidget(const SizedBox()); // saving closed the screen: start a new app
      await tester.pumpWidget(_app(AddMealScreen(date: other)));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Meal Name'), 'Mixed Rice');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Health 4/5 · vegetables'), warnIfMissed: false);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, 'vegetables'));
      await tester.tap(find.widgetWithText(FilterChip, 'fried'));
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      expect(find.text('Only this meal'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect((await db.getMealEntriesByDate(other)).single.healthTags, ['fried']);
      expect((await CatalogRepository(db).findFood('Mixed Rice'))!.healthTags, ['vegetables'], reason: 'the food keeps its own');
    });

    testWidgets('a large portion is this meal\'s calories, not the food\'s', (tester) async {
      tester.view.physicalSize = const Size(800, 2000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await CatalogRepository(db).saveFood(FoodItem(name: 'Laksa', kcal: 600, kcalSource: 'user'));
      await tester.pumpWidget(_app(AddMealScreen(date: pastDay)));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Meal Name'), 'Laksa');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Large'));
      await tester.pumpAndSettle();
      expect(find.text('≈ 840 from Laksa'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect((await db.getMealEntriesByDate(pastDay)).single.calories, 840);
      expect((await CatalogRepository(db).findFood('Laksa'))!.kcal, 600, reason: 'a serving of laksa is still 600');
    });

    testWidgets('typed calories become the food\'s, per serving', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(AddMealScreen(date: pastDay)));
      await tester.enterText(_field('Meal Name'), 'Laksa');
      await tester.enterText(_field('Qty'), '2');
      await tester.enterText(_field('Calories (optional)'), '1100');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final laksa = (await CatalogRepository(db).findFood('Laksa'))!;
      expect((laksa.kcal, laksa.kcalSource), (550.0, 'user'));
    });

    testWidgets('a known food\'s calories show as the default; a lookup fills them', (tester) async {
      await CatalogRepository(db).saveFood(FoodItem(name: 'Maggi', kcal: 380, kcalSource: 'off'));
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [calorieLookupProvider.overrideWithValue(_FakeLookup())],
          child: MaterialApp(home: AddMealScreen(date: pastDay)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(_field('Meal Name'), 'Maggi');
      await tester.pumpAndSettle();
      expect(find.text('≈ 380 from Maggi'), findsOneWidget);

      await tester.enterText(_field('Meal Name'), 'Mee goreng');
      await tester.pump();
      await tester.tap(find.text('Look up calories'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Open Food Facts (ODbL). Estimates, not nutrition advice.'), findsOneWidget);
      await tester.tap(find.text('Fried noodles'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_field('Calories (optional)')).controller!.text, '510');
      await tester.enterText(_field('Qty'), '2');
      await tester.pump();
      expect(tester.widget<TextField>(_field('Calories (optional)')).controller!.text, '1020');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final food = (await CatalogRepository(db).findFood('Mee goreng'))!;
      expect((food.kcal, food.kcalSource), (510.0, 'off'));
    });

    testWidgets('editing an old meal doesn\'t change its food\'s calories', (tester) async {
      final maggi = await CatalogRepository(db).saveFood(FoodItem(name: 'Maggi', kcal: 380, kcalSource: 'off'));
      await db.createMealEntry(MealEntry(date: pastDay, time: DateTime(2026, 10, 20, 12), name: 'Maggi', calories: 500, foodItemId: maggi));
      final meal = (await db.getMealEntriesByDate(pastDay)).single;
      await tester.pumpWidget(_app(AddMealScreen(entry: meal)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final food = (await CatalogRepository(db).findFood('Maggi'))!;
      expect((food.kcal, food.kcalSource), (380.0, 'off'));
    });

    testWidgets('editing an old meal never gives its food an estimate', (tester) async {
      await CatalogRepository(db).saveFood(FoodItem(name: 'Laksa', kcal: 590, kcalSource: 'user'));
      final rebus = await CatalogRepository(db).saveFood(FoodItem(name: 'Spicy Laksa'));
      await db.createMealEntry(MealEntry(date: pastDay, time: DateTime(2026, 10, 20, 12), name: 'Spicy Laksa', foodItemId: rebus));
      final meal = (await db.getMealEntriesByDate(pastDay)).single;
      await tester.pumpWidget(_app(AddMealScreen(entry: meal)));
      await tester.pumpAndSettle();
      expect(find.textContaining('An estimate'), findsNothing);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect((await CatalogRepository(db).findFood('Spicy Laksa'))!.kcal, isNull);
    });

    testWidgets('a quantity of 0 isn\'t saved', (tester) async {
      await tester.pumpWidget(_app(AddMealScreen(date: pastDay)));
      await tester.enterText(_field('Meal Name'), 'Laksa');
      await tester.enterText(_field('Qty'), '0');
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(find.text('Quantity must be at least 1'), findsOneWidget);
      expect(await db.getMealEntriesByDate(pastDay), isEmpty);
    });

    testWidgets('an imported meal can move to events & gifts', (tester) async {
      await db.createMealEntry(
        MealEntry(date: pastDay, time: DateTime(2026, 10, 20, 12), name: 'Farewell hotpot', price: 64.5, rawText: 'farewell hotpot 64.50', timeKnown: false),
      );
      final meal = (await db.getMealEntriesByDate(pastDay)).single;
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          Navigator(
            onGenerateRoute: (_) => MaterialPageRoute<void>(builder: (_) => AddMealScreen(entry: meal)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not a meal: move to events & gifts'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Move'));
      await tester.pumpAndSettle();
      expect(find.text('Edit event or gift'), findsOneWidget);
      expect(await db.getMealEntriesByDate(pastDay), isEmpty);
      final moved = (await SpendingRepository(db).forDay(pastDay)).single;
      expect(
        (moved.label, moved.amount, moved.rawText, moved.time),
        ('Farewell hotpot', 64.5, 'farewell hotpot 64.50', null),
        reason: 'an imported placeholder time is not passed on',
      );

      await tester.tap(find.widgetWithText(ChoiceChip, 'Gift'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect((await SpendingRepository(db).forDay(pastDay)).single.category, SpendingEntry.gift);
    });

    testWidgets('a new food starts with an estimate, which typing replaces', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await CatalogRepository(db).saveFood(FoodItem(name: 'Laksa', kcal: 590, kcalSource: 'user'));
      await db.createMealEntry(MealEntry(date: DateTime(2026, 10, 1), time: DateTime(2026, 10, 1, 12), name: 'Laksa'));
      await tester.pumpWidget(_app(AddMealScreen(date: pastDay)));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Meal Name'), 'Spicy Laksa');
      await tester.pump();
      expect(find.text('An estimate, like your Laksa. Type your own to change it.'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final food = (await CatalogRepository(db).findFood('Spicy Laksa'))!;
      expect((food.kcal, food.kcalSource), (590.0, 'estimate'));
    });

    testWidgets('a new food joins the catalog with its price', (tester) async {
      await tester.pumpWidget(_app(AddMealScreen(date: pastDay)));
      await tester.enterText(_field('Meal Name'), 'Laksa');
      await tester.enterText(_field('Price (optional)'), '6');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final laksa = await CatalogRepository(db).findFood('laksa');
      expect((laksa?.name, laksa?.lastPrice), ('Laksa', 6.0));
    });

    testWidgets('logs a meal without a price on the day it was opened for', (tester) async {
      await tester.pumpWidget(_app(AddMealScreen(date: pastDay)));
      await tester.enterText(_field('Meal Name'), 'Apple');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final meal = (await db.getAllMealEntries()).single;
      expect(meal.name, 'Apple');
      expect(meal.price, isNull);
      expect(meal.date, pastDay);
      expect(meal.time.day, pastDay.day);
    });

    testWidgets('rejects a non-numeric price', (tester) async {
      await tester.pumpWidget(_app(AddMealScreen(date: pastDay)));
      await tester.enterText(_field('Meal Name'), 'Rice');
      await tester.enterText(_field('Price (optional)'), 'abc');
      await tester.tap(find.text('Save'));
      await tester.pump();

      expect(find.text('Please enter a valid price'), findsOneWidget);
      expect(await db.getAllMealEntries(), isEmpty);
    });

    testWidgets('editing keeps the meal on its original day', (tester) async {
      final id = await db.createMealEntry(MealEntry(date: pastDay, time: DateTime(2026, 10, 20, 12), name: 'Noodles', price: 3.5));
      final entry = (await db.getAllMealEntries()).single;

      await tester.pumpWidget(_app(AddMealScreen(entry: entry)));
      await tester.enterText(_field('Meal Name'), 'Wanton Noodles');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final saved = (await db.getAllMealEntries()).single;
      expect(saved.id, id);
      expect(saved.name, 'Wanton Noodles');
      expect(saved.date, pastDay);
    });
  });

  group('AddExerciseScreen', () {
    Future<void> openWeights(WidgetTester tester, Widget screen) async {
      // Tall enough that usual chips and suggestions don't scroll the form
      // out of the lazily built list.
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(screen));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Weights'));
      await tester.pumpAndSettle();
    }

    testWidgets('bodyweight sets save without a weight', (tester) async {
      await openWeights(tester, AddExerciseScreen(date: pastDay));
      await tester.tap(find.text('Bodyweight'));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Exercise Name'), 'Situps');
      await tester.enterText(_field('Reps'), '60');
      await tester.enterText(_field('Sets'), '1');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final saved = (await db.getAllExerciseEntries()).single;
      expect(saved.exerciseName, 'Situps');
      expect(saved.weight, isNull);
      expect(saved.date, pastDay);
    });

    testWidgets('weighted sets still require a weight', (tester) async {
      await openWeights(tester, AddExerciseScreen(date: pastDay));
      await tester.enterText(_field('Exercise Name'), 'Curl');
      await tester.enterText(_field('Reps'), '12');
      await tester.enterText(_field('Sets'), '3');
      await tester.tap(find.text('Save'));
      await tester.pump();

      expect(find.text('Please enter valid weight'), findsOneWidget);
      expect(await db.getAllExerciseEntries(), isEmpty);
    });

    Future<void> seedExercises(DatabaseService db) async {
      final catalog = CatalogRepository(db);
      final pushups = await catalog.saveExercise(ExerciseItem(name: 'Push Ups', aliases: ['pushups']));
      final run = await catalog.saveExercise(ExerciseItem(name: 'Run', category: ExerciseItem.cardio));
      for (final d in [17, 18, 19]) {
        await db.createExerciseEntry(
          ExerciseEntry(
            date: DateTime(2026, 10, d),
            timestamp: DateTime(2026, 10, d, 19),
            type: ExerciseType.weightLifting,
            exerciseName: 'Push Ups',
            equipmentType: EquipmentType.bodyweight,
            reps: 20 + d - 17,
            sets: 3,
            exerciseItemId: pushups,
          ),
        );
      }
      await db.createExerciseEntry(
        ExerciseEntry(
          date: DateTime(2026, 10, 18),
          timestamp: DateTime(2026, 10, 18, 7),
          type: ExerciseType.run,
          runType: RunType.flat,
          distance: 5.2,
          duration: const Duration(minutes: 31),
          exerciseItemId: run,
        ),
      );
    }

    testWidgets('a usual exercise is one tap plus Save, prefilled from last time', (tester) async {
      await seedExercises(db);
      await tester.pumpWidget(_app(AddExerciseScreen(date: pastDay)));
      await tester.pumpAndSettle();
      expect(find.text('Your usual'), findsOneWidget);

      await tester.tap(find.widgetWithText(ActionChip, 'Push Ups'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final saved = (await db.getExerciseEntriesByDate(pastDay)).single;
      final item = await CatalogRepository(db).findExercise('Push Ups');
      expect((saved.exerciseName, saved.reps, saved.sets, saved.equipmentType), ('Push Ups', 22, 3, EquipmentType.bodyweight));
      expect(saved.exerciseItemId, item!.id);
    });

    testWidgets('a usual run comes back as a run with its distance', (tester) async {
      await seedExercises(db);
      await tester.pumpWidget(_app(AddExerciseScreen(date: pastDay)));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ActionChip, 'Run'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_field('Distance (km)')).controller!.text, '5.2');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final saved = (await db.getExerciseEntriesByDate(pastDay)).single;
      expect((saved.type, saved.distance, saved.duration), (ExerciseType.run, 5.2, const Duration(minutes: 31)));
    });

    testWidgets('suggests exercises while typing and corrects an alias', (tester) async {
      await seedExercises(db);
      await openWeights(tester, AddExerciseScreen(date: pastDay));
      await tester.enterText(_field('Exercise Name'), 'pus');
      await tester.pump();
      expect(find.widgetWithText(ListTile, 'Push Ups'), findsOneWidget);

      await tester.enterText(_field('Exercise Name'), 'pushups');
      await tester.pump();
      expect(find.text('Did you mean Push Ups?', findRichText: true), findsOneWidget);
    });

    testWidgets('a typed alias saves under the catalog name', (tester) async {
      await seedExercises(db);
      await openWeights(tester, AddExerciseScreen(date: pastDay));
      await tester.tap(find.text('Bodyweight'));
      await tester.pumpAndSettle();
      // Amounts first: suggestions under the name push them down the list.
      await tester.enterText(_field('Reps'), '15');
      await tester.enterText(_field('Sets'), '2');
      await tester.enterText(_field('Exercise Name'), 'pushups');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect((await db.getExerciseEntriesByDate(pastDay)).single.exerciseName, 'Push Ups');
    });

    testWidgets('a new exercise joins the catalog', (tester) async {
      await seedExercises(db);
      await openWeights(tester, AddExerciseScreen(date: pastDay));
      await tester.tap(find.text('Bodyweight'));
      await tester.pumpAndSettle();
      // Amounts first: suggestions under the name push them down the list.
      await tester.enterText(_field('Reps'), '10');
      await tester.enterText(_field('Sets'), '1');
      await tester.enterText(_field('Exercise Name'), 'Burpees');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final burpees = await CatalogRepository(db).findExercise('burpees');
      expect(burpees, isNotNull);
      expect((await db.getExerciseEntriesByDate(pastDay)).map((e) => e.exerciseItemId), contains(burpees!.id));
    });

    testWidgets('a usual exercise starts at how hard it felt last time', (tester) async {
      final run = await CatalogRepository(db).saveExercise(ExerciseItem(name: 'Run', category: ExerciseItem.cardio));
      await db.createExerciseEntry(
        ExerciseEntry(
          date: DateTime(2026, 10, 18),
          timestamp: DateTime(2026, 10, 18, 7),
          type: ExerciseType.run,
          runType: RunType.flat,
          distance: 5,
          duration: const Duration(minutes: 30),
          exerciseItemId: run,
          rpe: 6,
        ),
      );
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(AddExerciseScreen(date: pastDay)));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ActionChip, 'Run'));
      await tester.pumpAndSettle();
      expect(find.text('Same as last time. Drag if today was different.'), findsOneWidget);
      tester.widget<Slider>(find.byType(Slider)).onChanged!(8);
      await tester.pump();
      expect(find.text('Same as last time. Drag if today was different.'), findsNothing);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect((await db.getExerciseEntriesByDate(pastDay)).single.rpe, 8);
    });

    testWidgets('picking an exercise keeps amounts already typed', (tester) async {
      await seedExercises(db);
      await openWeights(tester, AddExerciseScreen(date: pastDay));
      await tester.enterText(_field('Reps'), '15');
      await tester.tap(find.widgetWithText(ActionChip, 'Push Ups'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_field('Reps')).controller!.text, '15');
      expect(tester.widget<TextField>(_field('Sets')).controller!.text, '');
    });

    testWidgets('switching to Run drops a weights exercise name', (tester) async {
      await seedExercises(db);
      await openWeights(tester, AddExerciseScreen(date: pastDay));
      await tester.enterText(_field('Exercise Name'), 'Push Ups');
      await tester.tap(find.byKey(const ValueKey('type-run')));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(_field('Exercise Name')).controller!.text, '');
    });

    testWidgets('a sport saves with its minutes and joins the catalog as a sport', (tester) async {
      await CatalogRepository(db).saveExercise(ExerciseItem(name: 'Badminton')); // filed as strength by an import
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(AddExerciseScreen(date: pastDay)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('type-sport')));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Exercise Name'), 'Badminton');
      await tester.tap(find.text('Save'));
      await tester.pump();
      expect(find.text('Please enter how many minutes'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, '1 h'));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final saved = (await db.getAllExerciseEntries()).single;
      expect((saved.type, saved.exerciseName, saved.duration, saved.amount), (ExerciseType.sport, 'Badminton', const Duration(hours: 1), '60 min'));
      expect((await CatalogRepository(db).findExercise('badminton'))!.category, ExerciseItem.sport);
    });

    testWidgets('how hard it felt is saved, and can be cleared', (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(AddExerciseScreen(date: pastDay)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('type-sport')));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Exercise Name'), 'Badminton');
      await tester.tap(find.widgetWithText(ChoiceChip, '1 h'));
      expect(find.text('Not said · tap the bar to rate'), findsOneWidget);
      tester.widget<Slider>(find.byType(Slider)).onChanged!(9);
      await tester.pump();
      expect(find.textContaining('Barely a word'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final saved = (await db.getAllExerciseEntries()).single;
      expect(saved.rpe, 9);

      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(AddExerciseScreen(entry: saved)));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'Clear'));
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect((await db.getAllExerciseEntries()).single.rpe, isNull);
    });

    testWidgets('editing keeps an imported entry\'s catalog link', (tester) async {
      final bench = await CatalogRepository(db).saveExercise(ExerciseItem(name: 'Bench Press'));
      await db.createExerciseEntry(
        ExerciseEntry(
          date: pastDay,
          timestamp: DateTime(2026, 10, 20, 19),
          type: ExerciseType.weightLifting,
          exerciseName: 'chest day',
          equipmentType: EquipmentType.barbell,
          reps: 8,
          weight: 60,
          sets: 3,
          exerciseItemId: bench,
          rawText: 'chest day 3x8 60kg',
        ),
      );
      final entry = (await db.getAllExerciseEntries()).single;
      await tester.pumpWidget(_app(AddExerciseScreen(entry: entry)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final saved = (await db.getAllExerciseEntries()).single;
      expect((saved.exerciseItemId, saved.rawText), (bench, 'chest day 3x8 60kg'));
    });

    test('times are typed as min:sec, h:mm:ss or minutes', () {
      expect(parseClock('29:40'), const Duration(minutes: 29, seconds: 40));
      expect(parseClock('1:05:30'), const Duration(hours: 1, minutes: 5, seconds: 30));
      expect(parseClock('30'), const Duration(minutes: 30));
      expect(parseClock(''), isNull);
      expect(parseClock('half an hour'), isNull);
      expect((clockText(const Duration(minutes: 29, seconds: 40)), clockText(const Duration(hours: 1, minutes: 5, seconds: 3))), ('29:40', '1:05:03'));
    });

    testWidgets('a run: time as min:sec, its pace worked out, and no time of day unless added', (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(AddExerciseScreen(date: pastDay)));
      await tester.pumpAndSettle();
      expect(find.text('Add time'), findsOneWidget);
      await tester.enterText(_field('Distance (km)'), '5');
      await tester.enterText(_field('Time'), '27:30');
      await tester.pump();
      expect(find.text('Worked out: 5:30 /km. Type to change it.'), findsOneWidget);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final run = (await db.getExerciseEntriesByDate(pastDay)).single;
      expect((run.distance, run.duration, run.timeKnown), (5.0, const Duration(minutes: 27, seconds: 30), false));
    });

    testWidgets('a sport can have a distance', (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_app(AddExerciseScreen(date: pastDay)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('type-sport')));
      await tester.pumpAndSettle();
      await tester.enterText(_field('Exercise Name'), 'Cycling');
      await tester.tap(find.widgetWithText(ChoiceChip, '1 h'));
      await tester.enterText(_field('Distance (optional)'), '18');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final ride = (await db.getExerciseEntriesByDate(pastDay)).single;
      expect((ride.type, ride.duration, ride.distance, ride.amount), (ExerciseType.sport, const Duration(hours: 1), 18.0, '60 min · 18.0 km'));
    });

    testWidgets('editing a past entry does not move it to today', (tester) async {
      await db.createExerciseEntry(
        ExerciseEntry(date: pastDay, timestamp: DateTime(2026, 10, 20, 19), type: ExerciseType.run, runType: RunType.flat, distance: 5),
      );
      final entry = (await db.getAllExerciseEntries()).single;

      await tester.pumpWidget(_app(AddExerciseScreen(entry: entry)));
      await tester.enterText(_field('Distance (km)'), '6');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final saved = (await db.getAllExerciseEntries()).single;
      expect(saved.distance, 6);
      expect(saved.date, pastDay);
      expect(saved.timestamp, DateTime(2026, 10, 20, 19));
    });
  });

  _barcodeTests();

  testWidgets('a new dish gets its spelling checked too', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await openTestDatabase();
    addTearDown(closeTestDatabase);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          foodSpellingProvider.overrideWith((ref) async => FoodSpelling(FoodSpelling.countWords(['Chicken, roasted', 'Rice, white']))),
        ],
        child: MaterialApp(home: AddMealScreen(date: DateTime(2026, 10, 20))),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(_field('Meal Name'), 'Chiken rice');
    await tester.pump();
    expect(find.text('Did you mean Chicken Rice?', findRichText: true), findsOneWidget);
    await tester.tap(find.text('Use it'));
    await tester.pump();
    expect(tester.widget<TextField>(_field('Meal Name')).controller!.text, 'Chicken Rice');
    expect(find.textContaining('Did you mean', findRichText: true), findsNothing);
  });
}

void _barcodeTests() {
  testWidgets('a barcode fills the name, brand and a serving\'s calories; an unknown one says so', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    await openTestDatabase();
    addTearDown(closeTestDatabase);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [calorieLookupProvider.overrideWithValue(_FakeLookup())],
        child: MaterialApp(home: AddMealScreen(date: DateTime(2026, 10, 20))),
      ),
    );
    await tester.pumpAndSettle();
    // No camera in tests (desktop): the number is typed.
    await tester.ensureVisible(find.text('Barcode'));
    await tester.tap(find.text('Barcode'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '9556001130120');
    await tester.tap(find.text('Look it up'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_field('Meal Name')).controller!.text, 'Cocoa malt drink');
    expect(tester.widget<TextField>(_field('Brand or chain (optional)')).controller!.text, 'Milo');
    expect(tester.widget<TextField>(_field('Calories (optional)')).controller!.text, '190');

    await tester.ensureVisible(find.text('Barcode'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Barcode'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '12345678');
    await tester.tap(find.text('Look it up'));
    await tester.pumpAndSettle();
    expect(find.textContaining('doesn’t know 12345678'), findsOneWidget);
  });
}

class _FakeLookup implements CalorieLookup {
  @override
  Future<List<CalorieMatch>> search(String query) async => [const CalorieMatch(name: 'Fried noodles', kcal: 510, basis: 'serving', source: 'off')];

  @override
  Future<CalorieMatch?> byBarcode(String code) async =>
      code == '9556001130120' ? const CalorieMatch(name: 'Cocoa malt drink', brand: 'Milo', kcal: 190, basis: 'serving', source: 'off') : null;
}
