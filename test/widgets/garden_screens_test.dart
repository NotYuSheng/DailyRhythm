import 'package:daily_rhythm/features/exercise/data/models/exercise_entry.dart';
import 'package:daily_rhythm/features/journal/data/models/journal_entry.dart';
import 'package:daily_rhythm/features/garden/presentation/widgets/day_log_card.dart';
import 'package:daily_rhythm/features/garden/presentation/screens/garden_month_screen.dart';
import 'package:daily_rhythm/features/today/presentation/today_screen.dart';
import 'package:daily_rhythm/features/garden/presentation/widgets/moment_sheet.dart';
import 'package:daily_rhythm/features/garden/presentation/widgets/plant_view.dart';
import 'package:daily_rhythm/features/meals/data/models/meal_entry.dart';
import 'package:daily_rhythm/features/exercise/presentation/screens/add_exercise_screen.dart';
import 'package:daily_rhythm/features/meals/presentation/screens/add_meal_screen.dart';
import 'package:daily_rhythm/main.dart';
import 'package:daily_rhythm/features/profile/data/weight_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:daily_rhythm/shared/models/mood_entry.dart';
import 'package:daily_rhythm/shared/services/database/database_service.dart';
import 'package:daily_rhythm/shared/services/database/repositories/checkin_repository.dart';
import 'package:daily_rhythm/shared/services/database/repositories/journal_repository.dart';
import 'package:daily_rhythm/shared/models/spending_entry.dart';
import 'package:daily_rhythm/shared/services/database/repositories/spending_repository.dart';
import 'package:daily_rhythm/shared/utils/date_utils.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:daily_rhythm/features/sleep/data/models/sleep_entry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_database.dart';

