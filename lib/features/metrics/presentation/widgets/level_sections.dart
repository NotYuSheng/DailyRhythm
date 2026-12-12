import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../exercise/domain/effort.dart';
import '../../../garden/presentation/garden_style.dart';
import '../../../meals/domain/diet_score.dart';
import '../../../profile/data/profile_providers.dart';
import '../../../profile/domain/profile.dart';
import '../../data/models/metric_data.dart';
import '../../data/services/day_ratings_service.dart' show Rating;
import '../../data/services/level_report.dart';
import 'period_overview_section.dart' show YearMetric;
import '../../../../shared/widgets/ui/ui.dart';

/// How hard the period's exercise days were, by the effort level Today
/// gives each one.
class EffortSection extends ConsumerWidget {
  const EffortSection({super.key, required this.range});

  final DateRange range;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return LevelCard(
      title: 'Exercise effort',
      subtitle: 'How hard each exercise day was, from what you logged',
      empty: 'Log exercise to see how hard your days were.',
      report: ref.watch(effortReportProvider(range)),
      levels: Effort.levels,
      palette: YearMetric.effort.colors,
      stats: (r) => [
        ('${r.counted}', 'of ${r.days} ${r.days == 1 ? 'day' : 'days'}'),
        (Effort.levels[r.usual!], 'usually'),
        ('${r.byLevel[3] + r.byLevel[4]}', r.byLevel[3] + r.byLevel[4] == 1 ? 'hard day' : 'hard days'),
      ],
      change: (r) => switch ((r.perWeek, r.previousPerWeek)) {
        (final now?, final was?) when (now - was).abs() >= 0.3 =>
          '${now.toStringAsFixed(1)} exercise days a week, ${now > was ? 'up' : 'down'} from ${was.toStringAsFixed(1)} ${previousWord(range)}',
        (final now?, _?) => 'About ${now.toStringAsFixed(1)} exercise days a week, as ${previousWord(range)}',
        _ => null,
      },
      weekdayNoun: 'exercise',
    );
  }
}

/// What was eaten on the period's days: calories, in the bands the
/// overview colours them (against your range when the profile gives one),
/// or how healthy the meals were.
class FoodSection extends ConsumerStatefulWidget {
  const FoodSection({super.key, required this.range, this.spending = false});

  final DateRange range;

  /// What was spent on food, alone; otherwise calories or health.
  final bool spending;

  @override
  ConsumerState<FoodSection> createState() => _FoodSectionState();
}

class _FoodSectionState extends ConsumerState<FoodSection> {
  static final _number = NumberFormat.decimalPattern();
  /// 0 calories, 1 health, 2 spending.
  late var _chosen = widget.spending ? 2 : 0;
  static final _money = NumberFormat.simpleCurrency(name: 'SGD', decimalDigits: 0);

