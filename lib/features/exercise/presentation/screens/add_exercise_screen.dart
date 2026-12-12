import 'package:forui/forui.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../garden/presentation/garden_style.dart';
import '../../../../shared/widgets/forms/time_wheel.dart';
import '../../../../shared/widgets/ui/ui.dart';

import '../../../../shared/utils/name_case.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/models/exercise_entry.dart';
import '../../data/models/exercise_item.dart';
import '../../domain/exercise_matcher.dart';
import '../../../../shared/services/database/database_provider.dart';
import '../../../../shared/services/database/repositories/catalog_repository.dart';
import '../../../../shared/widgets/name_suggestions.dart';
import '../../../../shared/widgets/forms/effort_slider.dart';
import '../../data/providers/exercise_providers.dart';
import '../../../../shared/utils/date_utils.dart';
import '../../../../shared/widgets/dialogs/delete_confirmation_dialog.dart';

/// A typed time: "29:40" (min:sec), "1:05:30" (h:mm:ss) or "30" (minutes).
/// Null when empty or not a time.
Duration? parseClock(String text) {
  final parts = text.trim().split(RegExp(r'[:.]'));
  if (parts.length == 1 && parts.first.isEmpty) return null;
  final n = [for (final p in parts) int.tryParse(p)];
  if (n.contains(null) || n.length > 3) return null;
  return switch (n) {
    [final m] => Duration(minutes: m!),
    [final m, final sec] => Duration(minutes: m!, seconds: sec!),
    [final h, final m, final sec] => Duration(hours: h!, minutes: m!, seconds: sec!),
    _ => null,
  };
}

/// [d] as "29:40", or "1:05:30" past an hour.
String clockText(Duration d) {
  String two(int v) => v.toString().padLeft(2, '0');
  final h = d.inHours, m = d.inMinutes % 60, sec = d.inSeconds % 60;
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '${d.inMinutes}:${two(sec)}';
}

class AddExerciseScreen extends ConsumerStatefulWidget {
  final ExerciseEntry? entry; // For editing existing entries
  final DateTime? date; // Day to log a new exercise on (defaults to today)

  const AddExerciseScreen({super.key, this.entry, this.date});

  @override
  ConsumerState<AddExerciseScreen> createState() => _AddExerciseScreenState();
}

class _AddExerciseScreenState extends ConsumerState<AddExerciseScreen> {
  ExerciseType _selectedType = ExerciseType.run;
  RunType _selectedRunType = RunType.flat;
  EquipmentType _selectedEquipmentType = EquipmentType.dumbbell;

  /// How hard it felt (Borg CR10), or null when not said.
  int? _rpe;

  /// Whether [_rpe] was copied from the last time this exercise was logged
  /// and hasn't been touched since.
  bool _rpeFromLast = false;

  // Run controllers
  final TextEditingController _distanceController = TextEditingController();

  /// A run's time, a pace, an interval and its rest, each typed as "29:40".
  final TextEditingController _durationController = TextEditingController();
  final TextEditingController _paceController = TextEditingController();
  final TextEditingController _intervalCountController = TextEditingController();
  final TextEditingController _intervalTimeController = TextEditingController();
  final TextEditingController _restTimeController = TextEditingController();

  /// A sport's minutes.
  final TextEditingController _sportMinutesController = TextEditingController();

  /// The day, changeable; and a time only if one is given.
  late DateTime _date = dayOf(widget.entry?.date ?? widget.date ?? DateTime.now());
  TimeOfDay? _pickedTime;
  late bool _hasTime = widget.entry?.timeKnown ?? false;

  // Weight lifting controllers
  final TextEditingController _exerciseNameController = TextEditingController();
  final TextEditingController _repsController = TextEditingController();
  final TextEditingController _weightController = TextEditingController();
  final TextEditingController _setsController = TextEditingController();

  final TextEditingController _notesController = TextEditingController();
  final FocusNode _nameFocus = FocusNode();