/// Scrolls [finder] fully into view, then taps it. Lazily built rows can
/// exist just off screen, where a tap would miss.
Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  late DatabaseService db;
  final today = dayOf(DateTime.now());
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await openTestDatabase();
    // Midday, so a run in the small hours doesn't open on yesterday.
    TodayScreen.clock = () => today.add(const Duration(hours: 12));
  });
  tearDown(() async {
    TodayScreen.clock = DateTime.now;
    await closeTestDatabase();
  });

  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1170, 2532); // 390×844 at 3×
    tester.view.devicePixelRatio = 3;
    // The plant sways unless reduced motion is on; tests can't settle on a loop.
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(ProviderScope(child: MaterialApp(home: screen)));
    await tester.pumpAndSettle();
  }

  testWidgets('today opens titled Today, asking how it is going', (tester) async {
    await pump(tester, const TodayScreen());
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('How’s today going?'), findsOneWidget);
    expect(find.byTooltip('Next day'), findsOneWidget);
    expect(find.text('Back to today'), findsNothing);
  });

  testWidgets('check-in saves ratings relative to a usual day', (tester) async {
    await pump(tester, const TodayScreen());
    await tester.scrollUntilVisible(find.bySemanticsLabel('Stress much lower'), 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.bySemanticsLabel('Energy a bit higher'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Energy a bit higher'));
    await tester.tap(find.bySemanticsLabel('Stress much lower'));
    await tester.pumpAndSettle();
    final checkin = await CheckinRepository(db).forDay(today);
    expect((checkin?.energy, checkin?.stress, checkin?.focus), (1, -2, null));

    // Tapping the chosen one again takes it off; the others stay.
    await tester.tap(find.bySemanticsLabel('Energy a bit higher'));
    await tester.pumpAndSettle();
    final cleared = await CheckinRepository(db).forDay(today);
    expect((cleared?.energy, cleared?.stress), (null, -2));
  });

  testWidgets('tapping the day’s mood again clears it', (tester) async {
    await pump(tester, const TodayScreen());
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.bySemanticsLabel('Mood good'), 200, scrollable: scrollable);
    await tapVisible(tester, find.bySemanticsLabel('Mood good'));
    expect((await db.getMoodEntryByDate(today))?.moodLevel, 4);
    await tapVisible(tester, find.bySemanticsLabel('Mood good'));
    expect(await db.getMoodEntryByDate(today), isNull);
  });

  testWidgets('a good moment is saved and shown on the day', (tester) async {
    await pump(tester, const TodayScreen());
    await tester.scrollUntilVisible(find.text('Add a moment'), 200, scrollable: find.byType(Scrollable).first);
    await tapVisible(tester, find.text('Add a moment'));

    await tester.enterText(find.byType(TextField), 'Coffee with an old friend');
    await tester.tap(find.descendant(of: find.byType(MomentSheet), matching: find.text('Great')));
    await tester.pump();
    await tester.ensureVisible(find.text('Save moment'));
    await tester.tap(find.text('Save moment'));
    await tester.pumpAndSettle();

    final saved = (await JournalRepository(db).forDay(today)).single;
    expect((saved.text, saved.mood, saved.time), ('Coffee with an old friend', 5, null));
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Coffee with an old friend'), 200, scrollable: scrollable);
  });

  testWidgets('a moment can be changed, keeping its time, and deleted', (tester) async {
    final time = DateTime(today.year, today.month, today.day, 9, 15);
    await JournalRepository(db).save(JournalEntry(date: today, time: time, text: 'Coffe with Sam', mood: 4));
    await pump(tester, const TodayScreen());
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Coffe with Sam'), 200, scrollable: scrollable);
    await tapVisible(tester, find.text('Coffe with Sam'));
    expect(find.text('Edit moment'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Coffee with Sam');
    await tester.tap(find.descendant(of: find.byType(MomentSheet), matching: find.text('Great')));
    await tester.pump();
    await tester.ensureVisible(find.text('Save changes'));
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    final changed = (await JournalRepository(db).forDay(today)).single;
    expect((changed.text, changed.mood, changed.time), ('Coffee with Sam', 5, time));
    expect(find.text('09:15', findRichText: true), findsNothing, reason: 'moments show no clock time');

    await tester.scrollUntilVisible(find.text('Coffee with Sam'), 200, scrollable: scrollable);
    await tapVisible(tester, find.text('Coffee with Sam'));
    await tester.ensureVisible(find.text('Delete moment'));
    await tester.tap(find.text('Delete moment'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(await JournalRepository(db).forDay(today), isEmpty);
    expect(find.text('Coffee with Sam'), findsNothing);
  });

  testWidgets('sides sit under their meal; meals and snacks are counted apart', (tester) async {
    DateTime at(int h) => DateTime(today.year, today.month, today.day, h);
    final fillet = await db.createMealEntry(MealEntry(date: today, time: at(19), name: 'McFillet', price: 6.4));
    await db.createMealEntry(MealEntry(date: today, time: at(19), name: 'McWings', price: 3.6, sideOf: fillet));
    await db.createMealEntry(MealEntry(date: today, time: at(16), name: 'Kaya Toast', kind: MealKind.snack));
    await pump(tester, const TodayScreen());
    await tester.scrollUntilVisible(find.text('+ McWings'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('1 meal · 1 snack'), findsOneWidget);
    expect(find.text('Kaya Toast (snack)'), findsOneWidget);
    expect(find.byIcon(Icons.drag_indicator), findsNWidgets(2), reason: 'a side moves with its meal');
    expect(tester.getTopLeft(find.text('+ McWings')).dx, greaterThan(tester.getTopLeft(find.text('McFillet')).dx));
  });

  testWidgets('Today says how sleep and food are going, in their own tiles', (tester) async {
    final dayBefore = DateTime(today.year, today.month, today.day - 1);
    await db.saveSleepEntry(SleepEntry(date: dayBefore, sleepTime: DateTime(dayBefore.year, dayBefore.month, dayBefore.day, 2)));
    await db.saveSleepEntry(SleepEntry(date: today, wakeUpTime: DateTime(today.year, today.month, today.day, 7)));
    await db.createMealEntry(MealEntry(date: today, time: DateTime(today.year, today.month, today.day, 12), name: 'Fried Chicken'));
    await pump(tester, const TodayScreen());
    final sleep = find.textContaining('5h last night, well under your');
    await tester.scrollUntilVisible(sleep, 200, scrollable: find.byType(Scrollable).first);
    expect(sleep, findsOneWidget);
    final food = find.textContaining('Heavier food today');
    await tester.scrollUntilVisible(food, 200, scrollable: find.byType(Scrollable).first);
    // Each under its own tile: sleep's under Sleep, food's under Meals.
    expect(tester.getTopLeft(sleep).dy, lessThan(tester.getTopLeft(find.text('Meals')).dy));
    expect(tester.getTopLeft(food).dy, greaterThan(tester.getTopLeft(find.text('Meals')).dy));
    expect(find.text('Off track'), findsWidgets);
  });

  testWidgets('a cab ride logs from Today with its app, fare and why', (tester) async {
    await pump(tester, const TodayScreen());
    final cabs = find.text('Cabs');
    await tester.scrollUntilVisible(cabs, 200, scrollable: find.byType(Scrollable).first);
    await tapVisible(tester, cabs);
    expect(find.text('Cab ride'), findsOneWidget);
    await tester.tap(find.text('Gojek'));
    await tester.enterText(find.widgetWithText(TextField, 'Fare'), '14.50');
    await tester.tap(find.text('Raining'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final ride = (await SpendingRepository(db).forDay(today)).single;
    expect((ride.label, ride.amount, ride.category, ride.reasons.join()), ('Gojek', 14.5, SpendingEntry.cab, 'rain'));
    await tester.scrollUntilVisible(find.textContaining('Gojek ·'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('raining'), findsOneWidget);
    expect(find.text('\$14.50'), findsWidgets);
  });

  testWidgets('meals on Today can be dragged into another order', (tester) async {
    for (final (name, hour) in [('Kaya Toast', 8), ('Laksa', 19)]) {
      await db.createMealEntry(MealEntry(date: today, time: DateTime(today.year, today.month, today.day, hour), name: name, quantity: 1));
    }
    await pump(tester, const TodayScreen());
    await tester.scrollUntilVisible(find.text('Laksa'), 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    final handles = find.byIcon(Icons.drag_indicator);
    expect(handles, findsNWidgets(2));
    final gesture = await tester.startGesture(tester.getCenter(handles.last));
    await tester.pump(const Duration(milliseconds: 100));
    await gesture.moveBy(const Offset(0, -220));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect([for (final m in await db.getMealEntriesByDate(today)) m.name], ['Laksa', 'Kaya Toast']);
  });

  testWidgets('a moment’s tags are grouped by category, symptoms last', (tester) async {
    await pump(tester, const TodayScreen());
    await tester.scrollUntilVisible(find.text('Add a moment'), 200, scrollable: find.byType(Scrollable).first);
    await tapVisible(tester, find.text('Add a moment'));

    final sheet = find.byType(MomentSheet);
    final appointments = find.descendant(of: sheet, matching: find.text('Appointments'));
    final health = find.descendant(of: sheet, matching: find.text('Health'));
    expect(appointments, findsOneWidget);
    expect(health, findsOneWidget);
    expect(tester.getTopLeft(health).dy, greaterThan(tester.getTopLeft(appointments).dy));
    expect(find.descendant(of: sheet, matching: find.widgetWithText(FilterChip, 'Work')), findsOneWidget);
  });

  testWidgets('mood and activities are set for the day', (tester) async {
    await pump(tester, const TodayScreen());
    final scrollable = find.byType(Scrollable).first;

    await tester.scrollUntilVisible(find.bySemanticsLabel('Mood good'), 200, scrollable: scrollable);
    await tapVisible(tester, find.bySemanticsLabel('Mood good'));
    expect((await db.getMoodEntryByDate(today))?.moodLevel, 4);
    await tester.scrollUntilVisible(find.text('Activities'), 200, scrollable: scrollable);
    await tapVisible(tester, find.text('Activities'));
    await tapVisible(tester, find.widgetWithText(ChoiceChip, 'Work'));
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Work')).selected, isTrue);
    expect(await db.getActivityEntriesByDate(today), isEmpty, reason: 'nothing is saved before Save');
    await tapVisible(tester, find.widgetWithText(ChoiceChip, 'Work'));
    for (var i = 0; i < 10 && find.widgetWithText(ChoiceChip, 'Social Event').hitTestable().evaluate().isEmpty; i++) {
      await tester.drag(find.byType(ListView).last, const Offset(0, 200));
      await tester.pumpAndSettle();
    }
    await tapVisible(tester, find.widgetWithText(ChoiceChip, 'Social Event'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect([for (final e in await db.getActivityEntriesByDate(today)) e.tagId].length, 1, reason: 'Work was unpicked');

    expect(find.text('Social Event'), findsOneWidget);
  });

  testWidgets('in the small hours Today opens on yesterday until yesterday has its mood', (tester) async {
    final yesterday = today.subtract(const Duration(days: 1));
    TodayScreen.clock = () => today.add(const Duration(hours: 1, minutes: 30));
    await pump(tester, const TodayScreen());
    expect(find.text(DateFormat('EEEE d MMMM').format(yesterday)), findsOneWidget);
    expect(find.text('It’s past midnight, so this is still yesterday.'), findsOneWidget);

    await db.upsertMoodEntry(MoodEntry(date: yesterday, timestamp: yesterday, moodLevel: 4, emoji: ''));
    await pump(tester, const SizedBox());
    await pump(tester, const TodayScreen());
    expect(find.text(DateFormat('EEEE d MMMM').format(today)), findsOneWidget, reason: 'yesterday was wrapped up');
    expect(find.text('It’s past midnight, so this is still yesterday.'), findsNothing);
  });

  testWidgets('a past day\'s buttons fit a 360dp phone with large text', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await pump(tester, TodayScreen(day: today.subtract(const Duration(days: 3))));
    expect(tester.takeException(), isNull);
    expect(find.text('Back to today'), findsOneWidget);
  });

  testWidgets('from 5am Today opens on today', (tester) async {
    TodayScreen.clock = () => today.add(const Duration(hours: 5));
    await pump(tester, const TodayScreen());
    expect(find.text(DateFormat('EEEE d MMMM').format(today)), findsOneWidget);
  });

  testWidgets('Activities groups tags, chores on their own, and the day shows what was picked', (tester) async {
    await pump(tester, const TodayScreen());
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Activities'), 200, scrollable: scrollable);
    await tapVisible(tester, find.text('Activities'));
    expect(find.text('Chores'), findsOneWidget);
    await tapVisible(tester, find.widgetWithText(ChoiceChip, 'Change Bedsheets'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('1 tag'), 200, scrollable: scrollable);
    expect(find.descendant(of: find.byType(DayLogCard), matching: find.text('Change Bedsheets')), findsOneWidget, reason: 'the picked tag shows as a chip');
  });

  testWidgets('Sleep reads as last night: bed and wake times, how long, then tonight\'s bedtime', (tester) async {
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    await db.saveSleepEntry(SleepEntry(date: yesterday, sleepTime: DateTime(yesterday.year, yesterday.month, yesterday.day, 23, 30)));
    await db.saveSleepEntry(SleepEntry(
      date: today,
      wakeUpTime: DateTime(today.year, today.month, today.day, 7),
      totalHours: 7.5,
      sleepTime: DateTime(today.year, today.month, today.day, 23, 45),
    ));
    await pump(tester, const TodayScreen());
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('23:30 → 07:00'), 200, scrollable: scrollable);
    expect(find.text('7h 30m asleep last night'), findsOneWidget);
    expect(find.text('Bedtime tonight'), findsOneWidget);
    expect(find.text('23:45'), findsOneWidget);
  });

  testWidgets('going back from Activities without Save keeps the day as it was', (tester) async {
    await pump(tester, const TodayScreen());
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Activities'), 200, scrollable: scrollable);
    await tapVisible(tester, find.text('Activities'));
    await tapVisible(tester, find.widgetWithText(ChoiceChip, 'Work'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(await db.getActivityEntriesByDate(today), isEmpty);
  });

  testWidgets('meals are listed in the order they were added, first at the top', (tester) async {
    for (final (i, name) in ['Kaya toast', 'Chicken rice', 'Laksa'].indexed) {
      await db.createMealEntry(MealEntry(date: today, time: today.add(Duration(hours: 8 + i * 4)), name: name));
    }
    await pump(tester, const TodayScreen());
    await tester.scrollUntilVisible(find.text('Laksa'), 200, scrollable: find.byType(Scrollable).first);
    final ys = [for (final n in ['Kaya toast', 'Chicken rice', 'Laksa']) tester.getTopLeft(find.text(n)).dy];
    expect(ys, orderedEquals([...ys]..sort()));
  });

  testWidgets('the exercise row shows how hard the day was and what it burned', (tester) async {
    await db.createExerciseEntry(ExerciseEntry(date: today, timestamp: today, type: ExerciseType.run, distance: 5));
    await pump(tester, const TodayScreen());
    await tester.scrollUntilVisible(find.text('1 logged · ≈350 kcal burned'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('≈350 kcal burned'), findsOneWidget, reason: '5 km at the default 70 kg');
  });

  testWidgets('meals are listed and open the meal editor', (tester) async {
    await db.createMealEntry(MealEntry(date: today, time: DateTime.now(), name: 'Chicken rice', price: 4.5));
    await pump(tester, const TodayScreen());
    final scrollable = find.byType(Scrollable).first;

    await tester.scrollUntilVisible(find.text('Chicken rice'), 200, scrollable: scrollable);
    expect(find.text('1 meal \u00b7 health 3/5'), findsOneWidget, reason: 'chicken rice: a typical plate');
    expect(find.text('\$4.50'), findsNWidgets(2), reason: 'the day\'s spend in the headline, and the meal\'s price');
    expect(find.text('Health 3/5 · a typical plate'), findsOneWidget, reason: 'each meal says its own');
    await tester.ensureVisible(find.text('Chicken rice'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chicken rice'));
    await tester.pumpAndSettle();
    expect(find.byType(AddMealScreen), findsOneWidget);
  });

  testWidgets('each meal shows its calories, then its health score', (tester) async {
    await db.createMealEntry(MealEntry(date: today, time: DateTime.now(), name: 'Fried rice', calories: 650));
    await pump(tester, const TodayScreen());
    await tester.scrollUntilVisible(find.text('≈650 kcal · Health 2/5 · fried'), 200, scrollable: find.byType(Scrollable).first);
  });

  testWidgets('app opens on Today; Journal, Insights and Me are tabs, and + logs something', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(const ProviderScope(child: DailyRhythmApp()));
    await tester.pumpAndSettle();
    expect(find.text('How’s today going?'), findsOneWidget);
    for (final tab in ['Today', 'Journal', 'Insights', 'Me']) {
      expect(find.bySemanticsLabel(tab), findsOneWidget, reason: '$tab is a tab');
    }

    await tester.tap(find.text('Journal').last);
    await tester.pumpAndSettle();
    expect(find.text(DateFormat('MMMM').format(DateTime.now())), findsOneWidget);
    expect(find.byTooltip('Back to today'), findsNothing, reason: 'a tab has nothing to go back to');

    await tester.tap(find.bySemanticsLabel('Log something'));
    await tester.pumpAndSettle();
    for (final kind in ['Food or drink', 'Exercise', 'Sleep', 'Moment', 'Learning', 'Cab ride', 'Event or gift']) {
      expect(find.text(kind), findsOneWidget);
    }
    await tester.tap(find.text('Food or drink'));
    await tester.pumpAndSettle();
    expect(find.byType(AddMealScreen), findsOneWidget);
  });

  testWidgets('the arrows step through days, and edits go to the day shown', (tester) async {
    final yesterday = DateTime(today.year, today.month, today.day - 1);
    await db.createMealEntry(MealEntry(date: yesterday, time: yesterday, name: 'Chicken rice', price: 4));
    await db.createMealEntry(MealEntry(date: yesterday, time: yesterday, name: 'Apple'));
    await pump(tester, const TodayScreen());
    expect(tester.widget<IconButton>(find.ancestor(of: find.byTooltip('Next day'), matching: find.byType(IconButton))).onPressed, isNull,
        reason: 'no stepping into the future');

    await tester.tap(find.byTooltip('Previous day'));
    await tester.pumpAndSettle();
    expect(find.text('Yesterday'), findsOneWidget);
    final scrollable = find.byType(Scrollable).first;

    await tester.scrollUntilVisible(find.bySemanticsLabel('Mood good'), 200, scrollable: scrollable);
    await tapVisible(tester, find.bySemanticsLabel('Mood good'));
    expect((await db.getMoodEntryByDate(yesterday))?.moodLevel, 4);
    expect(await db.getMoodEntryByDate(today), isNull);

    await tester.scrollUntilVisible(find.text('Apple'), 200, scrollable: scrollable);
    expect(find.text('Chicken rice'), findsOneWidget);
    expect(find.text('\$4.00'), findsNWidgets(2), reason: 'headline and the meal');

    await tester.ensureVisible(find.text('Meals'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Meals'));
    await tester.pumpAndSettle();
    expect(tester.widget<AddMealScreen>(find.byType(AddMealScreen)).date, yesterday);
    await tester.pageBack();
    await tester.pumpAndSettle();

    final exercise = find.descendant(of: find.byType(DayLogCard), matching: find.text('Exercise'));
    await tester.ensureVisible(exercise);
    await tester.pumpAndSettle();
    await tester.tap(exercise);
    await tester.pumpAndSettle();
    expect(tester.widget<AddExerciseScreen>(find.byType(AddExerciseScreen)).date, yesterday);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Back to today'), -300, scrollable: scrollable);
    await tapVisible(tester, find.text('Back to today'));
    expect(find.text('Back to today'), findsNothing, reason: 'no jump button on today itself');
    await tester.scrollUntilVisible(find.text('Today'), -300, scrollable: scrollable);
  });

  testWidgets('weight is logged, changed and removed on the day', (tester) async {
    await pump(tester, const TodayScreen());
    final tile = find.text('Weight');
    await tester.scrollUntilVisible(tile, 300, scrollable: find.byType(Scrollable).first);
    await tapVisible(tester, tile);
    expect(find.text('Today\u2019s weight'), findsOneWidget);
    expect(find.text('Remove'), findsNothing, reason: 'nothing to remove yet');
    await tester.enterText(find.byType(TextField), '70.4');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('70.4 kg'), findsOneWidget);
    expect((await WeightRepository(db).on(today))?.value, 70.4);

    await tapVisible(tester, tile);
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(await WeightRepository(db).on(today), isNull);
    expect(find.text('70.4 kg'), findsNothing);
  });

  testWidgets('the month garden counts plants, and a plant opens its day', (tester) async {
    await db.upsertMoodEntry(MoodEntry(date: DateTime(2025, 6, 3), timestamp: DateTime(2025, 6, 3), moodLevel: 4, emoji: ''));
    await db.upsertMoodEntry(MoodEntry(date: DateTime(2025, 6, 4), timestamp: DateTime(2025, 6, 4), moodLevel: 3, emoji: ''));
    await pump(tester, GardenMonthScreen(month: DateTime(2025, 6, 4)));

    expect(find.text('2 plants'), findsOneWidget);
    expect(find.byType(PlantView), findsNWidgets(30));
    expect(find.textContaining(': a bit of everything'), findsOneWidget);

    await tester.tap(find.bySemanticsLabel(RegExp(r'^5 June, nothing logged')));
    await tester.pumpAndSettle();
    expect(tester.widget<TodayScreen>(find.byType(TodayScreen)).day, DateTime(2025, 6, 5));
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    expect(find.text('A quiet day'), findsOneWidget, reason: 'still picked on the way back');

    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    expect(find.text('May 2025 garden'), findsOneWidget);
    expect(find.text('0 plants'), findsOneWidget);
  });

  testWidgets('the month opens in Metrics, with its moments; the year of gardens opens months', (tester) async {
    await db.upsertMoodEntry(MoodEntry(date: DateTime(2025, 6, 3), timestamp: DateTime(2025, 6, 3), moodLevel: 4, emoji: ''));
    await JournalRepository(db).save(JournalEntry(date: DateTime(2025, 6, 3), text: 'Picnic at the reservoir', mood: 5));
    await pump(tester, GardenMonthScreen(month: DateTime(2025, 6, 4)));

    await tapVisible(tester, find.text('June in Metrics'));
    expect(find.text('June 2025'), findsWidgets, reason: 'Metrics opens on that month');
    expect(find.text('June’s garden'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('“Picnic at the reservoir”'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Tue 3 Jun 2025 · Great'), findsOneWidget);
    expect(find.text('1 moment written'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tapVisible(tester, find.text('2025’s gardens'));
    expect(find.text('A year of gardens'), findsOneWidget);
    await tester.scrollUntilVisible(find.bySemanticsLabel('June: 1 plant'), 300, scrollable: find.byType(Scrollable).first);
    await tapVisible(tester, find.bySemanticsLabel('June: 1 plant'));
    expect(find.byType(GardenMonthScreen), findsWidgets, reason: 'a month tile opens its calendar');
  });
}
