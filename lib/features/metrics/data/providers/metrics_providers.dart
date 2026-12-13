import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../services/insights_service.dart';

import '../services/glance_service.dart';

import '../../../exercise/data/providers/effort_scale_provider.dart';
import '../../../exercise/data/providers/weekly_guide_provider.dart';

import '../../../../shared/services/database/database_provider.dart';
import '../services/day_ratings_service.dart';
import '../services/level_report.dart';
import '../services/fun_facts_service.dart';
import '../services/metrics_service.dart';
import '../services/period_overview_repository.dart';
import '../models/period_overview.dart';
import '../models/metric_data.dart';
import '../../../profile/data/profile_providers.dart';
import '../../../profile/domain/profile.dart';

/// Metrics service provider
final metricsServiceProvider = Provider<MetricsService>((ref) {
  final db = ref.watch(databaseProvider);
  return MetricsService(db);
});

/// Activity metrics provider
final activityMetricsProvider = FutureProvider.autoDispose.family<ActivityMetrics, DateRange>((ref, range) async {
  final service = ref.watch(metricsServiceProvider);
  return service.calculateActivityMetrics(range);
});

/// Insights provider
final metricsInsightsProvider = FutureProvider.autoDispose.family<List<MetricsInsight>, DateRange>((ref, range) async {
  final service = ref.watch(metricsServiceProvider);
  return service.generateInsights(range);
});

/// Fun facts provider
final funFactsProvider = FutureProvider.autoDispose.family<List<FunFact>, DateRange>((ref, range) async {
  // Calories burned use the profile's weight; without one, the default.
  double? weight;
  try {
    weight = (await ref.watch(profileProvider.future)).weightKg;
  } catch (_) {}
  return FunFactsService(ref.watch(databaseProvider)).factsFor(range, weightKg: weight);
});

/// The first day anything was logged, where stepping back stops.
/// The period at a glance, against the one before.
final glanceProvider = FutureProvider.autoDispose.family<Glance, DateRange>((ref, range) {
  return GlanceService(ref.watch(databaseProvider)).glanceFor(range);
});

/// Sleep's pattern and what goes with longer nights and the day after.
final sleepInsightsProvider = FutureProvider.autoDispose.family<SleepInsights, DateRange>((ref, range) async {
  final profile = await ref.watch(profileProvider.future);
  return InsightsService(ref.watch(databaseProvider)).sleep(range, sleepRange: PersonalRanges.sleepFor(profile.ageIn(DateTime.now())));
});

/// What goes with better days: mood, energy, stress and focus against
/// everything else.
final dayInsightsProvider = FutureProvider.autoDispose.family<DayInsights, DateRange>((ref, range) async {
  final profile = await ref.watch(profileProvider.future);
  return InsightsService(ref.watch(databaseProvider)).day(range, sleepRange: PersonalRanges.sleepFor(profile.ageIn(DateTime.now())));
});

Future<ValueRange> _sleepRange(Ref ref) async => PersonalRanges.sleepFor((await ref.watch(profileProvider.future)).ageIn(DateTime.now()));

/// Exercise: steadiness, runs, recovery and what goes with exercising.
final moveInsightsProvider = FutureProvider.autoDispose.family<MoveInsights, DateRange>(
  (ref, range) async => InsightsService(ref.watch(databaseProvider)).move(range, sleepRange: await _sleepRange(ref)),
);

/// Food: rhythm, where meals come from, drinks and healthier days.
final foodInsightsProvider = FutureProvider.autoDispose.family<FoodInsights, DateRange>(
  (ref, range) async => InsightsService(ref.watch(databaseProvider)).food(range, sleepRange: await _sleepRange(ref)),
);

/// Money: food habits and prices, cabs, and spending more.
final moneyInsightsProvider = FutureProvider.autoDispose.family<MoneyInsights, DateRange>(
  (ref, range) async => InsightsService(ref.watch(databaseProvider)).money(range, sleepRange: await _sleepRange(ref)),
);

/// Symptoms, what goes with them, and the watch's heart numbers.
final healthInsightsProvider = FutureProvider.autoDispose.family<HealthInsights, DateRange>(
  (ref, range) async => InsightsService(ref.watch(databaseProvider)).health(range, sleepRange: await _sleepRange(ref), before: previousPeriod(range)),
);

/// Activities not done for a while.
final sinceLastProvider = FutureProvider.autoDispose<List<SinceLast>>((ref) => InsightsService(ref.watch(databaseProvider)).sinceLast());

final firstLoggedDayProvider = FutureProvider.autoDispose<DateTime?>((ref) {
  return ref.watch(databaseProvider).firstLoggedDay();
});

/// Mood, energy, stress and focus, tag comparisons and watch averages.
final dayRatingsProvider = FutureProvider.autoDispose.family<DayRatingsReport, DateRange>((ref, range) {
  return DayRatingsService(ref.watch(databaseProvider)).reportFor(range);
});

/// Recomputes every metric, for when entries may have changed since the
/// Metrics tab was last built (it stays alive when switching tabs).
/// A period at a glance: every day, mood and sleep by group (a week by day,
/// a month by week, a year by month, all time by year) and a row per group.
final periodOverviewProvider = FutureProvider.autoDispose.family<PeriodOverview, (OverviewScale, DateRange)>((ref, key) {
  final (scale, range) = key;
  ref.watch(effortScaleProvider); // effort colours follow the scale
  return PeriodOverviewRepository(ref.watch(databaseProvider)).load(scale, range.start, range.end);
});

void invalidateMetrics(WidgetRef ref) {
  for (final provider in [
    activityMetricsProvider,
    metricsInsightsProvider,
    funFactsProvider,
    dayRatingsProvider,
    effortReportProvider,
    calorieReportProvider,
    healthReportProvider,
    foodSpendReportProvider,
    dailyFoodSpendProvider,
    ratingReportProvider,
    firstLoggedDayProvider,
    glanceProvider,
    sleepInsightsProvider,
    dayInsightsProvider,
    moveInsightsProvider,
    foodInsightsProvider,
    moneyInsightsProvider,
    healthInsightsProvider,
    sinceLastProvider,
    periodOverviewProvider,
    weightsProvider,
    weeklyGuideProvider,
  ]) {
    ref.invalidate(provider);
  }
}
