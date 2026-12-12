import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/palette.dart';
import '../../../shared/models/day_checkin.dart';
import '../../../shared/widgets/ui/ui.dart';

/// How the day went: a mood face, then energy, stress and focus against a
/// usual day. Tapping the chosen one again takes it off (null).
class CheckinCard extends StatelessWidget {
  const CheckinCard({
    super.key,
    required this.checkin,
    required this.mood,
    required this.isToday,
    required this.onMood,
    required this.onEnergy,
    required this.onStress,
    required this.onFocus,
  });

  final DayCheckin? checkin;
  final int? mood;
  final bool isToday;
  final ValueChanged<int?> onMood;
  final ValueChanged<int?> onEnergy;
  final ValueChanged<int?> onStress;
  final ValueChanged<int?> onFocus;

  static const moods = [
    (1, 'Awful', FLucideIcons.frown),
    (2, 'Bad', FLucideIcons.annoyed),
    (3, 'Meh', FLucideIcons.meh),
    (4, 'Good', FLucideIcons.smile),
    (5, 'Great', FLucideIcons.laugh),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    return UiPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(isToday ? 'How’s today going?' : 'How did the day go?', style: uiText(17, FontWeight.w700, c.foreground)),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              for (final (level, word, icon) in moods)
                Expanded(child: _MoodFace(word: word, icon: icon, selected: mood == level, onTap: () => onMood(mood == level ? null : level))),
            ],
          ),
          const SizedBox(height: 16),
          Divider(height: 1, color: c.border),
          const SizedBox(height: 14),
          Text('Compared with a usual day', style: uiText(15, FontWeight.w600, c.foreground)),
          const SizedBox(height: 8),
          _RelativeRow(label: 'Energy', value: checkin?.energy, onChanged: onEnergy),
          _RelativeRow(label: 'Stress', value: checkin?.stress, onChanged: onStress),
          _RelativeRow(label: 'Focus', value: checkin?.focus, onChanged: onFocus),
          ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(left: _RelativeRow.labelWidth, top: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [for (final w in ['Lower', 'Usual', 'Higher']) Text(w, style: uiText(12, FontWeight.w500, c.mutedForeground))],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MoodFace extends StatelessWidget {
  const _MoodFace({required this.word, required this.icon, required this.selected, required this.onTap});

  final String word;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final accentText = PaletteScope.of(context).accentText(c.brightness);
    return Semantics(
      button: true,
      selected: selected,
      label: 'Mood ${word.toLowerCase()}',
      hint: selected ? 'Tap again to clear' : null,
      excludeSemantics: true,
      child: InkResponse(
        onTap: onTap,
        radius: 32,
        child: Column(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: selected ? c.primary : c.secondary,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Icon(icon, size: 26, color: selected ? c.primaryForeground : c.mutedForeground),
            ),
            const SizedBox(height: 6),
            Text(
              word,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: uiText(12, selected ? FontWeight.w700 : FontWeight.w500, selected ? accentText : c.mutedForeground),
            ),
          ],
        ),
      ),
    );
  }
}

/// Five steps from much lower to much higher than usual, with the chosen
/// one's words under the label.
class _RelativeRow extends StatelessWidget {
  const _RelativeRow({required this.label, required this.value, required this.onChanged});

  final String label;
  final int? value;
  final ValueChanged<int?> onChanged;

  static const labelWidth = 92.0;
  static const words = {-2: 'Much lower', -1: 'A bit lower', 0: 'Usual', 1: 'A bit higher', 2: 'Much higher'};

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final accentText = PaletteScope.of(context).accentText(c.brightness);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(
            width: labelWidth,
            child: ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: uiText(15, FontWeight.w600, c.foreground)),
                  Text(
                    value == null ? 'Not set' : words[value]!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: uiText(12, FontWeight.w500, value == null ? c.mutedForeground : accentText),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: Container(
              height: 44,
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(color: c.secondary, borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  for (final MapEntry(key: v, value: word) in words.entries)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: value == v,
                        label: '$label ${word.toLowerCase()}',
                        hint: value == v ? 'Tap again to clear' : null,
                        excludeSemantics: true,
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onChanged(value == v ? null : v),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            margin: const EdgeInsets.symmetric(horizontal: 1.5),
                            decoration: BoxDecoration(
                              color: value == v ? c.primary : Colors.transparent,
                              borderRadius: BorderRadius.circular(9),
                            ),
                            child: Center(
                              child: Container(
                                width: v == 0 ? 8 : 6,
                                height: v == 0 ? 8 : 6,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: value == v ? c.primaryForeground : c.mutedForeground.withValues(alpha: .5),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
