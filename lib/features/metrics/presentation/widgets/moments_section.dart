import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../shared/services/database/database_provider.dart';
import '../../../../shared/services/database/repositories/journal_repository.dart';
import '../../../../shared/utils/date_utils.dart';
import '../../../garden/presentation/garden_style.dart';
import '../../../today/presentation/today_screen.dart';
import '../../../garden/presentation/widgets/moment_sheet.dart';
import '../../../journal/data/models/journal_entry.dart';
import '../../../journal/domain/highlights.dart';
import '../../data/models/metric_data.dart';
import '../../../../shared/widgets/ui/ui.dart';

/// The period's moments, up to today; all time from the first entry.
final periodMomentsProvider = FutureProvider.autoDispose.family<List<JournalEntry>, DateRange>((ref, range) async {
  final db = ref.watch(databaseProvider);
  final first = range.isAllTime ? await db.firstLoggedDay() : null;
  final today = dayOf(DateTime.now());
  final end = range.end.isAfter(today) ? today : dayOf(range.end);
  return JournalRepository(db).inRange(dayOf(first ?? range.start), end);
});

/// How many moments the period has, and a few worth seeing again; each
/// opens its day.
class MomentsSection extends ConsumerWidget {
  const MomentsSection({super.key, required this.range});

  final DateRange range;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = GardenColors.of(context);
    final moments = ref.watch(periodMomentsProvider(range)).value;
    if (moments == null || moments.isEmpty) return const SizedBox.shrink();
    final highlights = momentHighlights(moments);
    final n = moments.length;
    return GardenSection(
      title: 'Moments',
      subtitle: '$n ${n == 1 ? 'moment' : 'moments'} written',
      colors: colors,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final m in highlights) _MomentRow(moment: m),
          // Every moment, not just the few above.
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4)),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(builder: (_) => _AllMomentsScreen(range: range)),
              ),
              icon: const Icon(Icons.format_list_bulleted, size: 18),
              label: Text(n == 1 ? 'See it' : 'See all $n'),
            ),
          ),
        ],
      ),
    );
  }
}

/// A moment in a line or two with its day; opens the day.
class _MomentRow extends StatelessWidget {
  const _MomentRow({required this.moment});

  final JournalEntry moment;

  @override
  Widget build(BuildContext context) {
    final colors = GardenColors.of(context);
    final m = moment;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => TodayScreen(day: m.date))),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('“${m.text.trim()}”', style: uiText(15, FontWeight.w600, colors.ink)),
            Text(
              [DateFormat('EEE d MMM y').format(m.date), if (momentMoodWords[m.mood] case final w?) w].join(' · '),
              style: uiText(12, FontWeight.w500, colors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

/// Every moment of the period, newest first; each opens its day.
class _AllMomentsScreen extends ConsumerWidget {
  const _AllMomentsScreen({required this.range});

  final DateRange range;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = GardenColors.of(context);
    final moments = ref.watch(periodMomentsProvider(range)).value;
    return Scaffold(
      backgroundColor: colors.ground,
      appBar: AppBar(
        backgroundColor: colors.ground,
        scrolledUnderElevation: 0,
        title: Text('Moments, ${range.label}', style: uiText(18, FontWeight.w700, colors.ink)),
      ),
      body: moments == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                UiPanel(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Material(
                    type: MaterialType.transparency,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, m) in moments.reversed.indexed) ...[
                          if (i > 0) Divider(height: 1, color: colors.muted.withValues(alpha: .2)),
                          _MomentRow(moment: m),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
