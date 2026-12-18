import '../../domain/places.dart';
import '../../domain/diet_score.dart';
import '../../domain/plate.dart';

/// Where a meal came from (stored in `meal_entries.food_source`).
class FoodSource {
  FoodSource._();

  static const takeout = 'takeout';
  static const fastFood = 'fast_food';
  static const homemade = 'homemade';
  static const free = 'free';
  static const restaurant = 'restaurant';
  static const foodCourt = 'food_court';
  static const delivery = 'delivery';

  static const all = [takeout, fastFood, homemade, free, restaurant, foodCourt, delivery];

  static const labels = {
    homemade: 'Home cooked',
    takeout: 'Takeout',
    foodCourt: 'Food court',
    restaurant: 'Restaurant',
    fastFood: 'Fast food',
    delivery: 'Delivery',
    free: 'Treated / free',
  };
}

/// What a line is: a drink (its food is one), else its sitting's kind, a
/// meal or a snack. See docs/adr/0001-what-a-food-entry-is.rst.
class MealKind {
  MealKind._();

  static const meal = 'meal';
  static const snack = 'snack';
  static const drink = 'drink';

  static const all = [meal, snack, drink];

  /// [kind] if it's one of [all], else a meal.
  static String of(Object? kind) => all.contains(kind) ? kind as String : meal;
}

class MealEntry {
  final int? id;
  final DateTime date;
  final DateTime time;
  final String name;
  final int quantity;
  final double? price; // Total for the line; null when not recorded
  final int? calories;
  final List<String> tags;
  final String? notes;
  final String? foodSource; // one of FoodSource.all
  final int? foodItemId; // canonical food in food_items
  final String currency;
  final String? rawText; // original Daylio line, when imported
  final bool timeKnown; // false for imported meals, which have no time

  /// Health score categories set for this meal only; null uses the food's.
  final List<String>? healthTags;

  /// [MealKind.meal], [MealKind.snack] or [MealKind.drink].
  final String kind;

  /// Whether a drink had alcohol; false for anything else.
  final bool alcohol;

  /// The sitting this line is in, by the id of its first line (McWings
  /// bought with a McSpicy set); null when it starts its own sitting. Kept
  /// as `side_of` in the database.
  final int? sideOf;

  /// Changes to its food's usual plate (corn instead of fries, an egg
  /// added); empty for the plate as usual.
  final List<PlateChange> changes;

  /// What was added to the plate.
  Iterable<PlateChange> get added => changes.where((c) => c.added);

  /// How it was made this time ([Modifier] keys, or typed labels).
  final List<String> mods;

  /// Flagged to tidy up later: what's off ("Quantity, Sides: two eggs");
  /// null when not flagged.
  final String? flag;

  bool get flagged => flag != null;

  /// Only the place is known ("Din Tai Fung"), not what was eaten: its
  /// calories are a typical meal's unless given, and it isn't scored for
  /// health.
  final bool placeOnly;

  bool get isSnack => kind == MealKind.snack;
  bool get isDrink => kind == MealKind.drink;
  bool get isSide => sideOf != null;

  MealEntry({
    this.id,
    required this.date,
    required this.time,
    required this.name,
    this.quantity = 1,
    this.price,
    this.calories,
    this.tags = const [],
    this.notes,
    this.foodSource,
    this.foodItemId,
    this.currency = 'SGD',
    this.rawText,
    this.timeKnown = true,
    this.healthTags,
    this.kind = MealKind.meal,
    this.alcohol = false,
    this.sideOf,
    this.changes = const [],
    this.mods = const [],
    this.flag,
    this.placeOnly = false,
  });

