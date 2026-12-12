import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/garden_providers.dart';
import '../../domain/day_feedback.dart';
import '../garden_style.dart';

/// How the day is going, in a few lines: enough sleep, eating well, and
/// calories so far. Hidden until there's something to say.
class DayFeedbackCard extends ConsumerWidget {
  const DayFeedbackCard({super.key, required this.day});

  final DateTime day;

  static IconData _icon(FeedbackTopic t) => switch (t) {
        FeedbackTopic.sleep => Icons.bedtime_outlined,
        FeedbackTopic.food => Icons.eco_outlined,
        FeedbackTopic.calories => Icons.local_fire_department_outlined,
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = GardenColors.of(context);
    final lines = ref.watch(dayFeedbackProvider(day)).value ?? const <FeedbackLine>[];
    if (lines.isEmpty) return const SizedBox.shrink();
    Color tone(FeedbackTone t) => switch (t) {
          FeedbackTone.good => colors.leaf,
          FeedbackTone.okay => const Color(0xFFB7791F),
          FeedbackTone.low => const Color(0xFFC2410C),
        };
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: GardenSection(
        title: 'How you’re doing',
        colors: colors,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final l in lines)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(color: tone(l.tone).withValues(alpha: 0.14), borderRadius: BorderRadius.circular(10)),
                      child: Icon(_icon(l.topic), size: 18, color: tone(l.tone), semanticLabel: l.topic.name),
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(l.text, style: nunito(14, FontWeight.w600, colors.ink))),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
