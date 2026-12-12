import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/exercise/presentation/screens/add_exercise_screen.dart';
import '../../features/garden/data/garden_providers.dart';
import '../../features/garden/presentation/garden_style.dart';
import '../../features/garden/presentation/widgets/day_log_card.dart';
import '../../features/garden/presentation/widgets/moment_sheet.dart';
import '../../features/learning/presentation/add_learning_screen.dart';
import '../../features/meals/presentation/screens/add_meal_screen.dart';
import '../../features/sleep/presentation/screens/add_sleep_screen.dart';
import '../../features/spending/presentation/add_cab_screen.dart';
import '../../features/spending/presentation/add_spending_screen.dart';
import '../../shared/utils/date_utils.dart';

/// Something the + can log.
enum LogKind {
  food('Food or drink', 'A meal, a snack or a drink', FLucideIcons.utensils, DayTone.food),
  exercise('Exercise', 'A workout, a walk, a game', FLucideIcons.footprints, DayTone.move),
  sleep('Sleep', 'When you went to bed and woke', FLucideIcons.moon, DayTone.sleep),
  moment('Moment', 'Something that happened, with a note', FLucideIcons.notebookPen, DayTone.gift),
  learning('Learning', 'Something you studied or read', FLucideIcons.bookOpen, DayTone.learn),
  cab('Cab ride', 'A Grab, Gojek or taxi, and why', FLucideIcons.carTaxiFront, DayTone.ride),
  spending('Event or gift', 'Other money spent, not on food', FLucideIcons.wallet, DayTone.tag);

  const LogKind(this.label, this.hint, this.icon, this.tone);

  final String label;
  final String hint;
  final IconData icon;
  final DayTone tone;
}

/// Asks what to log, then opens its screen for [day]; refreshes the day
/// afterwards.
Future<void> showLogSheet(BuildContext context, WidgetRef ref, {DateTime Function() clock = DateTime.now}) async {
  final kind = await showModalBottomSheet<LogKind>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
              child: Text('Log something', style: context.theme.typography.body.lg.copyWith(fontWeight: FontWeight.w700)),
            ),
            FTileGroup(
              children: [
                for (final k in LogKind.values)
                  FTile(
                    prefix: Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(color: k.tone.tint(context), borderRadius: BorderRadius.circular(10)),
                      child: Icon(k.icon, size: 18, color: k.tone.ink(context)),
                    ),
                    title: Text(k.label),
                    subtitle: Text(k.hint),
                    suffix: const Icon(FLucideIcons.chevronRight),
                    onPress: () => Navigator.pop(context, k),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
  if (kind == null || !context.mounted) return;
  final day = dayOf(clock());
  Future<void> open(Widget screen) => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => screen));
  switch (kind) {
    case LogKind.food:
      await open(AddMealScreen(date: day));
    case LogKind.exercise:
      await open(AddExerciseScreen(date: day));
    case LogKind.sleep:
      await open(AddSleepScreen(date: day));
    case LogKind.learning:
      await open(AddLearningScreen(date: day));
    case LogKind.cab:
      await open(AddCabScreen(date: day));
    case LogKind.spending:
      await open(AddSpendingScreen(date: day));
    case LogKind.moment:
      await showMomentSheet(context, day);
  }
  invalidateDayLog(ref, day);
  invalidateGardenDay(ref, day);
}
