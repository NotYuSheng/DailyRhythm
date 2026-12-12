import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../../core/theme/app_theme.dart';
import '../../../shared/services/database/database_provider.dart';
import '../../../shared/utils/date_utils.dart';
import '../../ai/data/ai_providers.dart';
import '../../garden/presentation/widgets/day_log_card.dart';
import '../../meals/presentation/screens/add_meal_screen.dart';
import '../data/tidy_service.dart';
import '../../meals/data/models/meal_entry.dart';
import '../domain/tidy_item.dart';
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
  TidyReport? _report;
  final _picked = <String>{};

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
          child: TextButton.icon(onPressed: () => setState(() => _shown[section] = shown + _page), icon: const Icon(Icons.expand_more), label: Text('Show ${math.min(left, _page)} more ($left left)')),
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
    if (widget.start != null) {
      _start = dayOf(widget.start!);
      _end = dayOf(widget.end ?? DateTime.now());
      _range = _Range.custom;
    } else {
      _setRange(_Range.lastMonth);
    }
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
    });
    await _keepAwake(true);
    TidyReport? found;
    try {
      found = await _service.check(_start, _end);
      var fixes = found.fixes;
      final ai = _askAi ? ref.read(aiClientProvider) : null;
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
        fixes = _merge(fixes, more);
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

  void _show(TidyReport report) {
    if (!mounted) return;
    setState(() {
      _report = report;
      _shown.clear();
      // The AI's guesses wait for a yes; what a rule found is ticked.
      _picked
        ..clear()
        ..addAll([
          for (final f in report.fixes)
            if (!f.guess && f.type != TidyFix.renameType && f.type != TidyFix.rideType) f.key,
        ]);
    });
  }

  Future<void> _loadFile() async {
    final messenger = ScaffoldMessenger.of(context);
    final picked = await FilePicker.platform.pickFiles(dialogTitle: 'Choose a suggestions file', type: FileType.custom, allowedExtensions: ['json'], withData: true);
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
    final fixes = [
      for (final f in report.fixes)
        if (_picked.contains(f.key)) f,
    ];
    final left = [
      for (final f in report.fixes)
        if (!_picked.contains(f.key)) f,
    ];
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _progress = 'Applying…');
    await _keepAwake(true);
    try {
      final applied = await _service.apply(
        fixes,
        progress: (done, total) {
          if (mounted) setState(() => _progress = 'Applying $done of $total…');
        },
      );
      if (mounted) invalidateDayLog(ref, DateTime.now());
      await _loadFlagged();
      _show(TidyReport(fixes: left, flags: report.flags));
      messenger.showSnackBar(SnackBar(content: Text('Tidied $applied ${applied == 1 ? 'entry' : 'entries'}')));
    } finally {
      await _keepAwake(false);
      if (mounted) setState(() => _progress = null);
    }
  }

  Future<void> _dismiss(String key) async {
    await _service.dismiss([key]);
    final r = _report;
    if (r == null || !mounted) return;
    setState(() {
      _picked.remove(key);
      _report = TidyReport(
        fixes: [
          for (final f in r.fixes)
            if (f.key != key) f,
        ],
        flags: [
          for (final f in r.flags)
            if (f.key != key) f,
        ],
      );
    });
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ai = ref.watch(aiClientProvider);
    final report = _report;
    final busy = _progress != null;
    final date = DateFormat.yMMMd();
    final rows = <Widget>[
      Card(
        child: Padding(
          padding: const EdgeInsets.all(AppTheme.spacePulse3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Entries from', style: theme.textTheme.titleMedium),
              const SizedBox(height: AppTheme.spacePulse2),
              Wrap(
                spacing: AppTheme.spacePulse2,
                runSpacing: AppTheme.spacePulse2,
                children: [
                  for (final (r, label) in [(_Range.lastMonth, 'Last month'), (_Range.thisMonth, 'This month'), (_Range.threeMonths, 'Last 3 months'), (_Range.all, 'All time')])
                    ChoiceChip(
                      label: Text(label),
                      selected: _range == r,
                      onSelected: busy
                          ? null
                          : (_) => setState(() {
                              _setRange(r);
                              _report = null;
                            }),
                    ),
                  ChoiceChip(
                    label: Text(_range == _Range.custom ? '${date.format(_start)} – ${date.format(_end)}' : 'Pick dates…'),
                    selected: _range == _Range.custom,
                    onSelected: busy ? null : (_) => _pickRange(),
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Ask my AI too'),
                subtitle: Text(
                  ai == null ? 'Set up the AI assistant in Me > Connections to find snacks, two foods in one name and brands' : 'Finds snacks, two foods in one name and brands. Sends only the foods’ names',
                ),
                value: _askAi && ai != null,
                onChanged: ai == null || busy ? null : (v) => setState(() => _askAi = v),
              ),
              Wrap(
                spacing: AppTheme.spacePulse2,
                runSpacing: AppTheme.spacePulse1,
                children: [
                  FilledButton.icon(onPressed: busy ? null : _check, icon: const Icon(Icons.search), label: const Text('Check')),
                  TextButton.icon(onPressed: busy ? null : _loadFile, icon: const Icon(Icons.file_open_outlined), label: const Text('Load suggestions')),
                ],
              ),
              if (_progress case final p?) ...[
                const SizedBox(height: AppTheme.spacePulse2),
                Row(
                  children: [
                    const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                    const SizedBox(width: 10),
                    Expanded(child: Text(p)),
                    if (_log.isNotEmpty) TextButton(onPressed: _stop ? null : () => setState(() => _stop = true), child: Text(_stop ? 'Stopping…' : 'Stop')),
                  ],
                ),
              ],
              if (_log.isNotEmpty) ...[
                const SizedBox(height: AppTheme.spacePulse2),
                Row(
                  children: [
                    Text('AI log', style: theme.textTheme.titleSmall),
                    const Spacer(),
                    TextButton(onPressed: () => setState(() => _showLog = !_showLog), child: Text(_showLog ? 'Hide' : 'Show')),
                  ],
                ),
                if (_showLog) _LogView(lines: _log),
              ],
            ],
          ),
        ),
      ),
    ];
    final items = <Widget>[];
    if (_flagged.isNotEmpty) {
      items.add(
        ListTile(
          leading: const Icon(Icons.flag),
          title: Text('Flagged by you (${_flagged.length})', style: theme.textTheme.titleMedium),
        ),
      );
      _paged(
        'flagged',
        _flagged,
        items,
        build: (page) => [
          for (final m in page)
            ListTile(
              dense: true,
              title: Text(m.name),
              subtitle: Text('${date.format(m.date)} · ${m.flag!.isEmpty ? 'Flagged' : m.flag}'),
              onTap: busy ? null : () => _openFlagged(m),
              trailing: IconButton(icon: const Icon(Icons.check), tooltip: 'Mark fixed', onPressed: busy ? null : () => _markFixed(m)),
            ),
        ],
      );
    }
    if (report != null) {
      if (report.isEmpty) {
        items.add(
          Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Nothing to tidy. Nice.', style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
          ),
        );
      }
      if (report.fixes.isNotEmpty) {
        final ordered = [for (final t in TidyFix.types) ...report.fixes.where((f) => f.type == t)];
        items.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppTheme.spacePulse2),
            child: FilledButton.tonalIcon(onPressed: busy ? null : () => _review(ordered), icon: const Icon(Icons.style_outlined), label: Text('Review one by one (${report.fixes.length})')),
          ),
        );
      }
      for (final type in TidyFix.types) {
        final group = [
          for (final f in report.fixes)
            if (f.type == type) f,
        ];
        if (group.isEmpty) continue;
        final all = group.every((f) => _picked.contains(f.key));
        final guesses = group.where((f) => f.guess).length;
        items.add(
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('${TidyFix.titles[type]} (${group.length})', style: theme.textTheme.titleMedium),
            subtitle: type == TidyFix.renameType
                ? const Text('Word order can matter (egg fried rice, fried egg rice): tick the ones that are the same food')
                : guesses == 0
                ? null
                : Text(guesses == group.length ? 'The AI’s guesses: tick the ones you agree with' : '$guesses are the AI’s guesses, not ticked'),
            trailing: TextButton(
              onPressed: busy ? null : () => setState(() => all ? _picked.removeAll(group.map((f) => f.key)) : _picked.addAll(group.map((f) => f.key))),
              child: Text(all ? 'Untick all' : 'Yes to all'),
            ),
          ),
        );
        _paged(
          type,
          group,
          items,
          build: (page) => [
            for (final f in page)
              CheckboxListTile(
                dense: true,
                value: _picked.contains(f.key),
                onChanged: busy ? null : (on) => setState(() => on! ? _picked.add(f.key) : _picked.remove(f.key)),
                title: Text(f.label),
                subtitle: Text([if (f.date != null) date.format(f.date!), if (f.guess) 'AI’s guess'].join(' · ')).ifNotEmpty,
                secondary: f.type == TidyFix.placeType
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(icon: const Icon(Icons.edit_outlined), tooltip: 'Add what you had', onPressed: busy ? null : () => _openFix(f)),
                          IconButton(icon: const Icon(Icons.close), tooltip: 'Not this one', onPressed: () => _dismiss(f.key)),
                        ],
                      )
                    : IconButton(icon: const Icon(Icons.close), tooltip: 'Not this one', onPressed: () => _dismiss(f.key)),
              ),
          ],
        );
      }
      if (report.flags.isNotEmpty) {
        items.add(ListTile(title: Text('Worth a look (${report.flags.length})', style: theme.textTheme.titleMedium)));
        _paged(
          'flags',
          report.flags,
          items,
          build: (page) => [
            for (final f in page)
              ListTile(
                dense: true,
                title: Text(f.name),
                subtitle: Text('${date.format(f.date)} · ${f.reason}'),
                onTap: () => _open(f),
                trailing: IconButton(icon: const Icon(Icons.close), tooltip: 'Fine as it is', onPressed: () => _dismiss(f.key)),
              ),
          ],
        );
      }
    }
    final picked = report == null ? 0 : report.fixes.where((f) => _picked.contains(f.key)).length;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title ?? 'Tidy up'),
        actions: [
          PopupMenuButton<void>(
            enabled: !busy,
            itemBuilder: (_) => [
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
        padding: const EdgeInsets.fromLTRB(AppTheme.spacePulse3, AppTheme.spacePulse3, AppTheme.spacePulse3, 96),
        itemCount: rows.length + items.length,
        itemBuilder: (context, i) => i < rows.length ? rows[i] : items[i - rows.length],
      ),
      floatingActionButton: picked == 0 ? null : FloatingActionButton.extended(onPressed: busy ? null : _apply, icon: const Icon(Icons.check), label: Text('Apply $picked')),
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

extension on Text {
  /// Null for empty text, so a tile leaves the line out.
  Text? get ifNotEmpty => (data ?? '').isEmpty ? null : this;
}
