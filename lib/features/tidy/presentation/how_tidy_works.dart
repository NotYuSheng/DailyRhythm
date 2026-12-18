import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/widgets/ui/ui.dart';
import '../../../shared/widgets/ui/when_pills.dart';
import '../../garden/presentation/garden_style.dart';

/// What Tidy up does, step by step: open the first time, folded after.
class HowTidyWorks extends StatefulWidget {
  const HowTidyWorks({super.key});

  static const seenKey = 'tidy_how_seen';

  @override
  State<HowTidyWorks> createState() => _HowTidyWorksState();
}

class _HowTidyWorksState extends State<HowTidyWorks> {
  bool? _open;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((prefs) {
      final seen = prefs.getBool(HowTidyWorks.seenKey) ?? false;
      if (!seen) prefs.setBool(HowTidyWorks.seenKey, true);
      if (mounted) setState(() => _open = !seen);
    });
  }

  static const _steps = <(IconData, DayTone, String, String)>[
    (Icons.date_range, DayTone.tag, 'Pick the days', 'A month, three months, all time or your own dates.'),
    (
      Icons.search,
      DayTone.sleep,
      'Check',
      'Rules on this phone find snacks logged as meals, several foods in one name, sides on their own, counts in the name, cab rides and typos. '
          'With Ask my AI too, only food names go to your AI, for kinds and brands.',
    ),
    (Icons.checklist, DayTone.food, 'Review', 'Sure fixes come ticked; guesses, renames and typos wait for your yes. ✕ hides one for good.'),
    (Icons.check_circle_outline, DayTone.move, 'Apply', 'Names first, then kinds, splits and sides, then the rest. A food keeps its calories, price and brand.'),
    (Icons.history, DayTone.learn, 'Next time', 'Hidden ones stay hidden, and the AI isn’t asked again about foods it has answered.'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final open = _open ?? false;
    return UiCard(
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _open = !open),
          child: Row(
            children: [
              UiIconTile(Icons.account_tree_outlined, color: DayTone.tag.ink(context), tint: DayTone.tag.tint(context), size: 32),
              const SizedBox(width: 12),
              Expanded(child: Text('How it works', style: uiText(15, FontWeight.w700, c.foreground))),
              Icon(open ? Icons.expand_less : Icons.expand_more, color: c.mutedForeground),
            ],
          ),
        ),
        if (open) ...[
          const SizedBox(height: 14),
          for (final (i, (icon, tone, title, text)) in _steps.indexed)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // The step's number, joined to the next by a line.
                  SizedBox(
                    width: 32,
                    child: Column(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: tone.tint(context), shape: BoxShape.circle),
                          child: Icon(icon, size: 16, color: tone.ink(context)),
                        ),
                        if (i < _steps.length - 1) Expanded(child: Container(width: 2, margin: const EdgeInsets.symmetric(vertical: 3), color: c.border)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(top: 4, bottom: i < _steps.length - 1 ? 16 : 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${i + 1}. $title', style: uiText(14, FontWeight.w600, c.foreground)),
                          const SizedBox(height: 2),
                          Text(text, style: uiText(13, FontWeight.w400, c.mutedForeground, height: 1.4)),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}
