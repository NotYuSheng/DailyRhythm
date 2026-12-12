import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/palette.dart';
import '../../../shared/models/mood_entry.dart';
import '../../../shared/providers/common_providers.dart';
import '../../../shared/services/database/database_provider.dart';
import '../../../shared/services/database/repositories/checkin_repository.dart';
import '../../../shared/utils/date_utils.dart';
import '../../../shared/widgets/ui/ui.dart';
import '../../garden/data/garden_providers.dart';
import '../../garden/presentation/widgets/day_log_card.dart';
import '../../garden/presentation/widgets/moment_sheet.dart';
import '../../journal/data/models/journal_entry.dart';
import '../../tags/data/models/tag.dart';
import '../../tags/data/providers/tag_providers.dart';
import '../../tidy/presentation/tidy_prompt.dart';
import 'checkin_card.dart';
import 'moment_tile.dart';

/// One day: how it went, how sleep and food are going, what was logged,
/// and its moments. Opens on today; the arrows step to other days.
class TodayScreen extends ConsumerStatefulWidget {
  const TodayScreen({super.key, this.day});

  /// The day shown first; today when null (yesterday in the small hours,
  /// until yesterday has its mood).
  final DateTime? day;

  /// The time now; replaced in tests.
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  @override
  ConsumerState<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends ConsumerState<TodayScreen> {
  /// Before this hour the night isn't over: opening the app is still
  /// yesterday for someone who hasn't slept yet.
  static const _nightEndsHour = 5;

  /// Whether it opened on yesterday because it's the small hours.
  late bool _lateNight = widget.day == null && TodayScreen.clock().hour < _nightEndsHour;

  late DateTime _day = _lateNight
      ? dayOf(TodayScreen.clock()).subtract(const Duration(days: 1))
      : dayOf(widget.day ?? TodayScreen.clock());

  @override
  void initState() {
    super.initState();
    if (_lateNight) _todayIfYesterdayDone();
  }

  /// Yesterday already has its mood: it was wrapped up, so open on today.
  Future<void> _todayIfYesterdayDone() async {
    final yesterday = _day;
    if (await ref.read(databaseProvider).getMoodEntryByDate(yesterday) == null) return;
    if (mounted && _day == yesterday) {
      setState(() {
        _day = dayOf(TodayScreen.clock());
        _lateNight = false;
      });
    }
  }

  void _go(int days) => setState(() {
        _day = DateTime(_day.year, _day.month, _day.day + days);
        _lateNight = false;
      });

  /// Today, Yesterday, or the day of the week.
  static String _title(DateTime day, DateTime today) {
    final ago = daysBetween(day, today);
    if (ago == 0) return 'Today';
    if (ago == 1) return 'Yesterday';
    return DateFormat('EEEE').format(day);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final day = _day;
    final now = dayOf(TodayScreen.clock());
    final isToday = day == now;
    final mood = ref.watch(moodEntryProvider(day)).value;
    final checkin = ref.watch(checkinProvider(day)).value;
    final moments = ref.watch(momentsProvider(day)).value ?? const <JournalEntry>[];
    final tags = {for (final t in ref.watch(allTagsProvider).value ?? const <Tag>[]) t.id: t.name};

    /// Sets one rating, or takes it off when [value] is null.
    Future<void> saveCheckin(String field, int? value) async {
      await CheckinRepository(ref.read(databaseProvider)).update(
        day,
        energy: field == 'energy' ? value : null,
        stress: field == 'stress' ? value : null,
        focus: field == 'focus' ? value : null,
        clear: {if (value == null) field},
      );
      invalidateGardenDay(ref, day);
    }

    Future<void> addMoment([JournalEntry? entry]) async {
      if (await showMomentSheet(context, day, entry: entry)) invalidateGardenDay(ref, day);
    }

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
                      Text(DateFormat('EEEE d MMMM').format(day), style: uiText(14, FontWeight.w500, c.mutedForeground)),
                      Semantics(header: true, child: Text(_title(day, now), style: uiText(32, FontWeight.w800, c.foreground, height: 1.15))),
                    ],
                  ),
                ),
                _HeaderButton(icon: FLucideIcons.chevronLeft, tooltip: 'Previous day', onPressed: () => _go(-1)),
                const SizedBox(width: 8),
                _HeaderButton(icon: FLucideIcons.chevronRight, tooltip: 'Next day', onPressed: isToday ? null : () => _go(1)),
              ],
            ),
            if (_lateNight)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('It’s past midnight, so this is still yesterday.', style: uiText(14, FontWeight.w500, c.mutedForeground)),
              ),
            if (!isToday && !_lateNight)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: () => setState(() => _day = now),
                  style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4), minimumSize: const Size(0, 36)),
                  child: Text('Back to today', style: uiText(14, FontWeight.w600, PaletteScope.of(context).accentText(c.brightness))),
                ),
              ),
            const SizedBox(height: 16),
            CheckinCard(
              checkin: checkin,
              mood: mood?.moodLevel,
              isToday: isToday,
              onMood: (level) async {
                final db = ref.read(databaseProvider);
                if (level == null) {
                  // Tapped again: no mood for the day. A note written with
                  // it goes too, so ask first.
                  final current = mood;
                  if (current?.id == null) return;
                  if ((current!.notes ?? '').trim().isNotEmpty) {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('Clear the mood?'),
                        content: Text('Its note goes too: “${current.notes!.trim()}”'),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep')),
                          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Clear')),
                        ],
                      ),
                    );
                    if (ok != true) return;
                  }
                  await db.deleteMoodEntry(current.id!);
                } else {
                  // Change only the level: the day's mood notes stay.
                  await db.upsertMoodEntry(
                    MoodEntry(date: day, timestamp: DateTime.now(), moodLevel: level, emoji: mood?.emoji ?? '', notes: mood?.notes),
                  );
                }
                invalidateDayLog(ref, day);
              },
              onEnergy: (v) => saveCheckin('energy', v),
              onStress: (v) => saveCheckin('stress', v),
              onFocus: (v) => saveCheckin('focus', v),
            ),
            const SizedBox(height: 16),
            const TidyPrompt(),
            DayLogCard(day: day),
            UiSectionLabel('Moments', action: 'Add a moment', onAction: addMoment),
            if (moments.isEmpty)
              UiPanel(
                child: Text(
                  'Anything worth remembering? A moment is a line or two about something that happened.',
                  style: uiText(14, FontWeight.w400, c.mutedForeground),
                ),
              ),
            for (final m in moments) MomentTile(moment: m, tagNames: tags, onTap: () => addMoment(m)),
          ],
        ),
      ),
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
