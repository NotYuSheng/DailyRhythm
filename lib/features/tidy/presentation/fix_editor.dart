import 'package:material_ui/material_ui.dart';

import '../domain/tidy_item.dart';

/// Whether a suggestion of [type] has something to correct: a ride or a
/// side is only yes or no.
bool tidyFixEditable(String type) => const {TidyFix.brandType, TidyFix.renameType, TidyFix.splitType, TidyFix.quantityType, TidyFix.kindType}.contains(type);

/// Asks for a correction to [fixes] (one suggestion, or a group of renames
/// to one name): another brand, name, split, amount or kind. Returns the
/// corrected ones by key, or null when cancelled or incomplete.
Future<Map<String, TidyFix>?> editTidyFixes(BuildContext context, List<TidyFix> fixes) async {
  final f = fixes.first;
  final (label, help) = switch (f.type) {
    TidyFix.brandType => ('Brand', null),
    TidyFix.renameType => ('Call ${fixes.length == 1 ? 'it' : 'them'}', null),
    TidyFix.splitType => ('Foods', 'The meal first, then its sides, with + between'),
    TidyFix.quantityType => ('Food', null),
    _ => ('', null),
  };
  final result = await showDialog<(String, int?, String)>(
    context: context,
    builder: (_) => TidyFixEditor(
      title: {for (final x in fixes) x.name!}.join(', '),
      label: f.type == TidyFix.kindType ? null : label,
      help: help,
      text:
          switch (f.type) {
            TidyFix.brandType => f.brand,
            TidyFix.renameType => f.mainName,
            TidyFix.splitType => f.parts.join(' + '),
            TidyFix.quantityType => f.parts.first,
            _ => null,
          } ??
          '',
      count: f.type == TidyFix.quantityType ? f.count ?? 2 : null,
      kind: f.type == TidyFix.kindType ? f.kind ?? 'snack' : null,
    ),
  );
  if (result == null || !context.mounted) return null;
  final (text, n, kind) = result;
  final parts = [
    for (final p in text.split('+'))
      if (p.trim().isNotEmpty) p.trim(),
  ];
  final changed = <String, TidyFix>{
    for (final x in fixes)
      if (switch (x.type) {
            TidyFix.brandType when text.isNotEmpty => TidyFix.brand(name: x.name!, brand: text),
            TidyFix.renameType when text.isNotEmpty => TidyFix.rename(name: x.name!, to: text, count: x.count ?? 0),
            TidyFix.splitType when parts.length > 1 => TidyFix.split(mealId: x.mealId!, name: x.name!, date: x.date, parts: parts),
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
/// Pops (text, how many, kind).
class TidyFixEditor extends StatefulWidget {
  const TidyFixEditor({super.key, required this.title, this.label, this.help, required this.text, this.count, this.kind});

  final String title;
  final String? label, help;
  final String text;
  final int? count;
  final String? kind;

  @override
  State<TidyFixEditor> createState() => _TidyFixEditorState();
}

class _TidyFixEditorState extends State<TidyFixEditor> {
  late final _text = TextEditingController(text: widget.text);
  late final _count = TextEditingController(text: '${widget.count ?? ''}');
  late String _kind = widget.kind ?? 'snack';

  @override
  void dispose() {
    _text.dispose();
    _count.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: Column(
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
        if (widget.count != null)
          TextField(
            controller: _count,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'How many'),
          ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
      TextButton(onPressed: () => Navigator.pop(context, (_text.text.trim(), int.tryParse(_count.text.trim()), _kind)), child: const Text('Done')),
    ],
  );
}