  // Convert to Map for database
  /// Calories for the line: as logged, or else the food's calories per
  /// serving times the quantity. Null when neither is known.
  /// What was added to the plate counts on top, as far as it's known.
  double? caloriesWith(Map<int, double> foodKcal) {
    final own =
        calories?.toDouble() ??
        switch (foodKcal[foodItemId]) {
          final kcal? => kcal * quantity,
          null => placeOnly ? Places.typicalKcal * quantity : null,
        };
    final extra = [for (final c in added) ?c.kcal];
    if (extra.isEmpty) return own;
    return (own ?? 0) + extra.fold<double>(0, (s, k) => s + k);
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'date': date.toIso8601String(),
      'time': time.toIso8601String(),
      'name': name,
      'quantity': quantity,
      'price': price,
      'calories': calories,
      'tags': tags.join(','),
      'notes': notes,
      'food_source': foodSource,
      'food_item_id': foodItemId,
      'currency': currency,
      'raw_text': rawText,
      'time_known': timeKnown ? 1 : 0,
      'health_tags': DietScore.encodeTags(healthTags),
      'kind': kind,
      'alcohol': alcohol && kind == MealKind.drink ? 1 : 0,
      'side_of': sideOf,
      'changes': Plate.encodeChanges(changes, mods),
      'flag': flag,
      'place_only': placeOnly ? 1 : 0,
    };
  }

  // Create from Map (database)
  factory MealEntry.fromMap(Map<String, dynamic> map) {
    return MealEntry(
      id: map['id'] as int?,
      date: DateTime.parse(map['date'] as String),
      time: DateTime.parse(map['time'] as String),
      name: map['name'] as String,
      quantity: map['quantity'] as int? ?? 1,
      price: (map['price'] as num?)?.toDouble(),
      calories: map['calories'] as int?,
      tags: map['tags'] != null && (map['tags'] as String).isNotEmpty ? (map['tags'] as String).split(',') : [],
      notes: map['notes'] as String?,
      foodSource: map['food_source'] as String?,
      foodItemId: map['food_item_id'] as int?,
      currency: map['currency'] as String? ?? 'SGD',
      rawText: map['raw_text'] as String?,
      timeKnown: (map['time_known'] as int? ?? 1) != 0,
      healthTags: DietScore.decodeTags(map['health_tags']),
      kind: MealKind.of(map['kind']),
      alcohol: map['alcohol'] == 1,
      sideOf: map['side_of'] as int?,
      changes: Plate.decodeChanges(map['changes']),
      mods: Plate.decodeMods(map['changes']),
      flag: map['flag'] as String?,
      placeOnly: map['place_only'] == 1,
    );
  }

  // Copy with method for updates
  MealEntry copyWith({
    int? id,
    DateTime? date,
    DateTime? time,
    String? name,
    int? quantity,
    double? price,
    int? calories,
    List<String>? tags,
    String? notes,
    String? foodSource,
    int? foodItemId,
    String? currency,
    String? rawText,
    bool? timeKnown,
    List<String>? healthTags,
    String? kind,
    bool? alcohol,
    int? sideOf,
    List<PlateChange>? changes,
    List<String>? mods,
    String? flag,
    bool clearFlag = false,
    bool? placeOnly,
  }) {
    return MealEntry(
      id: id ?? this.id,
      date: date ?? this.date,
      time: time ?? this.time,
      name: name ?? this.name,
      quantity: quantity ?? this.quantity,
      price: price ?? this.price,
      calories: calories ?? this.calories,
      tags: tags ?? this.tags,
      notes: notes ?? this.notes,
      foodSource: foodSource ?? this.foodSource,
      foodItemId: foodItemId ?? this.foodItemId,
      currency: currency ?? this.currency,
      rawText: rawText ?? this.rawText,
      timeKnown: timeKnown ?? this.timeKnown,
      healthTags: healthTags ?? this.healthTags,
      kind: kind ?? this.kind,
      alcohol: alcohol ?? this.alcohol,
      changes: changes ?? this.changes,
      mods: mods ?? this.mods,
      sideOf: sideOf ?? this.sideOf,
      flag: clearFlag ? null : flag ?? this.flag,
      placeOnly: placeOnly ?? this.placeOnly,
    );
  }
}
