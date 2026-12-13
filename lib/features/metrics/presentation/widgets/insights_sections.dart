import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../shared/widgets/ui/ui.dart';
import '../../../garden/presentation/garden_style.dart';
import '../../data/models/metric_data.dart';
import '../../data/providers/metrics_providers.dart';
import '../../data/services/insights_service.dart';
import '../../data/services/level_report.dart';
import '../../../tags/presentation/screens/tags_screen.dart' show sinceText;
import 'days_list.dart';

/// "1h 40m" from minutes.
String _span(num minutes) {
  final m = minutes.abs().round();
  if (m < 60) return '$m min';
  return m % 60 == 0 ? '${m ~/ 60}h' : '${m ~/ 60}h ${m % 60}m';
}

String _hours(double h) => _span(h * 60);

/// When you sleep, how regular it is, the weekend shift and the last
/// week against your range.
class SleepPatternSection extends ConsumerWidget {
  const SleepPatternSection({super.key, required this.range});

  final DateRange range;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = GardenColors.of(context);
    final s = ref.watch(sleepInsightsProvider(range)).value;
    if (s == null || (s.bedtime == null && s.wake == null && s.lastWeekHours == null)) return const SizedBox.shrink();
    final rows = <(IconData, String, String)>[
      if (s.bedtime case final b?)
        (Icons.bedtime_outlined, 'In bed by', '${clockOf(b.low)}–${clockOf(b.high)} usually, varying by about ±${_span(b.spread)}'),
      if (s.wake case final w?) (Icons.wb_twilight, 'Up at', '${clockOf(w.low)}–${clockOf(w.high)} usually, varying by about ±${_span(w.spread)}'),
      if (_shift(s) case final shift?) (Icons.weekend_outlined, 'Weekends', shift),
      if (s.lastWeekHours case final h?)
        (
          Icons.hourglass_bottom,
          'Last 7 nights',
          () {
            final need = s.range.low * s.lastWeekNights;
            final short = need - h;
            final nights = s.lastWeekNights == 1 ? '1 night' : '${s.lastWeekNights} nights';
            return '${_hours(h)} over $nights logged, ${short > 0.25 ? '${_hours(short)} short of' : 'at least'} ${_hours(s.range.low)} a night';
          }(),
        ),
    ];
    return GardenSection(
      title: 'Your sleep pattern',
      subtitle: 'The middle half of your nights, so one late night doesn’t move it',
      colors: colors,
      child: Column(
        children: [
          for (final (icon, title, text) in rows)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  UiIconTile(icon, color: DayTone.sleep.ink(context), tint: DayTone.sleep.tint(context), size: 32),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(title, style: uiText(14, FontWeight.w600, colors.ink)),
                        Text(text, style: uiText(13, FontWeight.w400, colors.muted)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// How much later weekends run, when there are both kinds of days.
  static String? _shift(SleepInsights s) {
    String? part(double? weekday, double? weekend, String what) {
      if (weekday == null || weekend == null) return null;
      final d = weekend - weekday;
      if (d.abs() < 15) return '$what at about the same time';
      return '$what ${_span(d)} ${d > 0 ? 'later' : 'earlier'}';
    }

    final parts = [?part(s.weekdayWake, s.weekendWake, 'up'), ?part(s.weekdayBed, s.weekendBed, 'to bed')];
    if (parts.isEmpty) return null;
    final text = '${parts.join(', ')} than on work days'.replaceFirst('same time than on work days', 'same time as on work days');
    return '${text[0].toUpperCase()}${text.substring(1)}';
  }
}

/// Lines of "on days with this, that was…", the biggest differences first.
class AssociationList extends StatelessWidget {
  const AssociationList({super.key, required this.found, required this.unit, required this.empty});

  final List<Association> found;

  /// What the days are called in the lines: "nights", "days".
  final String unit;
  final String empty;

  @override
  Widget build(BuildContext context) {
    final colors = GardenColors.of(context);
    if (found.isEmpty) return Text(empty, style: uiText(13, FontWeight.w400, colors.muted));
    return Column(
      children: [
        for (final a in found)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 1),
                  child: Icon(a.difference > 0 ? Icons.north_east : Icons.south_east, size: 18, color: _tone(context, a)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(a.label, style: uiText(14, FontWeight.w600, colors.ink)),
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: '${a.outcome.name[0].toUpperCase()}${a.outcome.name.substring(1)} '),
                            TextSpan(text: a.outcome.format(a.withAverage), style: TextStyle(color: _tone(context, a), fontWeight: FontWeight.w700)),
                            TextSpan(text: ' on ${a.withDays} $unit, ${a.outcome.format(a.withoutAverage)} on the other ${a.withoutDays}'),
                          ],
                        ),
                        style: uiText(13, FontWeight.w400, colors.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  /// Green when it went with better, orange with worse; stress the other
  /// way round.
  static Color _tone(BuildContext context, Association a) {
    final better = a.outcome.higherIsBetter ? a.difference > 0 : a.difference < 0;
    return better ? Status.good.color(context) : Status.low.color(context);
  }
}

/// What goes with longer or shorter nights, and with the day after.
class SleepLinksSection extends ConsumerWidget {
  const SleepLinksSection({super.key, required this.range});

  final DateRange range;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = GardenColors.of(context);
    final s = ref.watch(sleepInsightsProvider(range)).value;
    if (s == null) return const SizedBox.shrink();
    const few = 'Not enough nights yet to tell. A month or more shows more.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GardenSection(
          title: 'What goes with your nights',
          subtitle: 'The evening before, against how long you slept. Goes together, not necessarily causes',
          colors: colors,
          child: AssociationList(found: s.nights, unit: 'nights', empty: few),
        ),
        const SizedBox(height: 14),
        GardenSection(
          title: 'The day after',
          subtitle: 'How the next day was rated after short or late nights',
          colors: colors,
          child: AssociationList(found: s.nextDay, unit: 'days', empty: 'Rate how days went on Today to see this.'),
        ),
      ],
    );
  }
}

/// Mood, energy, stress or focus against sleep, exercise, food, steps,
/// alcohol, activities and each other.
class BetterDaysSection extends ConsumerStatefulWidget {
  const BetterDaysSection({super.key, required this.range});

