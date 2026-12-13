import 'dart:math' as math;

import '../../../../shared/services/database/database_service.dart';
import '../../../../shared/services/database/repositories/checkin_repository.dart';
import '../../../../shared/models/spending_entry.dart';
import '../../../../shared/services/database/repositories/health_repository.dart';
import '../../../../shared/services/database/repositories/spending_repository.dart';
import '../../../exercise/data/models/exercise_entry.dart';
import '../../../meals/domain/diet_score.dart';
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

  /// Symptom tags.
  Set<String> symptoms = {};

  /// Evening things, for the night after: a drink with alcohol, a meal
  /// in the last three hours before bed, caffeine after 14:00, and hard
  /// exercise from 17:00.
  bool alcohol = false;
  bool lateMeal = false;
  bool lateCaffeine = false;
  bool eveningHardExercise = false;

  /// Bedtime tonight, which starts the next day's night.
  DateTime? bedTonight;

  double? hrv;

  /// What was logged, for the area insights.
  List<MealEntry> meals = [];
  List<ExerciseEntry> exercises = [];
  List<SpendingEntry> spends = [];

  bool get exercised => effort != null || exercises.isNotEmpty;
  bool get workday => date.weekday <= DateTime.friday;
  double get foodSpend => meals.fold(0.0, (s, m) => s + (m.currency == 'SGD' ? m.price ?? 0 : 0));
  List<SpendingEntry> get cabs => [for (final e in spends) if (e.isCab) e];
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

/// Exercise: how steady it is, runs, recovery, and what goes with
/// exercising.
class MoveInsights {
  const MoveInsights({
    this.exerciseDays = 0,
    this.days = 0,
    this.longestStreak = 0,
    this.longestGap = 0,
    this.byWeekday = const [0, 0, 0, 0, 0, 0, 0],
    this.runs = 0,
    this.runKm = 0,
    this.longestRunKm,
    this.fastestPace,
    this.earlyPace,
    this.latePace,
    this.recovery = const [],
    this.links = const [],
  });

  final int exerciseDays, days, longestStreak, longestGap;

  /// Exercise days by weekday, Monday first.
  final List<int> byWeekday;
  final int runs;
  final double runKm;
  final double? longestRunKm;

  /// Seconds a km: the fastest, and the average of the first and second
  /// half of the period's runs.
  final double? fastestPace, earlyPace, latePace;

  /// Resting heart rate and HRV the day after a hard session.
  final List<Association> recovery;

  /// What goes with exercising that day.
  final List<Association> links;
}

/// Food: when you eat, where, drinks, and what goes with healthier days.
class FoodInsights {
  const FoodInsights({
    this.firstMeal,
    this.lastMeal,
    this.timedDays = 0,
    this.lateDays = 0,
    this.noBreakfastDays = 0,
    this.mealsPerDay,
    this.sources = const [],
    this.weeks = 1,
    this.sugary = 0,
    this.caffeine = 0,
    this.alcohol = 0,
    this.alcoholByWeekday = const [0, 0, 0, 0, 0, 0, 0],
    this.links = const [],
  });

  /// The middle of first and last meal times (minutes after midnight), over
  /// days with timed meals.
  final double? firstMeal, lastMeal;
  final int timedDays;

  /// Days with a meal from 22:00, and days with meals but none before 11:00.
  final int lateDays, noBreakfastDays;
  final double? mealsPerDay;

  /// Where meals came from: label, meals, average health (1–5), average price.
  final List<({String label, int meals, double? health, double? price})> sources;

  final double weeks;
  final int sugary, caffeine, alcohol;
  final List<int> alcoholByWeekday;

  /// What goes with how healthy a day's food was.
  final List<Association> links;
}

/// Money: food cost, habits, prices going up, cabs, and what goes with
/// spending more.
class MoneyInsights {
  const MoneyInsights({
    this.habits = const [],
    this.priceUps = const [],
    this.cabRides = 0,
    this.cabSpend = 0,
    this.cabApps = const {},
    this.cabWeekday = 0,
    this.cabWeekend = 0,
    this.cabLinks = const [],
    this.spendLinks = const [],
  });

