import 'package:daily_rhythm/core/theme/app_theme.dart';
import 'package:daily_rhythm/features/metrics/presentation/screens/metrics_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:daily_rhythm/features/exercise/data/models/exercise_entry.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:daily_rhythm/shared/models/mood_entry.dart';
import 'package:daily_rhythm/features/today/presentation/today_screen.dart';
import 'package:daily_rhythm/features/profile/data/weight_repository.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:material_ui/material_ui.dart';

import 'package:daily_rhythm/shared/models/spending_entry.dart';
import 'package:daily_rhythm/shared/services/database/repositories/spending_repository.dart';

import 'package:daily_rhythm/features/journal/data/models/journal_entry.dart';
import 'package:daily_rhythm/shared/services/database/repositories/journal_repository.dart';

import 'package:daily_rhythm/shared/models/activity_entry.dart';
import 'package:daily_rhythm/features/tags/data/models/tag.dart';

import '../helpers/test_database.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await openTestDatabase();
  });
  tearDown(closeTestDatabase);

  testWidgets('every time range is on screen on a 360dp phone and selectable', (tester) async {
    stillGarden(tester);
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(theme: AppTheme.lightTheme, home: const MetricsScreen()),
    ));
    await tester.pumpAndSettle();

    const screenWidth = 360.0;
    for (final label in ['Week', 'Month', 'Year', 'All']) {
      final rect = tester.getRect(find.text(label));
      expect(rect.left, greaterThanOrEqualTo(0), reason: '$label starts off-screen');
      expect(rect.right, lessThanOrEqualTo(screenWidth), reason: '$label runs off-screen');
    }

    await tester.tap(find.text('Year'));
    await tester.pumpAndSettle();
    expect(find.text('${DateTime.now().year}'), findsOneWidget);
  });

  testWidgets('arrows step back to the first entry and forward to today', (tester) async {
    stillGarden(tester);
    final db = await openTestDatabase();
    final lastYear = DateTime.now().year - 1;
    await db.upsertMoodEntry(MoodEntry(date: DateTime(lastYear, 6, 1), timestamp: DateTime(lastYear, 6, 1), moodLevel: 3, emoji: ''));
    await tester.pumpWidget(ProviderScope(child: MaterialApp(theme: AppTheme.lightTheme, home: const MetricsScreen())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Year'));
    await tester.pumpAndSettle();

    await openArea(tester, 'Sleep');
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.chevron_right)).onPressed, isNull, reason: 'nothing after today');
    expect(find.text('Every day of the year'), findsNothing, reason: 'nothing logged this year');
    await tester.tap(find.byTooltip('Previous year'));
    await tester.pumpAndSettle();
    expect(find.text('$lastYear'), findsOneWidget);
    // A year's own view: every day, and a row per month.
    expect(find.text('Every day of the year'), findsOneWidget);
    final scrollable = find.byType(Scrollable).first;
    await openArea(tester, 'Money');
    await tester.scrollUntilVisible(find.text('Month by month'), 300, scrollable: scrollable);
    await tester.scrollUntilVisible(find.byTooltip('Next year'), -300, scrollable: scrollable);
    expect(tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.chevron_left)).onPressed, isNull, reason: 'nothing before the first entry');
    await tester.tap(find.byTooltip('Next year'));
    await tester.pumpAndSettle();
    expect(find.text('${lastYear + 1}'), findsOneWidget);
  });

  testWidgets('every period has its overview, grouped to fit', (tester) async {
    stillGarden(tester);
    final db = await openTestDatabase();
    final today = DateTime.now();
    final day = DateTime(today.year, today.month, today.day);
    await db.upsertMoodEntry(MoodEntry(date: day, timestamp: day, moodLevel: 4, emoji: ''));
    await tester.pumpWidget(ProviderScope(child: MaterialApp(theme: AppTheme.lightTheme, home: const MetricsScreen())));
    await tester.pumpAndSettle();

    final scrollable = find.byType(Scrollable).first;
    for (final (period, grid, table) in [
      ('Week', 'Every day of the week', 'Day by day'),
      ('Month', 'Every day of the month', 'Week by week'),
      ('Year', 'Every day of the year', 'Month by month'),
      ('All', 'Every week since you started', 'Year by year'),
    ]) {
      await tester.scrollUntilVisible(find.text(period), -300, scrollable: scrollable);
      await tester.tap(find.text(period));
      await tester.pumpAndSettle();
      // The glance sits above the areas; All time has nothing before it.
      expect(find.text('Good'), findsOneWidget);
      expect(find.textContaining('than before'), findsNothing);
      await openArea(tester, 'Mood');
      await tester.scrollUntilVisible(find.text(grid), 300, scrollable: scrollable);
      await openArea(tester, 'Exercise');
      await tester.scrollUntilVisible(find.text(table), 300, scrollable: scrollable);
      await openArea(tester, 'Overview');
    }
  });

  testWidgets('a grid square shows its value on tap and opens the day on double-tap', (tester) async {
    stillGarden(tester);
    final db = await openTestDatabase();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    await db.upsertMoodEntry(MoodEntry(date: today, timestamp: today, moodLevel: 4, emoji: ''));
    await tester.pumpWidget(ProviderScope(child: MaterialApp(theme: AppTheme.lightTheme, home: const MetricsScreen())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Week'));
    await tester.pumpAndSettle();
    await openArea(tester, 'Mood');

    final label = DateFormat('EEE d MMM y').format(today);
    final square = find.byWidgetPredicate((w) => w is Tooltip && (w.message ?? '').startsWith(label));
    await tester.ensureVisible(square);
    await tester.pumpAndSettle();
    await tester.tap(square);
    await tester.pump(const Duration(milliseconds: 400)); // past the double-tap wait
    await tester.pumpAndSettle();
    expect(find.text('$label\nMood: Good\nDouble-tap to open the day'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();

    await tester.tap(square);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(square);
    // Today's plant sways for ever, so pump the page transition through.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(TodayScreen), findsOneWidget);
  });

  testWidgets('Metrics checks the last 7 days against the weekly guide', (tester) async {
    stillGarden(tester);
    SharedPreferences.setMockInitialValues({});
    final db = await openTestDatabase();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    await db.createExerciseEntry(ExerciseEntry(
      date: today, timestamp: today, type: ExerciseType.run, runType: RunType.flat, distance: 5, duration: const Duration(minutes: 30),
    ));
    await tester.pumpWidget(ProviderScope(child: MaterialApp(theme: AppTheme.lightTheme, home: const MetricsScreen())));
    await tester.pumpAndSettle();
    // The glance's exercise tile opens the area.
    expect(find.text('1 day'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel(RegExp('^Exercise: 1 day')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Your last 7 days'), 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.text('60 of 150'), findsOneWidget);
    expect(find.text('0 of 2'), findsOneWidget);
    expect(find.text('90 more active minutes would reach your 150 a week.'), findsOneWidget);
  });

  testWidgets('Money shows food, events and cabs with why; cabs are not events', (tester) async {
    stillGarden(tester);
    final db = await openTestDatabase();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final repo = SpendingRepository(db);
    await repo.save(SpendingEntry(date: today, label: 'Grab', amount: 12, currency: 'SGD', category: SpendingEntry.cab, reasons: const ['late', 'rain']));
    await repo.save(SpendingEntry(date: today, label: 'Grab', amount: 8, currency: 'SGD', category: SpendingEntry.cab, reasons: const ['late']));
    await repo.save(SpendingEntry(date: today, label: 'Wedding gift', amount: 100, currency: 'SGD', category: SpendingEntry.gift));
    await tester.pumpWidget(ProviderScope(child: MaterialApp(theme: AppTheme.lightTheme, home: const MetricsScreen())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Week'));
    await tester.pumpAndSettle();
    await openArea(tester, 'Money');
    final scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.text('Why a cab'), 300, scrollable: scrollable);
    expect(find.text('\$120 in all'), findsOneWidget);
    expect(find.text('2 rides, about \$10 each'), findsOneWidget);
    expect(find.text('Running late 2'), findsOneWidget);
    expect(find.text('Raining 1'), findsOneWidget);
    // The day-by-day table's events leave the cabs out.
    expect(find.text('\$100'), findsWidgets);
    expect(find.text('\$120'), findsNothing);
  });

  testWidgets('Food has calories and health, Money only spending', (tester) async {
    stillGarden(tester);
    await tester.pumpWidget(ProviderScope(child: MaterialApp(theme: AppTheme.lightTheme, home: const MetricsScreen())));
    await tester.pumpAndSettle();
    await openArea(tester, 'Food');
    expect(find.widgetWithText(ChoiceChip, 'Calories'), findsWidgets);
    expect(find.widgetWithText(ChoiceChip, 'Spending'), findsNothing);
    await openArea(tester, 'Money');
    expect(find.widgetWithText(ChoiceChip, 'Calories'), findsNothing);
    expect(find.widgetWithText(ChoiceChip, 'Health'), findsOneWidget, reason: 'only the Health tab');
  });

  testWidgets('every moment of the period is a tap away, each opening its day', (tester) async {
    stillGarden(tester);
    final db = await openTestDatabase();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    for (final t in ['Bus was late', 'Rain all day']) {
      await JournalRepository(db).save(JournalEntry(date: today, text: t, createdAt: now));
    }
    await tester.pumpWidget(ProviderScope(child: MaterialApp(theme: AppTheme.lightTheme, home: const MetricsScreen())));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('See all 2'), 300, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('See all 2'));
    await tester.pumpAndSettle();
    expect(find.text('“Bus was late”'), findsOneWidget);
    await tester.tap(find.text('“Rain all day”'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(TodayScreen), findsOneWidget);
  });

  testWidgets('a top activity opens to its days, and a day opens', (tester) async {
    stillGarden(tester);
    final db = await openTestDatabase();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final yesterday = today.subtract(const Duration(days: 1));
    // All time: both days are in it, whatever today is.
    final swim = await db.createTag(Tag(name: 'Swimming', emoji: 'tag', category: 'Activity'));
    for (final d in [today, yesterday]) {
      await db.createActivityEntry(ActivityEntry(date: d, timestamp: d, tagId: swim));
    }
    await tester.pumpWidget(ProviderScope(child: MaterialApp(theme: AppTheme.lightTheme, home: const MetricsScreen())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Swimming'), 300, scrollable: find.byType(Scrollable).first);
    final label = DateFormat('EEE d MMM y').format(yesterday);
    expect(find.text(label), findsNothing);
    await tester.tap(find.text('Swimming'));
    await tester.pumpAndSettle();
    expect(find.text(DateFormat('EEE d MMM y').format(today)), findsOneWidget);
    await tester.ensureVisible(find.text(label));
    await tester.tap(find.text(label));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(TodayScreen), findsOneWidget);
  });

  testWidgets('exercise compares days a week with the whole period before', (tester) async {
    stillGarden(tester);
    final db = await openTestDatabase();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // Two days in last year's December (31 days): 0.5 a week.
    final lastYear = now.year - 1;
    for (final d in [DateTime(lastYear, 12, 3), DateTime(lastYear, 12, 20)]) {
      await db.createExerciseEntry(ExerciseEntry(date: d, timestamp: d, type: ExerciseType.run, distance: 3, duration: const Duration(minutes: 20)));
    }
    await db.createExerciseEntry(ExerciseEntry(date: today, timestamp: today, type: ExerciseType.run, distance: 3, duration: const Duration(minutes: 20)));
    await tester.pumpWidget(ProviderScope(child: MaterialApp(theme: AppTheme.lightTheme, home: const MetricsScreen())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Year'));
    await tester.pumpAndSettle();
    final days = DateTime(now.year, now.month, now.day).difference(DateTime(now.year)).inDays + 1;
    final rate = (1 / days * 7).toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
    final before = (2 / 365 * 7).toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
    expect(find.text('$rate a week, $before last year'), findsOneWidget);
  });

  testWidgets('Metrics shows weight with its change; it is logged on Today', (tester) async {
    stillGarden(tester);
    SharedPreferences.setMockInitialValues({});
    final db = await openTestDatabase();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    await WeightRepository(db).log(today.subtract(const Duration(days: 3)), 60);
    await WeightRepository(db).log(today, 60.8);
    await tester.pumpWidget(ProviderScope(child: MaterialApp(theme: AppTheme.lightTheme, home: const MetricsScreen())));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    await openArea(tester, 'Exercise');
    await tester.scrollUntilVisible(find.textContaining('60.8 kg on'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('+0.8 kg since'), findsOneWidget);
    expect(find.text('Log weight'), findsNothing);
  });
}

/// Opens an area of Insights by its chip, scrolling back up to it.
Future<void> openArea(WidgetTester tester, String name) async {
  final chip = find.widgetWithText(ChoiceChip, name).first;
  await tester.scrollUntilVisible(chip, -300, scrollable: find.byType(Scrollable).first);
  await tester.tap(chip);
  await tester.pumpAndSettle();
}

/// The garden scene moves forever; tests see it still, as with reduced
/// motion, so pumpAndSettle can settle.
void stillGarden(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
}
