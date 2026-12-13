import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../shared/models/activity_entry.dart';
import '../../../../shared/services/database/database_provider.dart';
import '../../../../shared/utils/date_utils.dart';
import '../../../../shared/widgets/ui/ui.dart';
import '../../../../shared/widgets/ui/when_pills.dart';
import '../../../tags/data/models/tag.dart';
import '../../../tags/data/providers/tag_providers.dart';
import '../../../tags/presentation/screens/tags_screen.dart';
import '../../../tags/presentation/tag_icons.dart';
import '../garden_style.dart';

/// Activity tags used on at least a quarter of the last eight weeks'
/// days: the ones picked most, shown first and stronger.
final frequentTagsProvider = FutureProvider.autoDispose<Set<int>>((ref) async {
  final db = await ref.watch(databaseProvider).database;
  final now = DateTime.now();
  final since = DateTime(now.year, now.month, now.day - ActivitiesScreen.frequentWindow);
  final rows = await db.rawQuery(
    'SELECT tagId, COUNT(DISTINCT date) AS days FROM activity_entries WHERE date >= ? GROUP BY tagId',
    [since.toIso8601String()],
  );
  return {
    for (final r in rows)
      if ((r['days'] as int) >= ActivitiesScreen.frequentWindow * ActivitiesScreen.frequentShare) r['tagId'] as int,
  };
});

/// Activity tags on most of [day]'s weekday over the eight weeks before
/// it: at least [ActivitiesScreen.usualShare] of those weekdays with any
/// activity logged, and at least four such days.
final usualOnWeekdayProvider = FutureProvider.autoDispose.family<Set<int>, DateTime>((ref, day) async {
  final db = await ref.watch(databaseProvider).database;
  final d = dayOf(day);
  final since = DateTime(d.year, d.month, d.day - ActivitiesScreen.frequentWindow);
  final rows = await db.rawQuery(
    "SELECT a.date, a.tagId FROM activity_entries a JOIN tags t ON t.id = a.tagId WHERE t.kind = 'activity' AND a.date >= ? AND a.date < ?",
    [since.toIso8601String(), d.toIso8601String()],
  );
  final days = <DateTime>{};
  final counts = <int, int>{};
  for (final r in rows) {
    final date = dayOf(DateTime.parse(r['date'] as String));
    if (date.weekday != d.weekday) continue;
    days.add(date);
    counts[r['tagId'] as int] = (counts[r['tagId'] as int] ?? 0) + 1;
  }
  if (days.length < 4) return const {};
  return {
    for (final MapEntry(key: id, value: n) in counts.entries)
      if (n >= days.length * ActivitiesScreen.usualShare) id,
  };
});

/// Tags what a day included. Like the other add screens, nothing is saved
/// until Save; going back leaves the day as it was.
class ActivitiesScreen extends ConsumerStatefulWidget {
  const ActivitiesScreen({super.key, required this.day});

  final DateTime day;

  /// Days looked back over, and the share of them a tag must be on, to
  /// count as frequent.
  static const frequentWindow = 56;
  static const frequentShare = 0.25;

  /// The share of a weekday a tag must be on to be usual for it.
  static const usualShare = 0.6;

  static const groups = [
    (TagKind.activity, 'Activities'),
    (TagKind.symptom, 'Symptoms'),
  ];

  @override
  ConsumerState<ActivitiesScreen> createState() => _ActivitiesScreenState();
}

class _ActivitiesScreenState extends ConsumerState<ActivitiesScreen> {
  /// The tags picked on screen; null until the day's saved tags load.
  Set<int>? _picked;
  bool _saving = false;

  Future<void> _save(Set<int> picked) async {
    if (_saving) return;
    setState(() => _saving = true);
    final db = ref.read(databaseProvider);
    final navigator = Navigator.of(context);
    // Read again: what was on screen may be out of date.
    final saved = await db.getActivityEntriesByDate(widget.day);
    for (final e in saved) {
      if (!picked.contains(e.tagId)) await db.deleteActivityEntry(e.id!);
    }
    final had = {for (final e in saved) e.tagId};
    for (final id in picked.difference(had)) {
      await db.createActivityEntry(ActivityEntry(date: widget.day, timestamp: DateTime.now(), tagId: id));
    }
    ref.invalidate(activityEntriesProvider(widget.day));
    if (mounted) navigator.pop();
  }

  /// Tags by group (Chores, Hobby, Work…), groups by name; one unnamed
  /// group when all share one.
  static List<(String?, List<Tag>)> _byGroup(Iterable<Tag> tags) {
    final groups = <String, List<Tag>>{};
    for (final t in tags) {
      groups.putIfAbsent(t.category, () => []).add(t);
    }
    if (groups.length <= 1) return [(null, tags.toList())];
    final names = groups.keys.toList()..sort();
    return [for (final n in names) (n, groups[n]!)];
  }

