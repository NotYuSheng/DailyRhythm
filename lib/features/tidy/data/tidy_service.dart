import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';

import '../../../shared/services/database/database_service.dart';
import '../../../shared/services/database/repositories/catalog_repository.dart';
import '../../../shared/utils/date_utils.dart';
import '../../../shared/utils/name_case.dart';
import '../../ai/data/ai_client.dart';
import '../../meals/data/models/food_item.dart';
import '../../meals/data/models/meal_entry.dart';
import '../../meals/domain/drinks.dart';
import '../../meals/domain/plate.dart';
import '../../meals/domain/places.dart';
import '../../../shared/models/spending_entry.dart';
import '../../../shared/services/database/repositories/spending_repository.dart';
import '../domain/brand_in_name.dart';
import '../domain/tidy_item.dart';

typedef TidyProgress = void Function(int done, int total);

/// Finds what's worth tidying in a range of entries, asks the AI for more
/// if wanted, and applies the fixes the user keeps.
class TidyService {
  TidyService(this._db);

  final DatabaseService _db;

  static const _dismissedKey = 'tidy_dismissed';

  /// The AI's answers by food name; the number goes up when the prompt
  /// changes.
  static const _answersKey = 'tidy_ai_answers_v1';

  /// Forgets the AI's answers, to ask about every food again.
  static Future<void> forgetAnswers() async => (await SharedPreferences.getInstance()).remove(_answersKey);

  /// Side-like foods, which logged on their own usually belong to a meal.
  static final _sideLike = RegExp(
    r'\b(?:fries|wedges|hash ?browns?|nuggets?|wings?|mc ?wings|coleslaw|corn|onion rings|drink|coke|pepsi|sprite|milo|egg|plain egg|rice|extra rice|bun|bao|soup|salad)\b',
    caseSensitive: false,
  );

  /// Names that may be several foods: "X with Y", "X w Y", "X + Y", "X, Y".
  static final _combined = RegExp(r'\s(?:w/?|with|\+|&)\s|,\s*\S', caseSensitive: false);

  static const _filler = {'with', 'w', 'and', 'n', 'of', 'the', 'a'};

  /// The same for names of one food in another order, case or spelling of
  /// joins: "Egg Plain" and "Plain Egg", "BBQ Chicken W/rice" and "BBQ
  /// Chicken with Rice", "Dumplings" and "Dumpling".
  static String sameFoodKey(String name) {
    final words = [
      for (final w in RegExp(r'[a-z0-9]+').allMatches(name.toLowerCase()).map((m) => m.group(0)!))
        if (!_filler.contains(w)) w.length > 3 && w.endsWith('s') && !w.endsWith('ss') ? w.substring(0, w.length - 1) : w,
    ]..sort();
    return words.join(' ');
  }

  /// A "meal" that was a ride: the app or word, alone ("Cab", "Grab").
  static final _ride = RegExp(r'^\s*(cab|taxi|grab|gojek|tada|zig|ryde|cdg|comfort)(?:\s+(?:ride|home|back))?\s*$', caseSensitive: false);

  /// The app a ride's name points to, as [SpendingEntry.cabApps] has it.
  static String rideApp(String name) {
    final word = _ride.firstMatch(name)?.group(1)?.toLowerCase();
    return switch (word) {
      'grab' => 'Grab',
      'gojek' => 'Gojek',
      'tada' => 'TADA',
      'zig' || 'cdg' || 'comfort' => 'Zig',
      'ryde' => 'Ryde',
      'taxi' => 'Street taxi',
      _ => 'Cab',
    };
  }

  /// Where a name joins foods: "with", "w/", "+", "&", "and", a comma.
  static final _joins = RegExp(r'\s+(?:with|w/?|\+|&|and)\s+|\s*,\s*', caseSensitive: false);

  /// A drink in a meal's name, "Fillet o fish with Milo": the food, then
  /// each drink. Null when the name isn't a food with a drink, so "Teh
  /// Peng" alone and "Fish and chips" aren't.
  static List<String>? drinkIn(String name) {
    final pieces = name.split(_joins).map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
    if (pieces.length < 2) return null;
    final drinks = [
      for (final p in pieces)
        if (Drinks.isDrink(p)) p,
    ];
    if (drinks.isEmpty || drinks.length == pieces.length) return null;
    // The food keeps its own joins: "Fish and chips with coke" is
    // "Fish and chips" and "coke".
    final joins = _joins.allMatches(name).toList();
    final kept = StringBuffer();
    var start = 0;
    String? pendingJoin;
    for (var k = 0; k <= joins.length; k++) {
      final end = k < joins.length ? joins[k].start : name.length;
      final piece = name.substring(start, end).trim();
      if (piece.isNotEmpty && !drinks.contains(piece)) {
        if (kept.isNotEmpty) kept.write(pendingJoin ?? ' ');
        kept.write(piece);
      }
      if (k < joins.length) {
        pendingJoin = joins[k].group(0);
        start = joins[k].end;
      }
    }
    final food = kept.toString().trim();
    if (food.isEmpty) return null;
    return [tidyName(food), for (final d in drinks) tidyName(d)];
  }

  /// A count written in the name: "2x Kopi", "2 x Kopi", "Kopi x2",
  /// "Kopi (2)". Not "4 pc nuggets", which is the food.
  static final _counted = [
    RegExp(r'^(\d{1,2})\s*[x×]\s+(.+)$', caseSensitive: false),
    RegExp(r'^(\d{1,2})[x×]\s*(.+)$', caseSensitive: false),
    RegExp(r'^(.+?)\s+[x×]\s*(\d{1,2})$', caseSensitive: false),
    RegExp(r'^(.+?)\s*\((\d{1,2})\)$'),
  ];

