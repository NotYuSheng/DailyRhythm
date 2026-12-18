import 'dart:math' as math;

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
import '../../today/presentation/today_screen.dart';
import 'entries_sheet.dart';
import 'fix_editor.dart';

/// Goes through suggestions one at a time. Yes changes that entry at once,
/// No hides the suggestion for good, Skip leaves it for later, Edit opens
/// the entry to fix by hand. Back goes over an earlier one: a new answer
/// replaces the old, so a yes can be corrected and said again. Stopping
/// keeps every answer given.
class TidyReviewScreen extends ConsumerStatefulWidget {
  const TidyReviewScreen({super.key, required this.fixes, required this.handled});

  final List<TidyFix> fixes;

  /// Keys of the suggestions answered here (yes, no or edited), filled in
  /// as it goes, so the list can drop them.
  final Set<String> handled;

  @override
  ConsumerState<TidyReviewScreen> createState() => _TidyReviewScreenState();
}

enum _Answer { yes, no, skipped, edited }

class _TidyReviewScreenState extends ConsumerState<TidyReviewScreen> {
  var _index = 0;
  var _busy = false;

  /// The suggestions as shown, a card a food: entries of the same food
  /// with the same suggestion are answered together. One the user
  /// corrected replaces the original, for every entry.
  late final _groups = TidyFix.together(widget.fixes);
  late final _fixes = [for (final g in _groups) g.first];

  Set<String> _keys(int i) => {for (final f in _groups[i]) f.key};

  void _setFix(int i, TidyFix to) {
    _groups[i] = [for (final f in _groups[i]) to.onEntry(f)];
    _fixes[i] = _groups[i].first;
  }

  /// What was answered for each, and for a yes, what it changed, so going
  /// back can take it back.
  final _answers = <int, _Answer>{};
  final _changes = <int, TidyChange>{};

  /// The furthest reached, so Next can go forward again after Back.
  var _furthest = 0;

  TidyService get _service => TidyService(ref.read(databaseProvider));

  TidyFix? get _fix => _index < _fixes.length ? _fixes[_index] : null;

  int _count(_Answer a) => _answers.values.where((x) => x == a).length;

  void _go(int to) => setState(() {
    _index = to.clamp(0, _fixes.length);
    _furthest = math.max(_furthest, _index);
    _busy = false;
  });

