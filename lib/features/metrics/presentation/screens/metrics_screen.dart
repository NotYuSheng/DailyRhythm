
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/models/metric_data.dart';
import '../../data/providers/metrics_providers.dart';
import '../../../garden/presentation/garden_style.dart';
import '../widgets/day_ratings_section.dart';
import '../widgets/level_sections.dart';
import '../widgets/fun_facts_section.dart';
import '../widgets/garden_scene_card.dart';
import '../widgets/moments_section.dart';
import '../../data/models/period_overview.dart';
import '../widgets/period_overview_section.dart';
import '../widgets/weight_section.dart';
import '../widgets/weekly_guide_section.dart';
import '../widgets/glance_section.dart';
import '../widgets/days_list.dart';
import '../widgets/insights_sections.dart';

import 'package:forui/forui.dart';
import '../../../../shared/widgets/ui/ui.dart';

/// Recomputes everything Insights shows, for when entries may have changed
/// since it was last built (it stays alive when switching tabs).
void invalidateInsights(WidgetRef ref) {
  invalidateMetrics(ref);
  ref.invalidate(periodGardenProvider);
  ref.invalidate(periodMomentsProvider);
}

class MetricsScreen extends ConsumerStatefulWidget {
  const MetricsScreen({super.key, this.month});

  /// Opens on this month (from the garden); the current month when null.
  final DateTime? month;

  @override
  ConsumerState<MetricsScreen> createState() => _MetricsScreenState();
}

class _MetricsScreenState extends ConsumerState<MetricsScreen> {
  _Period _period = _Period.month;

  /// Any day in the period shown; arrows move it back and forward. Null
  /// follows today, so a screen left open shows the new month when it comes.
  late DateTime? _anchor = widget.month;

  DateRange get _selectedRange => _selectedRangeFor(_anchor ?? DateTime.now());

  void _step(int delta) => setState(() {
    final day = _anchor ?? DateTime.now();
    final next = switch (_period) {
      _Period.week => DateTime(day.year, day.month, day.day + 7 * delta),
      _Period.month => DateTime(day.year, day.month + delta),
      _Period.year => DateTime(day.year + delta),
      _Period.all => day,
    };
    // Back at the period holding today: follow it again.
    final today = DateTime.now();
    _anchor = _selectedRangeFor(next).end.isBefore(DateTime(today.year, today.month, today.day)) ? next : null;
  });

  DateRange _selectedRangeFor(DateTime day) => switch (_period) {
    _Period.week => DateRange.week(day),
    _Period.month => DateRange.month(day),
    _Period.year => DateRange.year(day),
    _Period.all => DateRange.allTime(),
  };

  /// The area shown below the glance.
  _Area _area = _Area.overview;

