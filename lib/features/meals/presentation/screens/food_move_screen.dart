import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../shared/services/backup/backup_service.dart';
import '../../../../shared/services/database/database_provider.dart';
import '../../../../shared/widgets/ui/ui.dart';
import '../../data/food_move.dart';
import '../../data/providers/meal_providers.dart';

/// What moving to the new food model will do, before it does it: then a
/// backup, the move, and a check. Undone by restoring the backup.
class FoodMoveScreen extends ConsumerStatefulWidget {
  const FoodMoveScreen({super.key});

  @override
  ConsumerState<FoodMoveScreen> createState() => _FoodMoveScreenState();
}

class _FoodMoveScreenState extends ConsumerState<FoodMoveScreen> {
  FoodMovePlan? _plan;
  bool _busy = false;
  bool _moved = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final moved = await FoodMove.done();
    final plan = await FoodMove(ref.read(databaseProvider)).preview();
    if (!mounted) return;
    setState(() {
      _plan = plan;
      _moved = moved;
    });
  }

  Future<void> _move() async {
    setState(() => _busy = true);
    final problem = await FoodMove(ref.read(databaseProvider)).run();
    ref.invalidate(mealEntriesProvider);
    ref.invalidate(todayMealEntriesProvider);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _problem = problem;
      _moved = problem == null;
    });
    if (problem == null) await _load();
  }

  Future<void> _undo() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Undo the move?'),
        content: const Text('Everything goes back to the copy saved just before the move. Anything logged since is lost.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Undo')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final result = await BackupService.instance.restoreFromFile(await FoodMove.backupFile());
    if (result.success) await FoodMove.forget();
    if (!mounted) return;
    setState(() => _busy = false);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(result.success ? 'Undone' : 'Couldn’t undo'),
        content: Text(result.success ? 'Close the app and open it again to see your food as it was.' : result.message),
        actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final plan = _plan;
    final small = uiText(13, FontWeight.w400, c.mutedForeground);
    final date = DateFormat('d MMM y');
    Widget section(String title, String note, List<String> lines) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: UiPanel(
        child: Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: Text(title, style: uiText(15, FontWeight.w600, c.foreground)),
            subtitle: Text(note, style: small),
            children: [
              for (final l in lines.take(200))
                Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text(l, style: uiText(13, FontWeight.w400, c.foreground)),
                  ),
                ),
              if (lines.length > 200) Text('and ${lines.length - 200} more', style: small),
            ],
          ),
        ),
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('New way to log food')),
      body: plan == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(
                  'Each entry is one thing you paid for. What came in its price is on its plate. Things eaten together are one sitting: a meal, a snack, or a drink when it’s only drinks. Whether a food is a drink belongs to the food.',
                  style: uiText(14, FontWeight.w400, c.foreground),
                ),
                const SizedBox(height: 16),
                if (_problem != null) ...[Text(_problem!, style: uiText(14, FontWeight.w600, c.destructive)), const SizedBox(height: 12)],
                if (_moved) ...[Text('Moved. Money is the same on every day.', style: uiText(15, FontWeight.w600, c.foreground)), const SizedBox(height: 12)],
                if (plan.nothing)
                  Text(_moved ? 'Nothing left to move.' : 'Nothing to move: your food already fits.', style: small)
                else ...[
                  Text(_moved ? 'Still to move' : 'What will change', style: uiText(17, FontWeight.w700, c.foreground)),
                  const SizedBox(height: 8),
                  if (plan.toPlate.where((t) => !t.doubled) case final onto when onto.isNotEmpty)
                    section(
                      '${onto.length} onto their meal’s plate',
                      'Logged under a meal with no price of their own: they came in its price. Calories stay.',
                      [for (final t in onto) '${t.line.name} → ${t.meal.name}, ${date.format(t.line.date)}'],
                    ),
                  if (plan.toPlate.where((t) => t.doubled) case final twice when twice.isNotEmpty)
                    section(
                      '${twice.length} counted twice',
                      'Its meal already comes with it, so these go, and those days’ calories go down by what they added.',
                      [
                        for (final t in twice)
                          '${t.line.name} with ${t.meal.name}, ${date.format(t.line.date)}${t.kcal == null ? '' : ', −${t.kcal!.round()} kcal'}',
                      ],
                    ),
                  if (plan.bought > 0)
                    section(
                      '${plan.bought} bought with their meal',
                      'They have a price of their own, so they stay as they are, in the same sitting.',
                      const [],
                    ),
                  if (plan.kept.isNotEmpty)
                    section('${plan.kept.length} stay as they are', 'No price, but a note or a flag that a plate can’t keep.', [
                      for (final m in plan.kept) '${m.name}, ${date.format(m.date)}',
                    ]),
                  if (plan.orphans.isNotEmpty)
                    section('${plan.orphans.length} on their own', 'Their meal is gone, so each starts its own sitting.', [
                      for (final m in plan.orphans) '${m.name}, ${date.format(m.date)}',
                    ]),
                  if (plan.drinks.where((d) => d.drink) case final drinks when drinks.isNotEmpty)
                    section('${drinks.length} foods are drinks', 'Most of their entries were drinks, or their names say so.', [
                      for (final d in drinks)
                        '${d.name}${d.alcohol ? ' (alcohol)' : ''}${d.changed == 0 ? '' : ': ${d.changed} ${d.changed == 1 ? 'entry becomes a drink' : 'entries become drinks'}'}',
                    ]),
                  if (plan.drinks.where((d) => !d.drink && d.changed > 0) case final foods when foods.isNotEmpty)
                    section('${foods.length} foods logged as a drink sometimes', 'Most of their entries weren’t drinks, so those that were become food.', [
                      for (final d in foods) '${d.name}: ${d.changed} ${d.changed == 1 ? 'entry' : 'entries'}',
                    ]),
                  const SizedBox(height: 8),
                  Text(
                    'A copy of everything is saved first. Money stays the same on every day, and so do calories but for what was counted twice; if a day would differ, nothing changes.',
                    style: small,
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _busy ? null : _move,
                    icon: _busy ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.check),
                    label: const Text('Back up and move'),
                  ),
                ],
                if (_moved) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(onPressed: _busy ? null : _undo, icon: const Icon(Icons.undo), label: const Text('Undo the move')),
                ],
              ],
            ),
    );
  }
}
