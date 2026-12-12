/// Restaurants, chains and food places: a meal logged with only the place's
/// name ("Din Tai Fung") says where, not what.
class Places {
  Places._();

  /// Calories for a place-only meal with none given: a typical restaurant
  /// meal, as a rough guess.
  static const typicalKcal = 650.0;

  /// Common places in Singapore, matched without case, spaces or
  /// punctuation.
  static const known = [
    "McDonald's", 'Macs', 'McD', 'KFC', 'Burger King', 'Jollibee', 'Subway', 'MOS Burger', 'Popeyes', 'Texas Chicken',
    "Long John Silver's", 'Pizza Hut', "Domino's", 'Shake Shack', 'Five Guys', 'Wingstop', '4Fingers', 'Guzman y Gomez',
    'Din Tai Fung', 'Crystal Jade', 'Paradise Dynasty', 'Tim Ho Wan', 'Haidilao', 'Putien', 'Jumbo',
    'Ya Kun', 'Ya Kun Kaya Toast', 'Toast Box', 'Killiney', 'Old Chang Kee', 'Starbucks', 'Coffee Bean', 'Luckin',
    'Saizeriya', 'Sushi Express', 'Genki Sushi', 'Sushiro', 'Ichiban Boshi', 'Sushi Tei', 'Pepper Lunch', 'Yoshinoya',
    'Sukiya', 'Ajisen', 'Ippudo', 'Ichiran', "Nando's", 'Fish & Co', "Swensen's", 'Astons', "Collin's", 'Soup Spoon',
    "Stuff'd", 'Monster Curry', 'Kopitiam', 'Food Republic', 'Koufu', 'Food court', 'Hawker centre', 'Hawker',
    'Canteen', 'Cafe', 'Restaurant', 'Buffet',
  ];

  static String _key(String name) => name.toLowerCase().replaceAll(RegExp(r"[^a-z0-9]"), '');

  static final _knownKeys = {for (final p in known) _key(p)};

  /// Whether [name] is only a place: one of [known] or of [also] (brands
  /// the user's foods have), with an optional outlet in brackets.
  static bool isPlace(String name, {Iterable<String> also = const []}) {
    final bare = name.replaceAll(RegExp(r'\s*\(.*\)\s*$'), '');
    final key = _key(bare);
    if (key.isEmpty) return false;
    return _knownKeys.contains(key) || also.any((b) => _key(b) == key);
  }
}
