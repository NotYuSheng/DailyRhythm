import 'package:material_ui/material_ui.dart';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:forui/forui.dart';

import '../../../shared/widgets/ui/ui.dart';
import '../../meals/data/models/meal_entry.dart';
import '../../meals/domain/drinks.dart';
import '../../../shared/services/database/database_service.dart';
import '../../meals/presentation/screens/add_meal_screen.dart';
import '../data/tidy_service.dart';
import '../domain/tidy_item.dart';

/// Whether a suggestion is about one entry that can be opened to change
/// it by hand: every kind but a cab ride (which stops being food) and the
/// ones by name (brands, renames).
bool tidyFixOpensMeal(TidyFix fix) => fix.mealId != null && fix.type != TidyFix.rideType;

/// Applies [fix], then opens its meal as the suggestion left it, to change
/// anything before keeping it. Returns the change when saved (or deleted)
/// there; leaving without saving takes it back, and returns null.
Future<TidyChange?> applyAndOpenMeal(BuildContext context, DatabaseService db, TidyFix fix) async {
  final service = TidyService(db);
  final (applied, change) = await service.applyOne(fix);
  if (!context.mounted) return null;
  final entry = applied == 0 ? null : await db.getMealEntry(fix.mealId!);
  if (!context.mounted) return null;
  if (entry == null) {
    if (applied > 0) await service.takeBack(change);
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('That entry has changed since, so it can’t be changed this way.')));
    return null;
  }
  final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => AddMealScreen(entry: entry)));
  if (saved == true) return change;
  await service.takeBack(change);
  return null;
}

/// Whether a suggestion of [type] has something to correct: a ride or a
/// side is only yes or no.
bool tidyFixEditable(String type) => const {TidyFix.brandType, TidyFix.renameType, TidyFix.brandNameType, TidyFix.splitType, TidyFix.quantityType, TidyFix.kindType}.contains(type);

/// Asks for a correction to [fixes] (one suggestion, or a group of renames
/// to one name): another brand, name, split, amount or kind. Returns the
/// corrected ones by key, or null when cancelled or incomplete.
Future<Map<String, TidyFix>?> editTidyFixes(BuildContext context, List<TidyFix> fixes) async {
  final f = fixes.first;
  final (label, help) = switch (f.type) {
    TidyFix.brandType => ('Brand', null),
    TidyFix.renameType => ('Call ${fixes.length == 1 ? 'it' : 'them'}', null),
    TidyFix.brandNameType => ('Call it', 'Without the brand, ${f.brand}'),
    TidyFix.splitType => ('Foods', 'The meal first, then its sides, with + between'),
    TidyFix.quantityType => ('Food', null),
    _ => ('', null),
  };
  final result = await showDialog<(String, int?, String, List<String>)>(
    context: context,
    builder: (_) => TidyFixEditor(
      title: {for (final x in fixes) x.name!}.join(', '),
      label: f.type == TidyFix.kindType ? null : label,
      help: help,
      text:
          switch (f.type) {
            TidyFix.brandType => f.brand,
            TidyFix.renameType || TidyFix.brandNameType => f.mainName,
            TidyFix.splitType => f.parts.join(' + '),
            TidyFix.quantityType => f.parts.first,
            _ => null,
          } ??
          '',
      count: f.type == TidyFix.quantityType ? f.count ?? 2 : null,
      kind: f.type == TidyFix.kindType ? f.kind ?? 'snack' : null,
      kinds: f.type == TidyFix.splitType ? f.splitKinds() : null,
    ),
  );
  if (result == null || !context.mounted) return null;
  final (text, n, kind, kinds) = result;
  final parts = [
    for (final p in text.split('+'))
      if (p.trim().isNotEmpty) p.trim(),
  ];
  final changed = <String, TidyFix>{
    for (final x in fixes)
      if (switch (x.type) {
            TidyFix.brandType when text.isNotEmpty => TidyFix.brand(name: x.name!, brand: text),
            TidyFix.renameType when text.isNotEmpty => TidyFix.rename(name: x.name!, to: text, count: x.count ?? 0),
            TidyFix.brandNameType when text.isNotEmpty => TidyFix.brandName(name: x.name!, to: text, brand: x.brand!, count: x.count ?? 0),
            TidyFix.splitType when parts.length > 1 => TidyFix.split(
              mealId: x.mealId!,
              name: x.name!,
              date: x.date,
              parts: parts,
              kinds: kinds.length == parts.length ? kinds : const [],
            ),
            TidyFix.quantityType when text.isNotEmpty && n != null && n > 1 => TidyFix.quantity(
              mealId: x.mealId!,
              name: x.name!,
              date: x.date,
              food: text,
              count: n,
            ),
            TidyFix.kindType => TidyFix.kind(mealId: x.mealId!, name: x.name!, date: x.date, kind: kind),
            _ => null,
          }
          case final TidyFix y)
        x.key: y,
  };
  if (changed.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nothing changed: that didn’t look complete.')));
    return null;
  }
  return changed;
}

/// Corrects a suggestion: a text (brand, name, foods), an amount, or a kind.
/// Pops (text, how many, kind, what each part of a split is).
class TidyFixEditor extends StatefulWidget {
  const TidyFixEditor({super.key, required this.title, this.label, this.help, required this.text, this.count, this.kind, this.kinds});

