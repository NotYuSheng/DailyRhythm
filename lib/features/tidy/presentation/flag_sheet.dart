import 'package:material_ui/material_ui.dart';

/// What can be off about a food entry, to flag it for later.
const flagReasons = ['Quantity', 'Sides', 'Brand', 'Name', 'Price', 'Meal, snack or drink', 'Something else'];

/// Asks what's off about an entry: reasons to tick and a note. Returns the
/// flag to save ("Quantity, Sides: two eggs"), '' to clear it, or null when
/// cancelled.
Future<String?> showFlagSheet(BuildContext context, {String? current}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _FlagSheet(current: current),
  );
}

/// Splits a saved flag into its reasons and note.
(Set<String>, String) parseFlag(String? flag) {
  if (flag == null || flag.isEmpty) return (<String>{}, '');
  final colon = flag.indexOf(': ');
  final head = colon < 0 ? flag : flag.substring(0, colon);
  final reasons = {for (final r in head.split(', ')) if (flagReasons.contains(r)) r};
  // A flag that doesn't start with known reasons is all note.
  if (reasons.isEmpty) return (<String>{}, flag);
  return (reasons, colon < 0 ? '' : flag.substring(colon + 2));
}

String formatFlag(Iterable<String> reasons, String note) {
  final head = [for (final r in flagReasons) if (reasons.contains(r)) r].join(', ');
  final n = note.trim();
  return [if (head.isNotEmpty) head, if (n.isNotEmpty) n].join(': ');
}

class _FlagSheet extends StatefulWidget {
  const _FlagSheet({this.current});

  final String? current;

  @override
  State<_FlagSheet> createState() => _FlagSheetState();
}

class _FlagSheetState extends State<_FlagSheet> {
  late final Set<String> _reasons;
  late final TextEditingController _note;

  @override
  void initState() {
    super.initState();
    final (reasons, note) = parseFlag(widget.current);
    _reasons = reasons;
    _note = TextEditingController(text: note);
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final flag = formatFlag(_reasons, _note.text);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Fix this later', style: theme.textTheme.titleLarge),
          const SizedBox(height: 4),
          Text('It shows up in Tidy up until you mark it fixed.', style: theme.textTheme.bodyMedium),
          const SizedBox(height: 16),
          Text('What’s off?', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final r in flagReasons)
                FilterChip(
                  label: Text(r),
                  selected: _reasons.contains(r),
                  onSelected: (on) => setState(() => on ? _reasons.add(r) : _reasons.remove(r)),
                ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _note,
            onChanged: (_) => setState(() {}),
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Note (optional)', hintText: 'e.g. it was two, with an egg'),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              if (widget.current != null)
                TextButton(onPressed: () => Navigator.pop(context, ''), child: const Text('Remove flag')),
              const Spacer(),
              FilledButton(
                onPressed: flag.isEmpty ? null : () => Navigator.pop(context, flag),
                child: Text(widget.current == null ? 'Flag it' : 'Save'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
