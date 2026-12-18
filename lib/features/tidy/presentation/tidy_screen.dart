import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'package:forui/forui.dart';

import '../../today/presentation/today_screen.dart';
import '../../../shared/widgets/ui/ui.dart';
import '../../../shared/widgets/ui/when_pills.dart';
import '../../garden/presentation/garden_style.dart';
import '../../../shared/services/database/database_provider.dart';
import '../../../shared/utils/date_utils.dart';
import '../../ai/data/ai_providers.dart';
import '../../garden/presentation/widgets/day_log_card.dart';
import '../../meals/presentation/screens/add_meal_screen.dart';
import '../data/tidy_service.dart';
import '../../meals/data/models/meal_entry.dart';
import '../domain/tidy_item.dart';
import 'fix_editor.dart';
import '../../meals/data/food_move.dart';
import '../../meals/presentation/screens/food_move_screen.dart';
import 'entries_sheet.dart';
import 'how_tidy_works.dart';
import 'tidy_review_screen.dart';

/// Looks over a range of entries for what's worth fixing: suggested fixes
/// to tick and apply, and entries worth a look.
class TidyScreen extends ConsumerStatefulWidget {
  const TidyScreen({super.key, this.start, this.end, this.askAi = false, this.title});

  /// The range to check; last month when not given.
  final DateTime? start;
  final DateTime? end;

  /// Start with the AI switched on (after an update, say).
  final bool askAi;

  final String? title;

  @override
  ConsumerState<TidyScreen> createState() => _TidyScreenState();
}

enum _Range { lastMonth, thisMonth, threeMonths, all, custom }

class _TidyScreenState extends ConsumerState<TidyScreen> {
  late DateTime _start;
  late DateTime _end;
  late _Range _range;
  late bool _askAi = widget.askAi;
  String? _progress;

  /// Whether food has moved to the new model; until then it's offered.
  bool _moved = true;
  TidyReport? _report;
  final _picked = <String>{};

  /// The part being worked through (a [TidyFix] type, [_typos] or
  /// [_flags]); null shows the list of parts.
  String? _part;
  static const _typos = 'typo', _flags = 'flags', _mixed = 'mixed';

  /// The parts, in the order they're best done: names before the rest.
  static const _parts = [
    TidyFix.rideType,
    TidyFix.renameType,
    _typos,
    TidyFix.brandNameType,
    TidyFix.kindType,
    _mixed,
    TidyFix.splitType,
    TidyFix.sideType,
    TidyFix.quantityType,
    TidyFix.placeType,
    TidyFix.brandType,
    _flags,
  ];

  /// Which part [fix] is in: typos apart from other renames.
  static String partOf(TidyFix fix) => fix.type == TidyFix.renameType && fix.typo
      ? _typos
      : fix.mixed
      ? _mixed
      : fix.type;

  static String _title(String part) => switch (part) {
    _typos => 'Typos in names',
    _mixed => 'Same food, different kinds',
    _flags => 'Worth a look',
    _ => TidyFix.titles[part] ?? part,
  };

  /// Short names for the Look for choices.
  static const _short = {
    TidyFix.rideType: 'Cab rides',
    TidyFix.renameType: 'Other names',
    _typos: 'Typos',
    TidyFix.kindType: 'Snacks & drinks',
    _mixed: 'Mixed kinds',
    TidyFix.splitType: 'Several in one',
    TidyFix.sideType: 'Part of a meal',
    TidyFix.quantityType: 'Quantities',
    TidyFix.placeType: 'Just a place',
    TidyFix.brandType: 'Brands',
    TidyFix.brandNameType: 'Brand in name',
    _flags: 'Worth a look',
  };

  /// The parts the AI can help find.
  static const _aiParts = {TidyFix.kindType, TidyFix.splitType, TidyFix.brandType, TidyFix.brandNameType};

  /// Which parts a check looks for: all, unless narrowed.
  Set<String> _lookFor = {..._parts};
  static const _lookForKey = 'tidy_look_for';

  /// When the shown check ran; kept with it, so it can be picked up later.
  DateTime? _checkedAt;
  bool _resumed = false;

  /// The saved check is read before anything is saved over it.
  bool _restored = false;
  Timer? _saveTimer;

  /// The suggestions and ticks before the last apply, to show again on
  /// undo; and the last apply itself.
  (TidyReport, Set<String>)? _beforeApply;
  ({DateTime at, int count, bool changedSince})? _lastApply;

