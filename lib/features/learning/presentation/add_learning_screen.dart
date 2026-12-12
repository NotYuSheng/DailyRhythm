import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:forui/forui.dart';

import '../../garden/presentation/garden_style.dart';
import '../../../shared/widgets/ui/ui.dart';
import '../../../shared/widgets/ui/when_pills.dart';
import '../../../shared/services/database/database_provider.dart';
import '../../../shared/utils/date_utils.dart';
import '../../../shared/widgets/dialogs/delete_confirmation_dialog.dart';
import '../../../shared/widgets/forms/effort_slider.dart';
import '../../exercise/domain/effort.dart';
import '../data/learning_entry.dart';
import '../data/learning_providers.dart';
import '../data/learning_repository.dart';
import 'learning_kinds_screen.dart';

/// Logs or edits something learnt: one line, quick to add between tasks,
/// with a topic, how it came about and, if wanted, a reflection.
class AddLearningScreen extends ConsumerStatefulWidget {
  const AddLearningScreen({super.key, this.entry, this.date});

  final LearningEntry? entry;

  /// Day to log a new entry on (defaults to today).
  final DateTime? date;

  @override
  ConsumerState<AddLearningScreen> createState() => _AddLearningScreenState();
}

class _AddLearningScreenState extends ConsumerState<AddLearningScreen> {
  late final _what = TextEditingController(text: widget.entry?.what ?? '');
  late final _soWhat = TextEditingController(text: widget.entry?.soWhat ?? '');
  late final _nowWhat = TextEditingController(text: widget.entry?.nowWhat ?? '');
  late final _topic = TextEditingController(text: widget.entry?.topic ?? '');
  late final _minutes = TextEditingController(text: widget.entry?.minutes?.toString() ?? '');
  final _topicFocus = FocusNode();
  late String _how = widget.entry?.how ?? LearningHow.work;
  late String? _kind = widget.entry?.kind;
  late int? _rpe = widget.entry?.rpe;
  late bool _reflect = (widget.entry?.soWhat ?? widget.entry?.nowWhat) != null;
  bool _saving = false;
  late DateTime _day = dayOf(widget.entry?.date ?? widget.date ?? DateTime.now());

  static const _quickMinutes = [15, 30, 60, 120];

  @override
  void initState() {
    super.initState();
    _minutes.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    for (final c in [_what, _soWhat, _nowWhat, _topic, _minutes]) {
      c.dispose();
    }
    _topicFocus.dispose();
    super.dispose();
  }

