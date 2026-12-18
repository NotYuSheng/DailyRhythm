import '../data/models/meal_entry.dart';
import 'drinks.dart';

/// Lines eaten together: a meal, a snack or a drink (see
/// docs/adr/0001-what-a-food-entry-is.rst). Its first line starts it, and
/// the rest point at that line ([MealEntry.sideOf]).
class Sitting {
  Sitting(this.lines);

  /// Its lines, the first one first.
  final List<MealEntry> lines;

  MealEntry get first => lines.first;

  /// A drink when every line is one; else its first food's kind, a meal or
  /// a snack.
  String get kind => lines.where((l) => !l.isDrink).firstOrNull?.kind ?? MealKind.drink;

  /// The drinks in it, lines and plates alike: a set's Coke counts.
  int get drinks => lines.fold(0, (n, l) => n + (l.isDrink ? 1 : 0) + l.added.where((a) => Drinks.isDrink(a.side)).length);

  /// [meals] in sittings, in order. A line whose sitting's first line isn't
  /// among them starts its own.
  static List<Sitting> of(Iterable<MealEntry> meals) {
    final ids = {for (final m in meals) m.id};
    final by = <int?, List<MealEntry>>{};
    final order = <int?>[];
    for (final m in meals) {
      final key = m.sideOf != null && ids.contains(m.sideOf) ? m.sideOf : m.id;
      if (!by.containsKey(key)) order.add(key);
      (by[key] ??= []).add(m);
    }
    // The first line first, whatever order they came in.
    return [
      for (final k in order) Sitting([...by[k]!.where((m) => m.id == k), ...by[k]!.where((m) => m.id != k)]),
    ];
  }
}
