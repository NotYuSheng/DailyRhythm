import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../shared/services/database/database_provider.dart';
import '../../../../shared/utils/date_utils.dart';
import '../../../../shared/widgets/dialogs/delete_confirmation_dialog.dart';
import '../../../../shared/widgets/forms/time_wheel.dart';
import '../../../../shared/widgets/ui/ui.dart';
import '../../../garden/presentation/garden_style.dart';
import '../../data/models/sleep_entry.dart';
import '../../data/providers/sleep_providers.dart';

/// Up to [count] of the most frequent times, rounded to 15 minutes, in clock
/// order (bedtimes after midnight after the evening ones).
List<TimeOfDay> usualTimes(Iterable<DateTime?> times, {int count = 6}) {
  final counts = <int, int>{};
  for (final t in times.whereType<DateTime>()) {
    final minutes = ((t.hour * 60 + t.minute) / 15).round() * 15 % 1440;
    counts[minutes] = (counts[minutes] ?? 0) + 1;
  }
  final top = (counts.entries.toList()..sort((a, b) => b.value.compareTo(a.value))).take(count).map((e) => e.key).toList();
  top.sort((a, b) => ((a + 720) % 1440).compareTo((b + 720) % 1440));
  return [for (final m in top) TimeOfDay(hour: m ~/ 60, minute: m % 60)];
}

bool _weekend(DateTime d) => d.weekday == DateTime.saturday || d.weekday == DateTime.sunday;

/// The times of [entries] on days like [day] (weekdays or weekends), by
/// [timeOf]; all of them when too few are like it. [after] judges a bedtime
/// by the morning after it, so Friday night goes with weekends.
List<TimeOfDay> sameKindTimes(List<SleepEntry> entries, DateTime day, DateTime? Function(SleepEntry) timeOf, {bool after = false}) {
  DateTime morning(DateTime d) => after ? DateTime(d.year, d.month, d.day + 1) : d;
  final kind = _weekend(morning(day));
  final alike = [for (final e in entries) if (_weekend(morning(e.date)) == kind) timeOf(e)].whereType<DateTime>().toList();
  return usualTimes(alike.length >= 4 ? alike : entries.map(timeOf));
}

/// Rounded times just after [now] for a bedtime about to happen: the next
/// 5-minute mark, then the quarter hours after it, [count] in all.
List<TimeOfDay> laterTimes(DateTime now, {int count = 4}) {
  final minutes = now.hour * 60 + now.minute;
  final first = (minutes ~/ 5 + 1) * 5;
  final times = [first];
  while (times.length < count) {
    times.add((times.last ~/ 15 + 1) * 15);
  }
  return [for (final m in times) TimeOfDay(hour: m ~/ 60 % 24, minute: m % 60)];
}

/// Whether [now] is still the night that starts on [day]: the day itself, or
/// the small hours after it. A bedtime of 00:30 still belongs to the day before.
bool stillNightOf(DateTime day, DateTime now) {
  final today = dayOf(now);
  return today == dayOf(day) || (today == DateTime(day.year, day.month, day.day + 1) && now.hour < 6);
}

/// Which time the chips set.
enum _Slot { bed, wake, tonight }

/// A day's sleep, as the Today tile shows it: last night from bedtime to
/// waking, with how long that was; naps; and the bedtime that night, which
/// starts the next day's sleep. Last night's bedtime is kept on the day
/// before, so changing it here changes that day.
class AddSleepScreen extends ConsumerStatefulWidget {
  final SleepEntry? entry; // For editing existing entries
  final DateTime? date; // For specifying the date when creating new entries

  const AddSleepScreen({super.key, this.entry, this.date});

  /// The time now; replaced in tests.
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  @override
  ConsumerState<AddSleepScreen> createState() => _AddSleepScreenState();
}

class _AddSleepScreenState extends ConsumerState<AddSleepScreen> {
  late final DateTime _date = dayOf(widget.entry?.date ?? widget.date ?? DateTime.now());
  late DateTime? _wake = widget.entry?.wakeUpTime;
  late DateTime? _tonight = widget.entry?.sleepTime;
  late double? _nap = widget.entry?.napHours;
  DateTime? _bed;
  SleepEntry? _before; // the day before, holding last night's bedtime
  bool _loaded = false;
  late _Slot _slot = _wake == null ? _Slot.wake : _Slot.bed;