  static String? _text(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Future<void> _save() async {
    if (_saving) return;
    final what = _what.text.trim();
    final messenger = ScaffoldMessenger.of(context);
    if (what.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('Say what you learnt, in a line')));
      return;
    }
    final minutesText = _minutes.text.trim();
    final minutes = minutesText.isEmpty ? null : int.tryParse(minutesText);
    if (minutesText.isNotEmpty && (minutes == null || minutes <= 0)) {
      messenger.showSnackBar(const SnackBar(content: Text('Time spent is in whole minutes')));
      return;
    }
    final now = DateTime.now();
    final day = _day;
    final old = widget.entry;
    // Read before awaiting: the screen may be gone by the time it's saved.
    final container = ProviderScope.containerOf(context, listen: false);
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    await LearningRepository(container.read(databaseProvider)).save(LearningEntry(
      id: old?.id,
      date: day,
      // When it was logged, on its day; kept for ordering.
      time: switch (old?.time) {
        final t? => atTimeOfDay(day, t.hour, t.minute),
        null => atTimeOfDay(day, now.hour, now.minute),
      },
      what: what,
      soWhat: _text(_soWhat),
      nowWhat: _text(_nowWhat),
      topic: _text(_topic),
      how: _how,
      minutes: minutes,
      rpe: _rpe,
      kind: _kind,
    ));
    container.invalidate(learningProvider(day));
    if (old != null) container.invalidate(learningProvider(dayOf(old.date)));
    container.invalidate(learningTopicsProvider);
    if (mounted) navigator.pop();
  }

  Future<void> _delete() async {
    final container = ProviderScope.containerOf(context, listen: false);
    final confirmed = await showDeleteConfirmationDialog(context: context, title: 'Delete this entry', message: 'Delete “${widget.entry!.what}”?');
    if (!confirmed) return;
    await LearningRepository(container.read(databaseProvider)).delete(widget.entry!.id!);
    container.invalidate(learningProvider(dayOf(widget.entry!.date)));
    container.invalidate(learningTopicsProvider);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final ink = DayTone.learn.ink(context);
    final tint = DayTone.learn.tint(context);
    final topics = ref.watch(learningTopicsProvider).value ?? const <String>[];
    final kinds = ref.watch(learningKindsProvider).value ?? const <String>[];
    final small = uiText(13, FontWeight.w400, c.mutedForeground);
    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        title: Text(widget.entry == null ? 'Something learnt' : 'Edit what you learnt', style: uiText(18, FontWeight.w700, c.foreground)),
        actions: [
          if (widget.entry?.id != null) IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Delete', onPressed: _delete),
          TextButton(onPressed: _saving ? null : _save, child: const Text('Save')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          WhenPills(day: _day, onDay: (d) => setState(() => _day = d), color: ink),
          const SizedBox(height: 12),
          UiCard(children: [
            TextField(
              controller: _what,
              autofocus: widget.entry == null,
              minLines: 1,
              maxLines: 4,
              style: uiText(17, FontWeight.w600, c.foreground),
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'What I learnt', hintText: 'One line is enough'),
            ),
            const SizedBox(height: 12),
            RawAutocomplete<String>(
              textEditingController: _topic,
              focusNode: _topicFocus,
              optionsBuilder: (value) {
                final typed = value.text.trim().toLowerCase();
                return topics.where((t) => t.toLowerCase().contains(typed) && t.toLowerCase() != typed).take(5);
              },
              fieldViewBuilder: (context, controller, focusNode, onSubmitted) => TextField(
                controller: controller,
                focusNode: focusNode,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Topic (optional)', hintText: 'e.g. Flutter, Negotiation'),
              ),
              optionsViewBuilder: (context, onSelected, options) => Align(
                alignment: Alignment.topLeft,
                child: Material(
                  elevation: 4,
                  borderRadius: BorderRadius.circular(12),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220, maxWidth: 320),
                    child: ListView(
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      children: [for (final t in options) ListTile(dense: true, title: Text(t), onTap: () => onSelected(t))],
                    ),
                  ),
                ),
              ),
            ),
            if (topics.isNotEmpty && _topic.text.isEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [for (final t in topics.take(5)) ActionChip(label: Text(t), onPressed: () => setState(() => _topic.text = t))],
              ),
            ],
          ]),
          const SizedBox(height: 12),
          UiCard(children: [
            Row(
              children: [
                Expanded(child: Text('Kind (optional)', style: uiText(15, FontWeight.w700, c.foreground))),
                TextButton(
                  onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const LearningKindsScreen())),
                  child: const Text('Edit'),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final k in {...kinds, ?_kind})
                  UiChoice(label: k, selected: _kind == k, onSelected: (_) => setState(() => _kind = _kind == k ? null : k), tint: tint, ink: ink),
                ActionChip(
                  avatar: const Icon(Icons.add, size: 16),
                  label: const Text('New'),
                  tooltip: 'New kind of learning',
                  onPressed: () async {
                    final name = await addLearningKind(context, ref);
                    if (name != null && mounted) setState(() => _kind = name);
                  },
                ),
              ],
            ),
          ]),
          const SizedBox(height: 12),
          UiCard(title: 'How it came about', children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final h in LearningHow.all)
                  UiChoice(label: LearningHow.labels[h]!, selected: _how == h, onSelected: (_) => setState(() => _how = h), tint: tint, ink: ink),
              ],
            ),
          ]),
          const SizedBox(height: 12),
          UiCard(title: 'Time spent (optional)', children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final m in _quickMinutes)
                  UiChoice(
                    label: m < 60 ? '${m}m' : '${m ~/ 60}h',
                    selected: _minutes.text.trim() == '$m',
                    onSelected: (on) => _minutes.text = on ? '$m' : '',
                    tint: tint,
                    ink: ink,
                  ),
                SizedBox(
                  width: 110,
                  child: TextField(controller: _minutes, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Minutes', isDense: true)),
                ),
              ],
            ),
          ]),
          const SizedBox(height: 12),
          UiCard(title: 'How hard was it? (optional)', children: [
            EffortSlider(value: _rpe, cue: Effort.mindCue, onChanged: (v) => setState(() => _rpe = v)),
          ]),
          const SizedBox(height: 12),
          UiCard(children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('Reflect on it', style: uiText(15, FontWeight.w700, c.foreground)),
              subtitle: Text('So what, and now what? Optional', style: small),
              value: _reflect,
              onChanged: (v) => setState(() => _reflect = v),
            ),
            if (_reflect) ...[
              TextField(
                controller: _soWhat,
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'So what?', hintText: 'Why it matters, what it changes'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _nowWhat,
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Now what?', hintText: 'What you’ll do with it'),
              ),
            ],
          ]),
          const SizedBox(height: 8),
          Text('Only “What I learnt” is needed; the rest is for when you have a moment.', style: small),
        ],
      ),
    );
  }
}