  final DateRange range;

  @override
  ConsumerState<BetterDaysSection> createState() => _BetterDaysSectionState();
}

class _BetterDaysSectionState extends ConsumerState<BetterDaysSection> {
  String _outcome = 'mood';

  @override
  Widget build(BuildContext context) {
    final colors = GardenColors.of(context);
    final d = ref.watch(dayInsightsProvider(widget.range)).value;
    if (d == null) return const SizedBox.shrink();
    return GardenSection(
      title: 'What goes with better days',
      subtitle: 'Days with each thing against days without. Goes together, not necessarily causes',
      colors: colors,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final o in InsightsService.ratingOutcomes)
                ChoiceChip(
                  label: Text('${o.name[0].toUpperCase()}${o.name.substring(1)}'),
                  selected: _outcome == o.name,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _outcome = o.name),
                ),
            ],
          ),
          const SizedBox(height: 8),
          AssociationList(
            found: d.byOutcome[_outcome] ?? const [],
            unit: 'days',
            empty: 'Nothing stands out yet. More rated days, or a longer period, show more.',
          ),
        ],
      ),
    );
  }
}

/// A row with an icon, a title and a line under it.
class _Fact extends StatelessWidget {
  const _Fact(this.icon, this.tone, this.title, this.text);

  final IconData icon;
  final DayTone tone;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = GardenColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UiIconTile(icon, color: tone.ink(context), tint: tone.tint(context), size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: uiText(14, FontWeight.w600, colors.ink)),
                Text(text, style: uiText(13, FontWeight.w400, colors.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

const _weekdayNames = ['Mondays', 'Tuesdays', 'Wednesdays', 'Thursdays', 'Fridays', 'Saturdays', 'Sundays'];

String _pace(double secondsPerKm) {
  final s = secondsPerKm.round();
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}/km';
}

String _days(int n) => n == 1 ? '1 day' : '$n days';
String _money(double v) => '\$${v.toStringAsFixed(v >= 100 ? 0 : 2)}';
String _clock(double minutesAfterMidnight) {
  final m = minutesAfterMidnight.round() % (24 * 60);
  return '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';
}

/// Exercise: how steady, runs, recovery, and what goes with exercising.
class MoveInsightsSection extends ConsumerWidget {
  const MoveInsightsSection({super.key, required this.range});

  final DateRange range;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = GardenColors.of(context);
    final m = ref.watch(moveInsightsProvider(range)).value;
    if (m == null || m.exerciseDays == 0) return const SizedBox.shrink();
    final skipped = [
      for (final (i, n) in m.byWeekday.indexed)
        if (n == m.byWeekday.reduce((a, b) => a < b ? a : b)) _weekdayNames[i],
    ];
    final paceTrend = m.earlyPace != null && m.latePace != null && (m.latePace! - m.earlyPace!).abs() >= 5
        ? '${(m.earlyPace! - m.latePace!).abs().round()}s a km ${m.latePace! < m.earlyPace! ? 'faster' : 'slower'} in the later half of your runs (${_pace(m.earlyPace!)} → ${_pace(m.latePace!)})'
        : 'Over runs with both time and distance';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GardenSection(
          title: 'How steady',
          colors: colors,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Fact(Icons.local_fire_department_outlined, DayTone.move, 'Longest streak', '${_days(m.longestStreak)} in a row'),
              _Fact(Icons.hourglass_empty, DayTone.move, 'Longest break', '${_days(m.longestGap)} without exercise'),
              if (skipped.length <= 2) _Fact(Icons.event_busy_outlined, DayTone.move, 'Quietest', skipped.join(' and ')),
            ],
          ),
        ),
        if (m.runs > 0) ...[
          const SizedBox(height: 14),
          GardenSection(
            title: 'Runs',
            colors: colors,
            child: Column(
              children: [
                _Fact(Icons.directions_run, DayTone.move, '${m.runs} ${m.runs == 1 ? 'run' : 'runs'}, ${m.runKm.toStringAsFixed(1)} km',
                    'Longest ${m.longestRunKm!.toStringAsFixed(1)} km'),
                if (m.fastestPace != null) _Fact(Icons.speed, DayTone.move, 'Fastest ${_pace(m.fastestPace!)}', paceTrend),
              ],
            ),
          ),
        ],
        if (m.recovery.isNotEmpty) ...[
          const SizedBox(height: 14),
          GardenSection(
            title: 'Recovery',
            subtitle: 'From your watch, the day after a hard session against other days',
            colors: colors,
            child: AssociationList(found: m.recovery, unit: 'days', empty: ''),
          ),
        ],
        const SizedBox(height: 14),
        GardenSection(
          title: 'What goes with exercising',
          subtitle: 'How often you exercised on days with each thing. Goes together, not necessarily causes',
          colors: colors,
          child: AssociationList(found: m.links, unit: 'days', empty: 'Nothing stands out yet. A longer period shows more.'),
        ),
      ],
    );
  }
}

