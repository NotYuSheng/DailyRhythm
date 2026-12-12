import '../../../../shared/models/spending_entry.dart';
import '../../../../shared/services/database/database_service.dart';
import '../../../../shared/utils/date_utils.dart';
import '../models/metric_data.dart';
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
  });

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
    final before = range.isAllTime ? null : _before(current);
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
    );
  }

  /// The same number of days just before [r].
  static DateRange _before(DateRange r) {
    final days = r.end.difference(r.start).inDays + 1;
    final end = DateTime(r.start.year, r.start.month, r.start.day - 1);
    return DateRange(start: DateTime(end.year, end.month, end.day - days + 1), end: end, label: 'Before');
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
