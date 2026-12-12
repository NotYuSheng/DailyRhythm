import 'dart:math' as math;

import '../../../../shared/services/database/database_service.dart';
import '../../../../shared/services/database/repositories/checkin_repository.dart';
import '../../../../shared/services/database/repositories/health_repository.dart';
import '../../../../shared/utils/date_utils.dart';
import '../../../garden/data/garden_repository.dart';
import '../../../meals/data/models/meal_entry.dart';
import '../../../meals/domain/drinks.dart';
import '../../../profile/domain/profile.dart';
import '../../../tags/data/models/tag.dart';
import '../models/metric_data.dart';

/// What one day held, for comparing days with and without something.
class InsightDay {
  InsightDay(this.date);

  final DateTime date;

  /// The night that ended this morning: its length, and when it began and
  /// ended (bedtime on the evening before).
  double? sleepHours;
  DateTime? bedtime;
  DateTime? wake;

  int? mood;
  int? energy;
  int? stress;
  int? focus;
  double? steps;

  /// How hard the day's exercise was, 1–5; null without any.
  int? effort;

  /// How healthy the day's food was, 1–5; null without meals.
  double? diet;
  double? restingHr;

  /// Activity tags, routine ones included.
  Set<String> tags = {};

  /// Evening things, for the night after: a drink with alcohol, a meal
  /// in the last three hours before bed, caffeine after 14:00, and hard
  /// exercise from 17:00.
  bool alcohol = false;
  bool lateMeal = false;
  bool lateCaffeine = false;
  bool eveningHardExercise = false;

  /// Bedtime tonight, which starts the next day's night.
  DateTime? bedTonight;
}

/// An outcome on days with something against days without it. Says what
/// went together, never what caused what.
class Association {
  const Association({
    required this.label,
    required this.outcome,
    required this.withDays,
    required this.withoutDays,
    required this.withAverage,
    required this.withoutAverage,
  });

  /// What the days had: "After alcohol", "On days with Gym".
  final String label;

  /// What was compared on those days.
  final Outcome outcome;
  final int withDays;
  final int withoutDays;
  final double withAverage;
  final double withoutAverage;

  double get difference => withAverage - withoutAverage;

  /// Fewer days than this on either side say too little.
  static const minDays = 4;
}

/// How an outcome is measured and worded.
class Outcome {
  const Outcome(this.name, this.value, {required this.format, required this.threshold, this.unit = 'days', this.higherIsBetter = true});

  final String name;
  final double? Function(InsightDay day) value;
  final String Function(double v) format;

  /// A difference smaller than this isn't worth a line.
  final double threshold;

  /// What the days are called: "nights", "days".
  final String unit;

  /// For stress, lower is better; for the arrow's colour, nothing else.
  final bool higherIsBetter;
}

/// Compares [outcome] on days where [has] is true against days where it's
/// false (null leaves a day out). Null when either side has too few days
/// or the difference is too small to mention.
Association? compare(List<InsightDay> days, String label, bool? Function(InsightDay d) has, Outcome outcome) {
  final yes = <double>[], no = <double>[];
  for (final d in days) {
    final v = outcome.value(d);
    final h = has(d);
    if (v == null || h == null) continue;
    (h ? yes : no).add(v);
  }
  if (yes.length < Association.minDays || no.length < Association.minDays) return null;
  double mean(List<double> v) => v.reduce((a, b) => a + b) / v.length;
  final a = Association(label: label, outcome: outcome, withDays: yes.length, withoutDays: no.length, withAverage: mean(yes), withoutAverage: mean(no));
  return a.difference.abs() < outcome.threshold ? null : a;
}

/// The biggest differences first, then the ones on most days.
List<Association> ranked(Iterable<Association?> found, {int max = 6}) {
  final list = [for (final a in found) ?a]
    ..sort((a, b) {
      final d = b.difference.abs().compareTo(a.difference.abs());
      return d != 0 ? d : b.withDays.compareTo(a.withDays);
    });
  return list.take(max).toList();
}

/// When a clock time falls, in minutes after noon, so times either side of
/// midnight sort and average together.
int minutesAfterNoon(DateTime t) => ((t.hour - 12) % 24) * 60 + t.minute;

