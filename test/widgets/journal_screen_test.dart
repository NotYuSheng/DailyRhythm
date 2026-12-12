import 'package:daily_rhythm/features/journal/data/models/journal_entry.dart';
import 'package:daily_rhythm/features/journal/presentation/journal_screen.dart';
import 'package:daily_rhythm/features/meals/data/models/meal_entry.dart';
import 'package:daily_rhythm/features/today/presentation/today_screen.dart';
import 'package:daily_rhythm/shared/models/mood_entry.dart';
import 'package:daily_rhythm/shared/services/database/database_service.dart';
import 'package:daily_rhythm/shared/services/database/repositories/journal_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_database.dart';

void main() {
  late DatabaseService db;
  // Mid-month, so the days before are in the same month.
  final now = DateTime(2026, 6, 15, 12);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await openTestDatabase();
    JournalScreen.clock = () => now;
    TodayScreen.clock = () => now;
  });
  tearDown(() async {
    JournalScreen.clock = DateTime.now;
    TodayScreen.clock = DateTime.now;
    await closeTestDatabase();
  });

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const ProviderScope(child: MaterialApp(home: JournalScreen())));
    await tester.pumpAndSettle();
  }

  testWidgets('the month shows each day’s mood and moments, and lists logged days newest first', (tester) async {
    final d10 = DateTime(2026, 6, 10), d12 = DateTime(2026, 6, 12);
    await db.upsertMoodEntry(MoodEntry(date: d10, timestamp: d10, moodLevel: 2, emoji: ''));
    await db.upsertMoodEntry(MoodEntry(date: d12, timestamp: d12, moodLevel: 5, emoji: ''));
    await JournalRepository(db).save(JournalEntry(date: d12, text: 'Beach day with friends', mood: 5));
    await db.createMealEntry(MealEntry(date: d10, time: d10, name: 'Laksa'));
    await pump(tester);

    expect(find.text('June'), findsOneWidget);
    expect(find.bySemanticsLabel('12 June, mood great, 1 moment'), findsOneWidget);
    expect(find.bySemanticsLabel('10 June, mood bad'), findsOneWidget);
    expect(find.bySemanticsLabel('11 June, nothing logged'), findsOneWidget);
    expect(find.bySemanticsLabel('20 June, not yet'), findsOneWidget);
    expect(find.text('2 days logged'), findsOneWidget);

    final beach = find.text('Beach day with friends');
    await tester.scrollUntilVisible(beach, 200, scrollable: find.byType(Scrollable).first);
    expect(tester.getTopLeft(beach).dy, lessThan(tester.getTopLeft(find.text('1 meal')).dy), reason: 'newest first');

    await tester.tap(beach);
    await tester.pumpAndSettle();
    expect(find.byType(TodayScreen), findsOneWidget);
    expect(find.text(DateFormat('EEEE d MMMM').format(d12)), findsOneWidget);
  });

  testWidgets('months step back and not past this one', (tester) async {
    await pump(tester);
    final next = find.ancestor(of: find.byTooltip('Next month'), matching: find.byType(IconButton));
    expect(tester.widget<IconButton>(next).onPressed, isNull);
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    expect(find.text('May'), findsOneWidget);
    expect(find.text('Nothing logged yet'), findsOneWidget);
    expect(find.text('Nothing was logged this month. Quiet months are fine.'), findsOneWidget);
  });
}
