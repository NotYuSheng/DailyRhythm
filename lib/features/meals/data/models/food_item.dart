import 'dart:convert';

import '../../domain/diet_score.dart';
import '../../domain/plate.dart';

/// A canonical food: one name for its spelling variants, used for
/// autocomplete, the last price and (later) calories.
class FoodItem {
  final int? id;
  final String name;
  final List<String> aliases;
  final double? kcal; // per serving
  final String? kcalSource; // usda, sgfoodid, off, estimate, user
  final double? lastPrice;

  /// The brand or chain it's from ("McDonald's"), for lookups; null for
  /// a generic dish.
  final String? brand;

  /// The sides it usually comes with ("Fries", "Coleslaw"), which its
  /// calories and price include.
  final List<String> comesWith;

  /// Health score categories the user set for this food ([DietScore]);
  /// null leaves it to the name.
  final List<String>? healthTags;

  /// Whether it's a drink, everywhere it's logged; null when not decided
  /// yet (its entries' kind still says). Set with
  /// `CatalogRepository.setDrink`, not saved by [toMap].
  final bool? isDrink;

  /// Whether the drink has alcohol.
  final bool alcohol;

  FoodItem({
    this.id,
    required this.name,
    this.aliases = const [],
    this.kcal,
    this.kcalSource,
    this.lastPrice,
    this.healthTags,
    this.brand,
    this.comesWith = const [],
    this.isDrink,
    this.alcohol = false,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'aliases': jsonEncode(aliases),
      'kcal': kcal,
      'kcal_source': kcalSource,
      'last_price': lastPrice,
      'health_tags': DietScore.encodeTags(healthTags),
      'brand': brand,
      'comes_with': Plate.encodeSides(comesWith),
    };
  }

  factory FoodItem.fromMap(Map<String, dynamic> map) {
    return FoodItem(
      id: map['id'] as int?,
      name: map['name'] as String,
      aliases: _aliases(map['aliases'] as String?),
      kcal: (map['kcal'] as num?)?.toDouble(),
      kcalSource: map['kcal_source'] as String?,
      lastPrice: (map['last_price'] as num?)?.toDouble(),
      healthTags: DietScore.decodeTags(map['health_tags']),
      brand: map['brand'] as String?,
      comesWith: Plate.decodeSides(map['comes_with']),
      isDrink: switch (map['is_drink']) {
        final int v => v == 1,
        _ => null,
      },
      alcohol: map['alcohol'] == 1,
    );
  }

  /// Aliases are stored as a JSON list. A field written by hand or by an
  /// older tool may be blank or plain text ("a;b"); read those too, so one
  /// odd row can't break the catalog or an export.
  static List<String> _aliases(String? stored) {
    final text = stored?.trim() ?? '';
    if (text.startsWith('[')) return (jsonDecode(text) as List).cast<String>();
    return [
      for (final a in text.split(';'))
        if (a.trim().isNotEmpty) a.trim(),
    ];
  }
}
