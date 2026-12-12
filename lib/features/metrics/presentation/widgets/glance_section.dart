import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../shared/models/spending_entry.dart';
import '../../../../shared/widgets/ui/ui.dart';
import '../../../garden/presentation/garden_style.dart';
import '../../data/models/metric_data.dart';
import '../../data/providers/metrics_providers.dart';
import '../../data/services/level_report.dart';

final _whole = NumberFormat('#,##0');
String _money(double v) => '\$${_whole.format(v.round())}';

/// Mood 1–5 in words.
String moodWord(double mood) => const ['Awful', 'Bad', 'Okay', 'Good', 'Great'][(mood.round() - 1).clamp(0, 4)];

/// Sleep, mood, exercise and spending for the period, each against the
/// period before; tapping one opens its area ('sleep', 'mood', 'exercise',
/// 'money').
class GlanceGrid extends ConsumerWidget {
  const GlanceGrid({super.key, required this.range, required this.onOpen});

  final DateRange range;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glance = ref.watch(glanceProvider(range)).value;
    if (glance == null) return const SizedBox(height: 196);
    final g = glance;
    final last = previousWord(range);
    // Against the period before, in words: no good or bad colour.
    String? change(num? now, num? before, String Function(num) format, {String more = 'more', String less = 'less'}) {
      if (now == null || before == null || range.isAllTime) return null;
      final d = now - before;
      if (d.abs() < 0.05) return 'Same as $last';
      return '${format(d.abs())} ${d > 0 ? more : less} than $last';
    }