  /// The food and count in a name with a count in it, or null.
  static (String, int)? countIn(String name) {
    for (final (i, re) in _counted.indexed) {
      final m = re.firstMatch(name.trim());
      if (m == null) continue;
      final (n, food) = i < 2 ? (m.group(1)!, m.group(2)!) : (m.group(2)!, m.group(1)!);
      final count = int.parse(n);
      if (count > 1 && count <= 20 && food.trim().isNotEmpty) return (tidyName(food.trim()), count);
    }
    return null;
  }

  /// A number at the start that may be how many: "2 eggs", "two eggs";
  /// not a size ("4 pc nuggets", "500 ml milo") or a name ("3 in 1 coffee",
  /// "7 Up").
  static final _maybeCount = RegExp(
    r'^(\d{1,2}|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)\s+(?!(?:pc|pcs|piece|pieces|ml|cl|l|g|kg|oz|in|up|plus|%)(?:\b|\.|\s|$))(\S.*)$',
    caseSensitive: false,
  );
  static const _words = ['two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten', 'eleven', 'twelve'];

  /// The food and count in a name that may start with how many, or null.
  static (String, int)? maybeCountIn(String name) {
    final m = _maybeCount.firstMatch(name.trim());
    if (m == null) return null;
    final n = m.group(1)!.toLowerCase();
    final count = int.tryParse(n) ?? _words.indexOf(n) + 2;
    final food = m.group(2)!.trim();
    if (count < 2 || count > 20 || !RegExp('[a-z]', caseSensitive: false).hasMatch(food)) return null;
    return (tidyName(food), count);
  }

  Future<Set<String>> dismissed() async => (await SharedPreferences.getInstance()).getStringList(_dismissedKey)?.toSet() ?? {};

