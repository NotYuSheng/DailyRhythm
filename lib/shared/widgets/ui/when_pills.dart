import 'package:forui/forui.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../utils/date_utils.dart';
import '../forms/time_wheel.dart';
import 'ui.dart';

/// When something happened: its day, and its time if it has one. Tap the
/// day to change it; "Add time" to give one, × to take it off. Without
/// [onTime] there is no time to give.
class WhenPills extends StatelessWidget {
  const WhenPills({super.key, required this.day, required this.onDay, required this.color, this.time, this.onTime, this.timeTitle = 'When'});

  final DateTime day;
  final ValueChanged<DateTime> onDay;

  /// The time of day, or null for none.
  final TimeOfDay? time;

  /// Called with the picked time, or null when it's taken off.
  final ValueChanged<TimeOfDay?>? onTime;

  /// The icons' colour: the kind of entry's.
  final Color color;
  final String timeTitle;

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    Widget pill(IconData icon, String label, VoidCallback onTap) => InkWell(
          borderRadius: BorderRadius.circular(99),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: c.card, borderRadius: BorderRadius.circular(99), border: Border.all(color: c.border)),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(width: 6),
              Text(label, style: uiText(14, FontWeight.w600, c.foreground)),
            ]),
          ),
        );
    final t = time;
    final setTime = onTime;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        pill(Icons.calendar_today_outlined, DateFormat('EEE d MMM').format(day), () async {
          final picked = await showDatePicker(context: context, initialDate: day, firstDate: DateTime(2000), lastDate: dayOf(DateTime.now()));
          if (picked != null) onDay(dayOf(picked));
        }),
        if (setTime != null) ...[
          pill(t == null ? Icons.add : Icons.schedule, t == null ? 'Add time' : '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}', () async {
            final picked = await showTimeWheel(context, title: timeTitle, initial: t ?? TimeOfDay.now());
            if (picked != null) setTime(picked);
          }),
          if (t != null)
            IconButton(tooltip: 'No time', visualDensity: VisualDensity.compact, icon: const Icon(Icons.close, size: 18), onPressed: () => setTime(null)),
        ],
      ],
    );
  }
}

/// A card of the redesign with its own Material, so list tiles and chips
/// inside it show their ink.
class UiCard extends StatelessWidget {
  const UiCard({super.key, required this.children, this.title});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => UiPanel(
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (title case final t?)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(t, style: uiText(15, FontWeight.w700, context.theme.colors.foreground)),
                ),
              ...children,
            ],
          ),
        ),
      );
}

/// A choice chip in an entry kind's colour.
class UiChoice extends StatelessWidget {
  const UiChoice({super.key, required this.label, required this.selected, required this.onSelected, required this.tint, required this.ink, this.avatar});

  final String label;
  final bool selected;
  final ValueChanged<bool> onSelected;
  final Color tint, ink;
  final Widget? avatar;

  @override
  Widget build(BuildContext context) => ChoiceChip(
        label: Text(label),
        avatar: avatar,
        selected: selected,
        showCheckmark: false,
        selectedColor: tint,
        labelStyle: uiText(14, selected ? FontWeight.w700 : FontWeight.w500, selected ? ink : context.theme.colors.foreground),
        onSelected: onSelected,
      );
}
