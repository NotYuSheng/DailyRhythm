import 'package:intl/intl.dart';

import '../../../shared/utils/date_utils.dart';
import '../../meals/domain/diet_score.dart';
import '../../profile/domain/profile.dart';
import 'garden_day.dart';

/// How a line of feedback reads: on track, worth a look, or off track.
enum FeedbackTone { good, okay, low }

enum FeedbackTopic { sleep, food, calories }

class FeedbackLine {
  const FeedbackLine(this.topic, this.tone, this.text, {this.headline, this.soFar = false});

  final FeedbackTopic topic;
  final FeedbackTone tone;
  final String text;

  /// The figure or few words it's about, to show large: 6h 40m, Eating well.
  final String? headline;

  /// Still adding up: today's calories before the evening.
  final bool soFar;
}

/// A few plain lines on how a day is going, against the user's own ranges:
/// last night's sleep, how healthy the food has been, and calories so far.
/// Says nothing about what wasn't logged.
class DayFeedback {
  DayFeedback._();

  static final _number = NumberFormat.decimalPattern();

  /// [week] is the day and the six before it, any order; [day] is the one
  /// to talk about. [kcal] is what's been eaten that day, when known, and
  /// [now] says how much of it is left (a past day is over).
  static List<FeedbackLine> build({
    required DateTime day,
    required List<DayLog> week,
    required ValueRange sleepRange,
    ValueRange? kcalRange,
    double? kcal,
    required DateTime now,
  }) {
    final today = week.where((l) => dayOf(l.date) == dayOf(day)).firstOrNull;
    final isToday = dayOf(now) == dayOf(day);
    final lines = <FeedbackLine>[];
    String range(ValueRange r) => '${formatHours(r.low)}–${formatHours(r.high)}';

    // Sleep: last night, against the range for the user's age, and the week.
    final slept = [for (final l in week) ?l.sleepHours];
    final average = slept.length >= 3 ? slept.reduce((a, b) => a + b) / slept.length : null;
    final weekText = average == null ? '' : ' The last week averages ${formatHours(average)}.';
    if (today?.sleepHours case final h?) {
      final night = isToday ? 'last night' : 'the night before';
      final hl = formatHours(h);
      lines.add(switch (h) {
        _ when h < sleepRange.low - 1 => FeedbackLine(FeedbackTopic.sleep, FeedbackTone.low,
            '${formatHours(h)} $night, well under your ${range(sleepRange)}. ${isToday ? 'An earlier night tonight would help.' : 'A short night.'}$weekText',
            headline: hl),
        _ when h < sleepRange.low =>
          FeedbackLine(FeedbackTopic.sleep, FeedbackTone.okay, '${formatHours(h)} $night, a little under your ${range(sleepRange)}.$weekText', headline: hl),
        _ when h > sleepRange.high + 1 => FeedbackLine(FeedbackTopic.sleep, FeedbackTone.okay,
            '${formatHours(h)} $night, over your ${range(sleepRange)}. Fine now and then; often can mean you’re run down.$weekText',
            headline: hl),
        _ => FeedbackLine(FeedbackTopic.sleep, FeedbackTone.good, '${formatHours(h)} $night, within your ${range(sleepRange)}. Enough sleep.$weekText',
            headline: hl),
      });
    } else if (average != null && average < sleepRange.low) {
      lines.add(FeedbackLine(FeedbackTopic.sleep, FeedbackTone.okay, 'The last week averages ${formatHours(average)}, under your ${range(sleepRange)}.',
          headline: '${formatHours(average)} a night'));
    }

    // Food: how healthy it's been, and how many of the week's days were.
    final evening = !isToday || now.hour >= 20;
    final withMeals = [for (final l in week) if (DietScore.levelFor(l.diet) != null) l];
    final healthy = withMeals.where((l) => DietScore.levelFor(l.diet)! >= 4).length;
    final weekFood = withMeals.length >= 3 ? ' Healthy on $healthy of your last ${withMeals.length} days with meals.' : '';
    if (DietScore.levelFor(today?.diet) case final level?) {
      lines.add(switch (level) {
        >= 4 => FeedbackLine(FeedbackTopic.food, FeedbackTone.good, 'Eating well${isToday ? ' today' : ''}: mostly lighter, fresher food.$weekFood',
            headline: 'Eating well'),
        3 => FeedbackLine(FeedbackTopic.food, FeedbackTone.okay, 'Food is middle of the road${isToday ? ' so far' : ''}.$weekFood',
            headline: 'Middle of the road'),
        _ => FeedbackLine(FeedbackTopic.food, FeedbackTone.low,
            'Heavier food${isToday ? ' today' : ''}: fried, sweet or processed.${evening ? '' : ' Something with vegetables later would balance it.'}$weekFood',
            headline: 'Heavier food'),
      });
    }

    // Calories: so far during the day, against the range once it's over.
    if (kcal != null && kcalRange != null && kcal > 0) {
      final k = '≈${_number.format(kcal.round())} kcal';
      final r = '${_number.format(kcalRange.low.round())}–${_number.format(kcalRange.high.round())}';
      lines.add(switch (kcal) {
        _ when kcal > kcalRange.high =>
          FeedbackLine(FeedbackTopic.calories, FeedbackTone.low, '$k${evening ? '' : ' so far'}, over your $r.', headline: k, soFar: !evening),
        _ when kcal >= kcalRange.low =>
          FeedbackLine(FeedbackTopic.calories, FeedbackTone.good, '$k${evening ? '' : ' so far'}, within your $r.', headline: k, soFar: !evening),
        _ when evening => FeedbackLine(FeedbackTopic.calories, FeedbackTone.okay, '$k, under your $r. Only as full as what was logged.', headline: k),
        _ => FeedbackLine(FeedbackTopic.calories, FeedbackTone.okay, '$k so far of your $r.', headline: k, soFar: true),
      });
    }
    return lines;
  }
}
