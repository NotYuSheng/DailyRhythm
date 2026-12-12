import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/palette.dart';
import '../../../shared/utils/date_utils.dart';
import '../../../shared/widgets/ui/ui.dart';
import '../../metrics/presentation/screens/metrics_screen.dart';
import '../../tags/presentation/screens/tag_calendar_screen.dart';
import '../../today/presentation/checkin_card.dart';
import '../../today/presentation/today_screen.dart';
import '../data/journal_month.dart';

/// Looking back: a month as a calendar, each day coloured by its mood, and
/// the month's days as a list under it. Any day opens in full.
class JournalScreen extends ConsumerStatefulWidget {
  const JournalScreen({super.key, this.month});

  /// Any date in the month to show first; this month when null.
  final DateTime? month;

  /// The time now; replaced in tests.
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  @override
  ConsumerState<JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends ConsumerState<JournalScreen> {
  late DateTime _month = () {
    final d = widget.month ?? JournalScreen.clock();
    return DateTime(d.year, d.month);
  }();

  void _moveMonth(int delta) => setState(() => _month = DateTime(_month.year, _month.month + delta));

  void _open(DateTime day) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => TodayScreen(day: day)));

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final today = dayOf(JournalScreen.clock());
    final isCurrentMonth = _month.year == today.year && _month.month == today.month;
    final days = ref.watch(journalMonthProvider(_month));

    return Scaffold(
      backgroundColor: c.background,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (Navigator.canPop(context)) ...[
                  _HeaderButton(icon: FLucideIcons.x, tooltip: 'Close', onPressed: () => Navigator.pop(context)),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(DateFormat('y').format(_month), style: uiText(14, FontWeight.w500, c.mutedForeground)),
                      Semantics(
                        header: true,
                        child: Text(DateFormat('MMMM').format(_month), style: uiText(32, FontWeight.w800, c.foreground, height: 1.15)),
                      ),
                    ],
                  ),
                ),
                _HeaderButton(icon: FLucideIcons.chevronLeft, tooltip: 'Previous month', onPressed: () => _moveMonth(-1)),
                const SizedBox(width: 8),
                _HeaderButton(icon: FLucideIcons.chevronRight, tooltip: 'Next month', onPressed: isCurrentMonth ? null : () => _moveMonth(1)),
              ],
            ),
            const SizedBox(height: 16),
            ...days.when(
              loading: () => [const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))],
              error: (e, _) => [Text('Couldn’t load the journal: $e')],
              data: (list) {
                final past = [for (final d in list) if (!d.date.isAfter(today)) d];
                final logged = [for (final d in past.reversed) if (d.log.logged) d];
                return [
                  _Calendar(days: list, today: today, onPick: _open),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _LinkChip(
                        icon: FLucideIcons.chartNoAxesColumn,
                        label: '${DateFormat('MMMM').format(_month)} in Insights',
                        onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => MetricsScreen(month: _month))),
                      ),
                      _LinkChip(icon: FLucideIcons.tag, label: 'By tag', onPressed: () => pickTagCalendar(context, ref)),
                    ],
                  ),
                  UiSectionLabel(logged.isEmpty ? 'Nothing logged yet' : '${logged.length} ${logged.length == 1 ? 'day' : 'days'} logged'),
                  if (logged.isEmpty)
                    UiPanel(
                      child: Text(
                        isCurrentMonth ? 'Days you log show up here, newest first.' : 'Nothing was logged this month. Quiet months are fine.',
                        style: uiText(14, FontWeight.w400, c.mutedForeground),
                      ),
                    ),
                  for (final d in logged) _DayRow(day: d, onTap: () => _open(d.date)),
                ];
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// The colour for a mood from 1 (awful) to 5 (great).
Color moodColor(BuildContext context, int mood) {
  final dark = context.theme.colors.brightness == Brightness.dark;
  return switch (mood) {
    1 => dark ? const Color(0xFFF87171) : const Color(0xFFDC2626),
    2 => dark ? const Color(0xFFFB923C) : const Color(0xFFEA580C),
    3 => dark ? const Color(0xFFFACC15) : const Color(0xFFA16207),
    4 => dark ? const Color(0xFF4ADE80) : const Color(0xFF16A34A),
    _ => dark ? const Color(0xFF2DD4BF) : const Color(0xFF0F766E),
  };
}

class _Calendar extends StatelessWidget {
  const _Calendar({required this.days, required this.today, required this.onPick});

