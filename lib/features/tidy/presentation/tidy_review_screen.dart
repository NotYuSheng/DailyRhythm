import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'package:forui/forui.dart';

import '../../../shared/widgets/ui/ui.dart';
import '../../garden/presentation/garden_style.dart';
import '../../../shared/services/database/database_provider.dart';
import '../../garden/presentation/widgets/day_log_card.dart';
import '../../meals/data/models/meal_entry.dart';
import '../../meals/presentation/screens/add_meal_screen.dart';
import '../data/tidy_service.dart';
import '../domain/tidy_item.dart';

/// Goes through suggestions one at a time. Yes changes that entry at once,
/// No hides the suggestion for good, Skip leaves it for later, Edit opens
/// the entry to fix by hand. Stopping keeps every answer given.
class TidyReviewScreen extends ConsumerStatefulWidget {
  const TidyReviewScreen({super.key, required this.fixes, required this.handled});

  final List<TidyFix> fixes;

  /// Keys of the suggestions answered here (yes, no or edited), filled in
  /// as it goes, so the list can drop them.
  final Set<String> handled;

  @override
  ConsumerState<TidyReviewScreen> createState() => _TidyReviewScreenState();
}

class _TidyReviewScreenState extends ConsumerState<TidyReviewScreen> {
  var _index = 0;
  var _busy = false;
  var _yes = 0, _no = 0, _skipped = 0, _edited = 0;

  TidyService get _service => TidyService(ref.read(databaseProvider));

  TidyFix? get _fix => _index < widget.fixes.length ? widget.fixes[_index] : null;

  void _next() => setState(() {
        _index++;
        _busy = false;
      });

  Future<void> _answer(Future<void> Function(TidyFix fix) action) async {
    final fix = _fix;
    if (fix == null || _busy) return;
    setState(() => _busy = true);
    try {
      await action(fix);
    } finally {
      if (mounted) _next();
    }
  }

  Future<void> _sayYes(TidyFix fix) async {
    final messenger = ScaffoldMessenger.of(context);
    final applied = await _service.apply([fix]);
    widget.handled.add(fix.key);
    if (!mounted) return;
    invalidateDayLog(ref, fix.date ?? DateTime.now());
    if (applied == 0) {
      messenger.showSnackBar(SnackBar(
        content: Text(fix.type == TidyFix.brandType ? '${fix.name} already has a brand, so it was left as it is.' : 'That entry has changed since, so it was left as it is.'),
      ));
    } else {
      _yes++;
    }
  }

  Future<void> _sayNo(TidyFix fix) async {
    await _service.dismiss([fix.key]);
    widget.handled.add(fix.key);
    _no++;
  }