/// A time from minutes after noon.
String clockOf(num minutes) {
  final m = (minutes.round() + 12 * 60) % (24 * 60);
  return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
}

/// A clock range people usually keep: the middle half of [times].
({double low, double mid, double high, double spread})? window(List<int> times) {
  if (times.length < 4) return null;
  final sorted = [...times]..sort();
  double at(double q) => sorted[((sorted.length - 1) * q).round()].toDouble();
  final mean = sorted.reduce((a, b) => a + b) / sorted.length;
  final spread = math.sqrt(sorted.map((t) => (t - mean) * (t - mean)).reduce((a, b) => a + b) / sorted.length);
  return (low: at(0.25), mid: at(0.5), high: at(0.75), spread: spread);
}

/// Sleep at a glance: when, how regular, the weekend shift, the last
/// week's total against the range, and what goes with longer or shorter
/// nights and with the day after.
class SleepInsights {
  const SleepInsights({
    required this.range,
    this.bedtime,
    this.wake,
    this.weekdayWake,
    this.weekendWake,
    this.weekdayBed,
    this.weekendBed,
    this.lastWeekHours,
    this.lastWeekNights = 0,
    this.nights = const [],
    this.nextDay = const [],
    this.nightCount = 0,
  });

  final ValueRange range;
  final ({double low, double mid, double high, double spread})? bedtime;
  final ({double low, double mid, double high, double spread})? wake;

  /// Average wake and bedtime, as minutes after noon, on work days and on
  /// weekends (wake on Saturday and Sunday; bed on Friday and Saturday).
  final double? weekdayWake, weekendWake, weekdayBed, weekendBed;

  /// The last 7 nights to the period's end: hours slept over the nights
  /// logged.
  final double? lastWeekHours;
  final int lastWeekNights;

  /// What goes with longer or shorter nights.
  final List<Association> nights;

  /// What goes with how the next day was rated.
  final List<Association> nextDay;
  final int nightCount;
}

/// Mood, energy, stress or focus against everything else logged.
class DayInsights {
  const DayInsights({required this.byOutcome, required this.dayCount});

  final Map<String, List<Association>> byOutcome;
  final int dayCount;
}

class InsightsService {
  InsightsService(this._db);

  final DatabaseService _db;

  static final _caffeine = RegExp(r'\b(kopi|coffee|latte|cappuccino|americano|espresso|mocha|macchiato|teh|tea|coke|cola|pepsi|red bull|energy drink)\b', caseSensitive: false);

  /// Each day of [range] (all time from the first entry), with the day
  /// before so the first night has its evening.
  Future<List<InsightDay>> days(DateRange range) async {
    final first = range.isAllTime ? await _db.firstLoggedDay() : null;
    final today = dayOf(DateTime.now());
    final start = dayOf(first ?? range.start);
    final end = dayOf(range.end).isAfter(today) ? today : dayOf(range.end);
    final before = DateTime(start.year, start.month, start.day - 1);
    final byDay = <DateTime, InsightDay>{};
    for (var d = before; !d.isAfter(end); d = DateTime(d.year, d.month, d.day + 1)) {
      byDay[d] = InsightDay(d);
    }
    InsightDay? on(DateTime d) => byDay[dayOf(d)];

    final activityTags = {for (final t in await _db.getAllTags()) if (t.knownKind == TagKind.activity) t.name};
    for (final l in await GardenRepository(_db).logsInRange(before, end)) {
      final d = on(l.date);
      if (d == null) continue;
      d
        ..sleepHours = l.sleepHours
        ..mood = l.dayMood
        ..steps = l.steps
        ..effort = l.effort
        ..diet = l.diet
        ..tags = {for (final t in l.tagNames) if (activityTags.contains(t)) t};
    }
    final sleep = {for (final e in await _db.getSleepEntriesInRange(DateTime(before.year, before.month, before.day - 1), end)) dayOf(e.date): e};
    for (final d in byDay.values) {
      final e = sleep[d.date];
      d.wake = e?.wakeUpTime;
      d.bedTonight = e?.sleepTime;
      d.bedtime = sleep[DateTime(d.date.year, d.date.month, d.date.day - 1)]?.sleepTime;
    }
    for (final c in await CheckinRepository(_db).inRange(before, end)) {
      on(c.date)
        ?..energy = c.energy
        ..stress = c.stress
        ..focus = c.focus;
    }
    for (final m in await HealthRepository(_db).series('resting_hr', before, end)) {
      on(m.date)?.restingHr = m.value;
    }
    for (final m in await _db.getMealEntriesInRange(before, end)) {
      final d = on(m.date);
      if (d == null) continue;
      if (m.alcohol) d.alcohol = true;
      if (!m.timeKnown) continue;
      final caffeinated = (m.kind == MealKind.drink || Drinks.isDrink(m.name)) && _caffeine.hasMatch(m.name);
      if (caffeinated && m.time.hour >= 14) d.lateCaffeine = true;
      final bed = d.bedTonight;
      if (bed != null && m.kind != MealKind.drink && !m.isSide) {
        final gap = bed.difference(m.time).inMinutes;
        if (gap >= 0 && gap <= 180) d.lateMeal = true;
      }
    }
    for (final x in await _db.getExerciseEntriesInRange(before, end)) {
      if (x.timeKnown && x.timestamp.hour >= 17 && (x.rpe ?? 0) >= 7) on(x.date)?.eveningHardExercise = true;
    }
    return byDay.values.toList();
  }