  final List<JournalDay> days;
  final DateTime today;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    // Weeks start on Monday; blank cells before the 1st.
    final lead = days.first.date.weekday - 1;
    final weekdays = DateFormat.E();
    return UiPanel(
      padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
      child: Column(
        children: [
          Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: ExcludeSemantics(
                    child: Text(
                      weekdays.format(DateTime(2024, 1, 1 + i)).substring(0, 1),
                      textAlign: TextAlign.center,
                      style: uiText(12, FontWeight.w600, c.mutedForeground),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          GridView.count(
            crossAxisCount: 7,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: .9,
            children: [
              for (var i = 0; i < lead; i++) const SizedBox.shrink(),
              for (final d in days) _DayCell(day: d, today: today, onPick: onPick),
            ],
          ),
          const SizedBox(height: 4),
          ExcludeSemantics(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text('Awful', style: uiText(11, FontWeight.w500, c.mutedForeground)),
                const SizedBox(width: 6),
                for (var m = 1; m <= 5; m++)
                  Container(
                    width: 12,
                    height: 12,
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    decoration: BoxDecoration(color: moodColor(context, m).withValues(alpha: .45), shape: BoxShape.circle),
                  ),
                const SizedBox(width: 6),
                Text('Great', style: uiText(11, FontWeight.w500, c.mutedForeground)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DayCell extends StatelessWidget {
  const _DayCell({required this.day, required this.today, required this.onPick});

  final JournalDay day;
  final DateTime today;
  final ValueChanged<DateTime> onPick;

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final future = day.date.isAfter(today);
    final isToday = day.date == today;
    final mood = day.log.dayMood;
    final logged = day.log.logged;
    final label = [
      DateFormat('d MMMM').format(day.date),
      if (future)
        'not yet'
      else if (!logged)
        'nothing logged'
      else ...[
        if (mood != null) 'mood ${CheckinCard.moods[mood - 1].$2.toLowerCase()}',
        if (day.moments.isNotEmpty) '${day.moments.length} ${day.moments.length == 1 ? 'moment' : 'moments'}',
      ],
    ].join(', ');
    final fill = mood == null ? (logged ? c.secondary : Colors.transparent) : moodColor(context, mood).withValues(alpha: .3);
    return Semantics(
      button: !future,
      label: label,
      excludeSemantics: true,
      child: InkResponse(
        onTap: future ? null : () => onPick(day.date),
        radius: 24,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 36,
              height: 36,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: fill,
                shape: BoxShape.circle,
                border: isToday ? Border.all(color: c.primary, width: 2) : null,
              ),
              child: Text(
                '${day.date.day}',
                style: uiText(14, isToday || mood != null ? FontWeight.w700 : FontWeight.w500,
                    future ? c.mutedForeground.withValues(alpha: .5) : mood == null ? (logged ? c.foreground : c.mutedForeground) : c.foreground),
              ),
            ),
            const SizedBox(height: 3),
            Container(
              width: 5,
              height: 5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: day.moments.isEmpty ? Colors.transparent : PaletteScope.of(context).accentText(c.brightness),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A logged day in the list: its date and mood, what was logged, and its
/// first moment.
class _DayRow extends StatelessWidget {
  const _DayRow({required this.day, required this.onTap});

  final JournalDay day;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final l = day.log;
    final mood = l.dayMood;
    final exercise = l.exerciseKinds + l.workouts;
    final summary = [
      if (l.sleepHours case final h?) '${formatHours(h)} sleep',
      if (l.mealCount > 0) '${l.mealCount} ${l.mealCount == 1 ? 'meal' : 'meals'}',
      if (exercise > 0) exercise == 1 ? 'exercise' : '$exercise workouts',
      if (day.moments.length > 1) '${day.moments.length} moments',
    ].join(' · ');
    final moment = day.moments.where((m) => m.text.isNotEmpty).firstOrNull;
    final tags = [for (final t in l.tagNames) if (!l.routineTags.contains(t)) t];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: c.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: c.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 44,
                  child: Column(
                    children: [
                      Text(DateFormat('EEE').format(day.date).toUpperCase(), style: uiText(11, FontWeight.w600, c.mutedForeground)),
                      Text('${day.date.day}', style: uiText(22, FontWeight.w700, c.foreground, height: 1.1)),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                if (mood != null) ...[
                  UiIconTile(CheckinCard.moods[mood - 1].$3, color: moodColor(context, mood), semanticLabel: 'Mood ${CheckinCard.moods[mood - 1].$2.toLowerCase()}'),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (moment != null)
                        Text(moment.text, maxLines: 2, overflow: TextOverflow.ellipsis, style: uiText(15, FontWeight.w500, c.foreground)),
                      if (summary.isNotEmpty) Text(summary, style: uiText(13, FontWeight.w400, c.mutedForeground)),
                      if (tags.isNotEmpty)
                        Text(tags.join(', '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: uiText(13, FontWeight.w500, PaletteScope.of(context).accentText(c.brightness))),
                      if (moment == null && summary.isEmpty && tags.isEmpty)
                        Text(mood == null ? 'Checked in' : 'Mood only', style: uiText(13, FontWeight.w400, c.mutedForeground)),
                    ],
                  ),
                ),
                Icon(FLucideIcons.chevronRight, size: 18, color: c.mutedForeground),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LinkChip extends StatelessWidget {
  const _LinkChip({required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final accent = PaletteScope.of(context).accentText(c.brightness);
    return OutlinedButton.icon(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(0, 40),
        backgroundColor: c.card,
        side: BorderSide(color: c.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      icon: Icon(icon, size: 16, color: accent),
      label: Text(label, style: uiText(14, FontWeight.w600, accent)),
    );
  }
}

class _HeaderButton extends StatelessWidget {
  const _HeaderButton({required this.icon, required this.tooltip, required this.onPressed});

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: Icon(icon, size: 20),
      style: IconButton.styleFrom(
        minimumSize: const Size(44, 44),
        backgroundColor: c.card,
        foregroundColor: c.foreground,
        disabledBackgroundColor: c.card.withValues(alpha: .5),
        disabledForegroundColor: c.mutedForeground.withValues(alpha: .5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: c.border)),
      ),
    );
  }
}
