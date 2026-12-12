import 'package:daily_rhythm/features/garden/domain/day_feedback.dart';
import 'package:daily_rhythm/features/garden/domain/garden_day.dart';
import 'package:daily_rhythm/features/profile/domain/profile.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final day = DateTime(2026, 12, 12);
  const sleep = ValueRange(7, 9);
  const kcal = ValueRange(1900, 2300);
  List<DayLog> week(List<(double?, double?)> days) => [
        for (final (i, (h, diet)) in days.indexed) DayLog(date: DateTime(2026, 12, 12 - i), sleepHours: h, diet: diet, mealCount: diet == null ? 0 : 2),
      ];
  String text(List<FeedbackLine> lines, FeedbackTopic t) => lines.firstWhere((l) => l.topic == t).text;
  FeedbackTone tone(List<FeedbackLine> lines, FeedbackTopic t) => lines.firstWhere((l) => l.topic == t).tone;

  test('a short night and heavy food in the morning say so, with the week', () {
    final lines = DayFeedback.build(
      day: day,
      week: week([(5.5, 1.8), (6.0, 4.2), (7.5, 4.5), (6.5, 3.0), (null, null), (null, null), (null, null)]),
      sleepRange: sleep,
      kcalRange: kcal,
      kcal: 900,
      now: DateTime(2026, 12, 12, 13),
    );
    expect(tone(lines, FeedbackTopic.sleep), FeedbackTone.low);
    expect(text(lines, FeedbackTopic.sleep), '5h 30m last night, well under your 7h–9h. An earlier night tonight would help. The last week averages 6h 23m.');
    expect(text(lines, FeedbackTopic.food), 'Heavier food today: fried, sweet or processed. Something with vegetables later would balance it. Healthy on 2 of your last 4 days with meals.');
    expect(text(lines, FeedbackTopic.calories), '≈900 kcal so far of your 1,900–2,300.');
  });

  test('a good day reads as one; the evening judges calories', () {
    final lines = DayFeedback.build(day: day, week: week([(7.5, 4.4)]), sleepRange: sleep, kcalRange: kcal, kcal: 2400, now: DateTime(2026, 12, 12, 21));
    expect([for (final l in lines) l.tone], [FeedbackTone.good, FeedbackTone.good, FeedbackTone.low]);
    expect(text(lines, FeedbackTopic.calories), '≈2,400 kcal, over your 1,900–2,300.');
  });

  test('nothing logged, nothing said', () {
    expect(DayFeedback.build(day: day, week: week([(null, null)]), sleepRange: sleep, now: DateTime(2026, 12, 12, 9)), isEmpty);
  });

  test('before last night is logged, a short week says nothing about sleep', () {
    final lines = DayFeedback.build(day: day, week: week([(null, null), (5.0, null), (5.5, null)]), sleepRange: sleep, now: DateTime(2026, 12, 12, 7));
    expect(lines.where((l) => l.topic == FeedbackTopic.sleep), isEmpty);
  });
}