  final String title;
  final String? label, help;
  final String text;
  final int? count;
  final String? kind;
  final List<String>? kinds;

  @override
  State<TidyFixEditor> createState() => _TidyFixEditorState();
}

class _TidyFixEditorState extends State<TidyFixEditor> {
  late final _text = TextEditingController(text: widget.text);
  late final _count = TextEditingController(text: '${widget.count ?? ''}');
  late String _kind = widget.kind ?? 'snack';

  /// For a split: the parts as typed, and what each is.
  late var _parts = _split(widget.text);
  late var _kinds = widget.kinds ?? const <String>[];

  static List<String> _split(String text) => [
    for (final p in text.split('+'))
      if (p.trim().isNotEmpty) p.trim(),
  ];

  @override
  void initState() {
    super.initState();
    if (widget.kinds != null) _text.addListener(_retag);
  }

  /// Keeps each part's tag as the parts are typed: a part keeps its own,
  /// a new one is a side (or a drink, by its name).
  void _retag() {
    final parts = _split(_text.text);
    if (listEquals(parts, _parts)) return;
    final was = {
      for (final (i, p) in _parts.indexed)
        if (i < _kinds.length) p.toLowerCase(): _kinds[i],
    };
    setState(() {
      _kinds = [
        for (final (i, p) in parts.indexed)
          switch (was[p.toLowerCase()]) {
            final k? when i == 0 => TidyFix.ownKind(k) ?? (k == TidyFix.sidePart ? MealKind.meal : k),
            final k? when k != MealKind.meal && k != MealKind.snack => k,
            _ when i == 0 => MealKind.meal,
            _ => Drinks.isDrink(p) ? MealKind.drink : TidyFix.sidePart,
          },
      ];
      _parts = parts;
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _count.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.kind != null)
            Wrap(
              spacing: 8,
              children: [
                for (final k in const ['meal', 'snack', 'drink'])
                  ChoiceChip(label: Text('A $k'), selected: _kind == k, onSelected: (_) => setState(() => _kind = k)),
              ],
            ),
          if (widget.label != null)
            TextField(
              controller: _text,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: InputDecoration(labelText: widget.label, helperText: widget.help, helperMaxLines: 2),
            ),
          if (widget.kinds != null && _parts.length > 1) ...[
            const SizedBox(height: 12),
            SplitPartsEditor(
              parts: _parts,
              kinds: _kinds,
              onChanged: (parts, kinds) {
                _kinds = kinds;
                _parts = parts;
                _text.text = parts.join(' + ');
                setState(() {});
              },
            ),
          ],
          if (widget.count != null)
            TextField(
              controller: _count,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'How many'),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      TextButton(onPressed: () => Navigator.pop(context, (_text.text.trim(), int.tryParse(_count.text.trim()), _kind, _kinds)), child: const Text('Done')),
    ],
  );
}

/// The parts of a split, each tagged: the main first (a meal, a snack or a
/// drink), then each of the rest a side, its drink, or its own entry (a
/// meal, snack or drink on its own). Any part can be made the main.
class SplitPartsEditor extends StatelessWidget {
  const SplitPartsEditor({super.key, required this.parts, required this.kinds, required this.onChanged});

  final List<String> parts;

  /// With [parts]: the main's kind, then side or drink.
  final List<String> kinds;

  final void Function(List<String> parts, List<String> kinds) onChanged;

  void _set(int i, String kind) => onChanged(parts, [for (final (j, k) in kinds.indexed) j == i ? kind : k]);

  /// Part [i] becomes the main; the old main becomes its side (or drink).
  void _makeMain(int i) {
    final old = parts.first;
    // A part on its own keeps its kind as the main; a side takes the old main's.
    final mainKind = TidyFix.ownKind(kinds[i]) ?? (kinds.first == MealKind.drink ? MealKind.meal : kinds.first);
    onChanged(
      [
        parts[i],
        for (final (j, p) in parts.indexed)
          if (j != i) p,
      ],
      [
        mainKind,
        for (final (j, k) in kinds.indexed)
          if (j != i) j == 0 ? (Drinks.isDrink(old) ? MealKind.drink : TidyFix.sidePart) : k,
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    Widget chip(String label, bool on, VoidCallback tap, {String? tooltip}) => ChoiceChip(
      label: Text(label),
      selected: on,
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      onSelected: (_) => tap(),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, p) in parts.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(p, style: uiText(15, FontWeight.w600, c.foreground)),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: i == 0
                      ? [for (final k in MealKind.all) chip('Main $k', kinds.first == k, () => _set(0, k), tooltip: '$p is the main $k')]
                      : [
                          chip('Side', kinds[i] == TidyFix.sidePart, () => _set(i, TidyFix.sidePart), tooltip: '$p is a side'),
                          chip('Its drink', kinds[i] == MealKind.drink, () => _set(i, MealKind.drink), tooltip: '$p is a drink with it'),
                          for (final k in MealKind.all)
                            chip(
                              'Own $k',
                              kinds[i] == '${TidyFix.ownPrefix}$k',
                              () => _set(i, '${TidyFix.ownPrefix}$k'),
                              tooltip: '$p is a $k on its own',
                            ),
                          ActionChip(
                            label: const Text('Make main'),
                            tooltip: 'Make $p the main',
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            onPressed: () => _makeMain(i),
                          ),
                        ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}