  Future<SleepInsights> sleep(DateRange range, {required ValueRange sleepRange}) async {
    final all = await days(range);
    final inRange = all.skip(1).toList(); // the first is the evening before
    final bedTimes = [for (final d in inRange) if (d.bedtime case final b?) minutesAfterNoon(b)];
    final wakeTimes = [for (final d in inRange) if (d.wake case final w? when w.hour < 15) minutesAfterNoon(w)];
    double? avg(Iterable<int> v) => v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;
    bool weekendMorning(DateTime d) => d.weekday == DateTime.saturday || d.weekday == DateTime.sunday;
    // A bedtime belongs to the evening before its day: Friday and
    // Saturday nights end on Saturday and Sunday mornings.
    final weekdayWake = avg([for (final d in inRange) if (!weekendMorning(d.date) && d.wake != null && d.wake!.hour < 15) minutesAfterNoon(d.wake!)]);
    final weekendWake = avg([for (final d in inRange) if (weekendMorning(d.date) && d.wake != null && d.wake!.hour < 15) minutesAfterNoon(d.wake!)]);
    final weekdayBed = avg([for (final d in inRange) if (!weekendMorning(d.date) && d.bedtime != null) minutesAfterNoon(d.bedtime!)]);
    final weekendBed = avg([for (final d in inRange) if (weekendMorning(d.date) && d.bedtime != null) minutesAfterNoon(d.bedtime!)]);

    final last7 = inRange.length <= 7 ? inRange : inRange.sublist(inRange.length - 7);
    final logged = [for (final d in last7) ?d.sleepHours];

    // Each night against the evening before it.
    final nights = <InsightDay>[];
    final evening = <DateTime, InsightDay>{};
    for (final (i, d) in all.indexed) {
      if (i == 0) continue;
      evening[d.date] = all[i - 1];
      nights.add(d);
    }
    InsightDay prev(InsightDay d) => evening[d.date]!;
    final hours = Outcome('sleep', (d) => d.sleepHours, format: (v) => _hours(v), threshold: 0.25, unit: 'nights');
    final eveningTags = <String, int>{};
    for (final d in nights) {
      for (final t in prev(d).tags) {
        eveningTags[t] = (eveningTags[t] ?? 0) + 1;
      }
    }
    final nightFound = ranked([
      compare(nights, 'After alcohol', (d) => prev(d).alcohol, hours),
      compare(nights, 'After a meal within 3 hours of bed', (d) => prev(d).bedTonight == null ? null : prev(d).lateMeal, hours),
      compare(nights, 'After caffeine from 2pm', (d) => prev(d).lateCaffeine, hours),
      compare(nights, 'After hard exercise in the evening', (d) => prev(d).eveningHardExercise, hours),
      compare(nights, 'After any exercise', (d) => prev(d).effort != null, hours),
      compare(nights, 'After a stressful day', (d) => prev(d).stress == null ? null : prev(d).stress! >= 1, hours),
      for (final MapEntry(key: tag, value: n) in eveningTags.entries)
        if (n >= Association.minDays && n <= nights.length - Association.minDays) compare(nights, 'After $tag', (d) => prev(d).tags.contains(tag), hours),
    ]);

    // The day after: short nights, and late ones against your usual.
    final usualBed = window(bedTimes)?.mid;
    bool? short(InsightDay d) => d.sleepHours == null ? null : d.sleepHours! < sleepRange.low;
    bool? late(InsightDay d) => d.bedtime == null || usualBed == null ? null : minutesAfterNoon(d.bedtime!) > usualBed + 60;
    final nextFound = ranked([
      for (final o in ratingOutcomes) ...[
        compare(nights, 'After a short night (under ${_whole(sleepRange.low)}h)', short, o),
        compare(nights, 'After bed an hour past your usual', late, o),
      ],
    ]);

    return SleepInsights(
      range: sleepRange,
      bedtime: window(bedTimes),
      wake: window(wakeTimes),
      weekdayWake: weekdayWake,
      weekendWake: weekendWake,
      weekdayBed: weekdayBed,
      weekendBed: weekendBed,
      lastWeekHours: logged.isEmpty ? null : logged.reduce((a, b) => a + b),
      lastWeekNights: logged.length,
      nights: nightFound,
      nextDay: nextFound,
      nightCount: nights.where((d) => d.sleepHours != null).length,
    );
  }