  @override
  Widget build(BuildContext context) {
    final range = widget.range;
    String k(double v) => _number.format(v.round());
    void choose(int i) => setState(() => _chosen = i);
    const choices = ['Calories', 'Health'];
    String money(double v) => _money.format(v).replaceFirst('SGD', '\$');

    if (_chosen == 2) {
      return LevelCard(
        title: 'Food spending',
        subtitle: 'What you spent on food each day',
        empty: 'Add prices to meals to see your food spending.',
        report: ref.watch(foodSpendReportProvider(range)),
        levels: foodSpendLevels,
        palette: foodSpendColors,
        stats: (r) => [
          (money(r.average!), 'a day'),
          (money(r.average! * r.counted), 'in all'),
          ('${r.counted}', 'of ${r.days} ${r.days == 1 ? 'day' : 'days'}'),
        ],
        change: (r) => switch ((r.average, r.previousAverage)) {
          (final now?, final was?) when (now - was).abs() >= 1 =>
            '${money(now)} a day, ${now > was ? 'up' : 'down'} from ${money(was)} ${previousWord(range)}',
          (final now?, _?) => 'About ${money(now)} a day, as ${previousWord(range)}',
          _ => null,
        },
        extra: _DailySpend(range: range, money: money),
        note: 'Only meals with a price count. A side that came with its meal adds nothing; an add-on with its own price does.',
        weekdayNoun: 'spending',
      );
    }

    if (_chosen == 1) {
      return LevelCard(
        title: 'Food',
        subtitle: 'How healthy each day’s meals were, from 1 to 5',
        empty: 'Log meals to see how healthy your days were.',
        report: ref.watch(healthReportProvider(range)),
        levels: DietScore.levels,
        palette: YearMetric.health.colors,
        stats: (r) => [
          ('${r.average!.toStringAsFixed(1)}/5', 'on average'),
          ('${r.counted}', 'of ${r.days} ${r.days == 1 ? 'day' : 'days'}'),
          ('${r.byLevel[3] + r.byLevel[4]}', r.byLevel[3] + r.byLevel[4] == 1 ? 'healthy day (4–5)' : 'healthy days (4–5)'),
        ],
        change: (r) => switch ((r.average, r.previousAverage)) {
          (final now?, final was?) when (now - was).abs() >= 0.2 =>
            'Averaged ${now.toStringAsFixed(1)}/5, ${now > was ? 'up' : 'down'} from ${was.toStringAsFixed(1)} ${previousWord(range)}',
          (final now?, _?) => 'About ${now.toStringAsFixed(1)}/5, as ${previousWord(range)}',
          _ => null,
        },
        note: 'From what the meals are (fried, vegetables, sugary drinks…), weighted by calories. Tap a meal to change what’s in it.',
        weekdayNoun: 'logged',
        choices: choices,
        chosen: 1,
        onChoose: choose,
      );
    }

    final profile = ref.watch(profileProvider).value ?? const Profile();
    final kcal = PersonalRanges.kcalFor(profile, DateTime.now());
    return LevelCard(
      title: 'Food',
      subtitle: kcal == null ? 'Days with meals, by calories eaten' : 'Days with meals, against your range of ${k(kcal.low)}–${k(kcal.high)}',
      empty: 'Add calories to meals to see this.',
      report: ref.watch(calorieReportProvider((range, kcal?.low, kcal?.high))),
      levels: YearMetric.calories.levelsFor(kcal),
      palette: YearMetric.calories.colorsFor(kcal),
      stats: (r) => [
        ('≈${k(r.average!)}', 'a day'),
        ('${r.counted}', 'of ${r.days} ${r.days == 1 ? 'day' : 'days'}'),
        (kcal == null ? YearMetric.calories.levelsFor(null)[r.usual!] : '${r.byLevel[2]}', kcal == null ? 'usually' : r.byLevel[2] == 1 ? 'day in range' : 'days in range'),
      ],
      change: (r) => switch ((r.average, r.previousAverage)) {
        (final now?, final was?) when (now - was).abs() >= 50 =>
          '≈${k(now)} a day, ${now > was ? 'up' : 'down'} from ≈${k(was)} ${previousWord(range)}',
        (final now?, _?) => 'About ≈${k(now)} a day, as ${previousWord(range)}',
        _ => null,
      },
      note: 'Only days with calories on their meals count, and a day is only as full as what was logged.',
      weekdayNoun: 'logged',
      choices: choices,
      chosen: 0,
      onChoose: choose,
    );
  }
}

/// How days went, one rating at a time: mood (1–5), or energy, stress or
/// focus against a usual day.
class HowDaysWentSection extends ConsumerStatefulWidget {
  const HowDaysWentSection({super.key, required this.range});

  final DateRange range;

  @override
  ConsumerState<HowDaysWentSection> createState() => _HowDaysWentSectionState();
}

class _HowDaysWentSectionState extends ConsumerState<HowDaysWentSection> {
  var _rating = Rating.mood;

  /// Colours, lowest value first. More stress is the worse end, so its
  /// colours run the other way.
  static List<int> paletteFor(Rating r) => switch (r) {
        Rating.mood => YearMetric.mood.colors,
        Rating.stress => YearMetric.energy.colors.reversed.toList(),
        _ => YearMetric.energy.colors,
      };

  @override
  Widget build(BuildContext context) {
    final range = widget.range;
    final r0 = _rating;
    final mood = r0 == Rating.mood;
    String signed(double v) => '${v >= 0 ? '+' : '−'}${v.abs().toStringAsFixed(1)}';
    String avg(double v) => mood ? v.toStringAsFixed(1) : signed(v);
    return LevelCard(
      title: 'How days went',
      subtitle: mood ? 'Your mood each day, from Awful to Great' : '${r0.label} compared with a usual day',
      empty: 'Rate a day on the Today page to see this.',
      report: ref.watch(ratingReportProvider((range, r0))),
      levels: r0.words,
      palette: paletteFor(r0),
      stats: (r) {
        final good = r.byLevel[3] + r.byLevel[4];
        final low = r.byLevel[0] + r.byLevel[1];
        return [
          (r0.words[r.usual!], 'mostly'),
          ('${r.counted}', 'of ${r.days} ${r.days == 1 ? 'day rated' : 'days rated'}'),
          switch (r0) {
            Rating.mood => ('$good', good == 1 ? 'good day' : 'good days'),
            Rating.stress => ('$low', low == 1 ? 'calmer day' : 'calmer days'),
            _ => ('$good', good == 1 ? 'day above usual' : 'days above usual'),
          },
        ];
      },
      change: (r) => switch ((r.average, r.previousAverage)) {
        (final now?, final was?) when (now - was).abs() >= 0.3 =>
          '${r0.label} averaged ${avg(now)}, ${now > was ? 'higher' : 'lower'} than ${avg(was)} ${previousWord(range)}',
        (final now?, _?) => '${r0.label} averaged ${avg(now)}, about as ${previousWord(range)}',
        _ => null,
      },
      weekdayNoun: 'rated',
      choices: [for (final r in Rating.values) r.label],
      chosen: r0.index,
      onChoose: (i) => setState(() => _rating = Rating.values[i]),
    );
  }
}

