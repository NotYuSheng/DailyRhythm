import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/services/database/database_provider.dart';
import '../../../shared/widgets/ui/ui.dart';
import '../../garden/presentation/garden_style.dart';
import '../data/learning_providers.dart';
import '../data/learning_repository.dart';

/// Asks for a kind's name; null when cancelled or left empty.
Future<String?> askLearningKindName(BuildContext context, {String? initial}) async {
  final name = await showDialog<String>(context: context, builder: (_) => _NameDialog(initial: initial));
  final trimmed = name?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// Owns its text field's controller, so it lives as long as the dialog
/// does, closing animation included.
class _NameDialog extends StatefulWidget {
  const _NameDialog({this.initial});

  final String? initial;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _controller = TextEditingController(text: widget.initial ?? '');

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final adding = widget.initial == null;
    return AlertDialog(
      title: Text(adding ? 'New kind of learning' : 'Rename'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(hintText: 'e.g. Leadership, Finance'),
        onSubmitted: (v) => Navigator.pop(context, v),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        TextButton(onPressed: () => Navigator.pop(context, _controller.text), child: Text(adding ? 'Add' : 'Rename')),
      ],
    );
  }
}

/// Adds a kind; says so when one by that name is already there. Returns the
/// name to pick, or null.
Future<String?> addLearningKind(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final name = await askLearningKindName(context);
  if (name == null) return null;
  final kinds = ref.read(learningKindsProvider).value ?? const <String>[];
  final existing = kinds.where((k) => k.toLowerCase() == name.toLowerCase()).firstOrNull;
  if (existing != null) {
    messenger.showSnackBar(SnackBar(content: Text('“$existing” is already there')));
    return existing;
  }
  await LearningKindRepository(ref.read(databaseProvider)).add(name);
  ref.invalidate(learningKindsProvider);
  return name;
}

/// The kinds of learning: add, rename, reorder and delete.
class LearningKindsScreen extends ConsumerStatefulWidget {
  const LearningKindsScreen({super.key});

  @override
  ConsumerState<LearningKindsScreen> createState() => _LearningKindsScreenState();
}

class _LearningKindsScreenState extends ConsumerState<LearningKindsScreen> {
  Map<String, int> _counts = const {};

  @override
  void initState() {
    super.initState();
    _loadCounts();
  }

  Future<void> _loadCounts() async {
    final counts = await LearningKindRepository(ref.read(databaseProvider)).counts();
    if (mounted) setState(() => _counts = counts);
  }

  LearningKindRepository get _repo => LearningKindRepository(ref.read(databaseProvider));

  void _changed() {
    ref.invalidate(learningKindsProvider);
    // Entries show their kind on the day.
    ref.invalidate(learningProvider);
    _loadCounts();
  }

  Future<void> _rename(String from) async {
    final messenger = ScaffoldMessenger.of(context);
    final to = await askLearningKindName(context, initial: from);
    if (to == null || to == from) return;
    if (!await _repo.rename(from, to)) {
      messenger.showSnackBar(SnackBar(content: Text('There’s already a kind called “$to”')));
      return;
    }
    _changed();
  }

  Future<void> _delete(String name) async {
    final n = _counts[name.toLowerCase()] ?? 0;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete “$name”?'),
        content: Text(n == 0 ? 'No entries use it.' : '$n ${n == 1 ? 'entry keeps' : 'entries keep'} everything else, with no kind.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    await _repo.delete(name);
    _changed();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final kinds = ref.watch(learningKindsProvider).value;
    final ink = DayTone.learn.ink(context);
    final tint = DayTone.learn.tint(context);
    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        scrolledUnderElevation: 0,
        title: Text('Kinds of learning', style: uiText(18, FontWeight.w700, c.foreground)),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          if (await addLearningKind(context, ref) != null) _loadCounts();
        },
        icon: const Icon(Icons.add),
        label: const Text('Add a kind'),
      ),
      body: kinds == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                  child: Text('Pick one when you log something learnt. Drag to reorder; renaming changes it on past entries too.', style: uiText(13, FontWeight.w400, c.mutedForeground)),
                ),
                if (kinds.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('No kinds yet. Add one.', textAlign: TextAlign.center, style: uiText(14, FontWeight.w500, c.mutedForeground)),
                  )
                else
                  UiPanel(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Material(
                      type: MaterialType.transparency,
                      child: ReorderableListView(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        buildDefaultDragHandles: false,
                        onReorderItem: (from, to) async {
                          final list = [...kinds];
                          list.insert(to, list.removeAt(from));
                          await _repo.reorder(list);
                          ref.invalidate(learningKindsProvider);
                        },
                        children: [
                          for (final (i, k) in kinds.indexed)
                            ListTile(
                              key: ValueKey(k),
                              contentPadding: const EdgeInsets.only(left: 12, right: 4),
                              leading: ReorderableDragStartListener(index: i, child: Icon(Icons.drag_indicator, color: c.mutedForeground)),
                              title: Text(k, style: uiText(15, FontWeight.w600, c.foreground)),
                              subtitle: Text(switch (_counts[k.toLowerCase()] ?? 0) { 0 => 'Not used yet', 1 => '1 entry', final n => '$n entries' }, style: uiText(12, FontWeight.w400, c.mutedForeground)),
                              onTap: () => _rename(k),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(icon: Icon(Icons.edit_outlined, color: ink), tooltip: 'Rename $k', onPressed: () => _rename(k)),
                                  IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Delete $k', onPressed: () => _delete(k)),
                                ],
                              ),
                              tileColor: Colors.transparent,
                              selectedTileColor: tint,
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