  /// Opened by hand, or open because the day has a symptom.
  bool? _symptomsOpen;

  static const _weekdays = ['Mondays', 'Tuesdays', 'Wednesdays', 'Thursdays', 'Fridays', 'Saturdays', 'Sundays'];

  Widget _chips(List<Tag> tags, Set<int> picked, Set<int> frequent, DayTone tone) => Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          // The ones you pick most come first.
          for (final tag in [...tags.where((t) => frequent.contains(t.id)), ...tags.where((t) => !frequent.contains(t.id))])
            UiChoice(
              label: tag.name,
              avatar: Icon(tagIcon(tag), size: 16, color: picked.contains(tag.id) ? tone.ink(context) : context.theme.colors.mutedForeground),
              selected: picked.contains(tag.id),
              tint: tone.tint(context),
              ink: tone.ink(context),
              onSelected: (on) => setState(() => on ? picked.add(tag.id!) : picked.remove(tag.id)),
            ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final tags = ref.watch(allTagsProvider).value ?? const <Tag>[];
    final saved = ref.watch(activityEntriesProvider(widget.day)).value;
    final frequent = ref.watch(frequentTagsProvider).value ?? const <int>{};
    final usual = ref.watch(usualOnWeekdayProvider(widget.day)).value ?? const <int>{};
    final picked = _picked ??= saved == null ? null : {for (final e in saved) e.tagId};
    final activities = [for (final t in tags) if (t.kind == TagKind.activity) t];
    final symptoms = [for (final t in tags) if (t.kind == TagKind.symptom) t];
    final today = dayOf(DateTime.now());
    final isToday = dayOf(widget.day) == today;

    // Usual for this weekday and not ticked: a question, not a shortcut.
    final missing = [for (final t in activities) if (usual.contains(t.id) && !(picked?.contains(t.id) ?? true)) t.name];
    final symptomsPicked = picked == null ? 0 : symptoms.where((t) => picked.contains(t.id)).length;
    final symptomsOpen = _symptomsOpen ?? symptomsPicked > 0;

    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        scrolledUnderElevation: 0,
        title: Text(isToday ? 'What today included' : 'What the day included', style: uiText(18, FontWeight.w700, c.foreground)),
      ),
      body: picked == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                if (missing.isNotEmpty && !dayOf(widget.day).isAfter(today)) ...[
                  UiPanel(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        UiIconTile(Icons.help_outline, color: DayTone.tag.ink(context), tint: DayTone.tag.tint(context), size: 32),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Usually on ${_weekdays[widget.day.weekday - 1]}', style: uiText(14, FontWeight.w600, c.foreground)),
                              const SizedBox(height: 2),
                              Text(
                                '${missing.join(', ')} ${missing.length == 1 ? 'isn’t' : 'aren’t'} ticked. Did ${missing.length == 1 ? 'it' : 'they'} happen ${isToday ? 'today' : 'that day'}?',
                                style: uiText(13, FontWeight.w400, c.mutedForeground),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                // A card a group (Chores, Work, Hobby…), or one for them all.
                for (final (group, groupTags) in _byGroup(activities)) ...[
                  UiCard(title: group ?? 'Activities', children: [_chips(groupTags, picked, frequent, DayTone.tag)]),
                  const SizedBox(height: 12),
                ],
                if (symptoms.isNotEmpty)
                  UiCard(
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => setState(() => _symptomsOpen = !symptomsOpen),
                        child: Row(
                          children: [
                            Expanded(child: Text('Symptoms', style: uiText(15, FontWeight.w700, c.foreground))),
                            Text(symptomsPicked == 0 ? 'None' : '$symptomsPicked', style: uiText(13, FontWeight.w500, c.mutedForeground)),
                            const SizedBox(width: 4),
                            Icon(symptomsOpen ? Icons.expand_less : Icons.expand_more, color: c.mutedForeground),
                          ],
                        ),
                      ),
                      if (symptomsOpen)
                        for (final (group, groupTags) in _byGroup(symptoms)) ...[
                          if (group != null) Padding(padding: const EdgeInsets.only(top: 10, bottom: 6), child: Text(group, style: uiText(13, FontWeight.w600, c.mutedForeground))),
                          if (group == null) const SizedBox(height: 10),
                          _chips(groupTags, picked, frequent, DayTone.body),
                        ],
                    ],
                  ),
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    style: TextButton.styleFrom(minimumSize: const Size(0, 44)),
                    onPressed: () async {
                      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const TagsScreen()));
                      ref.invalidate(allTagsProvider);
                    },
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: Text('Edit tags', style: uiText(14, FontWeight.w600, c.primary)),
                  ),
                ),
              ],
            ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          decoration: BoxDecoration(color: c.card, border: Border(top: BorderSide(color: c.border))),
          child: FilledButton(
            onPressed: picked == null || _saving ? null : () => _save(picked),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
            child: const Text('Save'),
          ),
        ),
      ),
    );
  }
}