/// A card for days sorted into five levels: three numbers, every day by
/// level, each weekday's days stacked by level, and the change against the
/// period before.
class LevelCard extends StatelessWidget {
  const LevelCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.empty,
    required this.report,
    required this.levels,
    required this.palette,
    required this.stats,
    required this.change,
    required this.weekdayNoun,
    this.note,
    this.extra,
    this.choices = const [],
    this.chosen = 0,
    this.onChoose,
  });

  /// Shown under the numbers, such as each day's spending.
  final Widget? extra;

  final String title;
  final String subtitle;

  /// What to say when no day has a level.
  final String empty;
  final AsyncValue<LevelReport> report;
  final List<String> levels;
  final List<int> palette;

  /// The three numbers at the top: (value, what it is).
  final List<(String, String)> Function(LevelReport) stats;
  final String? Function(LevelReport) change;

  /// Fills "Most exercise days on Saturdays".
  final String weekdayNoun;

  /// A quieter line at the bottom.
  final String? note;

  /// What the card can show instead ("Calories", "Health"), as chips at
  /// the top; [chosen] is the one shown.
  final List<String> choices;
  final int chosen;
  final ValueChanged<int>? onChoose;

  @override
  Widget build(BuildContext context) {
    final colors = GardenColors.of(context);
    return GardenSection(
      title: title,
      subtitle: subtitle,
      colors: colors,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (choices.length > 1) ...[
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final (i, c) in choices.indexed)
                  ChoiceChip(label: Text(c), selected: i == chosen, onSelected: (_) => onChoose?.call(i)),
              ],
            ),
            const SizedBox(height: 12),
          ],
          report.when(
            // Keep the last one on screen while the next loads.
            skipLoadingOnReload: true,
            loading: () => const SizedBox(height: 120, child: Center(child: CircularProgressIndicator())),
            error: (_, _) => Text('$title isn’t available right now.', style: uiText(14, FontWeight.w600, colors.muted)),
            data: (r) => r.counted == 0 ? Text(empty, style: uiText(14, FontWeight.w600, colors.muted)) : _body(r, colors),
          ),
        ],
      ),
    );
  }

  Widget _body(LevelReport r, GardenColors colors) {
    final shades = [for (final c in palette) Color(c)];
    String dayName(int weekday) => DateFormat('EEEE').format(DateTime(2024, 1, weekday)); // 1 Jan 2024 was a Monday
    final busiest = r.busiestWeekday;
    final most = r.byWeekday.map((w) => w.fold(0, (a, b) => a + b)).reduce((a, b) => a > b ? a : b);
    final changeText = change(r);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [for (final (value, label) in stats(r)) _Stat(value: value, label: label, colors: colors)]),
        const SizedBox(height: 14),
        if (extra case final extra?) ...[extra, const SizedBox(height: 16)],
        // Every counted day, lowest level to highest.
        Semantics(
          label: [for (var i = 0; i < 5; i++) if (r.byLevel[i] > 0) '${levels[i]} ${r.byLevel[i]}'].join(', '),
          excludeSemantics: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  height: 18,
                  child: Row(
                    children: [
                      for (var i = 0; i < 5; i++)
                        if (r.byLevel[i] > 0) Expanded(flex: r.byLevel[i], child: ColoredBox(color: shades[i], child: const SizedBox.expand())),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 4,
                children: [
                  for (var i = 0; i < 5; i++)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(width: 10, height: 10, decoration: BoxDecoration(color: shades[i], borderRadius: BorderRadius.circular(3))),
                        const SizedBox(width: 4),
                        Text('${levels[i]} ${r.byLevel[i]}', style: uiText(12, FontWeight.w700, colors.muted)),
                      ],
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(busiest == null ? 'By weekday' : 'Most $weekdayNoun days on ${dayName(busiest)}s', style: uiText(14, FontWeight.w600, colors.ink)),
        const SizedBox(height: 8),
        // Each weekday's days, stacked lowest level at the bottom.
        Semantics(
          label: [
            for (var d = 0; d < 7; d++)
              if (r.byWeekday[d].any((n) => n > 0))
                '${dayName(d + 1)}: ${[for (var i = 0; i < 5; i++) if (r.byWeekday[d][i] > 0) '${levels[i]} ${r.byWeekday[d][i]}'].join(', ')}',
          ].join('. '),
          excludeSemantics: true,
          child: SizedBox(
            height: 96,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var d = 0; d < 7; d++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (r.byWeekday[d].fold(0, (a, b) => a + b) case final total when total > 0) ...[
                            Text('$total', style: uiText(11, FontWeight.w600, colors.muted)),
                            const SizedBox(height: 2),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: SizedBox(
                                height: 6 + total / most * 54,
                                child: Column(
                                  children: [
                                    for (var i = 4; i >= 0; i--)
                                      if (r.byWeekday[d][i] > 0)
                                        Expanded(flex: r.byWeekday[d][i], child: ColoredBox(color: shades[i], child: const SizedBox.expand())),
                                  ],
                                ),
                              ),
                            ),
                          ] else
                            Container(height: 3, color: colors.ground),
                          const SizedBox(height: 4),
                          Text(DateFormat('EEEEE').format(DateTime(2024, 1, d + 1)), style: uiText(12, FontWeight.w600, colors.muted)),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (changeText != null) ...[
          const SizedBox(height: 12),
          Text(changeText, style: uiText(13, FontWeight.w600, colors.muted)),
        ],
        if (note != null) ...[
          const SizedBox(height: 6),
          Text(note!, style: uiText(12, FontWeight.w600, colors.muted)),
        ],
      ],
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.value, required this.label, required this.colors});

  final String value;
  final String label;
  final GardenColors colors;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.only(right: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(value, maxLines: 1, style: uiText(20, FontWeight.w700, colors.ink)),
            ),
            Text(label, maxLines: 2, style: uiText(12, FontWeight.w500, colors.muted)),
          ],
        ),
      ),
    );
  }
}

