import '../../meals/domain/drinks.dart';

/// A suggested change to past entries, to review and apply: a meal that
/// was a snack, a name that was several foods, a side logged on its own, a
/// quantity written in the name, a food's brand.
class TidyFix {
  const TidyFix._(
    this.type, {
    this.mealId,
    this.name,
    this.date,
    this.kind,
    this.parts = const [],
    this.mainId,
    this.mainName,
    this.brand,
    this.count,
    this.guess = false,
    this.typo = false,
    this.kinds = const [],
    this.mixed = false,
    this.note,
  });

  /// Meal [mealId] ([name]) was a [kind].
  /// [mixed]: the food is logged as different kinds, and this is the one
  /// it usually is ([note] says how often).
  const TidyFix.kind({required int mealId, required String name, DateTime? date, required String kind, bool mixed = false, String? note})
    : this._(kindType, mealId: mealId, name: name, date: date, kind: kind, mixed: mixed, note: note);

  /// Meal [mealId] ([name]) was [parts]: the first is the meal, the rest its
  /// sides. [kinds], when given, goes with [parts]: the meal's kind (meal,
  /// snack or drink), then [sidePart] or drink for each of the rest, or
  /// [ownPrefix] and a kind for one that's its own entry.
  const TidyFix.split({required int mealId, required String name, DateTime? date, required List<String> parts, List<String> kinds = const []})
    : this._(splitType, mealId: mealId, name: name, date: date, parts: parts, kinds: kinds);

  /// In [kinds], whether a part came in the entry's price, so it goes on
  /// its plate: a side, or its drink. A part tagged own (`own:snack`) had
  /// its own price, and is a line bought with it.
  static bool onPlate(String kind) => kind == sidePart || kind == 'drink';

  /// In [kinds], a part that's a side of the meal (not a drink).
  static const sidePart = 'side';

  /// In [kinds], a part that's its own entry, not a side: "own:snack".
  static const ownPrefix = 'own:';

  /// The kind of a part that's its own entry, or null for one with the meal.
  static String? ownKind(String tag) => tag.startsWith(ownPrefix) ? tag.substring(ownPrefix.length) : null;

  /// Meal [mealId] ([name]) was a side of [mainId] ([mainName]).
  const TidyFix.side({required int mealId, required String name, DateTime? date, required int mainId, required String mainName})
    : this._(sideType, mealId: mealId, name: name, date: date, mainId: mainId, mainName: mainName);

  /// Meal [mealId] ([name]) was [count] of [parts]'s one food: "2x Kopi".
  /// A [note] says why it may not be ("2 eggs" may be the dish's name), so
  /// it isn't ticked.
  TidyFix.quantity({required int mealId, required String name, DateTime? date, required String food, required int count, String? note})
    : this._(quantityType, mealId: mealId, name: name, date: date, parts: [food], count: count, note: note);

  /// Meal [mealId] ([name]) is only the place it was at.
  const TidyFix.place({required int mealId, required String name, DateTime? date}) : this._(placeType, mealId: mealId, name: name, date: date);

  /// Every entry named [name] is the food [mainName], named in another
  /// order or spelling ("Egg Plain" and "Plain Egg"); [count] entries.
  /// [typo]: the names differ by a letter or two, not only in order.
  const TidyFix.rename({required String name, required String to, required int count, bool typo = false})
    : this._(renameType, name: name, mainName: to, count: count, typo: typo);

  /// Meal [mealId] ([name]) was a cab ride, not food.
  const TidyFix.ride({required int mealId, required String name, DateTime? date}) : this._(rideType, mealId: mealId, name: name, date: date);

  /// Every entry named [name] is [to] from [brand]: the brand comes out of
  /// the name and onto the food ("McDonald's McSpicy" → McSpicy, from
  /// McDonald's); [count] entries.
  const TidyFix.brandName({required String name, required String to, required String brand, required int count})
    : this._(brandNameType, name: name, mainName: to, brand: brand, count: count);

  /// Food [name] is from [brand].
  const TidyFix.brand({required String name, required String brand}) : this._(brandType, name: name, brand: brand);

  static const kindType = 'kind',
      splitType = 'split',
      sideType = 'side',
      quantityType = 'quantity',
      placeType = 'place',
      renameType = 'rename',
      rideType = 'ride',
      brandType = 'brand',
      brandNameType = 'brandName';

  /// Applied in this order: names first, so one food has one name, then kinds, then splits and sides, so sides take
  /// their meal's kind, then quantities, then brands, so a food a split or
  /// a quantity made gets its own.
  static const types = [rideType, renameType, brandNameType, kindType, splitType, sideType, quantityType, placeType, brandType];

  static const titles = {
    kindType: 'Snacks and drinks, not meals',
    splitType: 'Several foods in one name',
    sideType: 'Part of a meal, logged on its own',
    quantityType: 'Quantities in the name',
    rideType: 'Cab rides, not food',
    renameType: 'Same food, different names',
    placeType: 'Just the place, no dish',
    brandType: 'Brands',
    brandNameType: 'Brand in the name',
  };

