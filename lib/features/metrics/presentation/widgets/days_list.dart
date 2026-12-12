import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../shared/widgets/ui/ui.dart';
import '../../../garden/presentation/garden_style.dart';
import '../../../today/presentation/today_screen.dart';

/// A row that opens to show the days behind it, newest first; each day
/// opens that day.
class ExpandableDays extends StatefulWidget {
  const ExpandableDays({super.key, required this.header, required this.days});

  /// The row as it shows closed.
  final Widget header;

  final List<DateTime> days;

  @override
  State<ExpandableDays> createState() => _ExpandableDaysState();
}

class _ExpandableDaysState extends State<ExpandableDays> {
  static final _date = DateFormat('EEE d MMM y');
  bool _open = false;

  @override
  Widget build(BuildContext context) {
    final colors = GardenColors.of(context);
    final n = widget.days.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          button: true,
          expanded: _open,
          hint: _open ? 'Hides the days' : 'Shows the $n ${n == 1 ? 'day' : 'days'}',
          child: InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Row(
              children: [
                Expanded(child: widget.header),
                AnimatedRotation(
                  turns: _open ? 0.5 : 0,
                  duration: const Duration(milliseconds: 150),
                  child: Icon(Icons.expand_more, size: 20, color: colors.muted),
                ),
              ],
            ),
          ),
        ),
        if (_open)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final d in widget.days.reversed)
                  ActionChip(
                    label: Text(_date.format(d), style: uiText(12, FontWeight.w500, colors.ink)),
                    visualDensity: VisualDensity.compact,
                    tooltip: 'Open ${_date.format(d)}',
                    onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => TodayScreen(day: d))),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
