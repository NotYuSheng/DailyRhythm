import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../features/exercise/domain/effort.dart';

/// How hard something felt, 1–10 (Borg CR10), as one slider: the word
/// and what it feels like show as you drag, and the colour warms from
/// green to red. Optional: until it's moved it reads "Not said", and
/// Clear takes it back there.
class EffortSlider extends StatelessWidget {
  const EffortSlider({
    super.key,
    required this.value,
    required this.onChanged,
    this.cue = Effort.bodyCue,
    this.note,
  });

  final int? value;
  final ValueChanged<int?> onChanged;

  /// What each level feels like: the body by default, or the mind.
  final String Function(int) cue;

  /// A line under the slider, such as that it was filled from last time.
  final String? note;

  static const _easy = Color(0xFF2F9E5E);
  static const _middle = Color(0xFFE0982F);
  static const _hard = Color(0xFFD7260F);

  /// Green at 1, amber in the middle, red at 10.
  static Color colourOf(int rpe) {
    final t = (rpe - 1) / 9;
    return t < 0.5 ? Color.lerp(_easy, _middle, t * 2)! : Color.lerp(_middle, _hard, (t - 0.5) * 2)!;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rpe = value;
    final colour = rpe == null ? theme.colorScheme.outline : colourOf(rpe);
    final subtle = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: rpe == null
                  ? Text('Not said · tap the bar to rate', style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurfaceVariant))
                  : Text.rich(
                      TextSpan(children: [
                        TextSpan(text: '$rpe ', style: theme.textTheme.titleLarge?.copyWith(color: colour, fontWeight: FontWeight.w800)),
                        TextSpan(text: Effort.word(rpe), style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                        TextSpan(text: '  ${cue(rpe)}', style: subtle),
                      ]),
                    ),
            ),
            if (rpe != null)
              TextButton(
                onPressed: () => onChanged(null),
                child: const Text('Clear'),
              ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            // Unrated: a bare track, no knob sitting on a value.
            activeTrackColor: rpe == null ? colour.withValues(alpha: 0.2) : colour,
            thumbColor: colour,
            thumbShape: rpe == null ? const RoundSliderThumbShape(enabledThumbRadius: 0, elevation: 0, pressedElevation: 0) : null,
            inactiveTrackColor: colour.withValues(alpha: 0.2),
            overlayColor: colour.withValues(alpha: 0.12),
            trackHeight: 6,
            showValueIndicator: ShowValueIndicator.never,
          ),
          child: Slider(
            value: (rpe ?? 5).toDouble(),
            min: 1,
            max: 10,
            divisions: 9,
            semanticFormatterCallback: (v) => rpe == null ? 'Not said' : '${v.round()} of 10, ${Effort.word(v.round())!.toLowerCase()}',
            onChanged: (v) {
              final next = v.round();
              if (next != rpe) HapticFeedback.selectionClick();
              onChanged(next);
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [Text('Very easy', style: subtle), Text('Moderate', style: subtle), Text('All out', style: subtle)],
          ),
        ),
        if (note != null) ...[
          const SizedBox(height: 4),
          Text(note!, style: subtle),
        ],
      ],
    );
  }
}