  /// Undoes this one's earlier answer before another is given: a yes is
  /// taken back, a no offered again. False when a yes can't be taken back
  /// (the entry has changed since).
  Future<bool> _clear(int i) async {
    final fix = _fixes[i];
    switch (_answers[i]) {
      case _Answer.yes when _changes[i] != null:
        if (!await _service.takeBack(_changes[i]!)) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Can’t take that back: the entry has changed since.')));
          }
          return false;
        }
        _changes.remove(i);
        if (mounted) invalidateDayLog(ref, fix.date ?? DateTime.now());
      case _Answer.no:
        await _service.undismiss(_keys(i));
      default:
    }
    _answers.remove(i);
    widget.handled.removeAll(_keys(i));
    return true;
  }

  Future<void> _answer(Future<void> Function(TidyFix fix) action) async {
    final fix = _fix;
    if (fix == null || _busy) return;
    setState(() => _busy = true);
    var ok = false;
    try {
      ok = await _clear(_index);
      if (ok) await action(fix);
    } finally {
      if (mounted) ok ? _go(_index + 1) : setState(() => _busy = false);
    }
  }

  Future<void> _sayYes(TidyFix fix) async {
    final messenger = ScaffoldMessenger.of(context);
    final (applied, change) = await _service.applyTogether(_groups[_index]);
    widget.handled.addAll(_keys(_index));
    if (!mounted) return;
    invalidateDayLog(ref, fix.date ?? DateTime.now());
    if (applied == 0) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            fix.type == TidyFix.brandType
                ? '${fix.name} already has a brand, so it was left as it is.'
                : 'That entry has changed since, so it was left as it is.',
          ),
        ),
      );
    } else {
      _answers[_index] = _Answer.yes;
      _changes[_index] = change;
    }
  }

  Future<void> _sayNo(TidyFix fix) async {
    await _service.dismiss(_keys(_index));
    widget.handled.addAll(_keys(_index));
    _answers[_index] = _Answer.no;
  }

  Future<void> _skip(TidyFix fix) async => _answers[_index] = _Answer.skipped;

  Future<void> _edit(TidyFix fix) async {
    final entry = await ref.read(databaseProvider).getMealEntry(fix.mealId!);
    if (entry == null || !mounted) return;
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => AddMealScreen(entry: entry)));
    // Fixed by hand, so the suggestion may no longer fit.
    widget.handled.add(fix.key);
    _answers[_index] = _Answer.edited;
    if (mounted) invalidateDayLog(ref, entry.date);
  }

  /// A snack, drink or meal suggestion answered with what it really was:
  /// the one the entry already is means no change.
  Future<void> _sayKind(TidyFix fix, String kind) async {
    final m = _groups[_index].length == 1 ? await ref.read(databaseProvider).getMealEntry(fix.mealId!) : null;
    if (!mounted) return;
    if (m != null && m.kind == kind && _answers[_index] != _Answer.yes) return _answer(_sayNo);
    setState(() => _setFix(_index, TidyFix.kind(mealId: fix.mealId!, name: fix.name!, date: fix.date, kind: kind, mixed: fix.mixed, note: fix.note)));
    await _answer(_sayYes);
  }

  /// The day the entry is on, to see it with the rest of that day; for a
  /// suggestion by name (brand, rename), every entry with it, each opening
  /// its day.
  Future<void> _openDay(TidyFix fix) async {
    final db = ref.read(databaseProvider);
    final same = _groups[_index];
    if (fix.mealId == null || same.length > 1) {
      final entries = fix.mealId == null
          ? await db.mealsNamed([fix.name!])
          : [for (final f in same) ?await db.getMealEntry(f.mealId!)];
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (_) => TidyEntriesSheet(title: fix.name!, entries: entries),
      );
    } else {
      final day = (await db.getMealEntry(fix.mealId!))?.date ?? fix.date;
      if (day == null || !mounted) return;
      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => TodayScreen(day: day)));
    }
    // What was changed there shows on the card.
    if (mounted) setState(() {});
  }

  /// Corrects the suggestion. One about an entry opens it as the
  /// suggestion leaves it, to change anything: saved, that's the answer;
  /// left, it's as it was (an earlier answer stands). One by name (brand,
  /// rename) is corrected in a dialog and answered after.
  Future<void> _correct(TidyFix fix) async {
    final same = _groups[_index];
    if (!tidyFixOpensMeal(fix) || same.length > 1) {
      final changed = await editTidyFixes(context, same);
      if (changed == null || !mounted) return;
      setState(() {
        _groups[_index] = [for (final f in same) changed[f.key] ?? f];
        _fixes[_index] = _groups[_index].first;
      });
      return;
    }
    final i = _index, before = _answers[i];
    setState(() => _busy = true);
    try {
      if (!await _clear(i) || !mounted) return;
      final change = await applyAndOpenMeal(context, ref.read(databaseProvider), fix);
      if (!mounted) return;
      invalidateDayLog(ref, fix.date ?? DateTime.now());
      if (change != null) {
        widget.handled.add(fix.key);
        _answers[i] = _Answer.edited;
        _go(i + 1);
        return;
      }
      // Left without saving: back to the earlier answer.
      if (before == _Answer.yes) await _sayYes(fix);
      if (before == _Answer.no) await _sayNo(fix);
      if (before == _Answer.skipped || before == _Answer.edited) _answers[i] = before!;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final fix = _fix;
    final total = _fixes.length;
    final answer = _answers[_index];
    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        scrolledUnderElevation: 0,
        title: Text(fix == null ? 'All done' : 'Review', style: uiText(18, FontWeight.w700, c.foreground)),
      ),
      body: fix == null
          ? _Done(
              yes: _count(_Answer.yes),
              no: _count(_Answer.no),
              skipped: _count(_Answer.skipped),
              edited: _count(_Answer.edited),
              onBack: () => _go(_index - 1),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                Row(
                  children: [
                    IconButton(icon: const Icon(Icons.chevron_left), tooltip: 'Previous', onPressed: _busy || _index == 0 ? null : () => _go(_index - 1)),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(value: _index / total, minHeight: 6, backgroundColor: c.border),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text('${_index + 1} of $total', style: uiText(13, FontWeight.w600, c.mutedForeground)),
                    IconButton(icon: const Icon(Icons.chevron_right), tooltip: 'Next', onPressed: _busy || _index >= _furthest ? null : () => _go(_index + 1)),
                  ],
                ),
                if (answer != null) ...[const SizedBox(height: 8), _AnswerNote(answer)],
                const SizedBox(height: 16),
                _FixCard(
                  key: ValueKey(fix.key),
                  fix: fix,
                  entries: _groups[_index].length,
                  onSplit: _busy
                      ? null
                      : (parts, kinds) => setState(
                          () => _setFix(_index, TidyFix.split(mealId: fix.mealId!, name: fix.name!, date: fix.date, parts: parts, kinds: kinds)),
                        ),
                ),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  children: [
                    TextButton.icon(
                      onPressed: _busy ? null : () => _openDay(fix),
                      icon: const Icon(Icons.event_note_outlined, size: 18),
                      label: Text(fix.mealId == null || _groups[_index].length > 1 ? 'See the entries' : 'Open the day'),
                    ),
                    if (tidyFixOpensMeal(fix) || tidyFixEditable(fix.type))
                      TextButton.icon(
                        onPressed: _busy ? null : () => _correct(fix),
                        icon: const Icon(Icons.tune, size: 18),
                        label: const Text('Change the suggestion'),
                      ),
                  ],
                ),
                if (fix.type == TidyFix.kindType) ...[
                  Text('It was', style: uiText(13, FontWeight.w600, c.mutedForeground)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      for (final (i, k) in const [MealKind.meal, MealKind.snack, MealKind.drink].indexed) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: k == fix.kind
                              ? FilledButton(
                                  onPressed: _busy ? null : () => _sayKind(fix, k),
                                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                                  child: Text('A $k'),
                                )
                              : OutlinedButton(
                                  onPressed: _busy ? null : () => _sayKind(fix, k),
                                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                                  child: Text('A $k'),
                                ),
                        ),
                      ],
                    ],
                  ),
                ] else
                  FilledButton.icon(
                    onPressed: _busy ? null : () => _answer(_sayYes),
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    icon: const Icon(Icons.check),
                    label: Text(answer == _Answer.yes ? 'Yes, change it to this' : 'Yes, change it'),
                  ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _answer(_sayNo),
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  icon: const Icon(Icons.close),
                  label: Text(answer == _Answer.yes ? 'No, put it back as it was' : 'No, it’s right as it is'),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    if (fix.mealId != null && _groups[_index].length == 1)
                      Expanded(
                        child: TextButton.icon(
                          onPressed: _busy ? null : () => _answer(_edit),
                          icon: const Icon(Icons.edit_outlined),
                          label: const Text('Fix it myself'),
                        ),
                      ),
                    Expanded(
                      child: TextButton.icon(
                        onPressed: _busy ? null : () => _answer(_skip),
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

/// What was answered for a suggestion, when going back to it.
class _AnswerNote extends StatelessWidget {
  const _AnswerNote(this.answer);

  final _Answer answer;

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final (icon, text, tone) = switch (answer) {
      _Answer.yes => (Icons.check_circle_outline, 'Changed. Correct the suggestion and say yes again to change it to that instead.', DayTone.move),
      _Answer.no => (Icons.block, 'You said it’s right as it is.', DayTone.tag),
      _Answer.skipped => (Icons.skip_next, 'Skipped.', DayTone.tag),
      _Answer.edited => (Icons.edit_outlined, 'You fixed this one yourself.', DayTone.learn),
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(color: tone.tint(context), borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Icon(icon, size: 18, color: tone.ink(context)),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: uiText(13, FontWeight.w500, c.foreground))),
        ],
      ),
    );
  }
}

