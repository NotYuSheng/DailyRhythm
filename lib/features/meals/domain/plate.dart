import 'dart:convert';

import 'diet_score.dart';

/// A change to a food's usual plate: one of the sides it comes with
/// swapped for another or left out, or something added that it doesn't
/// usually come with ("an egg" on chicken rice). Changes count for calories
/// and health, never for price: what had a price of its own is a line of
/// its own (see docs/adr/0001-what-a-food-entry-is.rst).
class PlateChange {
  const PlateChange(this.side, {this.swapFor}) : added = false, count = 1, kcal = null;

  /// [side] on the plate as well, [count] of them; [kcal] for all of them,
  /// null when not known.
  const PlateChange.added(this.side, {this.count = 1, this.kcal}) : added = true, swapFor = null;

  /// The usual side ("Fries"), or what was added.
  final String side;

  /// What came instead ("Corn"); null when it was left out or added.
  final String? swapFor;

  /// Added to the plate rather than swapped or left out.
  final bool added;

  /// How many were added.
  final int count;

  /// The added part's calories, all [count] of them.
  final double? kcal;

  bool get leftOut => !added && swapFor == null;

  String get label => added
      ? (count > 1 ? '+ $count × $side' : '+ $side')
      : swapFor == null
      ? 'no $side'
      : '$swapFor instead of $side';

  Map<String, Object> toJson() => added ? {'add': side, if (count > 1) 'n': count, 'kcal': ?kcal} : {'side': side, 'for': ?swapFor};

  @override
  bool operator ==(Object other) =>
      other is PlateChange && other.side == side && other.swapFor == swapFor && other.added == added && other.count == count && other.kcal == kcal;

  @override
  int get hashCode => Object.hash(side, swapFor, added, count, kcal);
}

/// A food as it usually comes ("Chicken chop" with fries and coleslaw), and
/// a meal's changes to it. A meal with no changes is the plate as usual,
/// which its food's calories and health already describe, so meals logged
/// before a food had sides need nothing.
class Plate {
  Plate._();

  static List<String> decodeSides(Object? stored) => stored is String && stored.isNotEmpty
      ? [
          for (final s in (jsonDecode(stored) as List).cast<String>())
            if (s.trim().isNotEmpty) s.trim(),
        ]
      : const [];

  static String? encodeSides(List<String> sides) => sides.isEmpty ? null : jsonEncode(sides);

  static List<PlateChange> decodeChanges(Object? stored) {
    if (stored is! String || stored.isEmpty) return const [];
    return [
      for (final c in (jsonDecode(stored) as List).cast<Map<String, dynamic>>())
        if (c['side'] case final String side)
          PlateChange(side, swapFor: c['for'] as String?)
        else if (c['add'] case final String side when side.trim().isNotEmpty)
          PlateChange.added(side, count: (c['n'] as num?)?.toInt() ?? 1, kcal: (c['kcal'] as num?)?.toDouble()),
    ];
  }

  /// Changes and modifiers ([Modifier]) as stored, in one list.
  static String? encodeChanges(List<PlateChange> changes, [List<String> mods = const []]) => changes.isEmpty && mods.isEmpty
      ? null
      : jsonEncode([
          for (final c in changes) c.toJson(),
          for (final m in mods) {'mod': m},
        ]);

  static List<String> decodeMods(Object? stored) {
    if (stored is! String || stored.isEmpty) return const [];
    return [
      for (final c in (jsonDecode(stored) as List).cast<Map<String, dynamic>>())
        if (c['mod'] case final String mod when mod.trim().isNotEmpty) mod,
    ];
  }

  /// "Fries, coleslaw" typed in a box, as a list of sides.
  static List<String> parseSides(String typed) {
    final seen = <String>{};
    return [
      for (final s in typed.split(RegExp(r'[,;\n]')))
        if (s.trim() case final side when side.isNotEmpty && seen.add(side.toLowerCase())) side,
    ];
  }

  /// One serving's change in calories, from each side's calories
  /// ([kcalOf], null when unknown). A swap whose either side is unknown
  /// changes nothing.
  static double kcalChange(List<PlateChange> changes, double? Function(String name) kcalOf) {
    var change = 0.0;
    for (final c in changes) {
      // An addition's calories are its own ([PlateChange.kcal]).
      if (c.added) continue;
      final usual = kcalOf(c.side);
      if (usual == null) continue;
      if (c.swapFor case final other?) {
        final instead = kcalOf(other);
        if (instead != null) change += instead - usual;
      } else {
        change -= usual;
      }
    }
    return change;
  }

  /// The health categories of a plate as usual: the food's name and its
  /// sides'. [tagsOf] is a food's own categories, or what its name points to.
  static Set<String> usualTags(String name, List<String> sides, Set<String> Function(String name) tagsOf) => {
    ...DietScore.detect(name),
    for (final s in sides) ...tagsOf(s),
  };

  /// The categories of a plate with [changes], from its usual ones
  /// ([usual]): a left-out side takes away what only it brought, and a
  /// swapped-in one adds its own.
  static List<String> changedTags({
    required String name,
    required Set<String> usual,
    required List<String> sides,
    required List<PlateChange> changes,
    required Set<String> Function(String name) tagsOf,
  }) {
    final changed = {
      for (final c in changes)
        if (!c.added) c.side.toLowerCase(),
    };
    final kept = {
      ...DietScore.detect(name),
      for (final s in sides)
        if (!changed.contains(s.toLowerCase())) ...tagsOf(s),
    };
    final tags = {...usual};
    for (final c in changes) {
      if (!c.added) tags.removeAll(tagsOf(c.side).difference(kept));
    }
    for (final c in changes) {
      if (c.swapFor case final other?) tags.addAll(tagsOf(other));
      if (c.added) tags.addAll(tagsOf(c.side));
    }
    return [
      for (final cat in DietScore.categories)
        if (tags.contains(cat.key)) cat.key,
    ];
  }
}