  /// Only what [_lookFor] asks for.
  TidyReport _only(TidyReport r) => TidyReport(
    fixes: [
      for (final f in r.fixes)
        if (_lookFor.contains(partOf(f))) f,
    ],
    flags: _lookFor.contains(_flags) ? r.flags : const [],
  );

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _saveSoon();
  }

  void _saveSoon() {
    if (!_restored || _progress != null) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), _saveNow);
  }

  /// Keeps the check, ticks, dates and open part for next time; forgets
  /// it once there's nothing left.
  Future<void> _saveNow() {
    final r = _report;
    return TidyService.saveSession(
      r == null || r.isEmpty
          ? null
          : {
              'at': (_checkedAt ?? DateTime.now()).toIso8601String(),
              'range': _range.name,
              'start': _start.toIso8601String(),
              'end': _end.toIso8601String(),
              'report': r.toJson(),
              'picked': _picked.toList(),
              'part': ?_part,
            },
    );
  }

  /// Picks up where the last visit left off, and what to look for.
  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final look = prefs.getStringList(_lookForKey);
    final session = widget.start == null ? await TidyService.loadSession() : null;
    final last = await _service.lastApply();
    if (!mounted) return;
    setState(() {
      // Brand in the name came after Brands: looked for wherever brands are.
      if (look != null) {
        _lookFor = {...look.where(_parts.contains), if (look.contains(TidyFix.brandType)) TidyFix.brandNameType, if (look.contains(TidyFix.kindType)) _mixed};
      }
      _lastApply = last;
      final report = session == null ? null : TidyReport.fromJson(session['report'] as Map<String, dynamic>? ?? const {});
      if (session != null && report != null && !report.isEmpty) {
        _range = _Range.values.asNameMap()[session['range']] ?? _Range.custom;
        _start = DateTime.tryParse(session['start'] as String? ?? '') ?? _start;
        _end = DateTime.tryParse(session['end'] as String? ?? '') ?? _end;
        _report = report;
        _picked
          ..clear()
          ..addAll([
            for (final k in session['picked'] as List? ?? const [])
              if (k is String) k,
          ]);
        _part = session['part'] as String?;
        _checkedAt = DateTime.tryParse(session['at'] as String? ?? '');
        _resumed = true;
        _leaveIfDone();
      }
      _restored = true;
    });
  }

  Future<void> _setLookFor(Set<String> parts) async {
    setState(() {
      _lookFor = parts;
      _report = null;
      _part = null;
    });
    await (await SharedPreferences.getInstance()).setStringList(_lookForKey, parts.toList());
  }

  Future<void> _undo() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _progress = 'Putting it back…');
    final bool ok;
    try {
      ok = await _service.undo();
    } finally {
      if (mounted) setState(() => _progress = null);
    }
    if (!mounted) return;
    if (!ok) {
      messenger.showSnackBar(const SnackBar(content: Text('Can’t undo: entries were logged or changed since, and undoing would lose them.')));
      return;
    }
    invalidateDayLog(ref, DateTime.now());
    await _loadFlagged();
    final before = _beforeApply;
    setState(() {
      _lastApply = null;
      _beforeApply = null;
      if (before != null) {
        _report = before.$1;
        _picked
          ..clear()
          ..addAll(before.$2);
        _leaveIfDone();
      } else {
        // From an earlier visit: what's shown may no longer fit.
        _report = null;
        _part = null;
      }
    });
    messenger.showSnackBar(const SnackBar(content: Text('Put back as it was before the last tidy')));
  }

  /// The fixes in [_part], or all of them on the list of parts.
  List<TidyFix> _inPart(TidyReport r) => [
    for (final f in r.fixes)
      if (_part == null || partOf(f) == _part) f,
  ];

  /// How many rows each section shows; a page more at a time.
  static const _page = 25;
  final _shown = <String, int>{};

  /// The first rows of [section], and a "Show more" row when there are more.
  List<T> _paged<T>(String section, List<T> rows, List<Widget> items, {required List<Widget> Function(List<T> page) build}) {
    final shown = math.min(_shown[section] ?? _page, rows.length);
    final page = rows.sublist(0, shown);
    items.addAll(build(page));
    final left = rows.length - shown;
    if (left > 0) {
      items.add(
        Center(
          child: TextButton.icon(
            onPressed: () => setState(() => _shown[section] = shown + _page),
            icon: const Icon(Icons.expand_more),
            label: Text('Show ${math.min(left, _page)} more ($left left)'),
          ),
        ),
      );
    }
    return page;
  }

  /// What the AI check has done so far, a line each, newest last.
  final _log = <String>[];
  bool _stop = false;
  bool _showLog = true;

  void _addLog(String line) {
    if (!mounted) return;
    final t = DateFormat.Hms().format(DateTime.now());
    setState(() => _log.add('$t  $line'));
  }

  /// Entries flagged to fix, from any date.
  List<MealEntry> _flagged = const [];

  Future<void> _loadFlagged() async {
    final flagged = await ref.read(databaseProvider).flaggedMeals();
    if (mounted) setState(() => _flagged = flagged);
  }

  Future<void> _openFlagged(MealEntry entry) async {
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => AddMealScreen(entry: entry)));
    if (!mounted) return;
    invalidateDayLog(ref, entry.date);
    await _loadFlagged();
  }

  Future<void> _markFixed(MealEntry entry) async {
    await ref.read(databaseProvider).setMealFlag(entry.id!, null);
    if (!mounted) return;
    invalidateDayLog(ref, entry.date);
    await _loadFlagged();
  }

  @override
  void initState() {
    super.initState();
    _loadFlagged();
    FoodMove.done().then((moved) {
      if (mounted && !moved) setState(() => _moved = false);
    });
    if (widget.start != null) {
      _start = dayOf(widget.start!);
      _end = dayOf(widget.end ?? DateTime.now());
      _range = _Range.custom;
    } else {
      _setRange(_Range.lastMonth);
    }
    _restore();
  }

  void _setRange(_Range range) {
    final today = dayOf(DateTime.now());
    _range = range;
    final (start, end) = switch (range) {
      _Range.lastMonth => (DateTime(today.year, today.month - 1), DateTime(today.year, today.month, 0)),
      _Range.thisMonth => (DateTime(today.year, today.month), today),
      _Range.threeMonths => (DateTime(today.year, today.month - 3, today.day), today),
      _Range.all => (DateTime(2000), today),
      _Range.custom => (_start, _end),
    };
    _start = start;
    _end = end;
  }

  TidyService get _service => TidyService(ref.read(databaseProvider));

  /// Keeps the screen on while it works, so the phone sleeping doesn't cut
  /// it short.
  static Future<void> _keepAwake(bool on) async {
    try {
      await (on ? WakelockPlus.enable() : WakelockPlus.disable());
    } catch (_) {
      // Not everywhere (tests, desktop); it works without.
    }
  }

  @override
  void dispose() {
    if (_saveTimer?.isActive ?? false) {
      _saveTimer!.cancel();
      _saveNow();
    }
    _keepAwake(false);
    super.dispose();
  }

  Future<void> _check() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _progress = 'Looking…';
      _report = null;
      _log.clear();
      _stop = false;
      _showLog = true;
      _resumed = false;
    });
    await _keepAwake(true);
    TidyReport? found;
    try {
      found = _only(await _service.check(_start, _end));
      var fixes = found.fixes;
      final ai = _askAi && _lookFor.any(_aiParts.contains) ? ref.read(aiClientProvider) : null;
      if (ai != null) {
        _addLog('Checked by rule: ${found.fixes.length} suggestions, ${found.flags.length} worth a look.');
        final more = await _service.askAi(
          ai,
          _start,
          _end,
          progress: (done, total) {
            if (mounted) setState(() => _progress = 'Asking your AI: $done of $total foods…');
          },
          log: _addLog,
          stopped: () => _stop,
        );
        fixes = _merge(fixes, _only(TidyReport(fixes: more)).fixes);
        _addLog('Done: ${fixes.length} suggestions to look over.');
      }
      _show(TidyReport(fixes: fixes, flags: found.flags));
    } catch (e) {
      _addLog('Stopped: ${e.toString().split('\n').first}');
      // What was found by rule still shows; the AI's answers so far are
      // kept for the next check.
      if (found != null) _show(found);
      messenger.showSnackBar(SnackBar(content: Text('Stopped: $e')));
    } finally {
      await _keepAwake(false);
      if (mounted) setState(() => _progress = null);
    }
  }

  static List<TidyFix> _merge(List<TidyFix> a, List<TidyFix> b) {
    final keys = {for (final f in a) f.key};
    return [
      ...a,
      for (final f in b)
        if (keys.add(f.key)) f,
    ];
  }

  void _show(TidyReport report, {bool keepPart = false}) {
    if (!mounted) return;
    setState(() {
      if (!keepPart) _checkedAt = DateTime.now();
      _report = report;
      _shown.clear();
      // Back to the list when the part is done.
      final part = _part;
      if (!keepPart || (part != null && (part == _flags ? report.flags.isEmpty : !report.fixes.any((f) => partOf(f) == part)))) _part = null;
      // The AI's guesses wait for a yes; what a rule found is ticked.
      // After applying a part, the other parts keep their ticks.
      final keys = {for (final f in report.fixes) f.key};
      if (keepPart) {
        _picked.retainAll(keys);
      } else {
        _picked
          ..clear()
          ..addAll([
            for (final f in report.fixes)
              if (!f.askFirst) f.key,
          ]);
      }
    });
  }

  Future<void> _loadFile() async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = await FilePicker.platform.pickFiles(
      dialogTitle: 'Choose a suggestions file',
      type: FileType.custom,
      allowedExtensions: ['json'],
      withData: true,
    );
    final file = picked?.files.singleOrNull;
    if (file == null) return;
    try {
      final text = utf8.decode(file.bytes ?? await File(file.path!).readAsBytes());
      final fixes = await _service.load(text);
      _show(TidyReport(fixes: _merge(_report?.fixes ?? const [], fixes), flags: _report?.flags ?? const []));
      messenger.showSnackBar(SnackBar(content: Text('${fixes.length} suggestions to look over')));
    } on FormatException {
      messenger.showSnackBar(const SnackBar(content: Text('That isn’t a suggestions file.')));
    }
  }

  Future<void> _apply() async {
    final report = _report;
    if (report == null) return;
    final inPart = {for (final f in _inPart(report)) f.key};
    final fixes = [
      for (final f in report.fixes)
        if (_picked.contains(f.key) && inPart.contains(f.key)) f,
    ];
    final left = [
      for (final f in report.fixes)
        if (!fixes.contains(f)) f,
    ];
    final before = (report, {..._picked});
    setState(() => _progress = 'Applying…');
    await _keepAwake(true);
    try {
      await _service.apply(
        fixes,
        progress: (done, total) {
          if (mounted) setState(() => _progress = 'Applying $done of $total…');
        },
      );
      if (mounted) invalidateDayLog(ref, DateTime.now());
      await _loadFlagged();
      _show(TidyReport(fixes: left, flags: report.flags), keepPart: true);
      final last = await _service.lastApply();
      if (mounted) {
        setState(() {
          _beforeApply = before;
          _lastApply = last;
        });
      }
      // No popup: the list shows it's done, and Undo is in the menu.
    } finally {
      await _keepAwake(false);
      if (mounted) setState(() => _progress = null);
    }
  }

  Future<void> _dismiss(String key) => _dismissAll({key});

  Future<void> _dismissAll(Set<String> keys) async {
    await _service.dismiss(keys);
    final r = _report;
    if (r == null || !mounted) return;
    setState(() {
      _picked.removeAll(keys);
      _report = TidyReport(
        fixes: [
          for (final f in r.fixes)
            if (!keys.contains(f.key)) f,
        ],
        flags: [
          for (final f in r.flags)
            if (!keys.contains(f.key)) f,
        ],
      );
      _leaveIfDone();
    });
  }

  /// Back to the list of parts when the open one has nothing left.
  void _leaveIfDone() {
    final r = _report, part = _part;
    if (r == null || part == null) return;
    final left = part == _flags ? r.flags.isNotEmpty : r.fixes.any((f) => partOf(f) == part);
    if (!left) _part = null;
  }

  /// Goes through [fixes] one at a time, then drops the answered ones.
  Future<void> _review(List<TidyFix> fixes) async {
    final handled = <String>{};
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => TidyReviewScreen(fixes: fixes, handled: handled),
      ),
    );
    final r = _report;
    if (r == null || !mounted) return;
    setState(() {
      _picked.removeAll(handled);
      _report = TidyReport(
        fixes: [
          for (final f in r.fixes)
            if (!handled.contains(f.key)) f,
        ],
        flags: r.flags,
      );
      _leaveIfDone();
    });
  }

  /// Opens a suggestion's entry to fix it by hand; the suggestion goes, as
  /// the entry may no longer fit it.
  Future<void> _openFix(TidyFix fix) async {
    final entry = await ref.read(databaseProvider).getMealEntry(fix.mealId!);
    if (entry == null || !mounted) return;
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => AddMealScreen(entry: entry)));
    if (!mounted) return;
    invalidateDayLog(ref, entry.date);
    final r = _report;
    if (r == null) return;
    setState(() {
      _picked.remove(fix.key);
      _report = TidyReport(
        fixes: [
          for (final f in r.fixes)
            if (f.key != fix.key) f,
        ],
        flags: r.flags,
      );
      _leaveIfDone();
    });
  }

  /// The entries a suggestion is about, to look at or fix by hand: one
  /// entry opens its day; several are listed, each opening its day or the
  /// entry itself. Suggestions whose entries are gone
  /// or renamed since go too, as they no longer fit.
  Future<void> _showEntries(List<TidyFix> fixes) async {
    final db = ref.read(databaseProvider);
    Future<List<MealEntry>> load() async {
      final byName = [
        for (final f in fixes)
          if (f.mealId == null) f.name!,
      ];
      return [
        ...await db.mealsNamed(byName),
        for (final f in fixes)
          if (f.mealId != null) ?await db.getMealEntry(f.mealId!),
      ];
    }

    final entries = await load();
    if (!mounted) return;
    final title = {for (final f in fixes) f.name!}.join(', ');
    if (entries.length == 1 && fixes.every((f) => f.mealId != null)) {
      await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => TodayScreen(day: entries.single.date)));
    } else {
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (sheet) => TidyEntriesSheet(title: title, entries: entries),
      );
    }
    if (!mounted) return;
    final left = await load();
    final stale = {
      for (final f in fixes)
        if (f.mealId != null
            ? !left.any((m) => m.id == f.mealId && m.name.toLowerCase() == f.name!.toLowerCase())
            : !left.any((m) => m.name.toLowerCase() == f.name!.toLowerCase()))
          f.key,
    };
    for (final m in entries) {
      invalidateDayLog(ref, m.date);
    }
    final r = _report;
    if (stale.isEmpty || r == null || !mounted) return;
    setState(() {
      _picked.removeAll(stale);
      _report = TidyReport(
        fixes: [
          for (final f in r.fixes)
            if (!stale.contains(f.key)) f,
        ],
        flags: r.flags,
      );
      _leaveIfDone();
    });
  }

  Future<void> _open(TidyFlag flag) async {
    final db = ref.read(databaseProvider);
    final entry = await db.getMealEntry(flag.mealId);
    if (entry == null || !mounted) return;
    await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => AddMealScreen(entry: entry)));
    if (mounted) invalidateDayLog(ref, entry.date);
  }

  Future<void> _pickRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: dayOf(DateTime.now()),
      initialDateRange: DateTimeRange(start: _start.isBefore(DateTime(2000, 1, 2)) ? DateTime(dayOf(DateTime.now()).year) : _start, end: _end),
    );
    if (picked == null) return;
    setState(() {
      _range = _Range.custom;
      _start = picked.start;
      _end = picked.end;
      _report = null;
    });
  }

  /// Each kind of fix: its icon and colour.
  static (IconData, DayTone) _look(String type) => switch (type) {
    TidyFix.kindType => (Icons.cookie_outlined, DayTone.food),
    TidyFix.splitType => (Icons.call_split, DayTone.food),
    TidyFix.sideType => (Icons.rice_bowl_outlined, DayTone.food),
    TidyFix.quantityType => (Icons.numbers, DayTone.food),
    TidyFix.placeType => (Icons.storefront_outlined, DayTone.food),
    TidyFix.rideType => (Icons.local_taxi_outlined, DayTone.ride),
    TidyFix.renameType => (Icons.drive_file_rename_outline, DayTone.tag),
    _mixed => (Icons.rule, DayTone.food),
    _ => (Icons.sell_outlined, DayTone.tag),
  };

  /// A section's heading: icon, title with its count, a line under it, and
  /// an action on the right.
  Widget _heading(IconData icon, DayTone tone, String title, int count, {String? note, Widget? action}) {
    final c = context.theme.colors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          UiIconTile(icon, color: tone.ink(context), tint: tone.tint(context), size: 32),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    text: title,
                    children: [TextSpan(text: '  $count', style: uiText(14, FontWeight.w500, c.mutedForeground))],
                  ),
                  style: uiText(15, FontWeight.w700, c.foreground),
                ),
                if (note != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(note, style: uiText(12, FontWeight.w400, c.mutedForeground)),
                  ),
              ],
            ),
          ),
          ?action,
        ],
      ),
    );
  }

  /// "Old → new", the new part in the kind's colour.
  /// A suggestion's menu: change it when it's nearly right, or open the
  /// day (of each entry, when it's several) to fix it by hand.
  Widget _moreButton(List<TidyFix> fixes, bool busy) => PopupMenuButton<void Function()>(
    icon: const Icon(Icons.more_vert),
    tooltip: 'More',
    enabled: !busy,
    onSelected: (run) => run(),
    itemBuilder: (_) => [
      if (fixes.length == 1 && tidyFixOpensMeal(fixes.first))
        PopupMenuItem(
          value: () => _changeInMeal(fixes.first),
          child: const ListTile(leading: Icon(Icons.edit_outlined), title: Text('Change this suggestion')),
        )
      else if (tidyFixEditable(fixes.first.type))
        PopupMenuItem(
          value: () => _editFix(fixes),
          child: const ListTile(leading: Icon(Icons.edit_outlined), title: Text('Change this suggestion')),
        ),
      if (fixes.first.type == TidyFix.placeType)
        PopupMenuItem(
          value: () => _openFix(fixes.first),
          child: const ListTile(leading: Icon(Icons.restaurant_outlined), title: Text('Add what you had')),
        ),
      PopupMenuItem(
        value: () => _showEntries(fixes),
        child: const ListTile(leading: Icon(Icons.event_note_outlined), title: Text('Open the day')),
      ),
    ],
  );

  /// Applies a suggestion and opens its meal as it leaves it, to change
  /// anything; saved, it's done and leaves the list, left, it's undone.
  Future<void> _changeInMeal(TidyFix fix) async {
    final change = await applyAndOpenMeal(context, ref.read(databaseProvider), fix);
    if (!mounted) return;
    invalidateDayLog(ref, fix.date ?? DateTime.now());
    final r = _report;
    if (change == null || r == null) return;
    setState(() {
      _picked.remove(fix.key);
      _report = TidyReport(
        fixes: [
          for (final x in r.fixes)
            if (x.key != fix.key) x,
        ],
        flags: r.flags,
      );
      _leaveIfDone();
    });
  }

  /// A snack, drink or meal suggestion set to what it really was, for every
  /// entry of the food, and ticked.
  void _setKind(List<TidyFix> same, String kind) {
    final r = _report;
    if (r == null) return;
    final to = {for (final f in same) f.key: TidyFix.kind(mealId: f.mealId!, name: f.name!, date: f.date, kind: kind, mixed: f.mixed, note: f.note)};
    setState(() {
      _report = TidyReport(fixes: [for (final x in r.fixes) to[x.key] ?? x], flags: r.flags);
      _picked.addAll(to.keys);
    });
  }

  /// Lets the user correct a suggestion; the corrected one is theirs, so
  /// it's ticked.
  Future<void> _editFix(List<TidyFix> fixes) async {
    final changed = await editTidyFixes(context, fixes);
    final r = _report;
    if (changed == null || r == null || !mounted) return;
    setState(() {
      _report = TidyReport(fixes: [for (final x in r.fixes) changed[x.key] ?? x], flags: r.flags);
      _picked.addAll(changed.keys);
    });
  }

  Widget _change(String label, Color ink) {
    final c = context.theme.colors;
    final at = label.indexOf(' → ');
    if (at < 0) return Text(label, style: uiText(14, FontWeight.w500, c.foreground));
    return Text.rich(
      TextSpan(
        text: label.substring(0, at),
        children: [
          TextSpan(
            text: ' → ',
            style: TextStyle(color: c.mutedForeground),
          ),
          TextSpan(
            text: label.substring(at + 3),
            style: TextStyle(color: ink, fontWeight: FontWeight.w600),
          ),
        ],
      ),
      style: uiText(14, FontWeight.w500, c.foreground),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final ai = ref.watch(aiClientProvider);
    final report = _report;
    final busy = _progress != null;
    final date = DateFormat.yMMMd();
    final small = uiText(12, FontWeight.w400, c.mutedForeground);
    // In a part, only that part: the dates and the check wait on the list.
    final rows = _part != null && report != null
        ? <Widget>[]
        : <Widget>[
            if (!_moved) ...[
              UiCard(
                title: 'A new way to log food',
                children: [
                  Text(
                    'One entry for each thing you paid for, what came in its price on its plate, and drinks as drinks. See what would change before anything does.',
                    style: uiText(13, FontWeight.w400, c.mutedForeground),
                  ),
                  const SizedBox(height: 8),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.tonal(
                      onPressed: busy
                          ? null
                          : () async {
                              await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const FoodMoveScreen()));
                              final moved = await FoodMove.done();
                              if (mounted) setState(() => _moved = moved);
                            },
                      child: const Text('See what changes'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
            ],
            const HowTidyWorks(),
            const SizedBox(height: 12),
            UiCard(
              title: 'Check entries from',
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (r, label) in [
                      (_Range.lastMonth, 'Last month'),
                      (_Range.thisMonth, 'This month'),
                      (_Range.threeMonths, 'Last 3 months'),
                      (_Range.all, 'All time'),
                    ])
                      UiChoice(
                        label: label,
                        selected: _range == r,
                        tint: DayTone.tag.tint(context),
                        ink: DayTone.tag.ink(context),
                        onSelected: (_) {
                          if (busy) return;
                          setState(() {
                            _setRange(r);
                            _report = null;
                          });
                        },
                      ),
                    UiChoice(
                      label: _range == _Range.custom ? '${date.format(_start)} – ${date.format(_end)}' : 'Pick dates…',
                      selected: _range == _Range.custom,
                      tint: DayTone.tag.tint(context),
                      ink: DayTone.tag.ink(context),
                      avatar: const Icon(Icons.date_range, size: 16),
                      onSelected: (_) => busy ? null : _pickRange(),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(child: Text('Look for', style: uiText(14, FontWeight.w600, c.foreground))),
                    TextButton(
                      onPressed: busy ? null : () => _setLookFor(_lookFor.length == _parts.length ? {} : {..._parts}),
                      child: Text(_lookFor.length == _parts.length ? 'None' : 'All'),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final part in _parts)
                      UiChoice(
                        label: _short[part]!,
                        selected: _lookFor.contains(part),
                        tint: DayTone.food.tint(context),
                        ink: DayTone.food.ink(context),
                        onSelected: (on) => busy ? null : _setLookFor(on ? {..._lookFor, part} : ({..._lookFor}..remove(part))),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  secondary: UiIconTile(Icons.auto_awesome_outlined, color: DayTone.body.ink(context), tint: DayTone.body.tint(context), size: 32),
                  title: Text('Ask my AI too', style: uiText(14, FontWeight.w600, c.foreground)),
                  subtitle: Text(
                    ai == null
                        ? 'Set up the AI assistant in Me > Connections to find snacks, several foods in one name and brands'
                        : !_lookFor.any(_aiParts.contains)
                        ? 'Helps with snacks, two in one and brands; none of them is picked, so it isn’t asked'
                        : 'Finds snacks, several foods in one name and brands. Sends only the foods’ names',
                    style: small,
                  ),
                  value: _askAi && ai != null,
                  onChanged: ai == null || busy ? null : (v) => setState(() => _askAi = v),
                ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: busy || _lookFor.isEmpty ? null : _check,
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                  icon: const Icon(Icons.search),
                  label: const Text('Check'),
                ),
                if (_progress case final p?) ...[
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                      const SizedBox(width: 10),
                      Expanded(child: Text(p, style: uiText(13, FontWeight.w400, c.foreground))),
                      if (_log.isNotEmpty) TextButton(onPressed: _stop ? null : () => setState(() => _stop = true), child: Text(_stop ? 'Stopping…' : 'Stop')),
                    ],
                  ),
                ],
                if (_log.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text('AI log', style: uiText(13, FontWeight.w600, c.foreground)),
                      const Spacer(),
                      TextButton(onPressed: () => setState(() => _showLog = !_showLog), child: Text(_showLog ? 'Hide' : 'Show')),
                    ],
                  ),
                  if (_showLog) _LogView(lines: _log),
                ],
              ],
            ),
          ];
    final items = <Widget>[];
    void panel(List<Widget> children) => items.add(
      Padding(
        padding: const EdgeInsets.only(top: 12),
        child: UiCard(children: children),
      ),
    );
    if (_flagged.isNotEmpty) {
      final children = <Widget>[_heading(Icons.flag_outlined, DayTone.gift, 'Flagged by you', _flagged.length)];
      _paged(
        'flagged',
        _flagged,
        children,
        build: (page) => [
          for (final m in page)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(m.name, style: uiText(14, FontWeight.w500, c.foreground)),
              subtitle: Text('${date.format(m.date)} · ${m.flag!.isEmpty ? 'Flagged' : m.flag}', style: small),
              onTap: busy ? null : () => _openFlagged(m),
              trailing: IconButton(icon: const Icon(Icons.check), tooltip: 'Mark fixed', onPressed: busy ? null : () => _markFixed(m)),
            ),
        ],
      );
      panel(children);
    }
    if (report != null) {
      final part = _part;
      if (report.isEmpty) {
        items.add(
          Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              children: [
                UiIconTile(Icons.check, color: DayTone.move.ink(context), tint: DayTone.move.tint(context), size: 48),
                const SizedBox(height: 12),
                Text('Nothing to tidy. Nice.', style: uiText(16, FontWeight.w600, c.foreground), textAlign: TextAlign.center),
              ],
            ),
          ),
        );
      } else if (part == null) {
        // Each part with its count; open one to work through it alone.
        final n = report.fixes.length;
        items.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 18, 4, 0),
            child: Text(
              '${[if (n > 0) '$n ${n == 1 ? 'suggestion' : 'suggestions'}', if (report.flags.isNotEmpty) '${report.flags.length} worth a look'].join(' · ')}. Open a part to go through it on its own.'
              '${_resumed && _checkedAt != null ? ' Picked up from your check on ${DateFormat('d MMM, HH:mm').format(_checkedAt!)}; check again for anything new.' : ''}',
              style: uiText(13, FontWeight.w500, c.mutedForeground),
            ),
          ),
        );
        final tiles = <Widget>[];
        for (final key in _parts) {
          final fixes = [
            for (final f in report.fixes)
              if (partOf(f) == key) f,
          ];
          final count = key == _flags ? report.flags.length : fixes.length;
          if (count == 0) continue;
          final ticked = fixes.where((f) => _picked.contains(f.key)).length;
          final guesses = fixes.where((f) => f.askFirst).length;
          final (icon, tone) = key == _flags ? (Icons.visibility_outlined, DayTone.learn) : _look(key == _typos ? TidyFix.renameType : key);
          tiles.add(
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: UiIconTile(icon, color: tone.ink(context), tint: tone.tint(context), size: 36),
              title: Text(_title(key), style: uiText(15, FontWeight.w600, c.foreground)),
              subtitle: Text(
                key == _flags
                    ? 'To check by hand'
                    : [if (ticked > 0) '$ticked ticked', if (guesses > 0 && ticked < count) '${count - ticked} to decide'].join(' · '),
                style: small,
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  UiBadge('$count', color: tone.ink(context)),
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right, color: c.mutedForeground),
                ],
              ),
              onTap: busy ? null : () => setState(() => _part = key),
            ),
          );
        }
        panel(tiles);
        if (report.fixes.isNotEmpty) {
          items.add(
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: OutlinedButton.icon(
                onPressed: busy ? null : () => _review([for (final t in _parts) ...report.fixes.where((f) => partOf(f) == t)]),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(44)),
                icon: const Icon(Icons.style_outlined),
                label: Text(report.fixes.length == 1 ? 'Or review it on its own' : 'Or review all ${report.fixes.length} one by one'),
              ),
            ),
          );
        }
      } else {
        items.add(
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: busy ? null : () => setState(() => _part = null),
              icon: const Icon(Icons.arrow_back, size: 18),
              label: const Text('All parts'),
            ),
          ),
        );
        final fixes = _inPart(report);
        if (part != _flags && fixes.isNotEmpty) {
          items.add(
            FilledButton.icon(
              onPressed: busy ? null : () => _review(fixes),
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
              icon: const Icon(Icons.style_outlined),
              label: Text(fixes.length == 1 ? 'Review it on its own' : 'Review one by one (${fixes.length})'),
            ),
          );
        }
      }
      if (part != null && part != _flags) {
        final type = part;
        final group = _inPart(report);
        final all = group.every((f) => _picked.contains(f.key));
        final guesses = group.where((f) => f.guess).length;
        final (icon, tone) = _look(type == _typos ? TidyFix.renameType : type);
        final children = <Widget>[
          _heading(
            icon,
            tone,
            _title(type),
            group.length,
            note: type == _typos
                ? 'A letter or two apart, so maybe a typo, maybe another food: tick the typos'
                : type == TidyFix.renameType
                ? 'Word order can change the food (egg fried rice, fried egg rice): tick the ones that are the same'
                : type == _mixed
                ? 'Logged as one kind mostly, another now and then: pick what each food is, for all its entries'
                : type == TidyFix.brandNameType
                ? 'The brand moves onto the food, and the name keeps the dish. A name that’s only the brand stays as it is'
                : type == TidyFix.quantityType && group.any((f) => f.note != null)
                ? 'A count written in the name moves to how many. Ones that may be part of the name (2 eggs) wait for your tick'
                : guesses == 0
                ? null
                : guesses == group.length
                ? 'The AI’s guesses: tick the ones you agree with'
                : '$guesses are the AI’s guesses, not ticked',
            action: TextButton(
              onPressed: busy ? null : () => setState(() => all ? _picked.removeAll(group.map((f) => f.key)) : _picked.addAll(group.map((f) => f.key))),
              child: Text(all ? 'Untick all' : 'Yes to all'),
            ),
          ),
        ];
        if (type == TidyFix.renameType || type == _typos) {
          // One row a food: every name going to it, ticked together.
          final byTarget = <String, List<TidyFix>>{};
          for (final f in group) {
            (byTarget[f.mainName!.toLowerCase()] ??= []).add(f);
          }
          _paged(
            type,
            byTarget.values.toList(),
            children,
            build: (page) => [
              for (final names in page)
                () {
                  final keys = {for (final f in names) f.key};
                  final ticked = keys.where(_picked.contains).length;
                  final entries = names.fold(0, (n, f) => n + (f.count ?? 0));
                  return CheckboxListTile(
                    dense: true,
                    tristate: true,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: tone.ink(context),
                    value: ticked == keys.length ? true : (ticked == 0 ? false : null),
                    onChanged: busy ? null : (_) => setState(() => ticked == keys.length ? _picked.removeAll(keys) : _picked.addAll(keys)),
                    title: _change(
                      '${names.map((f) => f.name).join(', ')} → ${names.first.mainName} (${entries == 1 ? '1 entry' : '$entries entries'})',
                      tone.ink(context),
                    ),
                    subtitle: names.any((f) => f.guess) ? Text('AI’s guess', style: small) : null,
                    secondary: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _moreButton(names, busy),
                        IconButton(icon: const Icon(Icons.close), tooltip: 'Not this one', onPressed: () => _dismissAll(keys)),
                      ],
                    ),
                  );
                }(),
            ],
          );
        } else {
          // One row a food: its entries with the same suggestion, answered together.
          _paged(
            type,
            TidyFix.together(group),
            children,
            build: (page) => [
              for (final same in page)
                () {
                  final f = same.first;
                  final keys = {for (final x in same) x.key};
                  final ticked = keys.where(_picked.contains).length;
                  final dates = [for (final x in same) ?x.date]..sort();
                  final line = [
                    if (dates.isNotEmpty)
                      dates.length == 1 ? date.format(dates.first) : '${dates.length} entries, ${date.format(dates.first)} – ${date.format(dates.last)}',
                    ?f.note,
                    if (f.guess) 'AI’s guess',
                    if (f.typo) 'Maybe a typo',
                  ].join(' · ');
                  return CheckboxListTile(
                    dense: true,
                    tristate: same.length > 1,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    activeColor: tone.ink(context),
                    value: ticked == keys.length ? true : (ticked == 0 ? false : null),
                    onChanged: busy ? null : (_) => setState(() => ticked == keys.length ? _picked.removeAll(keys) : _picked.addAll(keys)),
                    title: _change(f.label, tone.ink(context)),
                    subtitle: f.type == TidyFix.kindType
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (line.isNotEmpty) Text(line, style: small),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 6,
                                children: [
                                  for (final k in MealKind.all)
                                    ChoiceChip(
                                      label: Text(k),
                                      visualDensity: VisualDensity.compact,
                                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                      selected: f.kind == k,
                                      tooltip: 'It was a $k',
                                      onSelected: busy ? null : (_) => _setKind(same, k),
                                    ),
                                ],
                              ),
                            ],
                          )
                        : line.isEmpty
                        ? null
                        : Text(line, style: small),
                    secondary: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _moreButton(same, busy),
                        IconButton(icon: const Icon(Icons.close), tooltip: 'Not this one', onPressed: () => _dismissAll(keys)),
                      ],
                    ),
                  );
                }(),
            ],
          );
        }
        panel(children);
      }
      if (part == _flags && report.flags.isNotEmpty) {
        final children = <Widget>[
          _heading(Icons.visibility_outlined, DayTone.learn, 'Worth a look', report.flags.length, note: 'Nothing to change for sure; open one to check it'),
        ];
        _paged(
          'flags',
          report.flags,
          children,
          build: (page) => [
            for (final f in page)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(f.name, style: uiText(14, FontWeight.w500, c.foreground)),
                subtitle: Text('${date.format(f.date)} · ${f.reason}', style: small),
                onTap: () => _open(f),
                trailing: IconButton(icon: const Icon(Icons.close), tooltip: 'Fine as it is', onPressed: () => _dismiss(f.key)),
              ),
          ],
        );
        panel(children);
      }
    }
    final picked = report == null || _part == null ? 0 : _inPart(report).where((f) => _picked.contains(f.key)).length;
    // Back from a part goes to the list of parts, not out of Tidy up.
    return PopScope(
      canPop: _part == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !busy) setState(() => _part = null);
      },
      child: Scaffold(
        backgroundColor: c.background,
        appBar: AppBar(
          backgroundColor: c.background,
          scrolledUnderElevation: 0,
          title: Text(_part == null ? widget.title ?? 'Tidy up' : _title(_part!), style: uiText(18, FontWeight.w700, c.foreground)),
          actions: [
            PopupMenuButton<void>(
              enabled: !busy,
              itemBuilder: (_) => [
                PopupMenuItem(onTap: _loadFile, child: const Text('Load suggestions from a file')),
                if (_lastApply case final last?)
                  PopupMenuItem(
                    onTap: _undo,
                    child: Text('Undo the last tidy (${last.count} ${last.count == 1 ? 'entry' : 'entries'}, ${DateFormat('d MMM, HH:mm').format(last.at)})'),
                  ),
                PopupMenuItem(
                  onTap: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    await TidyService.forgetAnswers();
                    messenger.showSnackBar(const SnackBar(content: Text('The next check asks the AI about every food again')));
                  },
                  child: const Text('Ask the AI about every food again'),
                ),
              ],
            ),
          ],
        ),
        body: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          itemCount: rows.length + items.length,
          itemBuilder: (context, i) => i < rows.length ? rows[i] : items[i - rows.length],
        ),
        bottomNavigationBar: picked == 0
            ? null
            : SafeArea(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                  decoration: BoxDecoration(
                    color: c.card,
                    border: Border(top: BorderSide(color: c.border)),
                  ),
                  child: FilledButton.icon(
                    onPressed: busy ? null : _apply,
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                    icon: const Icon(Icons.check),
                    label: Text('Apply $picked'),
                  ),
                ),
              ),
      ),
    );
  }
}

/// The AI check's log: newest at the bottom, following along as lines come
/// in.
class _LogView extends StatelessWidget {
  const _LogView({required this.lines});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 220,
      decoration: BoxDecoration(color: scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
      child: SelectionArea(
        child: ListView.builder(
          // Reversed, so it stays at the newest line.
          reverse: true,
          padding: const EdgeInsets.all(10),
          itemCount: lines.length,
          itemBuilder: (_, i) => Text(
            lines[lines.length - 1 - i],
            style: TextStyle(fontFamily: 'monospace', fontSize: 12, height: 1.4, color: scheme.onSurface),
          ),
        ),
      ),
    );
  }
}
