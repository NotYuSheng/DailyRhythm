import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'package:forui/forui.dart';

import '../../garden/presentation/garden_style.dart';
import '../../../shared/widgets/ui/ui.dart';
import '../../../shared/widgets/ui/when_pills.dart';
import '../../../shared/models/spending_entry.dart';
import '../../../shared/services/database/database_provider.dart';
import '../../../shared/services/database/repositories/spending_repository.dart';
import '../../../shared/utils/date_utils.dart';
import '../../../shared/widgets/dialogs/delete_confirmation_dialog.dart';
import '../data/spending_providers.dart';

/// Logs or edits a cab ride: which app or company, the fare, when, and why
/// a cab rather than something cheaper.
class AddCabScreen extends ConsumerStatefulWidget {
  const AddCabScreen({super.key, this.entry, this.date});

  final SpendingEntry? entry;

  /// Day to log a new ride on (defaults to today).
  final DateTime? date;

  @override
  ConsumerState<AddCabScreen> createState() => _AddCabScreenState();
}

class _AddCabScreenState extends ConsumerState<AddCabScreen> {
  late String _app = widget.entry?.label ?? SpendingEntry.cabApps.first;
  late final _otherApp = TextEditingController(text: SpendingEntry.cabApps.contains(_app) ? '' : _app);
  late final _fare = TextEditingController(text: _format(widget.entry?.amount));
  late final _notes = TextEditingController(text: widget.entry?.notes ?? '');
  late final Set<String> _reasons = {...?widget.entry?.reasons};
  late DateTime _day = dayOf(widget.entry?.date ?? widget.date ?? DateTime.now());

  /// Its time, if it has one: optional.
  late TimeOfDay? _time = switch (widget.entry?.time) {
    final t? => TimeOfDay.fromDateTime(t),
    null => null,
  };
  bool _saving = false;

  bool get _other => !SpendingEntry.cabApps.contains(_app);

  static String _format(double? v) => v == null ? '' : (v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(2));

  @override
  void dispose() {
    _otherApp.dispose();
    _fare.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final messenger = ScaffoldMessenger.of(context);
    final app = _other ? _otherApp.text.trim() : _app;
    final fare = double.tryParse(_fare.text.trim().replaceAll(r'$', ''));
    if (app.isEmpty) {
      messenger.showSnackBar(const SnackBar(content: Text('Which app or company?')));
      return;
    }
    if (fare == null || fare < 0) {
      messenger.showSnackBar(const SnackBar(content: Text('Please enter the fare')));
      return;
    }
    final day = _day;
    final old = widget.entry;
    // Read before awaiting: the screen may be gone by the time it's saved.
    final container = ProviderScope.containerOf(context, listen: false);
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    await SpendingRepository(container.read(databaseProvider)).save(SpendingEntry(
      id: old?.id,
      date: day,
      time: switch (_time) {
        final t? => atTimeOfDay(day, t.hour, t.minute),
        null => null,
      },
      label: app,
      amount: fare,
      currency: old?.currency ?? 'SGD',
      category: SpendingEntry.cab,
      notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      rawText: old?.rawText,
      reasons: [for (final r in SpendingEntry.cabReasons.keys) if (_reasons.contains(r)) r],
    ));
    container.invalidate(spendingProvider(day));
    if (old != null) container.invalidate(spendingProvider(dayOf(old.date)));
    if (mounted) navigator.pop();
  }

  Future<void> _delete() async {
    final container = ProviderScope.containerOf(context, listen: false);
    final confirmed = await showDeleteConfirmationDialog(context: context, title: 'Delete this ride', message: 'Delete this ${widget.entry!.label} ride?');
    if (!confirmed) return;
    await SpendingRepository(container.read(databaseProvider)).delete(widget.entry!.id!);
    container.invalidate(spendingProvider(dayOf(widget.entry!.date)));
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final ink = DayTone.ride.ink(context);
    final tint = DayTone.ride.tint(context);
    return Scaffold(
      backgroundColor: c.background,
      appBar: AppBar(
        backgroundColor: c.background,
        title: Text(widget.entry == null ? 'Cab ride' : 'Edit cab ride', style: uiText(18, FontWeight.w700, c.foreground)),
        actions: [
          if (widget.entry?.id != null) IconButton(icon: const Icon(Icons.delete_outline), tooltip: 'Delete', onPressed: _delete),
          TextButton(onPressed: _saving ? null : _save, child: const Text('Save')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          WhenPills(day: _day, onDay: (d) => setState(() => _day = d), time: _time, onTime: (t) => setState(() => _time = t), color: ink),
          const SizedBox(height: 12),
          UiCard(title: 'With', children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final a in SpendingEntry.cabApps) UiChoice(label: a, selected: _app == a, onSelected: (_) => setState(() => _app = a), tint: tint, ink: ink),
                UiChoice(label: 'Other', selected: _other, onSelected: (_) => setState(() => _app = _otherApp.text), tint: tint, ink: ink),
              ],
            ),
            if (_other) ...[
              const SizedBox(height: 8),
              TextField(
                controller: _otherApp,
                autofocus: widget.entry == null,
                textCapitalization: TextCapitalization.words,
                onChanged: (v) => setState(() => _app = v),
                decoration: const InputDecoration(labelText: 'App or company'),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _fare,
              autofocus: widget.entry == null && !_other,
              style: uiText(17, FontWeight.w600, c.foreground),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Fare', prefixText: r'$ '),
            ),
          ]),
          const SizedBox(height: 12),
          UiCard(title: 'Why a cab?', children: [
            Text('Optional. Tick any; it shows later what cabs are for.', style: uiText(13, FontWeight.w400, c.mutedForeground)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final MapEntry(key: k, value: label) in SpendingEntry.cabReasons.entries)
                  UiChoice(
                    label: label,
                    selected: _reasons.contains(k),
                    onSelected: (on) => setState(() => on ? _reasons.add(k) : _reasons.remove(k)),
                    tint: tint,
                    ink: ink,
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _notes,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Note (optional)', hintText: 'Home from the airport'),
            ),
          ]),
          const SizedBox(height: 8),
          Text('Cabs count as spending, apart from food.', style: uiText(13, FontWeight.w400, c.mutedForeground)),
        ],
      ),
    );
  }
}