  /// The user's exercises, for suggestions; empty until loaded.
  ExerciseMatcher _matcher = ExerciseMatcher(const []);
  List<ExerciseChoice> _usual = const [];

  @override
  void initState() {
    super.initState();
    final entry = widget.entry;
    if (entry != null) {
      _exerciseNameController.text = entry.exerciseName ?? '';
      _fill(entry);
      _notesController.text = entry.notes ?? '';
      _rpe = entry.rpe;
    }
    _exerciseNameController.addListener(() => setState(() {}));
    _loaded = _loadExercises();
  }

  /// Completes once suggestions are loaded; saving waits for it, so a
  /// typed alias is still saved under its exercise's name.
  late final Future<void> _loaded;

  /// Counts picks, so a slow lookup for an earlier pick can't fill the
  /// form after a later one.
  int _pick = 0;

  Future<void> _loadExercises() async {
    try {
      final catalog = CatalogRepository(ref.read(databaseProvider));
      final exercises = await catalog.exercisesWithUses();
      final day = dayOf(widget.date ?? DateTime.now());
      final usual = widget.entry == null ? await catalog.usualExercises(day) : const <ExerciseChoice>[];
      if (mounted) {
        setState(() {
          _matcher = ExerciseMatcher(exercises);
          _usual = usual;
        });
      }
    } catch (e) {
      debugPrint('Loading exercises for suggestions failed: $e');
    }
  }

  bool get _amountsEmpty =>
      [_distanceController, _durationController, _sportMinutesController, _intervalCountController, _repsController, _weightController, _setsController].every((c) => c.text.trim().isEmpty);

  /// Sets the type and amounts from [e] (not its name or notes).
  void _fill(ExerciseEntry e) {
    _selectedType = e.type;
    _selectedRunType = e.runType ?? RunType.flat;
    _selectedEquipmentType = e.equipmentType ?? EquipmentType.dumbbell;
    String text(num? v) => v?.toString() ?? '';
    String clock(Duration? d) => d == null || d == Duration.zero ? '' : clockText(d);
    _distanceController.text = text(e.distance);
    _durationController.text = e.type == ExerciseType.sport ? '' : clock(e.duration);
    _sportMinutesController.text = e.type == ExerciseType.sport && e.duration != null ? '${e.duration!.inMinutes}' : '';
    _paceController.text = clock(e.pace);
    _intervalTimeController.text = clock(e.intervalTime);
    _restTimeController.text = clock(e.restTime);
    _intervalCountController.text = text(e.intervalCount);
    _repsController.text = text(e.reps);
    _weightController.text = text(e.weight);
    _setsController.text = text(e.sets);
  }

  /// Picks a known exercise: its name, and the type and amounts from the
  /// last time it was logged, so a repeat needs only Save.
  /// Picks a known exercise: its name and, for a new entry with nothing
  /// typed yet, the type and amounts from the last time it was logged, so
  /// a repeat needs only Save. Pace isn't copied: it's hidden under More
  /// and wouldn't match a different run.
  Future<void> _choose(ExerciseItem item) async {
    _nameFocus.unfocus();
    final pick = ++_pick;
    setState(() {
      _exerciseNameController.text = item.name;
      _exerciseNameController.selection = TextSelection.collapsed(offset: item.name.length);
      _selectedType = ExerciseTypeNames.forCategory(item.category);
    });
    if (item.id == null || widget.entry != null || !_amountsEmpty) return;
    final last = await CatalogRepository(ref.read(databaseProvider)).lastExercise(item.id!);
    if (last == null || !mounted || pick != _pick || !_amountsEmpty) return;
    setState(() {
      _fill(last);
      _paceController.clear();
      if (_rpe == null && last.rpe != null) {
        _rpe = last.rpe;
        _rpeFromLast = true;
      }
    });
  }

