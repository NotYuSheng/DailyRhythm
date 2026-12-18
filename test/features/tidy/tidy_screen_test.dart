import 'package:daily_rhythm/features/meals/data/food_move.dart';
import 'package:daily_rhythm/features/tidy/presentation/how_tidy_works.dart';
import 'package:daily_rhythm/features/meals/data/models/meal_entry.dart';
import 'package:daily_rhythm/features/meals/presentation/screens/add_meal_screen.dart';
import 'package:daily_rhythm/features/tidy/domain/tidy_item.dart';
import 'package:daily_rhythm/features/today/presentation/today_screen.dart';
import 'package:daily_rhythm/features/tidy/presentation/tidy_review_screen.dart';
import 'package:daily_rhythm/features/tidy/presentation/tidy_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/test_database.dart';

/// Lets the database's real async work finish between frames.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump();
  }
}

/// Scrolls to Check and taps it.
Future<void> tapCheck(WidgetTester tester) async {
  await tester.ensureVisible(find.text('Check'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Check'));
}

/// Scrolls [finder] into view and taps it.
Future<void> tapShown(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
}

/// Scrolls to the part [title] on the list of parts and opens it.
Future<void> openPart(WidgetTester tester, String title) async {
  await tester.scrollUntilVisible(find.text(title), 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(find.text(title));
  await tester.pumpAndSettle();
  await tester.tap(find.text(title));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('checks a range, ticks the fixes and applies them, at phone width', (tester) async {
    SharedPreferences.setMockInitialValues({HowTidyWorks.seenKey: true, FoodMove.doneKey: true});
    final db = await openTestDatabase();
    addTearDown(closeTestDatabase);
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final day = DateTime(2026, 10, 14);
    final burger = await tester.runAsync(() => db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, 19), name: 'McSpicy')));
    final fries = await tester.runAsync(() => db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, 19, 2), name: 'Fries')));

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: TidyScreen(start: day, end: day),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tapCheck(tester);
    await settle(tester);
    await openPart(tester, 'Part of a meal, logged on its own');
    await tester.scrollUntilVisible(find.text('Fries → part of McSpicy'), 200);
    expect(find.text('Fries → part of McSpicy'), findsOneWidget);
    await tester.tap(find.text('Apply 1'));
    await settle(tester);
    // No price of its own: it came in the burger's, so it's on its plate.
    expect(await tester.runAsync(() => db.getMealEntry(fries!)), isNull);
    final meal = await tester.runAsync(() => db.getMealEntry(burger!));
    expect([for (final c in meal!.added) c.side], ['Fries']);
    await tester.scrollUntilVisible(find.text('Nothing to tidy. Nice.'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Nothing to tidy. Nice.'), findsOneWidget);
  });

  testWidgets('a food flagged from its edit screen waits in Tidy up until marked fixed', (tester) async {
    SharedPreferences.setMockInitialValues({HowTidyWorks.seenKey: true, FoodMove.doneKey: true});
    final db = await openTestDatabase();
    addTearDown(closeTestDatabase);
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final day = DateTime(2026, 10, 14);
    final id = await tester.runAsync(() => db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, 12), name: 'Chicken rice')));
    final entry = await tester.runAsync(() => db.getMealEntry(id!));

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(home: AddMealScreen(entry: entry)),
      ),
    );
    await settle(tester);
    await tester.tap(find.byTooltip('Fix this later'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Quantity'));
    await tester.enterText(find.byType(TextField).last, 'it was two');
    await tester.pump();
    await tester.tap(find.text('Flag it'));
    await settle(tester);
    expect(find.text('To fix: Quantity: it was two'), findsOneWidget);
    expect((await tester.runAsync(() => db.getMealEntry(id!)))!.flag, 'Quantity: it was two');

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: TidyScreen(start: day, end: day),
        ),
      ),
    );
    await settle(tester);
    await tester.scrollUntilVisible(find.textContaining('Quantity: it was two'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Flagged by you  1', findRichText: true), findsOneWidget);
    expect(find.textContaining('Quantity: it was two'), findsOneWidget);
    await tester.ensureVisible(find.byTooltip('Mark fixed'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Mark fixed'));
    await settle(tester);
    expect(find.text('Flagged by you  1', findRichText: true), findsNothing);
    expect((await tester.runAsync(() => db.getMealEntry(id!)))!.flag, isNull);
  });

  testWidgets('reviewing one by one: yes changes it at once, no hides it, and the list drops both', (tester) async {
    SharedPreferences.setMockInitialValues({HowTidyWorks.seenKey: true, FoodMove.doneKey: true});
    final db = await openTestDatabase();
    addTearDown(closeTestDatabase);
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final day = DateTime(2026, 10, 14);
    final teh = await tester.runAsync(() => db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, 9), name: 'Teh Peng', price: 1.8)));
    await tester.runAsync(() => db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, 15), name: '2x Laksa')));

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: TidyScreen(start: day, end: day),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tapCheck(tester);
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Or review all 2 one by one'), 200);
    await tester.tap(find.text('Or review all 2 one by one'));
    await settle(tester);

    expect(find.text('1 of 2'), findsOneWidget);
    expect(find.text('Teh Peng'), findsOneWidget);
    expect(find.text('a drink'), findsOneWidget);
    expect(find.textContaining('\$1.80'), findsOneWidget);
    expect(find.text('Found by a rule'), findsOneWidget);
    await tapShown(tester, find.text('A drink'));
    await settle(tester);
    expect((await tester.runAsync(() => db.getMealEntry(teh!)))!.kind, MealKind.drink);

    expect(find.text('2 of 2'), findsOneWidget);
    await tapShown(tester, find.text('No, it’s right as it is'));
    await settle(tester);
    expect(find.text('All looked over'), findsOneWidget);
    expect(find.textContaining('1 changed'), findsOneWidget);
    expect(find.textContaining('1 left as they were'), findsOneWidget);

    await tester.tap(find.text('Back to the list'));
    await settle(tester);
    expect(find.textContaining('one by one'), findsNothing);
    expect(find.text('Apply 1'), findsNothing);
  });

  testWidgets('a long group shows a page at a time', (tester) async {
    SharedPreferences.setMockInitialValues({HowTidyWorks.seenKey: true, FoodMove.doneKey: true});
    final db = await openTestDatabase();
    addTearDown(closeTestDatabase);
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final day = DateTime(2026, 10, 14);
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, 8, i), name: 'Kopi $i')));
    }
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: TidyScreen(start: day, end: day),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tapCheck(tester);
    await settle(tester);
    await openPart(tester, 'Snacks and drinks, not meals');
    expect(find.text('Check'), findsNothing, reason: 'a part shows only itself');
    expect(find.text('Snacks and drinks, not meals  30', findRichText: true), findsOneWidget);
    final more = find.text('Show 5 more (5 left)');
    await tester.scrollUntilVisible(more, 300);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -150));
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(more, findsNothing);
    await tester.scrollUntilVisible(find.text('Kopi 29 → a drink'), 300);
    expect(find.text('Apply 30'), findsOneWidget);
  });

  testWidgets('each part on its own: applying one keeps the others, and back returns to the parts', (tester) async {
    SharedPreferences.setMockInitialValues({HowTidyWorks.seenKey: true, FoodMove.doneKey: true});
    final db = await openTestDatabase();
    addTearDown(closeTestDatabase);
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final day = DateTime(2026, 10, 14);
    final teh = await tester.runAsync(() => db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, 9), name: 'Teh Peng')));
    final laksa = await tester.runAsync(() => db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, 15), name: '2x Laksa')));

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: TidyScreen(start: day, end: day),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tapCheck(tester);
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Quantities in the name'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Snacks and drinks, not meals'), findsOneWidget);
    expect(find.textContaining('Apply'), findsNothing, reason: 'apply works a part at a time');

    // Open a part and go back without applying.
    await openPart(tester, 'Quantities in the name');
    expect(find.text('Snacks and drinks, not meals'), findsNothing);
    await tester.tap(find.text('All parts'));
    await tester.pumpAndSettle();

    await openPart(tester, 'Snacks and drinks, not meals');
    await tester.tap(find.text('Apply 1'));
    await settle(tester);
    expect((await tester.runAsync(() => db.getMealEntry(teh!)))!.kind, MealKind.drink);
    expect((await tester.runAsync(() => db.getMealEntry(laksa!)))!.name, '2x Laksa', reason: 'the other part waits');
    await tester.scrollUntilVisible(find.text('Quantities in the name'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Quantities in the name'), findsOneWidget, reason: 'the done part closes, back to the list');
    expect(find.text('Snacks and drinks, not meals'), findsNothing);
    expect(find.text('1 ticked'), findsOneWidget);
  });

  testWidgets('How it works is open the first time, folded after', (tester) async {
    SharedPreferences.setMockInitialValues({FoodMove.doneKey: true});
    Widget app() => MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: const HowTidyWorks())),
    );
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('4. Apply'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('4. Apply'), findsNothing);
    await tester.tap(find.text('How it works'));
    await tester.pumpAndSettle();
    expect(find.text('4. Apply'), findsOneWidget);
  });

  testWidgets('look for only some parts; the check is picked up next time; one row a renamed food', (tester) async {
    SharedPreferences.setMockInitialValues({HowTidyWorks.seenKey: true, FoodMove.doneKey: true});
    final db = await openTestDatabase();
    addTearDown(closeTestDatabase);
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final day = DateTime(2026, 10, 14);
    for (final (i, name) in ['Mee hoon kuey', 'Mee hoon kuey', 'Mee hoon kuey', 'Mee hoon kueh', 'Mee hoon kuek', 'Teh Peng', '2x Laksa'].indexed) {
      await tester.runAsync(() => db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, 8 + i), name: name)));
    }
    Widget app() => ProviderScope(
      key: UniqueKey(),
      child: const MaterialApp(home: TidyScreen()),
    );

    await tester.pumpWidget(app());
    await settle(tester);
    // Only typos and quantities.
    await tester.tap(find.text('None'));
    await tester.pumpAndSettle();
    for (final chip in ['Typos', 'Quantities']) {
      await tester.ensureVisible(find.text(chip));
      await tester.tap(find.text(chip));
      await tester.pumpAndSettle();
    }
    expect((await tester.runAsync(SharedPreferences.getInstance))!.getStringList('tidy_look_for'), unorderedEquals(['typo', 'quantity']));
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        child: MaterialApp(
          home: TidyScreen(start: day, end: day),
        ),
      ),
    );
    await settle(tester);
    await tapCheck(tester);
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Typos in names'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Quantities in the name'), findsOneWidget);
    expect(find.text('Snacks and drinks, not meals'), findsNothing, reason: 'not looked for');

    await openPart(tester, 'Typos in names');
    expect(find.text('Mee hoon kueh, Mee hoon kuek → Mee hoon kuey (2 entries)'), findsOneWidget);
    await tester.tap(find.text('Mee hoon kueh, Mee hoon kuek → Mee hoon kuey (2 entries)'));
    await tester.pumpAndSettle();
    expect(find.text('Apply 2'), findsOneWidget, reason: 'one tick for both names');

    // Leave, come back: the check, the ticks and the open part are there.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pumpWidget(app());
    await settle(tester);
    expect(find.text('Apply 2'), findsOneWidget);
    await tester.tap(find.text('All parts'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.textContaining('Picked up from your check'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Picked up from your check'), findsOneWidget);
  });

  testWidgets('a wrong suggestion can be changed, and its entries looked at; one gone since drops it', (tester) async {
    SharedPreferences.setMockInitialValues({HowTidyWorks.seenKey: true, FoodMove.doneKey: true});
    final db = await openTestDatabase();
    addTearDown(closeTestDatabase);
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final day = DateTime(2026, 10, 14);
    final laksa = await tester.runAsync(() => db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, 15), name: '2x Laksa')));

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: TidyScreen(start: day, end: day),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tapCheck(tester);
    await settle(tester);
    await openPart(tester, 'Quantities in the name');
    expect(find.text('2x Laksa → 2 × Laksa'), findsOneWidget);

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    // Change it: the meal opens as the suggestion leaves it; leaving it undoes that.
    await tester.tap(find.text('Change this suggestion'));
    await settle(tester);
    expect(find.byType(AddMealScreen), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Laksa'), findsOneWidget);
    expect((await tester.runAsync(() => db.getMealEntry(laksa!)))!.quantity, 2);
    await tester.pageBack();
    await settle(tester);
    final undone = (await tester.runAsync(() => db.getMealEntry(laksa!)))!;
    expect((undone.name, undone.quantity), ('2x Laksa', 1));
    expect(find.text('2x Laksa → 2 × Laksa'), findsOneWidget, reason: 'still offered');

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    // One entry: its day opens.
    await tester.tap(find.text('Open the day'));
    await settle(tester);
    expect(find.byType(TodayScreen), findsOneWidget);
    // Fixed by hand on the day: the suggestion no longer fits.
    await tester.runAsync(() => db.deleteMealEntry(laksa!));
    Navigator.pop(tester.element(find.byType(TodayScreen)));
    await settle(tester);
    expect(find.text('2x Laksa → 2 × Laksa'), findsNothing);
  });

  testWidgets('the review goes back: a yes can be changed and said again, and a snack made a drink in a tap', (tester) async {
    SharedPreferences.setMockInitialValues({HowTidyWorks.seenKey: true, FoodMove.doneKey: true});
    final db = await openTestDatabase();
    addTearDown(closeTestDatabase);
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final day = DateTime(2026, 10, 14);
    final teh = await tester.runAsync(() => db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, 9), name: 'Teh Peng', price: 1.8)));
    final laksa = await tester.runAsync(() => db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, 15), name: '2x Laksa')));

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: TidyScreen(start: day, end: day),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tapCheck(tester);
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Or review all 2 one by one'), 200);
    await tester.tap(find.text('Or review all 2 one by one'));
    await settle(tester);

    // Said wrong: a snack, not the drink suggested.
    await tapShown(tester, find.text('A snack'));
    await settle(tester);
    expect((await tester.runAsync(() => db.getMealEntry(teh!)))!.kind, MealKind.snack);
    expect(find.text('2 of 2'), findsOneWidget);
    await tapShown(tester, find.text('Yes, change it'));
    await settle(tester);
    expect((await tester.runAsync(() => db.getMealEntry(laksa!)))!.quantity, 2);
    expect(find.text('All looked over'), findsOneWidget);

    // Back over the laksa: correct it and say yes again; the first change is taken back.
    await tapShown(tester, find.text('Go back over the last one'));
    await settle(tester);
    expect(find.textContaining('Changed.'), findsOneWidget);
    await tapShown(tester, find.text('Change the suggestion'));
    await settle(tester);
    await tester.pumpAndSettle();
    expect(find.byType(AddMealScreen), findsOneWidget);
    await tester.scrollUntilVisible(
      find.widgetWithText(TextField, '2'),
      200,
      scrollable: find.descendant(of: find.byType(AddMealScreen), matching: find.byType(Scrollable)).first,
    );
    await tester.enterText(find.widgetWithText(TextField, '2'), '3');
    await tester.tap(find.text('Save'));
    await settle(tester);
    final l = (await tester.runAsync(() => db.getMealEntry(laksa!)))!;
    expect((l.name, l.quantity), ('Laksa', 3));
    expect(find.text('All looked over'), findsOneWidget);

    // And back to the first: a drink after all.
    await tapShown(tester, find.text('Go back over the last one'));
    await settle(tester);
    await tester.tap(find.byTooltip('Previous'));
    await settle(tester);
    expect(find.text('1 of 2'), findsOneWidget);
    await tapShown(tester, find.text('A drink'));
    await settle(tester);
    expect((await tester.runAsync(() => db.getMealEntry(teh!)))!.kind, MealKind.drink);
    await tester.tap(find.byTooltip('Next'));
    await settle(tester);
    expect(find.text('All looked over'), findsOneWidget);
    expect(find.textContaining('1 changed'), findsOneWidget);
    expect(find.textContaining('1 fixed by you'), findsOneWidget);
  });

  testWidgets('two foods in one: each part tagged in the review, any made the main', (tester) async {
    SharedPreferences.setMockInitialValues({HowTidyWorks.seenKey: true, FoodMove.doneKey: true});
    final db = await openTestDatabase();
    addTearDown(closeTestDatabase);
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final day = DateTime(2026, 10, 14);
    final id = await tester.runAsync(() => db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, 12), name: 'Fries and McSpicy')));
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: TidyReviewScreen(
            fixes: [
              TidyFix.split(mealId: id!, name: 'Fries and McSpicy', date: day, parts: const ['Fries', 'McSpicy', 'Coke']),
            ],
            handled: {},
          ),
        ),
      ),
    );
    await settle(tester);
    expect(find.text('A meal'), findsWidgets);
    await tapShown(tester, find.byTooltip('Make McSpicy the main'));
    await tester.pumpAndSettle();
    await tapShown(tester, find.byTooltip('Coke had its own price'));
    await tester.pumpAndSettle();
    await tapShown(tester, find.text('Yes, change it'));
    await settle(tester);
    final meals = await tester.runAsync(() => db.getMealEntriesByDate(day));
    final main = meals!.firstWhere((m) => m.id == id);
    expect(main.name, 'McSpicy');
    // Fries came in its price, so they're on its plate; the Coke had its
    // own, so it's a line bought with it.
    expect([for (final c in main.added) c.side], ['Fries']);
    final coke = meals.firstWhere((m) => m.name == 'Coke');
    expect((coke.sideOf, coke.kind), (id, 'drink'));
    expect(meals.length, 2);
  });

  testWidgets('one suggestion can be reviewed on its own, and the review opens its day', (tester) async {
    SharedPreferences.setMockInitialValues({HowTidyWorks.seenKey: true, FoodMove.doneKey: true});
    final db = await openTestDatabase();
    addTearDown(closeTestDatabase);
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final day = DateTime(2026, 10, 14);
    await tester.runAsync(() => db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, 15), name: '2x Laksa')));

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: TidyScreen(start: day, end: day),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tapCheck(tester);
    await settle(tester);
    await openPart(tester, 'Quantities in the name');
    await tapShown(tester, find.text('Review it on its own'));
    await settle(tester);
    await tester.pumpAndSettle();
    expect(find.text('1 of 1'), findsOneWidget);
    await tapShown(tester, find.text('Open the day'));
    await settle(tester);
    await tester.pumpAndSettle();
    expect(find.byType(TodayScreen), findsOneWidget);
    expect(tester.widget<TodayScreen>(find.byType(TodayScreen)).day, day);
  });

  testWidgets('the same food with the same suggestion is one card: one answer changes every entry', (tester) async {
    SharedPreferences.setMockInitialValues({HowTidyWorks.seenKey: true, FoodMove.doneKey: true});
    final db = await openTestDatabase();
    addTearDown(closeTestDatabase);
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final day = DateTime(2026, 10, 14);
    final ids = [
      for (var d = 10; d <= 12; d++)
        (await tester.runAsync(() => db.createMealEntry(MealEntry(date: DateTime(2026, 10, d), time: DateTime(2026, 10, d, 9), name: 'Teh Peng'))))!,
    ];
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: TidyReviewScreen(
            fixes: [for (final (i, id) in ids.indexed) TidyFix.kind(mealId: id, name: 'Teh Peng', date: DateTime(2026, 10, 10 + i), kind: 'drink')],
            handled: {},
          ),
        ),
      ),
    );
    await settle(tester);
    expect(find.text('1 of 1'), findsOneWidget);
    expect(find.text('3 entries'), findsOneWidget);
    expect(find.text('Open the day'), findsOneWidget);
    await tapShown(tester, find.text('A snack'));
    await settle(tester);
    for (final id in ids) {
      expect((await tester.runAsync(() => db.getMealEntry(id)))!.kind, 'snack');
    }
    expect(find.textContaining('1 changed'), findsOneWidget);
    expect(day, isNotNull);
  });
}