  /// The foods that cost the most over the period: name, times, total.
  final List<({String name, int times, double total})> habits;

  /// Foods now costing more: name, the earlier and later average price.
  final List<({String name, double was, double now})> priceUps;

  final int cabRides;
  final double cabSpend;
  final Map<String, int> cabApps;
  final int cabWeekday, cabWeekend;

  /// What goes with taking a cab that day, and with spending more on food.
  final List<Association> cabLinks, spendLinks;
}

/// One symptom over a period: the days it was on, the period before, and
/// the last time ever.
class SymptomCount {
  const SymptomCount({required this.name, required this.days, this.before, this.last});

  final String name;
  final List<DateTime> days;

  /// Days in the period before, when there is one.
  final int? before;
  final DateTime? last;
}

/// Health: symptoms, what goes with days that have one, and the watch's
/// resting heart rate and HRV against the period before.
class HealthInsights {
  const HealthInsights({
    this.symptoms = const [],
    this.symptomDays = 0,
    this.days = 0,
    this.links = const [],
    this.restingHr,
    this.restingHrBefore,
    this.hrv,
    this.hrvBefore,
  });

  final List<SymptomCount> symptoms;
  final int symptomDays, days;
  final List<Association> links;
  final double? restingHr, restingHrBefore, hrv, hrvBefore;
}

/// An activity not done for a while: days since, and how often it
/// usually comes round.
class SinceLast {
  const SinceLast({required this.name, required this.last, required this.days, required this.uses, this.usualGap});

  final String name;
  final DateTime last;
  final int days, uses;

  /// The middle gap, in days, between its uses.
  final double? usualGap;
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