  Future<void> dismiss(Iterable<String> keys) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_dismissedKey, {...?prefs.getStringList(_dismissedKey), ...keys}.toList());
  }

  Future<List<MealEntry>> _meals(DateTime start, DateTime end) async {
    final db = await _db.database;
    final last = dayOf(end);
    final rows = await db.query(
      'meal_entries',
      where: 'date >= ? AND date < ?',
      whereArgs: [dayOf(start).toIso8601String(), DateTime(last.year, last.month, last.day + 1).toIso8601String()],
      orderBy: 'date, time, id',
    );
    return rows.map(MealEntry.fromMap).toList();
  }

  /// The checks that need nothing but the entries.
  Future<TidyReport> check(DateTime start, DateTime end) async {
    final meals = await _meals(start, end);
    final foods = {for (final f in await CatalogRepository(_db).searchFoods('', limit: 1 << 20)) f.id: f};
    final skip = await dismissed();
    final fixes = <TidyFix>[];
    final flags = <TidyFlag>[];
    final byDay = <DateTime, List<MealEntry>>{};
    for (final m in meals) {
      (byDay[dayOf(m.date)] ??= []).add(m);
    }
    final hasSides = {for (final m in meals) ?m.sideOf};
    final brands = {for (final f in foods.values) ?f.brand};
    for (final day in byDay.values) {
      for (final (i, m) in day.indexed) {
        final food = foods[m.foodItemId];
        // A side-like food on its own, next to a meal of that sitting.
        if (!m.isSide && !hasSides.contains(m.id) && _sideLike.hasMatch(m.name)) {
          final main = _mainFor(m, day);
          if (main != null) fixes.add(TidyFix.side(mealId: m.id!, name: m.name, date: m.date, mainId: main.id!, mainName: main.name));
        }
        // A ride logged as a meal.
        if (!m.isSide && !hasSides.contains(m.id) && _ride.hasMatch(m.name)) {
          fixes.add(TidyFix.ride(mealId: m.id!, name: m.name, date: m.date));
          continue;
        }
        // Only the restaurant, no dish.
        if (!m.placeOnly && !m.isSide && !hasSides.contains(m.id) && !Drinks.isDrink(m.name) && Places.isPlace(m.name, also: brands)) {
          fixes.add(TidyFix.place(mealId: m.id!, name: m.name, date: m.date));
        }
        final withDrink = m.isSide || hasSides.contains(m.id) ? null : drinkIn(m.name);
        if (withDrink != null) {
          // A meal with its drink in one name: the drink becomes its side.
          fixes.add(TidyFix.split(mealId: m.id!, name: m.name, date: m.date, parts: withDrink));
        } else if (!m.isDrink && Drinks.isDrink(m.name) && !_joins.hasMatch(m.name) && !hasSides.contains(m.id)) {
          // A drink by its name, logged as a meal or snack.
          fixes.add(TidyFix.kind(mealId: m.id!, name: m.name, date: m.date, kind: MealKind.drink));
        }
        final counted = m.quantity == 1 ? countIn(m.name) : null;
        if (counted case (final food, final count)) {
          fixes.add(TidyFix.quantity(mealId: m.id!, name: m.name, date: m.date, food: food, count: count));
        } else if ((m.quantity == 1 ? maybeCountIn(m.name) : null) case (final food, final count)) {
          const note = 'The number may be part of its name';
          fixes.add(TidyFix.quantity(mealId: m.id!, name: m.name, date: m.date, food: food, count: count, note: note));
        }
        if (withDrink == null && _combined.hasMatch(m.name) && !hasSides.contains(m.id)) {
          flags.add(TidyFlag(mealId: m.id!, name: m.name, date: m.date, reason: 'May be more than one food; the AI can split it'));
        }
        // Same food twice within a couple of minutes.
        if (i > 0 && day[i - 1].name.toLowerCase() == m.name.toLowerCase() && m.time.difference(day[i - 1].time).inMinutes.abs() <= 2) {
          flags.add(TidyFlag(mealId: m.id!, name: m.name, date: m.date, reason: 'Logged twice?'));
        }
        if (!m.isSide && m.price == null && food?.lastPrice != null && m.foodSource != 'free' && m.foodSource != 'homemade') {
          flags.add(TidyFlag(mealId: m.id!, name: m.name, date: m.date, reason: 'No price; usually \$${food!.lastPrice!.toStringAsFixed(2)}'));
        }
        if (m.price case final price? when price > 0) {
          final usual = food?.lastPrice;
          if (usual != null && usual > 0 && (price / m.quantity > usual * 2.5 || price / m.quantity < usual * 0.4)) {
            flags.add(TidyFlag(mealId: m.id!, name: m.name, date: m.date, reason: '\$${price.toStringAsFixed(2)}; usually \$${usual.toStringAsFixed(2)}'));
          }
        }
      }
    }
    // Meal or snack is the sitting's, so a food can be either; whether
    // it's a drink is the food's. Foods logged as both are settled by the
    // move to the new model (docs/adr/0001-what-a-food-entry-is.rst).
    final renames = await _renames({for (final m in meals) m.name});
    fixes.insertAll(0, renames);
    fixes.addAll(
      await _brandsInNames(
        {
          for (final m in meals)
            if (!m.placeOnly) m.name,
        },
        brands,
        skip: {for (final f in renames) f.name!},
      ),
    );
    return TidyReport(
      fixes: [
        for (final f in fixes)
          if (!skip.contains(f.key)) f,
      ],
      flags: [
        for (final f in flags)
          if (!skip.contains(f.key)) f,
      ],
    );
  }

  /// Names among [inRange] that start or end with a chain's name (or a
  /// brand the user's foods have) and say more: the brand comes out of
  /// the name and onto the food. A name that's only the brand stays.
  Future<List<TidyFix>> _brandsInNames(Set<String> inRange, Set<String> userBrands, {Set<String> skip = const {}}) async {
    final db = await _db.database;
    final counts = {
      for (final r in await db.rawQuery('SELECT name, COUNT(*) AS n FROM meal_entries GROUP BY name')) r['name'] as String: (r['n'] as num).toInt(),
    };
    final known = {...brandNames.keys, ...userBrands};
    return [
      for (final name in inRange.difference(skip))
        if (_brandIn(name, known) case (final to, final brand)) TidyFix.brandName(name: name, to: to, brand: brand, count: counts[name] ?? 1),
    ];
  }

  /// [name] without the brand it starts or ends with, and the brand.
  static (String, String)? _brandIn(String name, Iterable<String> brands) {
    (String, String)? best;
    for (final b in brands) {
      final to = withoutBrand(name, b, also: brandNames[b] ?? const []);
      if (to != null && (best == null || to.length > best.$1.length)) best = (to, b);
    }
    return best;
  }

  /// Names among [inRange] that are another name's food: each goes to the
  /// name used most, counting every entry.
  Future<List<TidyFix>> _renames(Set<String> inRange) async {
    final db = await _db.database;
    final groups = <String, List<(String, int)>>{};
    for (final r in await db.rawQuery('SELECT name, COUNT(*) AS n FROM meal_entries GROUP BY name')) {
      final name = r['name'] as String;
      final key = sameFoodKey(name);
      if (key.isEmpty) continue;
      (groups[key] ??= []).add((name, (r['n'] as num).toInt()));
    }
    final fixes = [
      for (final group in groups.values)
        if (group.length > 1)
          for (final (name, n) in group)
            if (inRange.contains(name) && name != _mostUsed(group)) TidyFix.rename(name: name, to: _mostUsed(group), count: n),
    ];

    // Names a letter or two off another's: the less used one goes to the
    // more used, when it's in range and not already going somewhere.
    final renamed = {for (final f in fixes) f.name};
    final keys = groups.keys.toList();
    int used(String key) => groups[key]!.fold(0, (s, e) => s + e.$2);
    for (final from in keys) {
      // The most used of its near names, if it's used more (a tie goes to
      // the first alphabetically, so only one of the two moves).
      bool beats(String k, String than) => used(k) > used(than) || (used(k) == used(than) && k.compareTo(than) < 0);
      String? to;
      for (final other in keys) {
        if (typoApart(from, other) && beats(other, to ?? from)) to = other;
      }
      if (to == null) continue;
      final target = _mostUsed(groups[to]!);
      for (final (name, n) in groups[from]!) {
        if (inRange.contains(name) && !renamed.contains(name)) {
          fixes.add(TidyFix.rename(name: name, to: target, count: n, typo: true));
          renamed.add(name);
        }
      }
    }
    return fixes;
  }

  /// Whether two [sameFoodKey]s are one word apart by a letter or two: the
  /// same words but one, which is 4 letters or longer and a letter off (two
  /// from 8 letters), from the same first letter. "chiken rice" and
  /// "chicken rice", not "kopi o" and "kopi c", "tang yuan" and "yuan
  /// yang", nor "2 egg" and "3 egg".
  static bool typoApart(String a, String b) {
    final x = a.split(' '), y = b.split(' ');
    if (x.length != y.length || a == b) return false;
    final onlyX = [...x], onlyY = [...y];
    for (final w in x) {
      if (onlyY.remove(w)) onlyX.remove(w);
    }
    if (onlyX.length != 1 || onlyY.length != 1) return false;
    final (p, q) = (onlyX.single, onlyY.single);
    // A slip rarely hits the first letter: "ring" and "wing" are two foods.
    if (p.length < 4 || q.length < 4 || p[0] != q[0] || RegExp(r'\d').hasMatch(p + q)) return false;
    final d = _distance(p, q);
    return d >= 1 && d <= (math.min(p.length, q.length) >= 8 ? 2 : 1);
  }

  /// Letters to add, drop, change or swap to make [a] into [b].
  static int _distance(String a, String b) {
    final d = List.generate(a.length + 1, (i) => List.generate(b.length + 1, (j) => i == 0 ? j : (j == 0 ? i : 0)));
    for (var i = 1; i <= a.length; i++) {
      for (var j = 1; j <= b.length; j++) {
        final cost = a[i - 1] == b[j - 1] ? 0 : 1;
        d[i][j] = math.min(math.min(d[i - 1][j] + 1, d[i][j - 1] + 1), d[i - 1][j - 1] + cost);
        if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) d[i][j] = math.min(d[i][j], d[i - 2][j - 2] + 1);
      }
    }
    return d[a.length][b.length];
  }

  /// The most used name, then the one in title case, then the first.
  static String _mostUsed(List<(String, int)> group) {
    final sorted = [...group]
      ..sort((a, b) {
        if (a.$2 != b.$2) return b.$2.compareTo(a.$2);
        final aTidy = tidyName(a.$1) == a.$1, bTidy = tidyName(b.$1) == b.$1;
        if (aTidy != bTidy) return aTidy ? -1 : 1;
        return a.$1.compareTo(b.$1);
      });
    return sorted.first.$1;
  }

  /// The meal a lone side most likely came with: the nearest non-side on
  /// its day, within half an hour when times are known.
  static MealEntry? _mainFor(MealEntry side, List<MealEntry> day) {
    MealEntry? best;
    var gap = 1 << 30;
    for (final m in day) {
      if (m.id == side.id || m.isSide || _sideLike.hasMatch(m.name) || m.isSnack != side.isSnack) continue;
      final g = m.time.difference(side.time).inMinutes.abs();
      if (side.timeKnown && m.timeKnown && g > 30) continue;
      if (g < gap) (best, gap) = (m, g);
    }
    return best;
  }

  /// Asks the AI about the foods' names (only the names are sent): meal or
  /// snack, several foods in one, and brand.
  Future<List<TidyFix>> askAi(
    AiClient ai,
    DateTime start,
    DateTime end, {
    TidyProgress? progress,
    void Function(String line)? log,
    bool Function()? stopped,
  }) async {
    final meals = [
      for (final m in await _meals(start, end))
        if (!m.isSide) m,
    ];
    final hasSides = {for (final m in await _meals(start, end)) ?m.sideOf};
    final brands = {for (final f in await CatalogRepository(_db).searchFoods('', limit: 1 << 20)) ?f.brand};
    // A place has no dish to ask about.
    final names = {
      for (final m in meals)
        if (!m.placeOnly && !Places.isPlace(m.name, also: brands) && !_ride.hasMatch(m.name)) m.name,
    }.toList();
    final foods = {for (final f in await CatalogRepository(_db).searchFoods('', limit: 1 << 20)) f.name.toLowerCase(): f};
    // Answers kept from earlier checks, so one cut short picks up where it
    // stopped; kept per prompt, as a new prompt asks something else.
    final prefs = await SharedPreferences.getInstance();
    final kept = switch (prefs.getString(_answersKey)) {
      final String json => (jsonDecode(json) as Map).cast<String, dynamic>(),
      null => <String, dynamic>{},
    };
    final answers = <String, Map<String, dynamic>>{
      for (final n in names)
        if (kept[n] case final Map<String, dynamic> a) n: a,
    };
    if (answers.isNotEmpty) log?.call('${answers.length} foods were asked about before; using those answers.');
    final asked = names.length;
    names.removeWhere(answers.containsKey);
    const size = 20;
    log?.call(asked > 0 && names.isEmpty ? 'Nothing new to ask.' : '${names.length} different foods to ask about, $size at a time.');
    var skippedInARow = 0;
    for (var i = 0; i < names.length; i += size) {
      if (stopped?.call() ?? false) {
        log?.call('Stopped after $i foods. Keeping what came back.');
        break;
      }
      final batch = names.sublist(i, math.min(i + size, names.length));
      final range = 'Foods ${i + 1}–${i + batch.length}';
      progress?.call(i, names.length);
      log?.call('$range: asking…');
      final String reply;
      final watch = Stopwatch()..start();
      try {
        reply = await _ask(ai, batch, range, log: log, stopped: stopped);
      } on AiException catch (e) {
        if (!e.canRetry) {
          log?.call('$range: ${e.message} Stopping; what came back is kept.');
          break;
        }
        skippedInARow++;
        if (skippedInARow >= 3) {
          log?.call('Three batches in a row failed, so the connection seems down. Stopping; what came back is kept. Check again later to carry on.');
          break;
        }
        log?.call('$range: skipped for now; the next check asks again.');
        continue;
      } on _Stopped {
        log?.call('Stopped after $i foods. Keeping what came back.');
        break;
      }
      skippedInARow = 0;
      final secs = (watch.elapsedMilliseconds / 1000).toStringAsFixed(1);
      try {
        final match = RegExp(r'\[.*\]', dotAll: true).firstMatch(reply);
        final list = match == null ? null : jsonDecode(match.group(0)!);
        if (list is List && list.length == batch.length) {
          final notes = <String>[];
          for (final (j, a) in list.indexed) {
            if (a is! Map<String, dynamic>) continue;
            answers[batch[j]] = a;
            kept[batch[j]] = a;
            if (_describe(batch[j], a) case final note?) notes.add(note);
          }
          await prefs.setString(_answersKey, jsonEncode(kept));
          log?.call('$range: answered in $secs s, ${notes.isEmpty ? 'nothing to change' : '${notes.length} to look at'}.');
          for (final n in notes) {
            log?.call('  $n');
          }
        } else {
          log?.call('$range: the reply didn’t match the list ($secs s); skipped.');
        }
      } on FormatException {
        log?.call('$range: the reply wasn’t readable; skipped.');
      }
    }
    progress?.call(names.length, names.length);
    final skip = await dismissed();
    final fixes = <TidyFix>[];
    final branded = <String>{};
    final counts = {
      for (final r in await (await _db.database).rawQuery('SELECT name, COUNT(*) AS n FROM meal_entries GROUP BY name'))
        r['name'] as String: (r['n'] as num).toInt(),
    };
    for (final m in meals) {
      final a = answers[m.name];
      if (a == null) continue;
      final (parts, kinds) = _parts(a);
      if (parts.length > 1 && !hasSides.contains(m.id)) {
        fixes.add(TidyFix.split(mealId: m.id!, name: m.name, date: m.date, parts: parts, kinds: kinds));
      }
      // A name with a food and a drink is split, not made a drink.
      if (a['kind'] case final kind? when (kind == MealKind.snack || (kind == MealKind.drink && drinkIn(m.name) == null)) && m.kind != kind) {
        fixes.add(TidyFix.kind(mealId: m.id!, name: m.name, date: m.date, kind: kind as String));
      }
      final brand = a['brand'];
      if (brand is String && brand.trim().isNotEmpty && branded.add(m.name.toLowerCase())) {
        // The brand in the name comes out of it; a name that's only the
        // brand keeps it, and its food gets the brand.
        final to = withoutBrand(m.name, brand.trim(), also: brandNames[brand.trim()] ?? const []);
        if (to != null) {
          fixes.add(TidyFix.brandName(name: m.name, to: to, brand: brand.trim(), count: counts[m.name] ?? 1));
        } else if (foods[m.name.toLowerCase()]?.brand == null) {
          fixes.add(TidyFix.brand(name: m.name, brand: brand.trim()));
        }
      }
    }
    return [
      for (final f in fixes)
        if (!skip.contains(f.key)) f.asGuess(),
    ];
  }

  /// How long to wait before each retry of a batch that failed in a way
  /// that may pass: a dropped connection, a timeout, a busy provider.
  static List<Duration> retryWaits = const [Duration(seconds: 5), Duration(seconds: 15), Duration(seconds: 45)];

  /// Asks about one batch, trying again after [retryWaits] when it fails in
  /// a way that may pass.
  static Future<String> _ask(AiClient ai, List<String> batch, String range, {void Function(String)? log, bool Function()? stopped}) async {
    for (var attempt = 0; ; attempt++) {
      try {
        return await ai.complete(system: _prompt, user: batch.join('\n'), quick: true, timeout: const Duration(seconds: 90));
      } on AiException catch (e) {
        if (!e.canRetry || attempt >= retryWaits.length) {
          log?.call('$range: failed: ${e.message}');
          rethrow;
        }
        final wait = retryWaits[attempt];
        log?.call('$range: failed: ${e.message} Trying again in ${wait.inSeconds} s…');
        // Waits in steps, so Stop doesn't wait out the whole delay.
        final until = DateTime.now().add(wait);
        while (DateTime.now().isBefore(until)) {
          if (stopped?.call() ?? false) throw const _Stopped();
          await Future<void>.delayed(const Duration(milliseconds: 250));
        }
      }
    }
  }

  /// An answer's parts, the meal first, with what each is (meal, snack or
  /// drink for the meal; side or drink for the rest), or no kinds when the
  /// answer didn't say. Parts come as names or as {"name", "kind"}.
  static (List<String>, List<String>) _parts(Map<String, dynamic> a) {
    final parts = <String>[], kinds = <String>[];
    for (final p in (a['parts'] as List?) ?? const []) {
      final (name, kind) = switch (p) {
        final String n => (n, null),
        {'name': final String n} => (n, p['kind']),
        _ => (null, null),
      };
      if (name == null || name.trim().isEmpty) continue;
      parts.add(tidyName(name.trim()));
      final first = kinds.isEmpty && parts.length == 1;
      kinds.add(switch (kind) {
        MealKind.drink => MealKind.drink,
        MealKind.meal || MealKind.snack when first => kind as String,
        _ when first => (a['kind'] is String && MealKind.all.contains(a['kind'])) ? a['kind'] as String : MealKind.meal,
        _ => Drinks.isDrink(name) ? MealKind.drink : TidyFix.sidePart,
      });
    }
    final said = ((a['parts'] as List?) ?? const []).any((p) => p is Map);
    return (parts, said ? kinds : const []);
  }

  /// What an answer suggests for [name], in a line, or null for nothing.
  static String? _describe(String name, Map<String, dynamic> a) {
    final parts = _parts(a).$1;
    final kind = a['kind'];
    final brand = a['brand'];
    final bits = [
      if (kind == MealKind.snack || kind == MealKind.drink) 'a $kind',
      if (parts.length > 1) parts.join(' + '),
      if (brand is String && brand.trim().isNotEmpty) brand.trim(),
    ];
    return bits.isEmpty ? null : '$name → ${bits.join(', ')}';
  }

  static const _prompt =
      'You tidy a food diary from Singapore. For each line (one food as logged) answer:\n'
      '- "kind": "meal", "snack" (desserts, bread, kueh, fruit, small bites) or "drink" (coffee, tea, juice, soft drinks, bubble tea, beer, wine).\n'
      '- "parts": only when the line joins separately ordered items: a meal with its sides and drinks, the main first, '
      'each {"name": ..., "kind": ...}: the main "meal", "snack" or "drink", each other "side" or "drink" '
      '("McSpicy with 4 pc nuggets and Coke" -> [{"name": "McSpicy", "kind": "meal"}, {"name": "4 pc nuggets", "kind": "side"}, {"name": "Coke", "kind": "drink"}]); '
      '[] for one dish even with "and"/"with" ("Fish and chips", "Chicken rice", "Maggi with egg").\n'
      '- "brand": the chain or brand it is clearly from ("McDonald\'s", "KFC", "Old Chang Kee"), or null for a generic dish.\n'
      'Reply with only a JSON array, one object per line in order: {"kind": ..., "parts": [...], "brand": ...}.';

  /// Suggestions from a file (made on a computer from an export), checked
  /// against what's here: a meal that's gone or renamed is left out.
  Future<List<TidyFix>> load(String json) async {
    final decoded = jsonDecode(json);
    final list = decoded is Map ? decoded['fixes'] : decoded;
    if (list is! List) throw const FormatException('Not a suggestions file');
    final db = await _db.database;
    final names = {
      for (final r in await db.query('meal_entries', columns: ['id', 'name'])) r['id'] as int: r['name'] as String,
    };
    final skip = await dismissed();
    return [
      for (final j in list.whereType<Map<String, dynamic>>())
        if (TidyFix.fromJson(j) case final fix?)
          if ((fix.mealId == null || names[fix.mealId]?.toLowerCase() == fix.name!.toLowerCase()) &&
              (fix.mainId == null || names.containsKey(fix.mainId)) &&
              !skip.contains(fix.key))
            fix.asGuess(),
    ];
  }

  /// Applies [fixes] in [TidyFix.types] order.
  /// Returns how many changed something.
  Future<int> apply(List<TidyFix> fixes, {TidyProgress? progress}) async {
    await _snapshot();
    final applied = await _apply(fixes, progress: progress);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_undoKey, jsonEncode({'at': DateTime.now().toIso8601String(), 'count': applied, 'print': await _fingerprint()}));
    return applied;
  }

  /// Applies one suggestion and notes the rows it changed, so it can be
  /// taken back on its own later ([takeBack]). Returns how many changed
  /// something (0 or 1) and the change.
  Future<(int, TidyChange)> applyOne(TidyFix fix) => applyTogether([fix]);

  /// [applyOne] for several at once (one food's entries), taken back
  /// together.
  Future<(int, TidyChange)> applyTogether(List<TidyFix> fixes) async {
    final before = await _rows();
    final applied = await apply(fixes);
    final after = await _rows();
    final was = <String, Map<int, Map<String, Object?>?>>{}, now = <String, Map<int, Map<String, Object?>?>>{};
    for (final t in _undoTables) {
      for (final id in {...before[t]!.keys, ...after[t]!.keys}) {
        final b = before[t]![id], a = after[t]![id];
        if (_same(b, a)) continue;
        (was[t] ??= {})[id] = b;
        (now[t] ??= {})[id] = a;
      }
    }
    return (applied, TidyChange(was, now));
  }

  /// Puts back the rows [change] changed, when they are still as it left
  /// them. False, and nothing touched, when one has changed since.
  Future<bool> takeBack(TidyChange change) async {
    final db = await _db.database;
    return db.transaction((txn) async {
      for (final MapEntry(key: t, value: rows) in change.after.entries) {
        for (final MapEntry(key: id, value: row) in rows.entries) {
          final current = await txn.query(t, where: 'id = ?', whereArgs: [id]);
          if (!_same(current.firstOrNull, row)) return false;
        }
      }
      for (final MapEntry(key: t, value: rows) in change.before.entries) {
        for (final MapEntry(key: id, value: row) in rows.entries) {
          if (row == null) {
            await txn.delete(t, where: 'id = ?', whereArgs: [id]);
          } else if (change.after[t]![id] == null) {
            await txn.insert(t, row);
          } else {
            await txn.update(t, row, where: 'id = ?', whereArgs: [id]);
          }
        }
      }
      return true;
    });
  }

  /// Offers dismissed suggestions again.
  Future<void> undismiss(Iterable<String> keys) async {
    final prefs = await SharedPreferences.getInstance();
    final drop = keys.toSet();
    await prefs.setStringList(_dismissedKey, [...?prefs.getStringList(_dismissedKey)?.where((k) => !drop.contains(k))]);
  }

  Future<Map<String, Map<int, Map<String, Object?>>>> _rows() async {
    final db = await _db.database;
    return {
      for (final t in _undoTables) t: {for (final r in await db.query(t)) r['id'] as int: r},
    };
  }

  static bool _same(Map<String, Object?>? a, Map<String, Object?>? b) => a == null || b == null ? a == b : jsonEncode(a) == jsonEncode(b);

  /// What Apply changes: meals, foods (with their other names) and, for a
  /// cab ride, spending.
  static const _undoTables = ['meal_entries', 'food_items', 'spending_entries'];
  static const _undoKey = 'tidy_undo_v1';

  /// Copies the tables Apply changes, so the last apply can be undone.
  Future<void> _snapshot() async {
    final db = await _db.database;
    await db.transaction((txn) async {
      for (final t in _undoTables) {
        await txn.execute('DROP TABLE IF EXISTS tidy_undo_$t');
        await txn.execute('CREATE TABLE tidy_undo_$t AS SELECT * FROM $t');
      }
    });
  }

  /// A sum of every row in the tables Apply changes, to tell whether
  /// anything has changed since.
  Future<String> _fingerprint() async {
    final db = await _db.database;
    var h = 0xcbf29ce484222325;
    for (final t in _undoTables) {
      for (final row in await db.rawQuery('SELECT * FROM $t ORDER BY id')) {
        for (final unit in jsonEncode(row).codeUnits) {
          h = ((h ^ unit) * 0x100000001b3) & 0xFFFFFFFFFFFF;
        }
      }
    }
    return h.toRadixString(16);
  }

  /// The last apply, if it can still be undone: when, how many entries,
  /// and whether anything was logged or changed since (then it can't).
  Future<({DateTime at, int count, bool changedSince})?> lastApply() async {
    final saved = (await SharedPreferences.getInstance()).getString(_undoKey);
    if (saved == null) return null;
    final j = jsonDecode(saved) as Map<String, dynamic>;
    return (at: DateTime.parse(j['at'] as String), count: j['count'] as int, changedSince: j['print'] != await _fingerprint());
  }

  /// Puts meals, foods and spending back as they were before the last
  /// apply. Only when nothing has changed since, so nothing newer is lost;
  /// false when it couldn't.
  Future<bool> undo() async {
    final last = await lastApply();
    if (last == null || last.changedSince) return false;
    final db = await _db.database;
    await db.transaction((txn) async {
      for (final t in _undoTables) {
        await txn.delete(t);
        await txn.execute('INSERT INTO $t SELECT * FROM tidy_undo_$t');
        await txn.execute('DROP TABLE tidy_undo_$t');
      }
    });
    await (await SharedPreferences.getInstance()).remove(_undoKey);
    return true;
  }

  static const _sessionKey = 'tidy_session_v1';

  /// Keeps a check's results, what's ticked and where you were, to pick up
  /// next time; null forgets it.
  static Future<void> saveSession(Map<String, Object?>? session) async {
    final prefs = await SharedPreferences.getInstance();
    session == null ? await prefs.remove(_sessionKey) : await prefs.setString(_sessionKey, jsonEncode(session));
  }

  static Future<Map<String, dynamic>?> loadSession() async {
    final saved = (await SharedPreferences.getInstance()).getString(_sessionKey);
    if (saved == null) return null;
    try {
      return jsonDecode(saved) as Map<String, dynamic>;
    } on FormatException {
      return null;
    }
  }

  Future<int> _apply(List<TidyFix> fixes, {TidyProgress? progress}) async {
    final catalog = CatalogRepository(_db);
    final db = await _db.database;
    final ordered = [for (final t in TidyFix.types) ...fixes.where((f) => f.type == t)];
    var applied = 0;
    for (final (i, fix) in ordered.indexed) {
      if (i % 25 == 0) progress?.call(i, ordered.length);
      final rows = fix.mealId == null ? const <Map<String, Object?>>[] : await db.query('meal_entries', where: 'id = ?', whereArgs: [fix.mealId]);
      final meal = rows.isEmpty ? null : MealEntry.fromMap(rows.single);
      switch (fix.type) {
        case TidyFix.brandType:
          // The foods its entries use, whatever their case; an entry logged
          // before the catalog may have none, and then gets one.
          final lower = fix.name!.trim().toLowerCase();
          final ids = {
            for (final r in await db.query('meal_entries', columns: ['food_item_id'], where: 'LOWER(TRIM(name)) = ?', whereArgs: [lower], distinct: true))
              ?r['food_item_id'] as int?,
            ?(await catalog.findFood(fix.name!))?.id,
          };
          var branded = false;
          for (final id in ids) {
            final food = await catalog.foodById(id);
            if (food != null && food.brand == null) {
              await catalog.saveFood(FoodItem(name: food.name, brand: fix.brand));
              branded = true;
            }
          }
          final unlinked = await db.query('meal_entries', columns: ['id'], where: 'LOWER(TRIM(name)) = ? AND food_item_id IS NULL', whereArgs: [lower]);
          if (unlinked.isNotEmpty) {
            final food = await catalog.findFood(fix.name!);
            final id = await catalog.saveFood(FoodItem(name: food?.name ?? fix.name!, brand: food?.brand == null ? fix.brand : null));
            await db.update('meal_entries', {'food_item_id': id}, where: 'LOWER(TRIM(name)) = ? AND food_item_id IS NULL', whereArgs: [lower]);
            branded = true;
          }
          if (branded) applied++;
        case TidyFix.kindType when meal != null && (!meal.isSide || fix.kind == MealKind.drink):
          // A drink is the food's, for all its entries.
          final food = meal.foodItemId ?? await catalog.saveFood(FoodItem(name: meal.name));
          if (meal.foodItemId == null) await db.update('meal_entries', {'food_item_id': food}, where: 'id = ?', whereArgs: [meal.id]);
          if (fix.kind == MealKind.drink) {
            await catalog.setDrink(food, drink: true, alcohol: Drinks.isAlcohol(meal.name));
          } else {
            if (meal.isDrink) await catalog.setDrink(food, drink: false);
            await db.update('meal_entries', {'kind': fix.kind}, where: "id = ? OR (side_of = ? AND kind != 'drink')", whereArgs: [meal.id, meal.id]);
          }
          applied++;
        case TidyFix.splitType when meal != null && !meal.isSide:
          // Foods first: the catalog has its own transactions.
          final foodIds = [for (final part in fix.parts) await catalog.saveFood(FoodItem(name: part))];
          final kinds = fix.splitKinds(meal.kind);
          final mainKind = kinds.first;
          final kcal = await catalog.foodCalories();
          await db.transaction((txn) async {
            // What came in its price goes on its plate, with its calories.
            final plate = [
              for (final (j, part) in fix.parts.indexed.skip(1))
                if (TidyFix.onPlate(kinds[j])) PlateChange.added(tidyName(part), kcal: kcal[foodIds[j]]),
            ];
            await txn.update(
              'meal_entries',
              {
                'name': tidyName(fix.parts.first),
                'food_item_id': foodIds.first,
                'kind': mainKind,
                if (mainKind == MealKind.drink) 'alcohol': Drinks.isAlcohol(fix.parts.first) ? 1 : 0,
                if (plate.isNotEmpty) 'changes': Plate.encodeChanges([...meal.changes, ...plate], meal.mods),
              },
              where: 'id = ?',
              whereArgs: [meal.id],
            );
            for (final (j, part) in fix.parts.indexed.skip(1)) {
              if (TidyFix.onPlate(kinds[j])) continue;
              final food = foodIds[j];
              await txn.insert(
                'meal_entries',
                (MealEntry(
                  date: meal.date,
                  time: meal.time,
                  name: tidyName(part),
                  foodSource: meal.foodSource,
                  foodItemId: food,
                  currency: meal.currency,
                  timeKnown: meal.timeKnown,
                  // Bought with it: a line in the same sitting, a drink or
                  // the sitting's food.
                  kind: TidyFix.ownKind(kinds[j]) == MealKind.drink || Drinks.isDrink(part)
                      ? MealKind.drink
                      : mainKind == MealKind.drink
                      ? MealKind.meal
                      : mainKind,
                  alcohol: (TidyFix.ownKind(kinds[j]) == MealKind.drink || Drinks.isDrink(part)) && Drinks.isAlcohol(part),
                  sideOf: meal.id,
                ).toMap())..remove('id'),
              );
            }
            await _dropUnusedFood(txn, meal.foodItemId);
          });
          applied++;
        case TidyFix.quantityType when meal != null && meal.quantity == 1:
          final food = await catalog.saveFood(FoodItem(name: fix.parts.first));
          await db.transaction((txn) async {
            await txn.update('meal_entries', {'name': fix.parts.first, 'food_item_id': food, 'quantity': fix.count}, where: 'id = ?', whereArgs: [meal.id]);
            if (meal.foodItemId != food) await _dropUnusedFood(txn, meal.foodItemId);
          });
          applied++;
        case TidyFix.rideType when meal != null && !meal.isSide:
          await SpendingRepository(_db).save(
            SpendingEntry(
              date: meal.date,
              time: meal.timeKnown ? meal.time : null,
              label: rideApp(meal.name),
              amount: meal.price ?? 0,
              currency: meal.currency,
              category: SpendingEntry.cab,
              notes: meal.price == null ? 'Fare not logged' : meal.notes,
              rawText: meal.rawText,
            ),
          );
          await _db.deleteMealEntry(meal.id!);
          applied++;
        case TidyFix.renameType:
          if (await _rename(fix.name!, fix.mainName!)) applied++;
        case TidyFix.brandNameType:
          // The name without its brand, and the brand on the food (one it
          // already has stays).
          if (await _rename(fix.name!, fix.mainName!, brand: fix.brand)) applied++;
        case TidyFix.placeType when meal != null && !meal.placeOnly:
          await db.update('meal_entries', {'place_only': 1}, where: 'id = ?', whereArgs: [meal.id]);
          applied++;
        case TidyFix.sideType when meal != null && !meal.isSide:
          final main = await db.query('meal_entries', where: 'id = ? AND side_of IS NULL', whereArgs: [fix.mainId]);
          if (main.isEmpty) break;
          final m = MealEntry.fromMap(main.single);
          // No price of its own: it came in the meal's price, so it goes on
          // that meal's plate, with its calories.
          if (meal.price == null && !meal.flagged && meal.notes == null) {
            final kcal = meal.caloriesWith(await catalog.foodCalories());
            await db.transaction((txn) async {
              final plate = [...m.changes, PlateChange.added(meal.name, count: meal.quantity, kcal: kcal)];
              await txn.update('meal_entries', {'changes': Plate.encodeChanges(plate, m.mods)}, where: 'id = ?', whereArgs: [m.id]);
              await txn.delete('meal_entries', where: 'id = ?', whereArgs: [meal.id]);
              await _dropUnusedFood(txn, meal.foodItemId);
            });
            applied++;
            break;
          }
          await db.update(
            'meal_entries',
            {
              'side_of': m.id,
              'time': m.time.toIso8601String(),
              // A drink stays a drink; other sides are what their meal is.
              'kind': meal.isDrink || Drinks.isDrink(meal.name) ? MealKind.drink : m.kind,
              if (!meal.isDrink && Drinks.isDrink(meal.name)) 'alcohol': Drinks.isAlcohol(meal.name) ? 1 : 0,
              'time_known': m.timeKnown ? 1 : 0,
            },
            where: 'id = ?',
            whereArgs: [meal.id],
          );
          applied++;
      }
    }
    progress?.call(ordered.length, ordered.length);
    return applied;
  }

  /// Every entry named [from] becomes [to]: one food, which keeps what it
  /// knows and takes what only [from]'s knew (and [brand], when it has
  /// none); [from] becomes another name for it. False when nothing is
  /// named [from] any more.
  Future<bool> _rename(String from, String to, {String? brand}) async {
    final catalog = CatalogRepository(_db);
    final db = await _db.database;
    final oldFoods = {
      for (final r in await db.query('meal_entries', columns: ['food_item_id'], where: 'name = ?', whereArgs: [from], distinct: true))
        ?r['food_item_id'] as int?,
    };
    if (oldFoods.isEmpty && (await db.query('meal_entries', where: 'name = ?', whereArgs: [from], limit: 1)).isEmpty) return false;
    final target = await catalog.findFood(to);
    final variant = oldFoods.isEmpty ? null : await catalog.foodById(oldFoods.first);
    // The food keeps what it knows; what only the other name knew
    // (calories, brand, price) comes along, and that name becomes an
    // alias, so typing it finds the food.
    final toId = await catalog.saveFood(
      FoodItem(
        name: to,
        aliases: [if (from.toLowerCase() != to.toLowerCase()) from],
        kcal: target?.kcal == null ? variant?.kcal : null,
        kcalSource: target?.kcal == null ? variant?.kcalSource : null,
        lastPrice: target?.lastPrice == null ? variant?.lastPrice : null,
        brand: target?.brand == null ? (brand ?? variant?.brand) : null,
      ),
    );
    await db.transaction((txn) async {
      await txn.update('meal_entries', {'name': to, 'food_item_id': toId}, where: 'name = ?', whereArgs: [from]);
      for (final id in oldFoods) {
        if (id != toId) await _dropUnusedFood(txn, id);
      }
    });
    return true;
  }

  static Future<void> _dropUnusedFood(dynamic txn, int? foodId) async {
    if (foodId == null) return;
    await txn.rawDelete('DELETE FROM food_items WHERE id = ? AND NOT EXISTS (SELECT 1 FROM meal_entries WHERE food_item_id = ?)', [foodId, foodId]);
  }
}

class _Stopped implements Exception {
  const _Stopped();
}

/// What applying one suggestion changed: each row before and after, by
/// table and id; null where there was none.
class TidyChange {
  const TidyChange(this.before, this.after);

  final Map<String, Map<int, Map<String, Object?>?>> before, after;
}
