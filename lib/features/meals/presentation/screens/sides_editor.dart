import 'package:material_ui/material_ui.dart';

import '../../domain/plate.dart';

/// What a food comes with, a side at a time: type one and add it, tap a
/// side other foods come with, or remove one with its cross. Pops the
/// sides, or null when cancelled.
class SidesEditor extends StatefulWidget {
  const SidesEditor({super.key, required this.food, required this.sides, this.known = const [], this.tidy = _same});

  final String food;
  final List<String> sides;

  /// Sides other foods come with, offered to tap.
  final List<String> known;

  /// How a typed side is written ("fries" → "Fries").
  final String Function(String) tidy;

  static String _same(String s) => s;

  @override
  State<SidesEditor> createState() => _SidesEditorState();
}

class _SidesEditorState extends State<SidesEditor> {
  late final List<String> _sides = [...widget.sides];
  final _controller = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  bool _has(String side) => _sides.any((s) => s.toLowerCase() == side.toLowerCase());

  /// Adds what's typed (a pasted list with commas adds each).
  void _addTyped() {
    final typed = Plate.parseSides(_controller.text);
    setState(() {
      for (final s in typed) {
        final side = widget.tidy(s);
        if (!_has(side)) _sides.add(side);
      }
      _controller.clear();
    });
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final typed = _controller.text.trim().toLowerCase();
    final offered = [
      for (final s in widget.known)
        if (!_has(s) && (typed.isEmpty || s.toLowerCase().contains(typed))) s,
    ].take(8);
    final small = Theme.of(context).textTheme.bodySmall;
    return AlertDialog(
      title: Text('What ${widget.food} comes with'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (_sides.isEmpty)
              Text('Nothing yet: add each side it comes with.', style: small)
            else
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final side in _sides)
                    InputChip(label: Text(side), deleteButtonTooltipMessage: 'Remove $side', onDeleted: () => setState(() => _sides.remove(side))),
                ],
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              focusNode: _focus,
              autofocus: _sides.isEmpty,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.done,
              decoration: InputDecoration(
                labelText: 'Add a side',
                hintText: 'e.g. Fries',
                suffixIcon: IconButton(icon: const Icon(Icons.add), tooltip: 'Add', onPressed: _addTyped),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _addTyped(),
            ),
            if (offered.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Other foods come with', style: small),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final s in offered)
                    ActionChip(
                      avatar: const Icon(Icons.add, size: 16),
                      label: Text(s),
                      onPressed: () => setState(() {
                        _sides.add(s);
                        _controller.clear();
                      }),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Text('Its calories and price are for the plate as usual. Swap or leave out a side on any meal.', style: small),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          // A side typed but not added yet still counts.
          onPressed: () {
            _addTyped();
            Navigator.pop(context, _sides);
          },
          child: const Text('Done'),
        ),
      ],
    );
  }
}