  /// Mood, energy, stress and focus against sleep, exercise, food, steps,
  /// alcohol, activities and each other.
  Future<DayInsights> day(DateRange range, {required ValueRange sleepRange}) async {
    final all = (await days(range)).skip(1).toList();
    final tagCounts = <String, int>{};
    for (final d in all) {
      for (final t in d.tags) {
        tagCounts[t] = (tagCounts[t] ?? 0) + 1;
      }
    }
    final rated = all.where((d) => d.mood != null || d.energy != null).length;
    final byOutcome = <String, List<Association>>{};
    for (final o in ratingOutcomes) {
      byOutcome[o.name] = ranked([
        compare(all, 'Slept ${_whole(sleepRange.low)}h or more', (d) => d.sleepHours == null ? null : d.sleepHours! >= sleepRange.low, o),
        compare(all, 'Exercised', (d) => d.effort != null, o),
        compare(all, 'A hard workout', (d) => d.effort == null ? null : d.effort! >= 4, o),
        compare(all, '8,000 steps or more', (d) => d.steps == null ? null : d.steps! >= 8000, o),
        compare(all, 'Ate on the healthy side (4–5)', (d) => d.diet == null ? null : d.diet! >= 3.5, o),
        compare(all, 'Had alcohol', (d) => d.alcohol, o),
        if (o.name != 'energy') compare(all, 'Energy above usual', (d) => d.energy == null ? null : d.energy! >= 1, o),
        if (o.name != 'stress') compare(all, 'Stress above usual', (d) => d.stress == null ? null : d.stress! >= 1, o),
        if (o.name != 'focus') compare(all, 'Focus above usual', (d) => d.focus == null ? null : d.focus! >= 1, o),
        for (final MapEntry(key: tag, value: n) in tagCounts.entries)
          if (n >= Association.minDays && n <= all.length - Association.minDays) compare(all, tag, (d) => d.tags.contains(tag), o),
      ], max: 8);
    }
    return DayInsights(byOutcome: byOutcome, dayCount: rated);
  }

  static final ratingOutcomes = [
    Outcome('mood', (d) => d.mood?.toDouble(), format: (v) => '${v.toStringAsFixed(1)}/5', threshold: 0.3),
    Outcome('energy', (d) => d.energy?.toDouble(), format: _relative, threshold: 0.3),
    Outcome('stress', (d) => d.stress?.toDouble(), format: _relative, threshold: 0.3, higherIsBetter: false),
    Outcome('focus', (d) => d.focus?.toDouble(), format: _relative, threshold: 0.3),
  ];

  static String _relative(double v) => '${v >= 0 ? '+' : '−'}${v.abs().toStringAsFixed(1)}';
  static String _whole(double v) => v == v.roundToDouble() ? '${v.round()}' : v.toStringAsFixed(1);
  static String _hours(double v) {
    final m = (v * 60).round();
    return '${m ~/ 60}h ${(m % 60).toString().padLeft(2, '0')}m';
  }
}
