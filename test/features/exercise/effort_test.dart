import 'package:daily_rhythm/features/exercise/domain/effort.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an entry counts its sets, or its reps over 10, by how hard it is', () {
    expect(Effort.entryPoints(run: false, name: 'Dumbbell curl to overhead press'), 1, reason: 'one set, moderate');
    expect(Effort.entryPoints(run: false, name: 'Sit ups', reps: 60), closeTo(4.2, 0.01));
    expect(Effort.entryPoints(run: false, name: 'Pull ups', reps: 10, sets: 3), 4.5);
    expect(Effort.entryPoints(run: false, name: 'Jumping jacks', reps: 100), 5);
    expect(Effort.entryPoints(run: false, name: 'Plank', notes: 'duration_min 2'), 4);
    expect(Effort.entryPoints(run: true, km: 5), 15);
  });

  test('a day takes the watch’s intensity minutes when higher, but a walk alone isn’t exercise', () {
    expect(Effort.dayPoints(2, intensityMinutes: 40), 20);
    expect(Effort.dayPoints(8, intensityMinutes: 4), 8);
    expect(Effort.dayPoints(0, intensityMinutes: 60), 0);
    expect(Effort.dayPoints(0, intensityMinutes: 60, watchWorkout: true), 30);
  });

  test('levels from light to very hard', () {
    expect(<double>[0, 1, 3, 6, 10, 16, 40].map(Effort.levelFor), [null, 1, 2, 3, 4, 5, 5]);
    expect(Effort.labelFor(4), 'Hard');
  });

  test('calories burned: METs times weight times time, roughly', () {
    // One moderate set: a minute at 8 METs = 8 × 3.5 × 60 / 200 = 8.4 kcal at 60 kg.
    expect(Effort.kcalBurned(run: false, weightKg: 60, name: 'Dumbbell curl to overhead press'), closeTo(8.4, 0.01));
    expect(Effort.kcalBurned(run: false, weightKg: 60, name: 'Push ups', reps: 30), closeTo(30.24, 0.01));
    expect(Effort.kcalBurned(run: true, weightKg: 60, km: 5), 300);
    expect(Effort.kcalBurned(run: false, weightKg: 60, name: 'Plank', notes: 'duration_min 2'), closeTo(8.4, 0.01));
  });

  test('a sport counts its minutes by how hard it usually is', () {
    expect(Effort.sportMets('Badminton'), 5.5);
    expect(Effort.sportMets('Table tennis'), 4.0, reason: 'not tennis');
    expect(Effort.sportMets('Tennis'), 7.0);
    expect(Effort.sportMets('Something new'), 5.5);
    // An hour of badminton: 5.5 × 60 / 20 = 16.5 points, about a 5 km run (15).
    expect(Effort.entryPoints(run: false, sport: true, name: 'Badminton', duration: const Duration(hours: 1)), 16.5);
    expect(Effort.entryPoints(run: false, sport: true, name: 'Badminton'), 16.5, reason: 'an hour when not given');
    // 5.5 METs × 3.5 × 60 kg / 200 = 5.775 kcal a minute.
    expect(Effort.kcalBurned(run: false, sport: true, weightKg: 60, name: 'Badminton', duration: const Duration(minutes: 30)), closeTo(173.25, 0.01));
  });

  test('how it felt scales its points; the chosen scale moves the levels', () {
    double pushups(int? rpe) => Effort.entryPoints(run: false, name: 'Push ups', reps: 20, sets: 3, rpe: rpe);
    expect(pushups(null), closeTo(7.2, 0.001));
    expect(pushups(5), closeTo(7.2, 0.001), reason: 'moderate leaves it');
    expect(pushups(3), closeTo(4.32, 0.001));
    expect(pushups(10), closeTo(14.4, 0.001));
    expect(Effort.feltFactor(1), 0.4, reason: 'never below 40%');

    addTearDown(() => Effort.scale = EffortScale.standard);
    expect(Effort.levelFor(10), 4);
    Effort.scale = EffortScale.athlete;
    expect(Effort.levelFor(10), 3, reason: 'Hard starts at 14 for an athlete');
    Effort.scale = EffortScale.gentle;
    expect(Effort.levelFor(7.5), 4, reason: 'and at 7 when starting out');
  });

  test('every level from 1 to 10 has a word and what it feels like', () {
    expect([for (var r = 1; r <= 10; r++) Effort.word(r)],
        ['Very easy', 'Very easy', 'Easy', 'Easy', 'Moderate', 'Moderate', 'Hard', 'Hard', 'Very hard', 'All out']);
    expect(Effort.word(null), isNull);
    expect(Effort.bodyCue(7), 'Only a few words at a time');
    expect(Effort.mindCue(5), 'Took steady focus');
  });
}