  Future<void> _edit(TidyFix fix) async {
    final entry = await ref.read(databaseProvider).getMealEntry(fix.mealId!);
    if (entry == null || !mounted) return;
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => AddMealScreen(entry: entry)));
    // Fixed by hand, so the suggestion may no longer fit.
    widget.handled.add(fix.key);
    _edited++;
    if (mounted) invalidateDayLog(ref, entry.date);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final fix = _fix;
    final total = widget.fixes.length;
    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        scrolledUnderElevation: 0,
        title: Text(fix == null ? 'All done' : 'Review', style: uiText(18, FontWeight.w700, c.foreground)),
      ),
      body: fix == null
          ? _Done(yes: _yes, no: _no, skipped: _skipped, edited: _edited)
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(value: _index / total, minHeight: 6, backgroundColor: c.border),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text('${_index + 1} of $total', style: uiText(13, FontWeight.w600, c.mutedForeground)),
                  ],
                ),
                const SizedBox(height: 16),
                _FixCard(key: ValueKey(fix.key), fix: fix),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: _busy ? null : () => _answer(_sayYes),
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  icon: const Icon(Icons.check),
                  label: const Text('Yes, change it'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _answer(_sayNo),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  icon: const Icon(Icons.close),
                  label: const Text('No, it’s right as it is'),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (fix.mealId != null)
                      Expanded(
                        child: TextButton.icon(
                          onPressed: _busy ? null : () => _answer(_edit),
                          icon: const Icon(Icons.edit_outlined),
                          label: const Text('Fix it myself'),
                        ),
                      ),
                    Expanded(
                      child: TextButton.icon(
                        onPressed: _busy
                            ? null
                            : () {
                                _skipped++;
                                _next();
                              },
                        icon: const Icon(Icons.skip_next),
                        label: const Text('Not sure, skip'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
    );
  }
}

/// One suggestion: the entry as it is, and what would change.
class _FixCard extends ConsumerWidget {
  const _FixCard({super.key, required this.fix});

  final TidyFix fix;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder<MealEntry?>(
      future: fix.mealId == null ? Future.value(null) : ref.read(databaseProvider).getMealEntry(fix.mealId!),
      builder: (context, snap) {
        final m = snap.data;
        final when = fix.date ?? m?.date;
        final details = [
          if (when != null) DateFormat('EEE d MMM y').format(when),
          if (m != null && m.timeKnown) DateFormat.jm().format(m.time),
          if (m?.price case final price?) formatMoney(price, m!.currency),
          if (m != null) m.isSide ? 'a side' : 'a ${m.kind}',
        ];
        final change = fix.label.contains(' → ') ? fix.label.substring(fix.label.indexOf(' → ') + 3) : fix.label;
        final c = context.theme.colors;
        final tone = fix.type == TidyFix.rideType ? DayTone.ride : fix.type == TidyFix.renameType || fix.type == TidyFix.brandType ? DayTone.tag : DayTone.food;
        Widget label(String text) => Text(text.toUpperCase(), style: uiText(11, FontWeight.w600, c.mutedForeground).copyWith(letterSpacing: 0.6));
        return UiPanel(
          padding: EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Row(
                  children: [
                    Expanded(child: Text(TidyFix.titles[fix.type] ?? '', style: uiText(14, FontWeight.w600, tone.ink(context)))),
                    UiBadge(fix.guess ? 'The AI’s guess' : 'Found by a rule', color: fix.guess ? DayTone.body.ink(context) : c.mutedForeground),
                  ],
                ),
              ),
              Divider(height: 1, color: c.border),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    label('Now'),
                    const SizedBox(height: 4),
                    Text(fix.name ?? '', style: uiText(20, FontWeight.w700, c.foreground)),
                    if (details.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [for (final d in details) Text(d, style: uiText(13, FontWeight.w400, c.mutedForeground))],
                      ),
                    ],
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                decoration: BoxDecoration(
                  color: tone.tint(context),
                  borderRadius: const BorderRadius.vertical(bottom: Radius.circular(17)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [Icon(Icons.arrow_downward, size: 14, color: tone.ink(context)), const SizedBox(width: 4), label('Suggested')]),
                    const SizedBox(height: 4),
                    Text(change, style: uiText(20, FontWeight.w700, tone.ink(context))),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _Done extends StatelessWidget {
  const _Done({required this.yes, required this.no, required this.skipped, required this.edited});

  final int yes, no, skipped, edited;

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final lines = [
      if (yes > 0) '$yes changed',
      if (edited > 0) '$edited fixed by you',
      if (no > 0) '$no left as they were',
      if (skipped > 0) '$skipped skipped, still in the list',
    ];
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(child: UiIconTile(Icons.check, color: DayTone.move.ink(context), tint: DayTone.move.tint(context), size: 56)),
          const SizedBox(height: 16),
          Text('All looked over', style: uiText(20, FontWeight.w700, c.foreground), textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(lines.isEmpty ? 'Nothing answered.' : lines.join('\n'), style: uiText(15, FontWeight.w400, c.mutedForeground, height: 1.5), textAlign: TextAlign.center),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: const Text('Back to the list'),
          ),
        ],
      ),
    );
  }
}