/// Each day's food spending as bars, coloured by level; weeks once the
/// period is longer than two months. A day without priced food is a gap.
class _DailySpend extends ConsumerWidget {
  const _DailySpend({required this.range, required this.money});

  final DateRange range;
  final String Function(double) money;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = GardenColors.of(context);
    final data = ref.watch(dailyFoodSpendProvider(range)).value;
    if (data == null) return const SizedBox(height: 110);
    final (start, end, spend) = data;
    final days = end.difference(start).inDays + 1;
    final weekly = days > 62;
    // Each bar: its first day and the total (null for nothing priced).
    final bars = <(DateTime, double?)>[];
    for (var d = start; !d.isAfter(end); d = DateTime(d.year, d.month, d.day + (weekly ? 7 : 1))) {
      double? total;
      for (var i = 0; i < (weekly ? 7 : 1); i++) {
        final day = DateTime(d.year, d.month, d.day + i);
        if (day.isAfter(end)) break;
        if (spend[day] case final v?) total = (total ?? 0) + v;
      }
      bars.add((d, total));
    }
    final most = bars.fold(0.0, (m, b) => (b.$2 ?? 0) > m ? b.$2! : m);
    final top = bars.where((b) => b.$2 == most && most > 0).firstOrNull;
    final label = DateFormat(weekly ? 'd MMM' : 'EEE d MMM');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(weekly ? 'Each week' : 'Each day', style: uiText(14, FontWeight.w600, colors.ink)),
        const SizedBox(height: 8),
        Semantics(
          label: [for (final (d, v) in bars) if (v != null) '${label.format(d)}: ${money(v)}'].join(', '),
          excludeSemantics: true,
          child: SizedBox(
            height: 90,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final (d, v) in bars)
                  Expanded(
                    child: Tooltip(
                      message: v == null ? '${label.format(d)}: nothing priced' : '${label.format(d)}: ${money(v)}',
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: bars.length > 40 ? 0.5 : 1.5),
                        child: Container(
                          height: v == null || most == 0 ? 2 : 4 + 86 * v / most,
                          decoration: BoxDecoration(
                            color: v == null ? colors.muted.withValues(alpha: 0.2) : Color(foodSpendColors[foodSpendBand(weekly ? v / 7 : v)]),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (top != null) ...[
          const SizedBox(height: 6),
          Text('Most on ${label.format(top.$1)}: ${money(top.$2!)}', style: uiText(12, FontWeight.w700, colors.muted)),
        ],
      ],
    );
  }
}
