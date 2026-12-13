import 'package:daily_rhythm/features/tidy/presentation/how_tidy_works.dart';
import 'package:daily_rhythm/features/meals/data/models/meal_entry.dart';
import 'package:daily_rhythm/features/meals/presentation/screens/add_meal_screen.dart';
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

void main() {
  testWidgets('checks a range, ticks the fixes and applies them, at phone width', (tester) async {
    SharedPreferences.setMockInitialValues({HowTidyWorks.seenKey: true});
    final db = await openTestDatabase();
    addTearDown(closeTestDatabase);
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final day = DateTime(2026, 10, 14);
    final burger = await tester.runAsync(() => db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, 19), name: 'McSpicy')));
    final fries = await tester.runAsync(() => db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, 19, 2), name: 'Fries')));

    await tester.pumpWidget(ProviderScope(child: MaterialApp(home: TidyScreen(start: day, end: day))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check'));
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Fries → a side of McSpicy'), 200);
    expect(find.text('Fries → a side of McSpicy'), findsOneWidget);
    await tester.tap(find.text('Apply 1'));
    await settle(tester);
    final side = await tester.runAsync(() => db.getMealEntry(fries!));
    expect(side!.sideOf, burger);
    expect(find.text('Nothing to tidy. Nice.'), findsOneWidget);
  });

  testWidgets('a food flagged from its edit screen waits in Tidy up until marked fixed', (tester) async {
    SharedPreferences.setMockInitialValues({HowTidyWorks.seenKey: true});
    final db = await openTestDatabase();
    addTearDown(closeTestDatabase);
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final day = DateTime(2026, 10, 14);
    final id = await tester.runAsync(() => db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, 12), name: 'Chicken rice')));
    final entry = await tester.runAsync(() => db.getMealEntry(id!));

    await tester.pumpWidget(ProviderScope(child: MaterialApp(home: AddMealScreen(entry: entry))));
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

    await tester.pumpWidget(ProviderScope(child: MaterialApp(home: TidyScreen(start: day, end: day))));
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
    SharedPreferences.setMockInitialValues({HowTidyWorks.seenKey: true});
    final db = await openTestDatabase();
    addTearDown(closeTestDatabase);
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final day = DateTime(2026, 10, 14);
    final teh = await tester.runAsync(() => db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, 9), name: 'Teh Peng', price: 1.8)));
    await tester.runAsync(() => db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, 15), name: '2x Laksa')));

    await tester.pumpWidget(ProviderScope(child: MaterialApp(home: TidyScreen(start: day, end: day))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check'));
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Review one by one (2)'), 200);
    await tester.tap(find.text('Review one by one (2)'));
    await settle(tester);

    expect(find.text('1 of 2'), findsOneWidget);
    expect(find.text('Teh Peng'), findsOneWidget);
    expect(find.text('a drink'), findsOneWidget);
    expect(find.textContaining('\$1.80'), findsOneWidget);
    expect(find.text('Found by a rule'), findsOneWidget);
    await tester.tap(find.text('Yes, change it'));
    await settle(tester);
    expect((await tester.runAsync(() => db.getMealEntry(teh!)))!.kind, MealKind.drink);

    expect(find.text('2 of 2'), findsOneWidget);
    await tester.tap(find.text('No, it’s right as it is'));
    await settle(tester);
    expect(find.text('All looked over'), findsOneWidget);
    expect(find.textContaining('1 changed'), findsOneWidget);
    expect(find.textContaining('1 left as they were'), findsOneWidget);

    await tester.tap(find.text('Back to the list'));
    await settle(tester);
    expect(find.textContaining('Review one by one'), findsNothing);
    expect(find.text('Apply 1'), findsNothing);
  });

  testWidgets('a long group shows a page at a time', (tester) async {
    SharedPreferences.setMockInitialValues({HowTidyWorks.seenKey: true});
    final db = await openTestDatabase();
    addTearDown(closeTestDatabase);
    tester.view.physicalSize = const Size(360 * 3, 800 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final day = DateTime(2026, 10, 14);
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, 8, i), name: 'Kopi $i')));
    }
    await tester.pumpWidget(ProviderScope(child: MaterialApp(home: TidyScreen(start: day, end: day))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check'));
    await settle(tester);
    await tester.scrollUntilVisible(find.text('Snacks and drinks, not meals  30', findRichText: true), 200, scrollable: find.byType(Scrollable).first);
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

  testWidgets('How it works is open the first time, folded after', (tester) async {
    SharedPreferences.setMockInitialValues({});
    Widget app() => MaterialApp(home: Scaffold(body: SingleChildScrollView(child: const HowTidyWorks())));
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
}
