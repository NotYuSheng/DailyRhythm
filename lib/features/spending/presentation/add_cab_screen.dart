import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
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
  late TimeOfDay _time = switch (widget.entry?.time) {
    final t? => TimeOfDay.fromDateTime(t),
    null => TimeOfDay.now(),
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
    final day = dayOf(widget.entry?.date ?? widget.date ?? DateTime.now());
    final old = widget.entry;
    // Read before awaiting: the screen may be gone by the time it's saved.
    final container = ProviderScope.containerOf(context, listen: false);
    final navigator = Navigator.of(context);
    setState(() => _saving = true);
    await SpendingRepository(container.read(databaseProvider)).save(SpendingEntry(
      id: old?.id,
      date: day,
      time: atTimeOfDay(day, _time.hour, _time.minute),
      label: app,
      amount: fare,
      currency: old?.currency ?? 'SGD',
      category: SpendingEntry.cab,
      notes: _notes.text.trim().isEmpty ? null : _notes.text.trim(),
      rawText: old?.rawText,
      reasons: [for (final r in SpendingEntry.cabReasons.keys) if (_reasons.contains(r)) r],
    ));
    container.invalidate(spendingProvider(day));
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
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.entry == null ? 'Cab ride' : 'Edit cab ride'),
        actions: [
          if (widget.entry?.id != null) IconButton(icon: const Icon(Icons.delete), tooltip: 'Delete', onPressed: _delete),
          TextButton(onPressed: _saving ? null : _save, child: const Text('Save')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(AppTheme.spacePulse3),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppTheme.spacePulse3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('With', style: theme.textTheme.titleSmall),
                  const SizedBox(height: AppTheme.spacePulse2),
                  Wrap(
                    spacing: AppTheme.spacePulse2,
                    runSpacing: AppTheme.spacePulse2,
                    children: [
                      for (final a in SpendingEntry.cabApps)
                        ChoiceChip(label: Text(a), selected: _app == a, onSelected: (_) => setState(() => _app = a)),
                      ChoiceChip(label: const Text('Other'), selected: _other, onSelected: (_) => setState(() => _app = _otherApp.text)),
                    ],
                  ),
                  if (_other) ...[
                    const SizedBox(height: AppTheme.spacePulse2),
                    TextField(
                      controller: _otherApp,
                      autofocus: widget.entry == null,
                      textCapitalization: TextCapitalization.words,
                      onChanged: (v) => setState(() => _app = v),
                      decoration: const InputDecoration(labelText: 'App or company'),
                    ),
                  ],
                  const SizedBox(height: AppTheme.spacePulse3),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _fare,
                          autofocus: widget.entry == null && !_other,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'Fare', prefixText: r'$ '),
                        ),
                      ),
                      const SizedBox(width: AppTheme.spacePulse3),
                      OutlinedButton.icon(
                        onPressed: () async {
                          final picked = await showTimePicker(context: context, initialTime: _time);
                          if (picked != null) setState(() => _time = picked);
                        },
                        icon: const Icon(Icons.schedule),
                        label: Text(_time.format(context)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppTheme.spacePulse3),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(AppTheme.spacePulse3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Why a cab?', style: theme.textTheme.titleSmall),
                  Text('Optional. Tick any; it shows later what cabs are for.', style: theme.textTheme.bodySmall),
                  const SizedBox(height: AppTheme.spacePulse2),
                  Wrap(
                    spacing: AppTheme.spacePulse2,
                    runSpacing: AppTheme.spacePulse2,
                    children: [
                      for (final MapEntry(key: k, value: label) in SpendingEntry.cabReasons.entries)
                        FilterChip(
                          label: Text(label),
                          selected: _reasons.contains(k),
                          onSelected: (on) => setState(() => on ? _reasons.add(k) : _reasons.remove(k)),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppTheme.spacePulse3),
                  TextField(
                    controller: _notes,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(labelText: 'Note (optional)', hintText: 'Home from the airport'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppTheme.spacePulse2),
          Text('Cabs count as spending, apart from food.', style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}