    final allTags = await _db.getAllTags();
    final activityTags = {for (final t in allTags) if (t.knownKind == TagKind.activity) t.name};
    final symptomTags = {for (final t in allTags) if (t.knownKind == TagKind.symptom) t.name};
    for (final l in await GardenRepository(_db).logsInRange(before, end)) {
      final d = on(l.date);
      if (d == null) continue;
      d
        ..sleepHours = l.sleepHours
        ..mood = l.dayMood
        ..steps = l.steps
        ..effort = l.effort
        ..diet = l.diet
        ..tags = {for (final t in l.tagNames) if (activityTags.contains(t)) t}
        ..symptoms = {for (final t in l.tagNames) if (symptomTags.contains(t)) t};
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
    for (final m in await HealthRepository(_db).series('hrv', before, end)) {
      on(m.date)?.hrv = m.value;
    }
    for (final e in await SpendingRepository(_db).inRange(before, end)) {
      on(e.date)?.spends.add(e);
    }
    for (final m in await _db.getMealEntriesInRange(before, end)) {
      final d = on(m.date);
      if (d == null) continue;
      d.meals.add(m);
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
      on(x.date)?.exercises.add(x);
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


  /// The longest run of days where [on] holds, in [days].
  static int _longest(List<InsightDay> days, bool Function(InsightDay) on) {
    var run = 0, best = 0;
    for (final d in days) {
      run = on(d) ? run + 1 : 0;
      if (run > best) best = run;
    }
    return best;
  }

  Future<MoveInsights> move(DateRange range, {required ValueRange sleepRange}) async {
    final all = await days(range);
    final inRange = all.skip(1).toList();
    final byWeekday = List.filled(7, 0);
    for (final d in inRange) {
      if (d.exercised) byWeekday[d.date.weekday - 1]++;
    }
    final runs = [
      for (final d in inRange)
        for (final x in d.exercises)
          if (x.type == ExerciseType.run && (x.distance ?? 0) > 0) x,
    ];
    double? pace(ExerciseEntry x) => x.pace != null
        ? x.pace!.inSeconds.toDouble()
        : x.duration != null && (x.distance ?? 0) > 0
            ? x.duration!.inSeconds / x.distance!
            : null;
    final paced = [for (final r in runs) ?pace(r)];
    double? mean(List<double> v) => v.isEmpty ? null : v.reduce((a, b) => a + b) / v.length;
    final half = paced.length ~/ 2;

    // The day after a hard session (or not), against resting HR and HRV.
    final hr = Outcome('resting heart rate', (d) => d.restingHr, format: (v) => '${v.round()} bpm', threshold: 1.5, higherIsBetter: false);
    final hrv = Outcome('HRV', (d) => d.hrv, format: (v) => '${v.round()} ms', threshold: 2);
    final after = <InsightDay>[];
    final dayBefore = <DateTime, InsightDay>{};
    for (final (i, d) in all.indexed) {
      if (i == 0) continue;
      dayBefore[d.date] = all[i - 1];
      after.add(d);
    }
    bool? hardBefore(InsightDay d) => (dayBefore[d.date]!.effort ?? 0) >= 4;
    final exercisedShare = Outcome('exercised', (d) => d.exercised ? 100 : 0, format: (v) => '${v.round()}%', threshold: 10);

    return MoveInsights(
      exerciseDays: inRange.where((d) => d.exercised).length,
      days: inRange.length,
      longestStreak: _longest(inRange, (d) => d.exercised),
      longestGap: _longest(inRange, (d) => !d.exercised),
      byWeekday: byWeekday,
      runs: runs.length,
      runKm: runs.fold(0.0, (s, r) => s + r.distance!),
      longestRunKm: runs.isEmpty ? null : runs.map((r) => r.distance!).reduce(math.max),
      fastestPace: paced.isEmpty ? null : paced.reduce(math.min),
      earlyPace: paced.length >= 4 ? mean(paced.sublist(0, half)) : null,
      latePace: paced.length >= 4 ? mean(paced.sublist(half)) : null,
      recovery: ranked([
        compare(after, 'The day after a hard session', hardBefore, hr),
        compare(after, 'The day after a hard session', hardBefore, hrv),
      ]),
      links: ranked([
        compare(inRange, 'Slept ${_whole(sleepRange.low)}h or more the night before', (d) => d.sleepHours == null ? null : d.sleepHours! >= sleepRange.low, exercisedShare),
        compare(inRange, 'A work day', (d) => d.workday, exercisedShare),
        compare(inRange, 'Energy above usual', (d) => d.energy == null ? null : d.energy! >= 1, exercisedShare),
        compare(inRange, 'Stress above usual', (d) => d.stress == null ? null : d.stress! >= 1, exercisedShare),
        compare(inRange, 'Had alcohol the evening before', (d) => dayBefore[d.date]?.alcohol, exercisedShare),
      ]),
    );
  }

  static final _sugary = RegExp(r'\b(bubble tea|boba|milk tea|milo|soda|coke|cola|sprite|pepsi|100plus|lemonade|juice|smoothie|frappe|frappuccino|bandung|chin chow|sugarcane|chocolate drink|horlicks|yakult|red bull)\b', caseSensitive: false);
  static final _unsweetened = RegExp(r'\b(kosong|zero|diet|no sugar|unsweetened)\b', caseSensitive: false);

  Future<FoodInsights> food(DateRange range, {required ValueRange sleepRange}) async {
    final all = await days(range);
    final inRange = all.skip(1).toList();
    final timed = [
      for (final d in inRange)
        if ([for (final m in d.meals) if (m.timeKnown && !m.isSide && m.kind != MealKind.drink) m] case final ms when ms.isNotEmpty) (d, ms..sort((a, b) => a.time.compareTo(b.time))),
    ];
    // Minutes after midnight, with the small hours counted after the
    // evening.
    int fromMidnight(DateTime t) => (t.hour < 4 ? t.hour + 24 : t.hour) * 60 + t.minute;
    final first = [for (final (_, ms) in timed) fromMidnight(ms.first.time)];
    final last = [for (final (_, ms) in timed) fromMidnight(ms.last.time)];
    double? median(List<int> v) {
      if (v.isEmpty) return null;
      final s = [...v]..sort();
      return s[s.length ~/ 2].toDouble();
    }

    final mealDays = inRange.where((d) => d.meals.any((m) => !m.isSide && m.kind == MealKind.meal)).toList();
    final bySource = <String, List<MealEntry>>{};
    for (final d in inRange) {
      for (final m in d.meals) {
        if (m.isSide || m.kind != MealKind.meal) continue;
        bySource.putIfAbsent(m.foodSource ?? '', () => []).add(m);
      }
    }
    final sources = [
      for (final MapEntry(key: src, value: ms) in bySource.entries)
        if (src.isNotEmpty)
          (
            label: FoodSource.labels[src] ?? src,
            meals: ms.length,
            health: () {
              final scores = [for (final m in ms) ?DietScore.forFood(m.name, tags: m.healthTags)?.score];
              return scores.isEmpty ? null : scores.reduce((a, b) => a + b) / scores.length;
            }(),
            price: () {
              final prices = [for (final m in ms) if (m.price != null && m.currency == 'SGD') m.price! / math.max(1, m.quantity)];
              return prices.isEmpty ? null : prices.reduce((a, b) => a + b) / prices.length;
            }(),
          ),
    ]..sort((a, b) => b.meals.compareTo(a.meals));

    var sugary = 0, caffeine = 0, alcohol = 0;
    final alcoholByWeekday = List.filled(7, 0);
    for (final d in inRange) {
      for (final m in d.meals) {
        if (m.alcohol) {
          alcohol++;
          alcoholByWeekday[d.date.weekday - 1]++;
        } else if (_caffeine.hasMatch(m.name)) {
          caffeine++;
        }
        if (_sugary.hasMatch(m.name) && !_unsweetened.hasMatch(m.name)) sugary++;
      }
    }

    final health = Outcome('health', (d) => d.diet, format: (v) => '${v.toStringAsFixed(1)}/5', threshold: 0.2);
    return FoodInsights(
      firstMeal: median(first),
      lastMeal: median(last),
      timedDays: timed.length,
      lateDays: timed.where((t) => t.$2.last.time.hour >= 22 || t.$2.last.time.hour < 4).length,
      noBreakfastDays: timed.where((t) => t.$2.first.time.hour >= 11).length,
      mealsPerDay: mealDays.isEmpty ? null : mealDays.fold(0, (s, d) => s + d.meals.where((m) => !m.isSide && m.kind == MealKind.meal).length) / mealDays.length,
      sources: sources,
      weeks: math.max(1, inRange.length / 7),
      sugary: sugary,
      caffeine: caffeine,
      alcohol: alcohol,
      alcoholByWeekday: alcoholByWeekday,
      links: ranked([
        compare(inRange, 'Slept ${_whole(sleepRange.low)}h or more', (d) => d.sleepHours == null ? null : d.sleepHours! >= sleepRange.low, health),
        compare(inRange, 'A work day', (d) => d.workday, health),
        compare(inRange, 'Stress above usual', (d) => d.stress == null ? null : d.stress! >= 1, health),
        compare(inRange, 'Exercised', (d) => d.exercised, health),
        compare(inRange, 'Ate out (not home cooked)', (d) => d.meals.isEmpty ? null : d.meals.any((m) => m.foodSource != null && m.foodSource != FoodSource.homemade), health),
        compare(inRange, 'First meal before 10:00', (d) {
          final timedMeals = [for (final m in d.meals) if (m.timeKnown && !m.isSide) m.time];
          return timedMeals.isEmpty ? null : timedMeals.reduce((a, b) => a.isBefore(b) ? a : b).hour < 10;
        }, health),
        compare(inRange, 'Had alcohol', (d) => d.alcohol, health),
      ]),
    );
  }

  Future<MoneyInsights> money(DateRange range, {required ValueRange sleepRange}) async {
    final all = await days(range);
    final inRange = all.skip(1).toList();
    final byFood = <String, List<(DateTime, double)>>{};
    final names = <String, String>{};
    for (final d in inRange) {
      for (final m in d.meals) {
        if (m.price == null || m.currency != 'SGD' || m.price == 0) continue;
        final key = m.name.trim().toLowerCase();
        names.putIfAbsent(key, () => m.name.trim());
        byFood.putIfAbsent(key, () => []).add((m.time, m.price! / math.max(1, m.quantity)));
      }
    }
    final habits = [
      for (final MapEntry(key: k, value: v) in byFood.entries) (name: names[k]!, times: v.length, total: v.fold(0.0, (s, p) => s + p.$2)),
    ]..sort((a, b) => b.total.compareTo(a.total));
    final priceUps = <({String name, double was, double now})>[];
    for (final MapEntry(key: k, value: v) in byFood.entries) {
      if (v.length < 4) continue;
      v.sort((a, b) => a.$1.compareTo(b.$1));
      final half = v.length ~/ 2;
      double mean(Iterable<(DateTime, double)> x) => x.fold(0.0, (s, p) => s + p.$2) / x.length;
      final was = mean(v.take(half)), now = mean(v.skip(half));
      if (now >= was * 1.08 && now - was >= 0.2) priceUps.add((name: names[k]!, was: was, now: now));
    }
    priceUps.sort((a, b) => (b.now / b.was).compareTo(a.now / a.was));

    final cabs = [for (final d in inRange) ...d.cabs];
    final apps = <String, int>{};
    for (final c in cabs) {
      apps[c.label] = (apps[c.label] ?? 0) + 1;
    }
    final tookCab = Outcome('took a cab', (d) => d.cabs.isEmpty ? 0 : 100, format: (v) => '${v.round()}%', threshold: 8, higherIsBetter: false);
    final spent = Outcome('food spending', (d) => d.meals.any((m) => m.price != null) ? d.foodSpend : null, format: (v) => '\$${v.toStringAsFixed(2)}', threshold: 1.5, higherIsBetter: false);
    final dayBefore = {for (final (i, d) in all.indexed) if (i > 0) d.date: all[i - 1]};
    bool? short(InsightDay d) => d.sleepHours == null ? null : d.sleepHours! < sleepRange.low;
    return MoneyInsights(
      habits: habits.take(5).toList(),
      priceUps: priceUps.take(5).toList(),
      cabRides: cabs.length,
      cabSpend: cabs.fold(0.0, (s, c) => s + (c.currency == 'SGD' ? c.amount : 0)),
      cabApps: Map.fromEntries(apps.entries.toList()..sort((a, b) => b.value.compareTo(a.value))),
      cabWeekday: inRange.where((d) => d.workday).fold(0, (s, d) => s + d.cabs.length),
      cabWeekend: inRange.where((d) => !d.workday).fold(0, (s, d) => s + d.cabs.length),
      cabLinks: cabs.length < 6
          ? const []
          : ranked([
              compare(inRange, 'After a short night (under ${_whole(sleepRange.low)}h)', short, tookCab),
              compare(inRange, 'A work day', (d) => d.workday, tookCab),
              compare(inRange, 'Stress above usual', (d) => d.stress == null ? null : d.stress! >= 1, tookCab),
              compare(inRange, 'After alcohol the evening before', (d) => dayBefore[d.date]?.alcohol, tookCab),
            ]),
      spendLinks: ranked([
        compare(inRange, 'Stress above usual', (d) => d.stress == null ? null : d.stress! >= 1, spent),
        compare(inRange, 'After a short night (under ${_whole(sleepRange.low)}h)', short, spent),
        compare(inRange, 'A work day', (d) => d.workday, spent),
        compare(inRange, 'Exercised', (d) => d.exercised, spent),
        compare(inRange, 'Ate out (not home cooked)', (d) => d.meals.isEmpty ? null : d.meals.any((m) => m.foodSource != null && m.foodSource != FoodSource.homemade), spent),
      ]),
    );
  }


  Future<HealthInsights> health(DateRange range, {required ValueRange sleepRange, DateRange? before}) async {
    final all = await days(range);
    final inRange = all.skip(1).toList();
    final earlier = before == null ? const <InsightDay>[] : (await days(before)).skip(1).toList();
    final dayBefore = {for (final (i, d) in all.indexed) if (i > 0) d.date: all[i - 1]};
    final db = await _db.database;
    final lastRows = await db.rawQuery(
      "SELECT t.name, MAX(a.date) AS last FROM activity_entries a JOIN tags t ON t.id = a.tagId WHERE t.kind = 'symptom' GROUP BY t.id",
    );
    final last = {for (final r in lastRows) r['name'] as String: DateTime.tryParse(r['last'] as String? ?? '')};
    final names = {for (final d in inRange) ...d.symptoms};
    final symptoms = [
      for (final n in names)
        SymptomCount(
          name: n,
          days: [for (final d in inRange) if (d.symptoms.contains(n)) d.date],
          before: before == null ? null : earlier.where((d) => d.symptoms.contains(n)).length,
          last: last[n],
        ),
    ]..sort((a, b) => b.days.length.compareTo(a.days.length));
    final hadOne = Outcome('a symptom', (d) => d.symptoms.isEmpty ? 0 : 100, format: (v) => '${v.round()}%', threshold: 8, higherIsBetter: false);
    double? mean(Iterable<double?> v) {
      final known = [for (final x in v) ?x];
      return known.isEmpty ? null : known.reduce((a, b) => a + b) / known.length;
    }

    bool? short(InsightDay d) => d.sleepHours == null ? null : d.sleepHours! < sleepRange.low;
    return HealthInsights(
      symptoms: symptoms,
      symptomDays: inRange.where((d) => d.symptoms.isNotEmpty).length,
      days: inRange.length,
      links: symptoms.isEmpty
          ? const []
          : ranked([
              compare(inRange, 'After a short night (under ${_whole(sleepRange.low)}h)', short, hadOne),
              compare(inRange, 'After alcohol the evening before', (d) => dayBefore[d.date]?.alcohol, hadOne),
              compare(inRange, 'After a late meal the evening before', (d) => dayBefore[d.date]?.bedTonight == null ? null : dayBefore[d.date]!.lateMeal, hadOne),
              compare(inRange, 'Stress above usual', (d) => d.stress == null ? null : d.stress! >= 1, hadOne),
              compare(inRange, 'Exercised', (d) => d.exercised, hadOne),
              compare(inRange, 'The day after a hard workout', (d) => (dayBefore[d.date]?.effort ?? 0) >= 4, hadOne),
              compare(inRange, 'Ate on the healthy side (4–5)', (d) => d.diet == null ? null : d.diet! >= 3.5, hadOne),
              compare(inRange, '8,000 steps or more', (d) => d.steps == null ? null : d.steps! >= 8000, hadOne),
            ]),
      restingHr: mean(inRange.map((d) => d.restingHr)),
      restingHrBefore: before == null ? null : mean(earlier.map((d) => d.restingHr)),
      hrv: mean(inRange.map((d) => d.hrv)),
      hrvBefore: before == null ? null : mean(earlier.map((d) => d.hrv)),
    );
  }

  /// Activities by how long since they were last done, longest first:
  /// those done at least [minUses] times, last more than a week ago.
  Future<List<SinceLast>> sinceLast({DateTime? today, int minUses = 3}) async {
    final now = dayOf(today ?? DateTime.now());
    final db = await _db.database;
    final rows = await db.rawQuery(
      "SELECT t.name, a.date FROM activity_entries a JOIN tags t ON t.id = a.tagId WHERE t.kind = 'activity' GROUP BY t.id, a.date ORDER BY a.date",
    );
    final dates = <String, List<DateTime>>{};
    for (final r in rows) {
      if (DateTime.tryParse(r['date'] as String) case final d?) (dates[r['name'] as String] ??= []).add(dayOf(d));
    }
    final found = <SinceLast>[];
    for (final MapEntry(key: name, value: ds) in dates.entries) {
      if (ds.length < minUses) continue;
      final since = now.difference(ds.last).inDays;
      if (since < 8) continue;
      final gaps = [for (var i = 1; i < ds.length; i++) ds[i].difference(ds[i - 1]).inDays]..sort();
      found.add(SinceLast(name: name, last: ds.last, days: since, uses: ds.length, usualGap: gaps.isEmpty ? null : gaps[gaps.length ~/ 2].toDouble()));
    }
    return found..sort((a, b) => b.days.compareTo(a.days));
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