  final String type;
  final int? mealId;
  final String? name;
  final DateTime? date;
  final String? kind;
  final List<String> parts;
  final int? mainId;
  final String? mainName;
  final String? brand;
  final int? count;

  /// For a split: what each part is (see [TidyFix.split]); empty for the
  /// usual (the meal as logged, drinks by name, the rest sides).
  final List<String> kinds;

  /// A kind suggested because the food is logged as different kinds.
  final bool mixed;

  /// Why, in a line: "Usually a drink: 20 of 23 times".
  final String? note;

  /// The same suggestion for another entry of the same food ([other]'s
  /// entry, day and key).
  TidyFix onEntry(TidyFix other) => TidyFix._(
    type,
    mealId: other.mealId,
    name: other.name,
    date: other.date,
    kind: kind,
    parts: parts,
    mainId: other.mainId,
    mainName: other.mainName,
    brand: brand,
    count: count,
    guess: guess,
    typo: typo,
    kinds: kinds,
    mixed: mixed,
    note: note,
  );

  /// Suggestions about entries of the same food that suggest the same, so
  /// they're answered once: a group a food, in [fixes]' order. Sides (each
  /// with its own meal) and suggestions by name stay one each.
  static List<List<TidyFix>> together(Iterable<TidyFix> fixes) {
    final groups = <String, List<TidyFix>>{};
    for (final f in fixes) {
      final alone = f.mealId == null || f.type == sideType;
      (groups[alone ? f.key : '${f.type}|${f.mixed}|${f.name?.toLowerCase()}'] ??= []).add(f);
    }
    return groups.values.toList();
  }

  /// [kinds], or the usual ones when none were given; [mealKind] is the
  /// entry's kind as logged.
  List<String> splitKinds([String mealKind = 'meal']) =>
      kinds.length == parts.length && parts.isNotEmpty ? kinds : [mealKind, for (final p in parts.skip(1)) Drinks.isDrink(p) ? 'drink' : sidePart];

  /// Suggested by the AI (or a suggestions file) rather than by a rule:
  /// likelier to be wrong, so not ticked until the user says yes.
  final bool guess;

  /// A rename for a name a letter or two off another ("Chiken rice"):
  /// maybe a typo, maybe another food, so not ticked.
  final bool typo;

  /// Waits for a yes rather than being ticked: the AI's guesses, maybe
  /// typos, mixed kinds, maybe-counts, renames and brands out of names.
  bool get askFirst => guess || typo || mixed || (type == quantityType && note != null) || type == renameType || type == brandNameType || type == rideType;

  /// The same suggestion, marked as the AI's.
  TidyFix asGuess() => TidyFix._(
    type,
    mealId: mealId,
    name: name,
    date: date,
    kind: kind,
    parts: parts,
    mainId: mainId,
    mainName: mainName,
    brand: brand,
    count: count,
    guess: true,
    typo: typo,
    kinds: kinds,
    mixed: mixed,
    note: note,
  );

  /// Identifies it, so a dismissed one isn't offered again.
  String get key => switch (type) {
    brandType => 'brand:${name?.toLowerCase()}',
    renameType => 'rename:${name?.toLowerCase()}',
    brandNameType => 'brandName:${name?.toLowerCase()}',
    _ => '$type:$mealId',
  };

  /// What it changes, in a line.
  String get label => switch (type) {
    kindType => '$name → a $kind',
    splitType => () {
      final k = splitKinds();
      String part(int i, String p) => i == 0
          ? (kinds.isNotEmpty && k[0] != 'meal' ? '$p (${k[0]})' : p)
          : switch (ownKind(k[i])) {
              final own? => '$p (own $own)',
              _ => k[i] == 'drink' ? '$p (drink)' : p,
            };
      return '$name → ${[for (final (i, p) in parts.indexed) part(i, p)].join(' + ')}';
    }(),
    sideType => '$name → part of $mainName',
    quantityType => '$name → $count × ${parts.first}',
    placeType => '$name → a meal there, dish unknown',
    rideType => '$name → a cab ride',
    renameType => '$name → $mainName (${count == 1 ? '1 entry' : '$count entries'})',
    brandNameType => '$name → $mainName, from $brand (${count == 1 ? '1 entry' : '$count entries'})',
    _ => '$name → $brand',
  };

  Map<String, Object?> toJson() => {
    'type': type,
    'meal': ?mealId,
    'name': ?name,
    if (date != null) 'date': date!.toIso8601String().substring(0, 10),
    'kind': ?kind,
    if (parts.isNotEmpty) 'parts': parts,
    if (kinds.isNotEmpty) 'kinds': kinds,
    'of': ?mainId,
    'ofName': ?mainName,
    'brand': ?brand,
    'count': ?count,
    if (type == renameType || type == brandNameType) 'to': mainName,
    if (guess) 'guess': true,
    if (typo) 'typo': true,
    if (mixed) 'mixed': true,
    'note': ?note,
  };