/// One suggestion: the entry as it is, and what would change.
class _FixCard extends ConsumerWidget {
  const _FixCard({super.key, required this.fix, this.onSplit, this.entries = 1});

  final TidyFix fix;

  /// How many entries of the food it's for, all answered together.
  final int entries;

  /// For several foods in one: the parts retagged (main, side, drink).
  final void Function(List<String> parts, List<String> kinds)? onSplit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FutureBuilder<MealEntry?>(
      future: fix.mealId == null ? Future.value(null) : ref.read(databaseProvider).getMealEntry(fix.mealId!),
      builder: (context, snap) {
        final m = snap.data;
        final when = fix.date ?? m?.date;
        final details = [
          if (entries > 1) '$entries entries' else if (when != null) DateFormat('EEE d MMM y').format(when),
          ?fix.note,
          if (entries == 1 && m != null && m.timeKnown) DateFormat.jm().format(m.time),
          if (m?.price case final price? when entries == 1) formatMoney(price, m!.currency),
          if (m != null) m.isSide ? 'a side' : 'a ${m.kind}',
        ];
        final change = fix.label.contains(' → ') ? fix.label.substring(fix.label.indexOf(' → ') + 3) : fix.label;
        final c = context.theme.colors;
        final tone = fix.type == TidyFix.rideType
            ? DayTone.ride
            : fix.type == TidyFix.renameType || fix.type == TidyFix.brandType || fix.type == TidyFix.brandNameType
            ? DayTone.tag
            : DayTone.food;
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
                      Wrap(spacing: 6, runSpacing: 4, children: [for (final d in details) Text(d, style: uiText(13, FontWeight.w400, c.mutedForeground))]),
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
                    Row(
                      children: [
                        Icon(Icons.arrow_downward, size: 14, color: tone.ink(context)),
                        const SizedBox(width: 4),
                        label('Suggested'),
                      ],
                    ),
                    const SizedBox(height: 4),
                    if (fix.type == TidyFix.splitType && onSplit != null) ...[
                      const SizedBox(height: 4),
                      SplitPartsEditor(parts: fix.parts, kinds: fix.splitKinds(m?.kind ?? MealKind.meal), onChanged: onSplit!),
                    ] else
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
  const _Done({required this.yes, required this.no, required this.skipped, required this.edited, required this.onBack});

  final int yes, no, skipped, edited;
  final VoidCallback onBack;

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
          Center(
            child: UiIconTile(Icons.check, color: DayTone.move.ink(context), tint: DayTone.move.tint(context), size: 56),
          ),
          const SizedBox(height: 16),
          Text('All looked over', style: uiText(20, FontWeight.w700, c.foreground), textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(
            lines.isEmpty ? 'Nothing answered.' : lines.join('\n'),
            style: uiText(15, FontWeight.w400, c.mutedForeground, height: 1.5),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: const Text('Back to the list'),
          ),
          const SizedBox(height: 8),
          TextButton.icon(onPressed: onBack, icon: const Icon(Icons.chevron_left), label: const Text('Go back over the last one')),
        ],
      ),
    );
  }
}
