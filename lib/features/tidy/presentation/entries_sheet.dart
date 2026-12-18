import 'package:forui/forui.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/ui/ui.dart';
import '../../meals/data/models/meal_entry.dart';
import '../../meals/presentation/screens/add_meal_screen.dart';
import '../../today/presentation/today_screen.dart';

/// The entries behind a suggestion, newest first: tap one to open its day,
/// or the pencil to change the entry itself.
class TidyEntriesSheet extends StatelessWidget {
  const TidyEntriesSheet({super.key, required this.title, required this.entries});

  final String title;
  final List<MealEntry> entries;

  static final _date = DateFormat('EEE d MMM y');

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final n = entries.length;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text(title, style: uiText(17, FontWeight.w700, c.foreground)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                n == 0 ? 'No entries left with this name.' : '${n == 1 ? '1 entry' : '$n entries'}. Tap one to open its day, or the pencil to change the entry itself.',
                style: uiText(13, FontWeight.w400, c.mutedForeground),
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final m in entries)
                    ListTile(
                      title: Text(_date.format(m.date), style: uiText(14, FontWeight.w500, c.foreground)),
                      subtitle: Text(
                        [m.name, if (m.timeKnown) DateFormat.Hm().format(m.time)].join(' · '),
                        style: uiText(13, FontWeight.w400, c.mutedForeground),
                      ),
                      onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => TodayScreen(day: m.date))),
                      trailing: IconButton(
                        icon: const Icon(Icons.edit_outlined),
                        tooltip: 'Change this entry',
                        onPressed: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => AddMealScreen(entry: m))),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
