import '../../../../shared/models/spending_entry.dart';
import '../../../../shared/services/database/database_service.dart';
import '../../../../shared/utils/date_utils.dart';
import '../models/metric_data.dart';
import 'level_report.dart';
import 'metrics_service.dart';

/// A period at a glance, each against the period before (null for all
/// time, or when nothing was logged then).
class Glance {
  const Glance({
    this.sleepHours,
    this.sleepHoursBefore,
    this.mood,
    this.moodBefore,
    this.exerciseDays = 0,
    this.exerciseDaysBefore,
    this.foodSpend = 0,
    this.foodSpendBefore,
    this.cabSpend = 0,
    this.cabRides = 0,
    this.cabRidesBefore,
    this.cabReasons = const {},
    this.eventSpend = 0,
    this.days = 1,
    this.daysBefore,
  });

  /// Days the period covers so far (cut at today), and the whole period
  /// before; counts are compared as rates, so months of different lengths
  /// and a month still going compare fairly.
  final int days;
  final int? daysBefore;

  double get exercisePerWeek => exerciseDays / days * 7;
  double? get exercisePerWeekBefore => exerciseDaysBefore == null || daysBefore == null ? null : exerciseDaysBefore! / daysBefore! * 7;
  double get foodPerDay => foodSpend / days;
  double? get foodPerDayBefore => foodSpendBefore == null || daysBefore == null ? null : foodSpendBefore! / daysBefore!;

  /// Average hours asleep a night; null when no nights.
  final double? sleepHours, sleepHoursBefore;

  /// Average mood, 1–5; null when none rated.
  final double? mood, moodBefore;

  final int exerciseDays;
  final int? exerciseDaysBefore;

  /// Dollars (SGD) on food.
  final double foodSpend;
  final double? foodSpendBefore;

  final double cabSpend;
  final int cabRides;
  final int? cabRidesBefore;

  /// Why cabs were taken, most common first ([SpendingEntry.cabReasons] keys).
  final Map<String, int> cabReasons;

  /// Events, gifts and other spending that isn't food or cabs.
  final double eventSpend;
}

class GlanceService {
  GlanceService(this._db);

  final DatabaseService _db;

  Future<Glance> glanceFor(DateRange range) async {
    final first = range.isAllTime ? await _db.firstLoggedDay() : null;
    final current = DateRange(start: dayOf(first ?? range.start), end: dayOf(range.end), label: range.label);
    // The calendar period before (all of last month), not the same number
    // of days just before.
    final before = switch (previousPeriod(range)) {
      final p? => DateRange(start: dayOf(p.start), end: dayOf(p.end), label: p.label),
      null => null,
    };
    final metrics = MetricsService(_db);
    final sleep = await metrics.calculateSleepMetrics(current, previousRange: before);
    final mood = await metrics.calculateMoodMetrics(current, previousRange: before);
    final now = await _counts(current);
    final then = before == null ? null : await _counts(before);
    return Glance(
      sleepHours: sleep.dailyData.isEmpty ? null : sleep.averageHours,
      sleepHoursBefore: sleep.previousAverageHours,
      mood: mood.dailyData.isEmpty ? null : mood.averageMood,
      moodBefore: mood.previousAverageMood,
      exerciseDays: now.exerciseDays,
      exerciseDaysBefore: then?.exerciseDays,
      foodSpend: now.food,
      foodSpendBefore: then == null || then.food == 0 ? null : then.food,
      cabSpend: now.cabSpend,
      cabRides: now.cabRides,
      cabRidesBefore: then?.cabRides,
      cabReasons: now.reasons,
      eventSpend: now.events,
      days: current.end.difference(current.start).inDays + 1,
      daysBefore: before == null ? null : before.end.difference(before.start).inDays + 1,
    );
  }

  Future<({int exerciseDays, double food, double cabSpend, int cabRides, Map<String, int> reasons, double events})> _counts(DateRange r) async {
    final db = await _db.database;
    final to = DateTime(r.end.year, r.end.month, r.end.day + 1);
    final args = [r.start.toIso8601String(), to.toIso8601String()];
    const inRange = 'date >= ? AND date < ?';
    num first(List<Map<String, Object?>> rows, String key) => (rows.first[key] as num?) ?? 0;
    final exercise = await db.rawQuery('SELECT COUNT(DISTINCT substr(date, 1, 10)) AS n FROM exercise_entries WHERE $inRange', args);
    final food = await db.rawQuery("SELECT SUM(price) AS total FROM meal_entries WHERE $inRange AND price IS NOT NULL AND currency = 'SGD'", args);
    final cabs = await db.rawQuery(
      "SELECT amount, reasons FROM spending_entries WHERE $inRange AND category = '${SpendingEntry.cab}' AND currency = 'SGD'",
      args,
    );
    final events = await db.rawQuery(
      "SELECT SUM(amount) AS total FROM spending_entries WHERE $inRange AND COALESCE(category, '') != '${SpendingEntry.cab}' AND currency = 'SGD' AND amount > 0",
      args,
    );
    final reasons = <String, int>{};
    var cabSpend = 0.0;
    for (final c in cabs) {
      cabSpend += (c['amount'] as num?)?.toDouble() ?? 0;
      for (final r in ((c['reasons'] as String?) ?? '').split(',')) {
        if (r.isNotEmpty) reasons[r] = (reasons[r] ?? 0) + 1;
      }
    }
    final sorted = Map.fromEntries(reasons.entries.toList()..sort((a, b) => b.value.compareTo(a.value)));
    return (
      exerciseDays: first(exercise, 'n').toInt(),
      food: first(food, 'total').toDouble(),
      cabSpend: cabSpend,
      cabRides: cabs.length,
      reasons: sorted,
      events: first(events, 'total').toDouble(),
    );
  }
}