  /// One from a suggestions file, or null when it doesn't make sense.
  static TidyFix? fromJson(Map<String, dynamic> j) {
    final name = j['name'];
    if (name is! String || name.trim().isEmpty) return null;
    final date = switch (j['date']) {
      final String d => DateTime.tryParse(d),
      _ => null,
    };
    final meal = j['meal'];
    final fix = _fromJson(j, name, date, meal);
    if (fix == null) return null;
    final marked = j['typo'] == true && fix.type == renameType ? TidyFix.rename(name: fix.name!, to: fix.mainName!, count: fix.count ?? 0, typo: true) : fix;
    return j['guess'] == true ? marked.asGuess() : marked;
  }

  static TidyFix _split(int meal, String name, DateTime? date, List<String> parts, Object? kinds) {
    final k = [
      for (final x in kinds is List ? kinds : const [])
        if (x is String) x,
    ];
    final valid =
        k.length == parts.length &&
        const {'meal', 'snack', 'drink'}.contains(k.first) &&
        k.skip(1).every((x) => x == sidePart || x == 'drink' || const {'meal', 'snack', 'drink'}.contains(ownKind(x)));
    return TidyFix.split(mealId: meal, name: name, date: date, parts: parts, kinds: valid ? k : const []);
  }

  static TidyFix? _fromJson(Map<String, dynamic> j, String name, DateTime? date, Object? meal) {
    return switch (j['type']) {
      kindType when meal is int && (j['kind'] == 'meal' || j['kind'] == 'snack' || j['kind'] == 'drink') => TidyFix.kind(
        mealId: meal,
        name: name,
        date: date,
        kind: j['kind'] as String,
        mixed: j['mixed'] == true,
        note: j['note'] is String ? j['note'] as String : null,
      ),
      splitType when meal is int && j['parts'] is List && (j['parts'] as List).whereType<String>().length > 1 => _split(meal, name, date, [
        for (final p in j['parts'] as List)
          if (p is String && p.trim().isNotEmpty) p.trim(),
      ], j['kinds']),
      sideType when meal is int && j['of'] is int => TidyFix.side(
        mealId: meal,
        name: name,
        date: date,
        mainId: j['of'] as int,
        mainName: (j['ofName'] as String?) ?? 'its meal',
      ),
      quantityType when meal is int && j['count'] is int && (j['count'] as int) > 1 && j['parts'] is List && (j['parts'] as List).firstOrNull is String =>
        TidyFix.quantity(
          mealId: meal,
          name: name,
          date: date,
          food: ((j['parts'] as List).first as String).trim(),
          count: j['count'] as int,
          note: j['note'] is String ? j['note'] as String : null,
        ),
      renameType when j['to'] is String && (j['to'] as String).trim().isNotEmpty => TidyFix.rename(
        name: name,
        to: (j['to'] as String).trim(),
        count: j['count'] is int ? j['count'] as int : 0,
      ),
      rideType when meal is int => TidyFix.ride(mealId: meal, name: name, date: date),
      placeType when meal is int => TidyFix.place(mealId: meal, name: name, date: date),
      brandNameType when j['to'] is String && (j['to'] as String).trim().isNotEmpty && j['brand'] is String && (j['brand'] as String).trim().isNotEmpty =>
        TidyFix.brandName(name: name, to: (j['to'] as String).trim(), brand: (j['brand'] as String).trim(), count: j['count'] is int ? j['count'] as int : 0),
      brandType when j['brand'] is String && (j['brand'] as String).trim().isNotEmpty => TidyFix.brand(name: name, brand: (j['brand'] as String).trim()),
      _ => null,
    };
  }
}

/// An entry worth a look, with why: no price when the food usually has
/// one, a possible duplicate, a price far from usual.
class TidyFlag {
  const TidyFlag({required this.mealId, required this.name, required this.date, required this.reason});

  final int mealId;
  final String name;
  final DateTime date;
  final String reason;

  String get key => 'flag:$mealId:$reason';

  Map<String, Object?> toJson() => {'meal': mealId, 'name': name, 'date': date.toIso8601String(), 'reason': reason};

  static TidyFlag? fromJson(Map<String, dynamic> j) => switch (j) {
    {'meal': final int meal, 'name': final String name, 'date': final String date, 'reason': final String reason} when DateTime.tryParse(date) != null =>
      TidyFlag(mealId: meal, name: name, date: DateTime.parse(date), reason: reason),
    _ => null,
  };
}

/// What a check found.
class TidyReport {
  const TidyReport({this.fixes = const [], this.flags = const []});

  final List<TidyFix> fixes;
  final List<TidyFlag> flags;

  bool get isEmpty => fixes.isEmpty && flags.isEmpty;

  Map<String, Object?> toJson() => {
    'fixes': [for (final f in fixes) f.toJson()],
    'flags': [for (final f in flags) f.toJson()],
  };

  static TidyReport fromJson(Map<String, dynamic> j) => TidyReport(
    fixes: [
      for (final f in (j['fixes'] as List? ?? const []))
        if (f is Map<String, dynamic>) ?TidyFix.fromJson(f),
    ],
    flags: [
      for (final f in (j['flags'] as List? ?? const []))
        if (f is Map<String, dynamic>) ?TidyFlag.fromJson(f),
    ],
  );
}