  /// The slots set with Now, shown picked although the clock moves on.
  final Set<_Slot> _pickedNow = {};
  List<TimeOfDay> _usualWake = const [], _usualBed = const [], _usualTonight = const [];

  DateTime get _dayBefore => DateTime(_date.year, _date.month, _date.day - 1);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final db = ref.read(databaseProvider);
    final before = await db.getSleepEntryByDate(_dayBefore);
    final entries = await db.getSleepEntriesInRange(DateTime(_date.year, _date.month, _date.day - 60), _dayBefore);
    if (!mounted) return;
    setState(() {
      _before = before;
      _bed = before?.sleepTime;
      _loaded = true;
      if (_wake != null && _bed == null) _slot = _Slot.bed;
      _usualWake = sameKindTimes(entries, _date, (e) => e.wakeUpTime);
      _usualBed = sameKindTimes(entries, _dayBefore, (e) => e.sleepTime, after: true);
      _usualTonight = sameKindTimes(entries, _date, (e) => e.sleepTime, after: true);
    });
  }

  DateTime? _timeOf(_Slot s) => switch (s) {
        _Slot.bed => _bed,
        _Slot.wake => _wake,
        _Slot.tonight => _tonight,
      };

  void _set(_Slot s, DateTime? t, {bool now = false}) => setState(() {
        now ? _pickedNow.add(s) : _pickedNow.remove(s);
        switch (s) {
          case _Slot.bed:
            _bed = t;
          case _Slot.wake:
            _wake = t;
          case _Slot.tonight:
            _tonight = t;
        }
        // Waking set first, then on to the bedtime before it.
        if (s == _Slot.wake && t != null && _bed == null) _slot = _Slot.bed;
      });

  /// The day a slot's time is on: last night's bedtime is the day before's.
  DateTime _dayOf(_Slot s) => s == _Slot.bed ? _dayBefore : _date;

  /// The chips for [s]: Now when it can be now, then the usual times.
  List<(String, TimeOfDay, bool)> _choices(_Slot s) {
    final now = AddSleepScreen.clock();
    final nowFits = switch (s) {
      _Slot.wake => dayOf(now) == _date,
      // Tonight's bedtime is now only in the evening or the small hours.
      _Slot.tonight => stillNightOf(_date, now) && (now.hour >= 18 || dayOf(now) != _date),
      _Slot.bed => false,
    };
    final out = <(String, TimeOfDay, bool)>[];
    void add(String label, TimeOfDay t, bool isNow) {
      if (!out.any((c) => c.$2 == t && !c.$3)) out.add((label, t, isNow));
    }

    if (nowFits) add('Now', TimeOfDay.fromDateTime(now), true);
    if (s == _Slot.tonight && nowFits) {
      for (final t in laterTimes(now)) {
        add(t.format24(), t, false);
      }
    }
    for (final t in switch (s) {
      _Slot.bed => _usualBed,
      _Slot.wake => _usualWake,
      _Slot.tonight => _usualTonight,
    }) {
      add(t.format24(), t, false);
    }
    return out;
  }

  Future<void> _pickOther(_Slot s) async {
    final usual = _choices(s).where((c) => !c.$3).map((c) => c.$2).firstOrNull;
    final picked = await showTimeWheel(
      context,
      title: switch (s) {
        _Slot.bed => 'Went to bed',
        _Slot.wake => 'Woke up',
        _Slot.tonight => 'Going to bed',
      },
      initial: switch (_timeOf(s)) {
        final t? => TimeOfDay.fromDateTime(t),
        null => usual ?? (s == _Slot.wake ? const TimeOfDay(hour: 7, minute: 0) : const TimeOfDay(hour: 23, minute: 0)),
      },
    );
    if (picked != null) _set(s, atTimeOfDay(_dayOf(s), picked.hour, picked.minute));
  }

  Future<void> _pickNap() async {
    final controller = TextEditingController(text: _nap == null ? '' : '${(_nap! * 60).round()}');
    final minutes = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Nap'),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Minutes', suffixText: 'min'),
          onSubmitted: (v) => Navigator.pop(context, int.tryParse(v.trim())),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, int.tryParse(controller.text.trim())), child: const Text('Set')),
        ],
      ),
    );
    controller.dispose();
    if (minutes != null && minutes >= 0) setState(() => _nap = minutes == 0 ? null : minutes / 60);
  }

  Future<void> _save() async {
    if (_bed == null && _wake == null && _tonight == null && _nap == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Set when you went to bed or woke up')));
      return;
    }
    final container = ProviderScope.containerOf(context, listen: false);
    final db = container.read(databaseProvider);
    try {
      // Last night's bedtime first, so this day's length uses it.
      if (_loaded && _bed != _before?.sleepTime) {
        final b = _before;
        await db.saveSleepEntry(SleepEntry(
          id: b?.id,
          date: _dayBefore,
          wakeUpTime: b?.wakeUpTime,
          sleepTime: _bed,
          napHours: b?.napHours,
          tags: b?.tags ?? const [],
        ));
      }
      final existing = widget.entry ?? await db.getSleepEntryByDate(_date);
      await db.saveSleepEntry(SleepEntry(
        id: existing?.id,
        date: _date,
        wakeUpTime: _wake,
        sleepTime: _tonight,
        napHours: _nap,
        tags: existing?.tags ?? const [],
      ));
      for (final d in [_dayBefore, _date, DateTime(_date.year, _date.month, _date.day + 1)]) {
        container.invalidate(sleepEntriesProvider(d));
      }
      container.invalidate(todaySleepEntriesProvider);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error: ${e.toString().split('\n').first}'), duration: const Duration(seconds: 5)),
        );
      }
    }
  }

  Future<void> _confirmDelete() async {
    // Read before awaiting: ref can't be used once the screen is gone.
    final container = ProviderScope.containerOf(context, listen: false);
    final confirmed = await showDeleteConfirmationDialog(
      context: context,
      title: 'Delete Sleep Entry',
      message: 'Delete this day’s wake-up, naps and bedtime?',
    );
    if (!confirmed || widget.entry?.id == null) return;
    await container.read(databaseProvider).deleteSleepEntry(widget.entry!.id!);
    // The next day's total depended on this night's bedtime.
    container.invalidate(sleepEntriesProvider(_date));
    container.invalidate(sleepEntriesProvider(DateTime(_date.year, _date.month, _date.day + 1)));
    container.invalidate(todaySleepEntriesProvider);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    messenger.showSnackBar(const SnackBar(content: Text('Sleep entry deleted'), duration: Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final day = DateFormat('EEE d');
    final isToday = dayOf(AddSleepScreen.clock()) == _date;
    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.entry == null ? 'Sleep' : 'Edit sleep', style: uiText(18, FontWeight.w700, c.foreground)),
            Text('${day.format(_dayBefore)} → ${DateFormat('EEE d MMM').format(_date)}', style: uiText(13, FontWeight.w500, c.mutedForeground)),
          ],
        ),
        actions: [
          if (widget.entry?.id != null) IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Delete', onPressed: _confirmDelete),
          TextButton(onPressed: _save, child: const Text('Save')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          const UiSectionLabel('Last night'),
          _lastNight(context),
          const UiSectionLabel('Naps'),
          UiPanel(child: _naps(context)),
          UiSectionLabel(isToday ? 'Tonight' : 'That night'),
          UiPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _timeRow(context, 'Going to bed', _tonight, onClear: () => _set(_Slot.tonight, null)),
                const SizedBox(height: 4),
                Text(isToday ? 'Starts tomorrow’s sleep.' : 'Starts the next day’s sleep.', style: uiText(13, FontWeight.w400, c.mutedForeground)),
                const SizedBox(height: 12),
                _chips(context, _Slot.tonight),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _lastNight(BuildContext context) {
    final c = context.theme.colors;
    final ink = DayTone.sleep.ink(context);
    final hours = _bed != null && _wake != null ? sleepDurationHours(_bed!, _wake!) : null;
    Widget side(_Slot s, String label, DateTime? t, CrossAxisAlignment align) {
      final active = _slot == s;
      return Expanded(
        child: Semantics(
          button: true,
          selected: active,
          label: '$label, ${t == null ? 'not set' : t.format24()}',
          excludeSemantics: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => _slot = s),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: active ? DayTone.sleep.tint(context) : null,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: active ? ink : c.border, width: active ? 1.5 : 1),
              ),
              child: Column(
                crossAxisAlignment: align,
                children: [
                  Text(label, style: uiText(13, FontWeight.w600, active ? ink : c.mutedForeground)),
                  const SizedBox(height: 2),
                  Text(t == null ? '--:--' : t.format24(), style: uiText(26, FontWeight.w700, t == null ? c.mutedForeground : c.foreground)),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return UiPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              side(_Slot.bed, 'Went to bed', _bed, CrossAxisAlignment.start),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Column(
                  children: [
                    Text(hours == null ? '' : formatHours(hours), style: uiText(13, FontWeight.w700, ink)),
                    Icon(Icons.arrow_forward, size: 18, color: c.mutedForeground),
                  ],
                ),
              ),
              side(_Slot.wake, 'Woke up', _wake, CrossAxisAlignment.end),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  _slot == _Slot.bed ? 'When you went to bed' : 'When you woke up',
                  style: uiText(14, FontWeight.w600, c.foreground),
                ),
              ),
              if (_timeOf(_slot) != null)
                TextButton(
                  onPressed: () => _set(_slot, null),
                  style: TextButton.styleFrom(minimumSize: const Size(0, 36)),
                  child: const Text('Clear'),
                ),
            ],
          ),
          const SizedBox(height: 6),
          _chips(context, _slot),
        ],
      ),
    );
  }

  Widget _timeRow(BuildContext context, String label, DateTime? t, {required VoidCallback onClear}) {
    final c = context.theme.colors;
    return Row(
      children: [
        Expanded(child: Text(label, style: uiText(15, FontWeight.w600, c.foreground))),
        Text(t == null ? 'Not set' : t.format24(), style: uiText(20, FontWeight.w700, t == null ? c.mutedForeground : c.foreground)),
        if (t != null) IconButton(tooltip: 'Clear', icon: const Icon(Icons.close, size: 20), onPressed: onClear),
      ],
    );
  }

  Widget _chips(BuildContext context, _Slot s) {
    final selected = switch (_timeOf(s)) {
      final t? => TimeOfDay.fromDateTime(t),
      null => null,
    };
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (label, t, isNow) in _choices(s))
          _chip(
            context,
            label,
            // Now stays picked as the minutes pass; a time is picked when it matches.
            isNow ? _pickedNow.contains(s) : !_pickedNow.contains(s) && selected == t,
            () => _set(s, atTimeOfDay(_dayOf(s), t.hour, t.minute), now: isNow),
          ),
        ActionChip(label: const Text('Other…'), onPressed: () => _pickOther(s)),
      ],
    );
  }

  Widget _chip(BuildContext context, String label, bool selected, VoidCallback onTap) => ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        selectedColor: DayTone.sleep.tint(context),
        labelStyle: uiText(14, selected ? FontWeight.w700 : FontWeight.w500, selected ? DayTone.sleep.ink(context) : context.theme.colors.foreground),
        onSelected: (_) => onTap(),
      );

  Widget _naps(BuildContext context) {
    const presets = [20, 30, 45, 60, 90, 120];
    final minutes = _nap == null ? null : (_nap! * 60).round();
    String fmt(int m) => formatHours(m / 60);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _chip(context, 'None', minutes == null, () => setState(() => _nap = null)),
        for (final m in presets) _chip(context, fmt(m), minutes == m, () => setState(() => _nap = m / 60)),
        if (minutes != null && !presets.contains(minutes)) _chip(context, fmt(minutes), true, _pickNap),
        ActionChip(label: const Text('Other…'), onPressed: _pickNap),
      ],
    );
  }
}

extension on TimeOfDay {
  String format24() => '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
}

extension on DateTime {
  String format24() => TimeOfDay.fromDateTime(this).format24();
}
