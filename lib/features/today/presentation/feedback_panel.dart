import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/ui/ui.dart';
import '../../garden/data/garden_providers.dart';
import '../../garden/domain/day_feedback.dart';

/// How the day is going: sleep, food and calories, each with its figure, a
/// Good / Okay / Off track badge and a line on why. Hidden until there's
/// something to say.
class FeedbackPanel extends ConsumerWidget {
  const FeedbackPanel({super.key, required this.day});

  final DateTime day;

  static (String, IconData) _topic(FeedbackTopic t) => switch (t) {
        FeedbackTopic.sleep => ('Sleep', FLucideIcons.moon),
        FeedbackTopic.food => ('Food', FLucideIcons.salad),
        FeedbackTopic.calories => ('Calories', FLucideIcons.flame),
      };

  static Status statusOf(FeedbackTone t) => switch (t) {
        FeedbackTone.good => Status.good,
        FeedbackTone.okay => Status.okay,
        FeedbackTone.low => Status.low,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lines = ref.watch(dayFeedbackProvider(day)).value ?? const <FeedbackLine>[];
    if (lines.isEmpty) return const SizedBox.shrink();
    final c = context.theme.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const UiSectionLabel('How you’re doing'),
        UiPanel(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(
            children: [
              for (final (i, l) in lines.indexed) ...[
                if (i > 0) Divider(height: 1, color: c.border),
                _Line(line: l),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.line});

  final FeedbackLine line;

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    final (title, icon) = FeedbackPanel._topic(line.topic);
    final status = FeedbackPanel.statusOf(line.tone);
    final color = status.color(context);
    final word = line.soFar
        ? 'So far'
        : switch (status) {
            Status.good => 'Good',
            Status.okay => 'Okay',
            Status.low => 'Off track',
          };
    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            UiIconTile(icon, color: line.soFar ? c.mutedForeground : color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(title, style: uiText(13, FontWeight.w500, c.mutedForeground))),
                      UiBadge(word, color: line.soFar ? c.mutedForeground : color),
                    ],
                  ),
                  if (line.headline != null) Text(line.headline!, style: uiText(18, FontWeight.w700, c.foreground)),
                  const SizedBox(height: 2),
                  Text(line.text, style: uiText(14, FontWeight.w400, c.mutedForeground)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