/// Food: when you eat, where from, drinks, and what goes with healthier days.
class FoodInsightsSection extends ConsumerWidget {
  const FoodInsightsSection({super.key, required this.range});

  final DateRange range;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = GardenColors.of(context);
    final f = ref.watch(foodInsightsProvider(range)).value;
    if (f == null) return const SizedBox.shrink();
    String perWeek(int n) => (n / f.weeks).toStringAsFixed(n / f.weeks < 10 ? 1 : 0);
    final drinkDays = [
      for (final (i, n) in f.alcoholByWeekday.indexed)
        if (n > 0 && n >= f.alcoholByWeekday.reduce((a, b) => a > b ? a : b)) _weekdayNames[i],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (f.timedDays >= 4)
          GardenSection(
            title: 'When you eat',
            subtitle: 'On ${f.timedDays} days with meal times',
            colors: colors,
            child: Column(
              children: [
                _Fact(Icons.wb_sunny_outlined, DayTone.food, 'First meal around ${_clock(f.firstMeal!)}',
                    f.noBreakfastDays == 0 ? 'Every day before 11:00' : 'Nothing before 11:00 on ${_days(f.noBreakfastDays)}'),
                _Fact(Icons.nights_stay_outlined, DayTone.food, 'Last meal around ${_clock(f.lastMeal!)}',
                    f.lateDays == 0 ? 'Never from 22:00' : 'From 22:00 on ${_days(f.lateDays)}'),
                if (f.mealsPerDay != null) _Fact(Icons.restaurant, DayTone.food, '${f.mealsPerDay!.toStringAsFixed(1)} meals a day', 'Snacks and drinks not counted'),
              ],
            ),
          ),
        if (f.sources.isNotEmpty) ...[
          const SizedBox(height: 14),
          GardenSection(
            title: 'Where your meals come from',
            subtitle: 'How healthy and how much, on average',
            colors: colors,
            child: Column(
              children: [
                for (final s in f.sources.take(6))
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Expanded(child: Text(s.label, style: uiText(14, FontWeight.w600, colors.ink))),
                        Text('${s.meals}', style: uiText(13, FontWeight.w600, colors.ink)),
                        SizedBox(width: 64, child: Text(s.health == null ? '–' : '${s.health!.toStringAsFixed(1)}/5', textAlign: TextAlign.end, style: uiText(13, FontWeight.w400, colors.muted))),
                        SizedBox(width: 64, child: Text(s.price == null ? '–' : _money(s.price!), textAlign: TextAlign.end, style: uiText(13, FontWeight.w400, colors.muted))),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (f.sugary + f.caffeine + f.alcohol > 0) ...[
          const SizedBox(height: 14),
          GardenSection(
            title: 'Drinks',
            subtitle: 'A week, on average',
            colors: colors,
            child: Column(
              children: [
                if (f.caffeine > 0) _Fact(Icons.coffee_outlined, DayTone.food, '${perWeek(f.caffeine)} with caffeine', 'Kopi, teh, coffee, cola and the like'),
                if (f.sugary > 0) _Fact(Icons.local_drink_outlined, DayTone.food, '${perWeek(f.sugary)} sweet', 'Bubble tea, juice, soft drinks; kosong and zero left out'),
                if (f.alcohol > 0)
                  _Fact(Icons.sports_bar_outlined, DayTone.food, '${perWeek(f.alcohol)} with alcohol', drinkDays.isEmpty || drinkDays.length > 2 ? 'Spread across the week' : 'Mostly on ${drinkDays.join(' and ')}'),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        GardenSection(
          title: 'What goes with healthier days',
          subtitle: 'How healthy the day’s food was, 1–5, on days with each thing. Goes together, not necessarily causes',
          colors: colors,
          child: AssociationList(found: f.links, unit: 'days', empty: 'Nothing stands out yet. A longer period shows more.'),
        ),
      ],
    );
  }
}

/// Money: where food money goes, prices going up, cabs, and spending more.
class MoneyInsightsSection extends ConsumerWidget {
  const MoneyInsightsSection({super.key, required this.range});

  final DateRange range;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = GardenColors.of(context);
    final m = ref.watch(moneyInsightsProvider(range)).value;
    if (m == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (m.habits.isNotEmpty)
          GardenSection(
            title: 'Where food money goes',
            subtitle: 'What cost the most over the period, a price times how often',
            colors: colors,
            child: Column(
              children: [
                for (final h in m.habits)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Row(
                      children: [
                        Expanded(child: Text(h.name, style: uiText(14, FontWeight.w600, colors.ink), overflow: TextOverflow.ellipsis)),
                        Text('${h.times}×', style: uiText(13, FontWeight.w400, colors.muted)),
                        SizedBox(width: 72, child: Text(_money(h.total), textAlign: TextAlign.end, style: uiText(14, FontWeight.w600, colors.ink))),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        if (m.priceUps.isNotEmpty) ...[
          const SizedBox(height: 14),
          GardenSection(
            title: 'Costing more',
            subtitle: 'The same food, earlier against later in the period',
            colors: colors,
            child: Column(
              children: [
                for (final p in m.priceUps)
                  _Fact(Icons.trending_up, DayTone.gift, p.name, '${_money(p.was)} → ${_money(p.now)}, ${((p.now / p.was - 1) * 100).round()}% more'),
              ],
            ),
          ),
        ],
        if (m.cabRides > 0) ...[
          const SizedBox(height: 14),
          GardenSection(
            title: 'Cabs',
            colors: colors,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Fact(Icons.local_taxi_outlined, DayTone.ride, '${m.cabRides} ${m.cabRides == 1 ? 'ride' : 'rides'}, ${_money(m.cabSpend)}',
                    '${m.cabWeekday} on work days, ${m.cabWeekend} at weekends${m.cabApps.length > 1 ? ' · ${m.cabApps.entries.map((e) => '${e.key} ${e.value}').join(', ')}' : ''}'),
                if (m.cabLinks.isNotEmpty) AssociationList(found: m.cabLinks, unit: 'days', empty: ''),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        GardenSection(
          title: 'What goes with spending more',
          subtitle: 'Food spending on days with each thing. Goes together, not necessarily causes',
          colors: colors,
          child: AssociationList(found: m.spendLinks, unit: 'days', empty: 'Nothing stands out yet. A longer period shows more.'),
        ),
      ],
    );
  }
}

/// Symptoms over the period: each with its days (open to see them), the
/// period before, and the last time; what goes with them; and the watch's
/// resting heart rate and HRV.
class HealthInsightsSection extends ConsumerWidget {
  const HealthInsightsSection({super.key, required this.range});

  final DateRange range;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = GardenColors.of(context);
    final h = ref.watch(healthInsightsProvider(range)).value;
    if (h == null) return const SizedBox.shrink();
    final before = previousPeriod(range) == null ? null : previousWord(range);
    final today = DateTime.now();
    String change(double? now, double? was, String unit) {
      if (now == null) return 'No watch data';
      final base = '${now.round()} $unit on average';
      if (was == null || before == null) return base;
      final d = (now - was).round();
      return d == 0 ? '$base, the same as $before' : '$base, ${d.abs()} ${d > 0 ? 'higher' : 'lower'} than $before';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GardenSection(
          title: 'Symptoms',
          subtitle: h.symptoms.isEmpty ? null : 'On ${_days(h.symptomDays)} of ${h.days}. Open one to see its days',
          colors: colors,
          child: h.symptoms.isEmpty
              ? Text('None logged in this period.', style: uiText(13, FontWeight.w400, colors.muted))
              : Column(
                  children: [
                    for (final s in h.symptoms)
                      ExpandableDays(
                        days: s.days,
                        header: _Fact(
                          Icons.healing_outlined,
                          DayTone.body,
                          '${s.name}  ·  ${_days(s.days.length)}',
                          [
                            if (s.before != null && before != null) '${s.before} $before',
                            if (s.last != null) 'last ${sinceText(s.last!, today)}',
                          ].join(', '),
                        ),
                      ),
                  ],
                ),
        ),
        if (h.symptoms.isNotEmpty) ...[
          const SizedBox(height: 14),
          GardenSection(
            title: 'What goes with symptom days',
            subtitle: 'How often a day had a symptom, with and without each thing. Goes together, not necessarily causes',
            colors: colors,
            child: AssociationList(found: h.links, unit: 'days', empty: 'Nothing stands out yet. A longer period shows more.'),
          ),
        ],
        if (h.restingHr != null || h.hrv != null) ...[
          const SizedBox(height: 14),
          GardenSection(
            title: 'Heart',
            subtitle: 'From your watch',
            colors: colors,
            child: Column(
              children: [
                _Fact(Icons.favorite_border, DayTone.body, 'Resting heart rate', change(h.restingHr, h.restingHrBefore, 'bpm')),
                if (h.hrv != null) _Fact(Icons.monitor_heart_outlined, DayTone.body, 'HRV', change(h.hrv, h.hrvBefore, 'ms')),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// Activities not done for a while: days since, against how often they
/// usually come round. Open one to see its days.
class BeenAWhileSection extends ConsumerWidget {
  const BeenAWhileSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = GardenColors.of(context);
    final found = ref.watch(sinceLastProvider).value ?? const <SinceLast>[];
    if (found.isEmpty) return const SizedBox.shrink();
    // Overdue first: longest past their usual gap.
    final overdue = [...found]..sort((a, b) => (b.days / (b.usualGap ?? 1).clamp(1, 1e9)).compareTo(a.days / (a.usualGap ?? 1).clamp(1, 1e9)));
    return GardenSection(
      title: 'Been a while',
      subtitle: 'Since you last did these, against how often they usually come round',
      colors: colors,
      child: Column(
        children: [
          for (final s in overdue.take(8))
            _Fact(
              Icons.history,
              DayTone.tag,
              '${s.name}  ·  ${s.days} days',
              [
                'Last on ${_date(s.last)}',
                if (s.usualGap case final g?) g <= 1.5 ? 'usually most days' : 'usually every ${g.round()} days',
              ].join(', '),
            ),
        ],
      ),
    );
  }

  static String _date(DateTime d) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day} ${months[d.month - 1]}${d.year == DateTime.now().year ? '' : ' ${d.year}'}';
  }
}
