import 'package:daily_rhythm/features/exercise/data/models/exercise_entry.dart';
import 'package:daily_rhythm/features/meals/data/models/meal_entry.dart';
import 'package:daily_rhythm/features/metrics/data/models/metric_data.dart';
import 'package:daily_rhythm/features/metrics/data/services/insights_service.dart';
import 'package:daily_rhythm/features/profile/domain/profile.dart';
import 'package:daily_rhythm/features/sleep/data/models/sleep_entry.dart';
import 'package:daily_rhythm/shared/models/mood_entry.dart';
import 'package:daily_rhythm/shared/services/database/repositories/checkin_repository.dart';
import 'package:daily_rhythm/features/tags/data/models/tag.dart';
import 'package:daily_rhythm/shared/models/activity_entry.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_database.dart';

void main() {
  tearDown(closeTestDatabase);
  const range7to9 = ValueRange(7, 9);

  test('nights after alcohol are shorter; short nights go with lower energy', () async {
    final db = await openTestDatabase();
    // November 2026: in bed at 23:00, except after a beer (every 4th day),
    // up at 07:30 or, after a beer, 05:30. Energy is lower after the short nights.
    final days = [for (var d = 1; d <= 30; d++) DateTime(2026, 11, d)];
    for (final day in days) {
      final beerBefore = (day.day - 1) % 4 == 0 && day.day > 1;
      await db.saveSleepEntry(SleepEntry(
        date: day,
        wakeUpTime: day.add(Duration(hours: beerBefore ? 5 : 7, minutes: 30)),
        sleepTime: day.add(Duration(hours: day.weekday >= 5 && day.weekday <= 6 ? 24 : 23)),
      ));
      if (day.day % 4 == 0) {
        await db.createMealEntry(MealEntry(date: day, time: day.add(const Duration(hours: 21)), name: 'Tiger Beer', kind: MealKind.drink, alcohol: true));
      }
      await CheckinRepository(db).update(day, energy: beerBefore ? -1 : 1);
      await db.upsertMoodEntry(MoodEntry(date: day, timestamp: day, moodLevel: beerBefore ? 2 : 4, emoji: ''));
    }
    final range = DateRange(start: DateTime(2026, 11, 1), end: DateTime(2026, 11, 30), label: 'November 2026');
    final s = await InsightsService(db).sleep(range, sleepRange: range7to9);

    final alcohol = s.nights.firstWhere((a) => a.label == 'After alcohol');
    // Two hours shorter, give or take the later weekend bedtimes.
    expect(alcohol.difference, closeTo(-2, 0.3));
    expect(alcohol.withDays, 7);

    final short = s.nextDay.firstWhere((a) => a.label.startsWith('After a short night') && a.outcome.name == 'energy');
    expect((short.withAverage, short.withoutAverage), (-1.0, 1.0));

    // In bed at 23:00 on work nights, midnight on Friday and Saturday.
    expect(clockOf(s.bedtime!.mid), '23:00');
    expect(s.weekendBed! - s.weekdayBed!, closeTo(60, 25));

    final d = await InsightsService(db).day(range, sleepRange: range7to9);
    final slept = d.byOutcome['mood']!.firstWhere((a) => a.label == 'Slept 7h or more');
    expect((slept.withAverage, slept.withoutAverage), (4.0, 2.0));
  });

  test('too few days on a side say nothing', () {
    final days = [for (var i = 0; i < 10; i++) InsightDay(DateTime(2026, 11, i + 1))..mood = i < 2 ? 1 : 5..alcohol = i < 2];
    expect(compare(days, 'Had alcohol', (d) => d.alcohol, InsightsService.ratingOutcomes.first), isNull);
  });

  test('clock times either side of midnight average together', () {
    expect(clockOf((minutesAfterNoon(DateTime(2026, 1, 1, 23, 30)) + minutesAfterNoon(DateTime(2026, 1, 2, 0, 30))) / 2), '00:00');
  });

  test('move, food and money: streaks, meal times, price rises', () async {
    final db = await openTestDatabase();
    // November 2026: exercise on the 1st–5th and from the 20th; breakfast
    // at 08:00, dinner at 19:00; laksa goes from \$5 to \$6.
    for (var d = 1; d <= 30; d++) {
      final day = DateTime(2026, 11, d);
      if (d <= 5 || d >= 20) {
        await db.createExerciseEntry(ExerciseEntry(date: day, timestamp: day.add(const Duration(hours: 7)), type: ExerciseType.run, distance: 5, duration: const Duration(minutes: 30), exerciseName: 'Run'));
      }
      await db.createMealEntry(MealEntry(date: day, time: day.add(const Duration(hours: 8)), name: 'Kaya toast', price: 3));
      await db.createMealEntry(MealEntry(date: day, time: day.add(const Duration(hours: 19)), name: 'Laksa', price: d <= 15 ? 5 : 6));
    }
    final range = DateRange(start: DateTime(2026, 11, 1), end: DateTime(2026, 11, 30), label: 'November 2026');
    final service = InsightsService(db);

    final move = await service.move(range, sleepRange: range7to9);
    expect((move.exerciseDays, move.longestStreak, move.longestGap), (16, 11, 14));
    expect((move.runs, move.runKm, move.fastestPace), (16, 80.0, 360.0));

    final food = await service.food(range, sleepRange: range7to9);
    expect((food.firstMeal, food.lastMeal, food.noBreakfastDays, food.lateDays), (8 * 60.0, 19 * 60.0, 0, 0));
    expect(food.mealsPerDay, 2.0);

    final money = await service.money(range, sleepRange: range7to9);
    expect(money.habits.first.name, 'Laksa');
    expect(money.priceUps.single, (name: 'Laksa', was: 5.0, now: 6.0));
  });

  test('symptoms: days, the period before, and what goes with them; activities not done for a while', () async {
    final db = await openTestDatabase();
    final tags = {for (final t in await db.getAllTags()) t.name: t};
    final headache = tags.values.firstWhere((t) => t.knownKind == TagKind.symptom);
    final draw = tags['Draw']!;
    // November: a headache the day after each beer (every 4th day); one in October.
    for (var d = 1; d <= 30; d++) {
      final day = DateTime(2026, 11, d);
      await db.saveSleepEntry(SleepEntry(date: day, wakeUpTime: day.add(const Duration(hours: 7)), sleepTime: day.add(const Duration(hours: 23))));
      if (d % 4 == 0) await db.createMealEntry(MealEntry(date: day, time: day.add(const Duration(hours: 21)), name: 'Tiger Beer', kind: MealKind.drink, alcohol: true));
      if (d % 4 == 1 && d > 1) await db.createActivityEntry(ActivityEntry(date: day, timestamp: day, tagId: headache.id!));
    }
    await db.createActivityEntry(ActivityEntry(date: DateTime(2026, 10, 9), timestamp: DateTime(2026, 10, 9), tagId: headache.id!));
    final range = DateRange(start: DateTime(2026, 11, 1), end: DateTime(2026, 11, 30), label: 'November 2026');
    final h = await InsightsService(db).health(range, sleepRange: range7to9, before: DateRange.month(DateTime(2026, 10, 1)));
    expect((h.symptoms.single.name, h.symptoms.single.days.length, h.symptoms.single.before), (headache.name, 7, 1));
    final alcohol = h.links.firstWhere((a) => a.label == 'After alcohol the evening before');
    expect((alcohol.withAverage, alcohol.withoutAverage), (100.0, 0.0));

    // Draw every 3 days in September, then nothing.
    for (var d = 1; d <= 28; d += 3) {
      await db.createActivityEntry(ActivityEntry(date: DateTime(2026, 9, d), timestamp: DateTime(2026, 9, d), tagId: draw.id!));
    }
    final since = await InsightsService(db).sinceLast(today: DateTime(2026, 12, 13));
    final d = since.singleWhere((s) => s.name == 'Draw');
    expect((d.days, d.usualGap, d.uses), (DateTime(2026, 12, 13).difference(DateTime(2026, 9, 28)).inDays, 3.0, 10));
  });
}