  @override
  void dispose() {
    _distanceController.dispose();
    _durationController.dispose();
    _paceController.dispose();
    _intervalCountController.dispose();
    _intervalTimeController.dispose();
    _restTimeController.dispose();
    _sportMinutesController.dispose();
    _exerciseNameController.dispose();
    _repsController.dispose();
    _weightController.dispose();
    _setsController.dispose();
    _notesController.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final (typeLabel, hint) = switch (_selectedType) {
      ExerciseType.run => ('Run', 'Run (optional)'),
      ExerciseType.weightLifting => ('Weights', 'Bench Press'),
      ExerciseType.sport => ('Sport', 'Badminton'),
    };
    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        title: Text(widget.entry == null ? 'Add Exercise' : 'Edit Exercise', style: uiText(18, FontWeight.w700, c.foreground)),
        actions: [
          if (widget.entry != null) IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Delete', onPressed: _confirmDelete),
          TextButton(onPressed: _saveExercise, child: const Text('Save')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          _when(context),
          const SizedBox(height: 12),

          // The kind first: it decides everything below.
          Row(
            children: [
              for (final (i, (type, label, icon)) in const [
                (ExerciseType.run, 'Run', Icons.directions_run),
                (ExerciseType.weightLifting, 'Weights', Icons.fitness_center),
                (ExerciseType.sport, 'Sport', Icons.sports_tennis),
              ].indexed) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: _typeTile(context, type, label, icon))],
            ],
          ),
          const SizedBox(height: 12),

          _panel(context, [
            _heading(context, typeLabel),
            Focus(
              onFocusChange: (_) => setState(() {}),
              child: TextField(
                controller: _exerciseNameController,
                focusNode: _nameFocus,
                style: uiText(17, FontWeight.w600, c.foreground),
                decoration: InputDecoration(labelText: 'Exercise Name', hintText: hint),
                textCapitalization: TextCapitalization.sentences,
              ),
            ),
            NameSuggestions<ExerciseItem>(text: _exerciseNameController.text, focused: _nameFocus.hasFocus, matcher: _matcher, usual: _usual, onChoose: _choose),
            const SizedBox(height: 12),
            ...switch (_selectedType) {
              ExerciseType.run => _runFields(context),
              ExerciseType.weightLifting => _weightFields(context),
              ExerciseType.sport => _sportFields(context),
            },
          ]),
          const SizedBox(height: 12),

          _panel(context, [
            _heading(context, 'How hard did it feel?'),
            EffortSlider(
              value: _rpe,
              onChanged: (v) => setState(() {
                _rpe = v;
                _rpeFromLast = false;
              }),
              note: _rpeFromLast ? 'Same as last time. Drag if today was different.' : 'Optional. Easier or harder than moderate changes the day’s effort.',
            ),
          ]),
          const SizedBox(height: 12),

          // Rarely needed, folded away.
          UiPanel(
            padding: EdgeInsets.zero,
            child: Material(
              type: MaterialType.transparency,
              child: ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                title: Text('Notes', style: uiText(15, FontWeight.w700, c.foreground)),
                subtitle: Text(
                  _notesController.text.trim().isEmpty ? 'Add a note' : _notesController.text.trim().split('\n').first,
                  style: uiText(13, FontWeight.w400, c.mutedForeground),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                initiallyExpanded: _notesController.text.isNotEmpty,
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                children: [
                  TextField(
                    controller: _notesController,
                    decoration: const InputDecoration(labelText: 'Notes (Optional)', hintText: 'Add any notes...'),
                    maxLines: 3,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => setState(() {}),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _panel(BuildContext context, List<Widget> children) => UiPanel(
    // Its own Material, for the list tiles' ink.
    child: Material(
      type: MaterialType.transparency,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    ),
  );

  Widget _heading(BuildContext context, String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(text, style: uiText(15, FontWeight.w700, context.theme.colors.foreground)),
  );

  /// One of the three kinds, as a big button with its icon.
  Widget _typeTile(BuildContext context, ExerciseType type, String label, IconData icon) {
    final c = context.theme.colors;
    final selected = _selectedType == type;
    final ink = DayTone.move.ink(context);
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        key: ValueKey('type-${type.name}'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => setState(() {
          // A run's distance isn't a ride's or a swim's.
          if ((_selectedType == ExerciseType.sport) != (type == ExerciseType.sport)) _distanceController.clear();
          _selectedType = type;
          // A known exercise of another kind ("Bench Press" when switching
          // to Run) no longer names this one.
          final known = _matcher.exact(_exerciseNameController.text)?.item;
          if (known != null && ExerciseTypeNames.forCategory(known.category) != _selectedType) {
            _exerciseNameController.clear();
          }
        }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: selected ? DayTone.move.tint(context) : c.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? ink : c.border, width: selected ? 1.5 : 1),
          ),
          child: Column(
            children: [
              Icon(icon, color: selected ? ink : c.mutedForeground),
              const SizedBox(height: 4),
              Text(label, style: uiText(14, selected ? FontWeight.w700 : FontWeight.w500, selected ? ink : c.foreground)),
            ],
          ),
        ),
      ),
    );
  }

  /// The day, and the time if one is given: most aren't timed.
  Widget _when(BuildContext context) {
    final c = context.theme.colors;
    Widget pill(IconData icon, String label, VoidCallback onTap) => InkWell(
      borderRadius: BorderRadius.circular(99),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(color: c.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: DayTone.move.ink(context)),
            const SizedBox(width: 6),
            Text(label, style: uiText(14, FontWeight.w600, c.foreground)),
          ],
        ),
      ),
    );
    final time = _shownTime;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        pill(Icons.calendar_today_outlined, DateFormat('EEE d MMM').format(_date), _pickDay),
        pill(time == null ? Icons.add : Icons.schedule, time == null ? 'Add time' : DateFormat.Hm().format(time), _pickTime),
        if (time != null)
          IconButton(
            tooltip: 'No time',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close, size: 18),
            onPressed: () => setState(() {
              _hasTime = false;
              _pickedTime = null;
            }),
          ),
      ],
    );
  }

  DateTime? get _shownTime {
    if (!_hasTime) return null;
    if (_pickedTime case final t?) return atTimeOfDay(_date, t.hour, t.minute);
    return widget.entry?.timestamp;
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2000), lastDate: dayOf(DateTime.now()));
    if (picked != null && mounted) setState(() => _date = dayOf(picked));
  }

  Future<void> _pickTime() async {
    final picked = await showTimeWheel(context, title: 'When', initial: TimeOfDay.fromDateTime(_shownTime ?? DateTime.now()));
    if (picked != null && mounted) {
      setState(() {
        _pickedTime = picked;
        _hasTime = true;
      });
    }
  }

  /// A whole number with − and + either side.
  Widget _stepper(TextEditingController controller, String label, {String hint = ''}) {
    final value = int.tryParse(controller.text.trim()) ?? 0;
    void step(int by) => setState(() => controller.text = '${(value + by).clamp(1, 999)}');
    return Row(
      children: [
        IconButton(tooltip: 'Fewer $label', visualDensity: VisualDensity.compact, onPressed: value > 1 ? () => step(-1) : null, icon: const Icon(Icons.remove)),
        Expanded(
          child: TextField(
            controller: controller,
            textAlign: TextAlign.center,
            decoration: InputDecoration(labelText: label, hintText: hint, contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14)),
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
          ),
        ),
        IconButton(tooltip: 'More $label', visualDensity: VisualDensity.compact, onPressed: () => step(1), icon: const Icon(Icons.add)),
      ],
    );
  }

  Widget _clockField(TextEditingController controller, String label, {String hint = '30:00', String? helper}) => TextField(
    controller: controller,
    decoration: InputDecoration(labelText: label, hintText: hint, helperText: helper, helperMaxLines: 2),
    keyboardType: TextInputType.datetime,
    onChanged: (_) => setState(() {}),
  );

  List<Widget> _runFields(BuildContext context) {
    const gap = SizedBox(width: 12);
    if (_selectedRunType == RunType.interval) {
      return [
        _runTypePicker(),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _distanceController,
                decoration: const InputDecoration(labelText: 'Distance per interval (km)', hintText: '0.4'),
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
              ),
            ),
            gap,
            Expanded(
              child: TextField(
                controller: _intervalCountController,
                decoration: const InputDecoration(labelText: 'Number of intervals', hintText: '8'),
                keyboardType: TextInputType.number,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(child: _clockField(_intervalTimeController, 'Time per interval', hint: '2:00')),
            gap,
            Expanded(child: _clockField(_restTimeController, 'Rest time', hint: '1:30')),
          ],
        ),
      ];
    }
    final worked = _workedPace;
    return [
      _runTypePicker(),
      const SizedBox(height: 12),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: TextField(
              controller: _distanceController,
              decoration: const InputDecoration(labelText: 'Distance (km)', hintText: '5.0'),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
            ),
          ),
          gap,
          Expanded(
            child: _clockField(_durationController, 'Time', hint: '29:40', helper: 'min:sec, or h:mm:ss'),
          ),
        ],
      ),
      const SizedBox(height: 12),
      _clockField(
        _paceController,
        'Pace per km (optional)',
        hint: worked == null ? '5:30' : clockText(worked),
        helper: worked == null || _paceController.text.trim().isNotEmpty ? null : 'Worked out: ${clockText(worked)} /km. Type to change it.',
      ),
    ];
  }

  /// Distance over time, when both are given.
  Duration? get _workedPace {
    final km = double.tryParse(_distanceController.text.trim());
    final time = parseClock(_durationController.text);
    if (km == null || km <= 0 || time == null || time == Duration.zero) return null;
    return Duration(seconds: (time.inSeconds / km).round());
  }

  Widget _runTypePicker() => SegmentedButton<RunType>(
    showSelectedIcon: false,
    segments: const [
      ButtonSegment(value: RunType.flat, label: Text('Flat Run')),
      ButtonSegment(value: RunType.interval, label: Text('Intervals')),
    ],
    selected: {_selectedRunType},
    onSelectionChanged: (s) => setState(() => _selectedRunType = s.first),
  );

  List<Widget> _weightFields(BuildContext context) {
    final c = context.theme.colors;
    final ink = DayTone.move.ink(context);
    return [
      Text('Equipment', style: uiText(13, FontWeight.w600, c.mutedForeground)),
      const SizedBox(height: 6),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final type in EquipmentType.values)
            ChoiceChip(
              label: Text(type.displayName),
              selected: _selectedEquipmentType == type,
              showCheckmark: false,
              selectedColor: DayTone.move.tint(context),
              labelStyle: uiText(14, _selectedEquipmentType == type ? FontWeight.w700 : FontWeight.w500, _selectedEquipmentType == type ? ink : c.foreground),
              onSelected: (_) => setState(() => _selectedEquipmentType = type),
            ),
        ],
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(child: _stepper(_setsController, 'Sets', hint: '3')),
          const SizedBox(width: 8),
          Expanded(child: _stepper(_repsController, 'Reps', hint: '10')),
        ],
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _weightController,
        decoration: InputDecoration(labelText: _selectedEquipmentType.weightLabel, hintText: _selectedEquipmentType == EquipmentType.bodyweight ? 'Optional' : '20', suffixText: 'kg'),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
      ),
    ];
  }

  /// How long the game lasted, in minutes, with the usual lengths a tap
  /// away; and a distance for a ride or a swim.
  List<Widget> _sportFields(BuildContext context) {
    final minutes = int.tryParse(_sportMinutesController.text.trim());
    return [
      TextField(
        controller: _sportMinutesController,
        decoration: const InputDecoration(labelText: 'How long', hintText: '60', suffixText: 'min'),
        keyboardType: TextInputType.number,
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final m in const [30, 60, 90, 120])
            ChoiceChip(
              label: Text(m < 60 || m % 60 != 0 ? '$m min' : '${m ~/ 60} h'),
              selected: minutes == m,
              showCheckmark: false,
              selectedColor: DayTone.move.tint(context),
              onSelected: (_) => setState(() => _sportMinutesController.text = '$m'),
            ),
        ],
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _distanceController,
        decoration: const InputDecoration(labelText: 'Distance (optional)', hintText: 'A ride or a swim', suffixText: 'km'),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
      ),
    ];
  }

  Future<void> _saveExercise() async {
    await _loaded;
    try {
      // Its day as set here; its time as picked, else its own (on the new
      // day if moved), else now, kept only for ordering when untimed.
      final now = DateTime.now();
      final date = _date;
      final kept = widget.entry?.timestamp;
      final timestamp = switch (_pickedTime) {
        final t? => atTimeOfDay(date, t.hour, t.minute),
        null when kept != null => atTimeOfDay(date, kept.hour, kept.minute),
        null => atTimeOfDay(date, now.hour, now.minute),
      };

      ExerciseEntry entry;

      if (_selectedType == ExerciseType.run) {
        if (_selectedRunType == RunType.flat) {
          // Flat run
          final distance = double.tryParse(_distanceController.text);
          final duration = parseClock(_durationController.text);
          final pace = parseClock(_paceController.text);
          if (_durationController.text.trim().isNotEmpty && duration == null) {
            _showError('Type the time as min:sec, like 29:40');
            return;
          }

          if (distance == null || distance <= 0) {
            _showError('Please enter a valid distance');
            return;
          }

          entry = ExerciseEntry(
            id: widget.entry?.id,
            date: date,
            timestamp: timestamp,
            type: ExerciseType.run,
            runType: RunType.flat,
            distance: distance,
            duration: duration ?? Duration.zero,
            pace: pace == null || pace == Duration.zero ? null : pace,
            exerciseName: _typedName,
            notes: _notesController.text.isEmpty ? null : _notesController.text,
          );
        } else {
          // Interval run
          final distance = double.tryParse(_distanceController.text);
          final intervalCount = int.tryParse(_intervalCountController.text);

          if (distance == null || distance <= 0) {
            _showError('Please enter a valid distance per interval');
            return;
          }
          if (intervalCount == null || intervalCount <= 0) {
            _showError('Please enter a valid number of intervals');
            return;
          }

          entry = ExerciseEntry(
            id: widget.entry?.id,
            date: date,
            timestamp: timestamp,
            type: ExerciseType.run,
            runType: RunType.interval,
            distance: distance,
            intervalTime: parseClock(_intervalTimeController.text) ?? Duration.zero,
            restTime: parseClock(_restTimeController.text) ?? Duration.zero,
            intervalCount: intervalCount,
            exerciseName: _typedName,
            notes: _notesController.text.isEmpty ? null : _notesController.text,
          );
        }
      } else if (_selectedType == ExerciseType.sport) {
        final name = _typedName;
        final minutes = int.tryParse(_sportMinutesController.text.trim());
        final distanceText = _distanceController.text.trim();
        final distance = distanceText.isEmpty ? null : double.tryParse(distanceText);
        if (distanceText.isNotEmpty && (distance == null || distance <= 0)) {
          _showError('Please enter a valid distance');
          return;
        }
        if (name == null) {
          _showError('Please enter the sport');
          return;
        }
        if (minutes == null || minutes <= 0) {
          _showError('Please enter how many minutes');
          return;
        }
        entry = ExerciseEntry(
          id: widget.entry?.id,
          date: date,
          timestamp: timestamp,
          type: ExerciseType.sport,
          exerciseName: name,
          duration: Duration(minutes: minutes),
          distance: distance,
          notes: _notesController.text.isEmpty ? null : _notesController.text,
        );
      } else {
        // Weight lifting
        final exerciseName = _typedName ?? '';
        final reps = int.tryParse(_repsController.text);
        final weightText = _weightController.text.trim();
        final weight = weightText.isEmpty ? null : double.tryParse(weightText);
        // Bodyweight sets (push-ups, sit-ups, planks) need no added weight.
        final weightRequired = _selectedEquipmentType != EquipmentType.bodyweight;
        final sets = int.tryParse(_setsController.text);

        if (exerciseName.isEmpty) {
          _showError('Please enter an exercise name');
          return;
        }
        if (reps == null || reps <= 0) {
          _showError('Please enter valid reps');
          return;
        }
        if (weightText.isNotEmpty && (weight == null || weight < 0)) {
          _showError('Please enter valid weight');
          return;
        }
        if (weightRequired && (weight == null || weight <= 0)) {
          _showError('Please enter valid weight');
          return;
        }
        if (sets == null || sets <= 0) {
          _showError('Please enter valid sets');
          return;
        }

        entry = ExerciseEntry(
          id: widget.entry?.id,
          date: date,
          timestamp: timestamp,
          type: ExerciseType.weightLifting,
          exerciseName: exerciseName,
          equipmentType: _selectedEquipmentType,
          reps: reps,
          weight: weight,
          sets: sets,
          notes: _notesController.text.isEmpty ? null : _notesController.text,
        );
      }

      // Link to the catalog (adding new exercises to it); a run with no
      // name is just "Run". An edit that keeps the name and type keeps its
      // link (imports can link a name to a differently named item), and
      // keeps the imported line.
      final db = ref.read(databaseProvider);
      // Names are kept in one style, however they were typed.
      if (entry.exerciseName case final typed?) entry = entry.copyWith(exerciseName: tidyName(typed));
      final old = widget.entry;
      final unchanged = old != null && old.type == entry.type && (old.exerciseName ?? '').toLowerCase() == (entry.exerciseName ?? '').toLowerCase();
      final itemName = entry.exerciseName ?? (entry.type == ExerciseType.run ? 'Run' : null);
      final itemId = unchanged && old.exerciseItemId != null
          ? old.exerciseItemId
          : itemName == null
          ? null
          : await CatalogRepository(db).saveExercise(ExerciseItem(name: itemName, category: entry.type.category));
      entry = entry.copyWith(exerciseItemId: itemId, rawText: widget.entry?.rawText);
      entry = ExerciseEntry.fromMap({...entry.toMap(), 'rpe': _rpe, 'time_known': _hasTime ? 1 : 0}); // copyWith can't clear it

      if (widget.entry == null) {
        await db.createExerciseEntry(entry);
      } else {
        await db.updateExerciseEntry(entry);
      }

      // Refresh exercise data
      ref.invalidate(exerciseEntriesProvider(date));
      if (widget.entry != null) {
        ref.invalidate(exerciseEntriesProvider(dayOf(widget.entry!.date)));
      }

      if (mounted) {
        final messenger = ScaffoldMessenger.of(context);
        Navigator.pop(context);
        messenger.showSnackBar(SnackBar(content: Text(widget.entry == null ? 'Exercise added!' : 'Exercise updated!')));
      }
    } catch (e) {
      _showError('Error saving exercise: $e');
    }
  }

  /// The typed name as the catalog spells it (an alias becomes its
  /// exercise's name), or null when nothing is typed.
  String? get _typedName {
    final typed = _exerciseNameController.text.trim();
    if (typed.isEmpty) return null;
    return _matcher.exact(typed)?.item.name ?? typed;
  }

  void _showError(String message) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message), backgroundColor: Theme.of(context).colorScheme.onSurface));
    }
  }

  Future<void> _confirmDelete() async {
    // Read before awaiting: ref can't be used once the screen is gone.
    final container = ProviderScope.containerOf(context, listen: false);
    final confirmed = await showDeleteConfirmationDialog(context: context, title: 'Delete Exercise', message: 'Are you sure you want to delete this exercise entry?');
    if (!confirmed || widget.entry?.id == null) return;

    await container.read(databaseProvider).deleteExerciseEntry(widget.entry!.id!);
    container.invalidate(exerciseEntriesProvider(dayOf(widget.entry!.date)));
    if (!mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    messenger.showSnackBar(const SnackBar(content: Text('Exercise deleted'), duration: Duration(seconds: 2)));
  }
}