  @override
  Widget build(BuildContext context) {
    final colors = GardenColors.of(context);
    final range = _selectedRange;
    final scale = _period.scale;
    const gap = SizedBox(height: 14);
    final sections = switch (_area) {
      _Area.overview => [
        // The period's plants at a glance; tap for the calendar.
        GardenSceneCard(range: range),
        // What was written, and a few moments worth seeing again.
        MomentsSection(range: range),
        FunFactsSection(range: range),
        _buildActivityBreakdown(),
        const BeenAWhileSection(),
      ],
      _Area.sleep => [
        SleepPatternSection(range: range),
        SleepLinksSection(range: range),
        PeriodOverviewSection(scale: scale, range: range, metrics: const [YearMetric.sleep], parts: const {OverviewPart.days, OverviewPart.sleep}),
      ],
      _Area.mood => [
        PeriodOverviewSection(scale: scale, range: range, metrics: const [YearMetric.mood, YearMetric.energy], parts: const {OverviewPart.days}),
        // Mood, energy, stress and focus; what goes with better days; watch.
        DayRatingsSection(range: range),
        BetterDaysSection(range: range),
      ],
      _Area.exercise => [
        PeriodOverviewSection(
          scale: scale,
          range: range,
          metrics: const [YearMetric.effort, YearMetric.steps],
          parts: const {OverviewPart.days, OverviewPart.bodyTable},
        ),
        EffortSection(range: range),
        MoveInsightsSection(range: range),
        // The last 7 days against the weekly guide, with advice.
        const WeeklyGuideSection(),
        WeightSection(range: range),
      ],
      _Area.food => [
        PeriodOverviewSection(
          scale: scale,
          range: range,
          metrics: const [YearMetric.calories, YearMetric.health],
          parts: const {OverviewPart.days, OverviewPart.foodTable},
        ),
        FoodSection(range: range),
        FoodInsightsSection(range: range),
      ],
      _Area.health => [HealthInsightsSection(range: range)],
      _Area.money => [
        MoneySection(range: range),
        FoodSection(range: range, spending: true),
        MoneyInsightsSection(range: range),
        PeriodOverviewSection(scale: scale, range: range, parts: const {OverviewPart.moneyTable}),
      ],
    };

    return Scaffold(
      backgroundColor: colors.ground,
      appBar: AppBar(
        backgroundColor: colors.ground,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text('Insights', style: uiText(20, FontWeight.w700, colors.ink)),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildTimeRangeSelector(),
            gap,
            // Sleep, mood, exercise and spending against the period before;
            // each opens its area.
            GlanceGrid(range: range, onOpen: (area) => setState(() => _area = _Area.values.byName(area))),
            const SizedBox(height: 18),
            _buildAreaTabs(),
            gap,
            for (final (i, section) in sections.indexed) ...[if (i > 0) gap, section],
          ],
        ),
      ),
    );
  }

  Widget _buildAreaTabs() {
    final colors = GardenColors.of(context);
    // Full size and scrolling sideways, rather than squeezed to fit.
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          for (final (i, area) in _Area.values.indexed) ...[
            if (i > 0) const SizedBox(width: 6),
            ChoiceChip(
              label: Text(area.label),
              selected: area == _area,
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              labelStyle: uiText(14, area == _area ? FontWeight.w600 : FontWeight.w500, area == _area ? colors.card : colors.ink),
              selectedColor: colors.ink,
              backgroundColor: colors.card,
              side: BorderSide(color: area == _area ? colors.ink : context.theme.colors.border),
              shape: const StadiumBorder(),
              onSelected: (_) => setState(() => _area = area),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTimeRangeSelector() {
    final colors = GardenColors.of(context);
    final range = _selectedRange;
    final today = DateTime.now();
    final first = ref.watch(firstLoggedDayProvider).value;
    final canGoBack = first != null && range.start.isAfter(first);
    final canGoForward = range.end.isBefore(DateTime(today.year, today.month, today.day));
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<_Period>(
            showSelectedIcon: false,
            segments: [
              for (final p in _Period.values)
                ButtonSegment<_Period>(
                  value: p,
                  // Shrinks at large text sizes rather than overflowing.
                  label: FittedBox(fit: BoxFit.scaleDown, child: Text(p.label, maxLines: 1, softWrap: false)),
                ),
            ],
            selected: {_period},
            // Each kind opens on the period holding today.
            onSelectionChanged: (selection) => setState(() {
              _period = selection.first;
              _anchor = null;
            }),
          ),
        ),
        if (_period != _Period.all) ...[
          const SizedBox(height: AppTheme.spacePulse2),
          Row(
            children: [
              IconButton(
                onPressed: canGoBack ? () => _step(-1) : null,
                tooltip: 'Previous ${_period.label.toLowerCase()}',
                icon: const Icon(Icons.chevron_left),
                style: IconButton.styleFrom(minimumSize: const Size(44, 44), backgroundColor: colors.card),
              ),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(range.label, textAlign: TextAlign.center, style: uiText(17, FontWeight.w700, colors.ink)),
                ),
              ),
              IconButton(
                onPressed: canGoForward ? () => _step(1) : null,
                tooltip: 'Next ${_period.label.toLowerCase()}',
                icon: const Icon(Icons.chevron_right),
                style: IconButton.styleFrom(minimumSize: const Size(44, 44), backgroundColor: colors.card),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildActivityBreakdown() {
    final activityAsync = ref.watch(activityMetricsProvider(_selectedRange));
    final colors = GardenColors.of(context);

    return GardenSection(
      title: 'Top activities',
      colors: GardenColors.of(context),
      child: activityAsync.when(
        data: (metrics) {
          if (metrics.topActivities.isEmpty) {
            return _buildEmptyState('No activities logged for this period');
          }

          // Habits on nearly every day say little; list them once, then
          // rank what varied.
          final everyday = [
            for (final a in metrics.topActivities)
              if (a.everyday) a.tagName,
          ];
          final varied = metrics.topActivities.where((a) => !a.everyday).take(5).toList();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (everyday.isNotEmpty) ...[
                Text('Most days', style: uiText(13, FontWeight.w600, colors.leaf)),
                Text(everyday.join(', '), style: uiText(14, FontWeight.w700, colors.ink)),
                if (varied.isNotEmpty) const SizedBox(height: AppTheme.spacePulse3),
              ],
              if (varied.isNotEmpty) Text('Some days', style: uiText(13, FontWeight.w600, colors.leaf)),
              for (final activity in varied)
                Padding(
                  padding: const EdgeInsets.only(top: AppTheme.spacePulse2),
                  child: ExpandableDays(
                    days: activity.days,
                    header: Row(
                      children: [
                        Expanded(child: Text(activity.tagName, style: uiText(14, FontWeight.w700, colors.ink))),
                        Text('${activity.count} ${activity.count == 1 ? 'day' : 'days'}', style: uiText(14, FontWeight.w700, colors.ink)),
                        const SizedBox(width: AppTheme.spacePulse2),
                        Text('${activity.percentage.toStringAsFixed(0)}%', style: uiText(12, FontWeight.w700, colors.muted)),
                        const SizedBox(width: 4),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => _buildEmptyState('Error loading activity data'),
      ),
    );
  }

  Widget _buildEmptyState(String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppTheme.spacePulse3),
        child: Text(message, textAlign: TextAlign.center, style: uiText(14, FontWeight.w600, GardenColors.of(context).muted)),
      ),
    );
  }
}

/// The areas of Insights, one shown at a time.
enum _Area {
  overview('Overview'),
  sleep('Sleep'),
  mood('Mood'),
  exercise('Exercise'),
  food('Food'),
  money('Money'),
  health('Health');

  const _Area(this.label);

  final String label;
}

/// The kinds of period Metrics shows; all but [all] step with arrows.
enum _Period {
  week('Week', OverviewScale.week),
  month('Month', OverviewScale.month),
  year('Year', OverviewScale.year),
  all('All', OverviewScale.all);

  const _Period(this.label, this.scale);

  final String label;
  final OverviewScale scale;
}