    String perWeek(double v) => v.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
    String perDay(double v) => '\$${v.toStringAsFixed(v < 10 ? 2 : 0)}';
    final exerciseBefore = g.exercisePerWeekBefore;
    final foodBefore = g.foodPerDayBefore;
    final tiles = [
      _Tile(
        area: 'sleep',
        tone: DayTone.sleep,
        icon: Icons.bedtime_outlined,
        label: 'Sleep',
        value: g.sleepHours == null ? '–' : '${g.sleepHours!.toStringAsFixed(1)}h',
        detail: g.sleepHours == null ? 'No nights logged' : change(g.sleepHours, g.sleepHoursBefore, (d) => '${d.toStringAsFixed(1)}h') ?? 'a night',
      ),
      _Tile(
        area: 'mood',
        tone: DayTone.tag,
        icon: Icons.sentiment_satisfied_outlined,
        label: 'Mood',
        value: g.mood == null ? '–' : moodWord(g.mood!),
        detail: g.mood == null ? 'No days rated' : change(g.mood, g.moodBefore, (d) => d.toStringAsFixed(1), more: 'higher', less: 'lower') ?? '${g.mood!.toStringAsFixed(1)} of 5',
      ),
      _Tile(
        area: 'exercise',
        tone: DayTone.move,
        icon: Icons.directions_run,
        label: 'Exercise',
        value: '${g.exerciseDays} ${g.exerciseDays == 1 ? 'day' : 'days'}',
        // A rate: a month of 31 days, or one still going, compares fairly.
        detail: range.isAllTime || exerciseBefore == null
            ? '${perWeek(g.exercisePerWeek)} a week'
            : '${perWeek(g.exercisePerWeek)} a week, ${perWeek(exerciseBefore)} $last',
      ),
      _Tile(
        area: 'money',
        tone: DayTone.food,
        icon: Icons.payments_outlined,
        label: 'Spent',
        value: g.foodSpend == 0 ? '–' : _money(g.foodSpend),
        detail: [
          if (g.foodSpend > 0) foodBefore == null || range.isAllTime ? '${perDay(g.foodPerDay)} a day on food' : '${perDay(g.foodPerDay)} a day, ${perDay(foodBefore)} $last',
          if (g.cabRides > 0) '+ ${_money(g.cabSpend)} on ${g.cabRides} ${g.cabRides == 1 ? 'cab' : 'cabs'}',
        ].join('\n').ifEmpty ?? 'Nothing priced',
      ),
    ];
    return Column(
      children: [
        for (final (r, row) in [tiles.sublist(0, 2), tiles.sublist(2)].indexed)
          Padding(
            padding: EdgeInsets.only(bottom: r == 0 ? 10 : 0),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, t) in row.indexed) ...[
                    if (i > 0) const SizedBox(width: 10),
                    Expanded(
                      child: _GlanceTile(tile: t, onTap: () => onOpen(t.area)),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Tile {
  const _Tile({required this.area, required this.tone, required this.icon, required this.label, required this.value, required this.detail});

  final String area, label, value, detail;
  final DayTone tone;
  final IconData icon;
}

class _GlanceTile extends StatelessWidget {
  const _GlanceTile({required this.tile, required this.onTap});

  final _Tile tile;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    return Semantics(
      button: true,
      label: '${tile.label}: ${tile.value}, ${tile.detail}. Opens ${tile.label.toLowerCase()}.',
      excludeSemantics: true,
      child: Material(
        color: c.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: c.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    UiIconTile(tile.icon, color: tile.tone.ink(context), tint: tile.tone.tint(context), size: 28),
                    const SizedBox(width: 8),
                    Expanded(child: Text(tile.label, style: uiText(13, FontWeight.w500, c.mutedForeground))),
                    Icon(Icons.chevron_right, size: 18, color: c.mutedForeground),
                  ],
                ),
                const SizedBox(height: 10),
                Text(tile.value, maxLines: 1, overflow: TextOverflow.ellipsis, style: uiText(22, FontWeight.w700, c.foreground, height: 1.1)),
                const SizedBox(height: 4),
                Text(tile.detail, style: uiText(12, FontWeight.w400, c.mutedForeground)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Where the money went: food, events and gifts, and cabs with why.
class MoneySection extends ConsumerWidget {
  const MoneySection({super.key, required this.range});

  final DateRange range;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = GardenColors.of(context);
    final g = ref.watch(glanceProvider(range)).value;
    if (g == null) return const SizedBox.shrink();
    final total = g.foodSpend + g.eventSpend + g.cabSpend;
    if (total == 0) {
      return GardenSection(
        title: 'Money',
        colors: colors,
        child: Text('Nothing with a price logged in this period.', style: uiText(14, FontWeight.w400, colors.muted)),
      );
    }
    Widget row(DayTone tone, IconData icon, String label, String? sub, double amount) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          UiIconTile(icon, color: tone.ink(context), tint: tone.tint(context), size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: uiText(14, FontWeight.w600, colors.ink)),
                if (sub != null) Text(sub, style: uiText(12, FontWeight.w400, colors.muted)),
              ],
            ),
          ),
          Text(_money(amount), style: uiText(15, FontWeight.w700, colors.ink)),
        ],
      ),
    );
    final reasons = [for (final e in g.cabReasons.entries.take(3)) '${SpendingEntry.cabReasons[e.key] ?? e.key} ${e.value}'];
    return GardenSection(
      title: 'Money',
      subtitle: '${_money(total)} in all',
      colors: colors,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // One bar split by where it went.
          LayoutBuilder(
            builder: (context, box) => Row(
              children: [
                for (final (amount, tone) in [(g.foodSpend, DayTone.food), (g.eventSpend, DayTone.gift), (g.cabSpend, DayTone.ride)])
                  if (amount > 0)
                    Container(
                      width: box.maxWidth * amount / total,
                      height: 10,
                      decoration: BoxDecoration(color: tone.ink(context), border: Border(right: BorderSide(color: colors.card, width: 2))),
                    ),
              ],
            ),
          ),
          if (g.foodSpend > 0) row(DayTone.food, Icons.restaurant, 'Food', null, g.foodSpend),
          if (g.eventSpend > 0) row(DayTone.gift, Icons.card_giftcard, 'Events and gifts', null, g.eventSpend),
          if (g.cabRides > 0)
            row(
              DayTone.ride,
              Icons.local_taxi_outlined,
              'Cabs',
              '${g.cabRides} ${g.cabRides == 1 ? 'ride' : 'rides'}, about ${_money(g.cabSpend / g.cabRides)} each'
                  '${(g.cabRidesBefore ?? 0) > 0 && !range.isAllTime ? ', ${g.cabRidesBefore} before' : ''}',
              g.cabSpend,
            ),
          if (reasons.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Why a cab', style: uiText(12, FontWeight.w600, colors.muted)),
            const SizedBox(height: 6),
            Wrap(spacing: 6, runSpacing: 6, children: [for (final r in reasons) UiBadge(r, color: DayTone.ride.ink(context))]),
          ],
        ],
      ),
    );
  }
}

extension on String {
  String? get ifEmpty => isEmpty ? null : this;
}
