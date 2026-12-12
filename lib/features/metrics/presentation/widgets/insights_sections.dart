import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../shared/widgets/ui/ui.dart';
import '../../../garden/presentation/garden_style.dart';
import '../../data/models/metric_data.dart';
import '../../data/providers/metrics_providers.dart';
import '../../data/services/insights_service.dart';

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
