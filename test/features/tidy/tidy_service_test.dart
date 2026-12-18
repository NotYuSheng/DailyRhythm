import 'dart:convert';

import 'package:daily_rhythm/features/ai/data/ai_client.dart';
import 'package:daily_rhythm/features/meals/data/models/food_item.dart';
import 'package:daily_rhythm/features/meals/data/models/meal_entry.dart';
import 'package:daily_rhythm/features/garden/data/garden_repository.dart';
import 'package:daily_rhythm/features/meals/domain/diet_score.dart';
import 'package:daily_rhythm/features/meals/domain/places.dart';
import 'package:daily_rhythm/features/tidy/data/tidy_service.dart';
import 'package:daily_rhythm/shared/models/spending_entry.dart';
import 'package:daily_rhythm/shared/services/database/repositories/spending_repository.dart';
import 'package:daily_rhythm/features/tidy/domain/tidy_item.dart';
import 'package:daily_rhythm/shared/services/database/database_service.dart';
import 'package:daily_rhythm/shared/services/database/repositories/catalog_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/test_database.dart';

void main() {
  late DatabaseService db;
  late TidyService tidy;
  final day = DateTime(2026, 10, 14);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await openTestDatabase();
    tidy = TidyService(db);
  });
  tearDown(closeTestDatabase);

  Future<int> meal(String name, {int hour = 12, int minute = 0, double? price, int? foodId}) =>
      db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, hour, minute), name: name, price: price, foodItemId: foodId));

  test('finds a side logged on its own, a double entry and a missing usual price', () async {
    final laksaFood = await CatalogRepository(db).saveFood(FoodItem(name: 'Laksa', lastPrice: 5));
    final burger = await meal('McSpicy', price: 6.5);
    await meal('Fries', minute: 3);
    await meal('Laksa', hour: 19, foodId: laksaFood);
    await meal('Laksa', hour: 19, minute: 1, foodId: laksaFood, price: 5);
    final report = await tidy.check(day, day);
    expect([for (final f in report.fixes) (f.type, f.name, f.mainId)], [(TidyFix.sideType, 'Fries', burger)]);
    expect([for (final f in report.flags) f.reason], containsAll(['Logged twice?', 'No price; usually \$5.00']));

    await tidy.dismiss([report.fixes.single.key]);
    expect((await tidy.check(day, day)).fixes, isEmpty, reason: 'dismissed stays dismissed');
  });

  test('a drink logged as a meal is suggested as a drink, and applies with its alcohol', () async {
    await meal('Teh Peng');
    final wine = await meal('Red Wine', hour: 20);
    final fixes = (await tidy.check(day, day)).fixes;
    expect([for (final f in fixes) (f.type, f.name, f.kind)], [(TidyFix.kindType, 'Teh Peng', MealKind.drink), (TidyFix.kindType, 'Red Wine', MealKind.drink)]);
    await tidy.apply(fixes);
    final saved = (await db.getMealEntry(wine))!;
    expect((saved.kind, saved.alcohol), (MealKind.drink, true));
  });

  test('what a rule finds is not a guess; the AI’s and a file’s are', () async {
    final kopi = await meal('Teh Peng');
    expect((await tidy.check(day, day)).fixes.single.guess, isFalse);
    final loaded = await tidy.load(
      jsonEncode({
        'fixes': [
          {'type': 'kind', 'meal': kopi, 'name': 'Teh Peng', 'kind': 'drink'},
        ],
      }),
    );
    expect(loaded.single.guess, isTrue);
  });

  test('a suggestions file applies: brand, snack, split and side', () async {
    final chop = await meal('Chicken chop w coleslaw', price: 9);
    final kopi = await meal('Kopi', hour: 15);
    final burger = await meal('McSpicy', hour: 19);
    final wings = await meal('McWings', hour: 19, minute: 2);
    final gone = await meal('Renamed since', hour: 20);
    await db.updateMealEntry((await db.getMealEntry(gone))!.copyWith(name: 'Something else'));
    final file = jsonEncode({
      'fixes': [
        {
          'type': 'split',
          'meal': chop,
          'name': 'Chicken chop w coleslaw',
          'parts': ['Chicken chop', 'Coleslaw'],
        },
        {'type': 'kind', 'meal': kopi, 'name': 'Kopi', 'kind': 'snack'},
        {'type': 'side', 'meal': wings, 'name': 'McWings', 'of': burger, 'ofName': 'McSpicy'},
        {'type': 'brand', 'name': 'McSpicy', 'brand': 'McDonald’s'},
        {'type': 'brand', 'name': 'Coleslaw', 'brand': 'KFC'},
        {'type': 'kind', 'meal': gone, 'name': 'Renamed since', 'kind': 'snack'},
        {'type': 'nonsense'},
      ],
    });
    final fixes = await tidy.load(file);
    expect(fixes.length, 5, reason: 'the renamed meal and the nonsense are left out');
    await CatalogRepository(db).saveFood(FoodItem(name: 'McSpicy'));
    expect(await tidy.apply(fixes), 5, reason: 'Coleslaw is made by the split, before its brand');

    final meals = await db.getMealEntriesByDate(day);
    final main = meals.firstWhere((m) => m.id == chop);
    final side = meals.firstWhere((m) => m.sideOf == chop);
    expect((main.name, main.price, side.name, side.price), ('Chicken Chop', 9.0, 'Coleslaw', null));
    expect(meals.firstWhere((m) => m.id == kopi).kind, MealKind.snack);
    final w = meals.firstWhere((m) => m.id == wings);
    expect((w.sideOf, w.time), (burger, DateTime(2026, 10, 14, 19)));
    expect((await CatalogRepository(db).findFood('McSpicy'))!.brand, 'McDonald’s');
    expect(await CatalogRepository(db).findFood('Chicken chop w coleslaw'), isNull, reason: 'the old food goes');
  });

  test('a count in the name becomes the quantity; a bare number waits for a yes', () async {
    final kopi = await meal('2x Kopi', price: 3.4);
    await meal('Teh x 3', hour: 15);
    await meal('4 pc nuggets', hour: 19);
    await meal('3 in 1 coffee', hour: 20);
    await meal('2 eggs', hour: 8);
    await meal('Two kaya toast', hour: 9);
    final report = await tidy.check(day, day);
    final counts = [
      for (final f in report.fixes)
        if (f.type == TidyFix.quantityType) (f.label, f.askFirst),
    ];
    expect(counts, [('2 eggs → 2 × Eggs', true), ('Two kaya toast → 2 × Kaya Toast', true), ('2x Kopi → 2 × Kopi', false), ('Teh x 3 → 3 × Teh', false)]);
    expect(report.flags.where((f) => f.reason.startsWith('A number')), isEmpty);

    await tidy.apply([
      for (final f in report.fixes)
        if (f.type == TidyFix.quantityType) f,
    ]);
    final saved = (await db.getMealEntry(kopi))!;
    expect((saved.name, saved.quantity, saved.price), ('Kopi', 2, 3.4));
    expect(TidyService.countIn('Kopi (2)'), ('Kopi', 2));
    expect(TidyService.countIn('McNuggets 6pc'), isNull);
    expect(TidyService.maybeCountIn('7 Up'), isNull);
    expect(TidyService.maybeCountIn('500 ml milo'), isNull);
    expect(TidyService.maybeCountIn('2 pcs prata'), isNull);
    expect(TidyService.maybeCountIn('twelve wings'), ('Wings', 12));
  });

  test('a flag is kept until cleared, and goes out and back in the backup', () async {
    final id = await meal('Chicken rice');
    await db.setMealFlag(id, 'Quantity, Sides: two eggs');
    expect([for (final m in await db.flaggedMeals()) (m.name, m.flag)], [('Chicken rice', 'Quantity, Sides: two eggs')]);
    final edited = (await db.getMealEntry(id))!.copyWith(price: 4.5);
    await db.updateMealEntry(edited);
    expect((await db.getMealEntry(id))!.flag, 'Quantity, Sides: two eggs', reason: 'editing keeps it');
    await db.setMealFlag(id, null);
    expect(await db.flaggedMeals(), isEmpty);
  });
  test('a meal with its drink in the name splits off the drink, which stays a drink', () async {
    final fish = await meal('Fillet o fish with milo', price: 6.1);
    await meal('Fish and chips with coke', hour: 19);
    await meal('Teh Peng', hour: 15);
    await meal('Fish and chips', hour: 20);
    final fixes = (await tidy.check(day, day)).fixes;
    expect(
      [for (final f in fixes) f.label],
      unorderedEquals([
        'Fillet o fish with milo → Fillet O Fish + Milo (drink)',
        'Teh Peng → a drink',
        'Fish and chips with coke → Fish and Chips + Coke (drink)',
      ]),
    );
    await tidy.apply(fixes);
    final rows = await db.getMealEntriesByDate(day);
    final milo = rows.firstWhere((m) => m.name == 'Milo');
    expect((milo.sideOf, milo.kind), (fish, MealKind.drink));
    expect((await db.getMealEntry(fish))!.kind, MealKind.meal);
  });

  test('a drink logged on its own joins its meal as a drink', () async {
    final burger = await meal('Fillet o fish');
    final milo = await meal('Milo', minute: 2);
    final fixes = (await tidy.check(day, day)).fixes;
    await tidy.apply(fixes);
    final saved = (await db.getMealEntry(milo))!;
    expect((saved.sideOf, saved.kind), (burger, MealKind.drink));
  });

  test('asking the AI logs each batch as it goes, and stops when asked', () async {
    for (var i = 0; i < 25; i++) {
      await meal('Food $i', minute: i);
    }
    final lines = <String>[];
    var batches = 0;
    final ai = _FakeAi((user) {
      batches++;
      final n = user.split('\n').length;
      return jsonEncode([
        for (var i = 0; i < n; i++) i == 0 ? {'kind': 'drink', 'parts': [], 'brand': null} : {'kind': 'meal', 'parts': [], 'brand': null},
      ]);
    });
    final fixes = await tidy.askAi(ai, day, day, log: lines.add);
    expect(batches, 2);
    expect(lines.first, '25 different foods to ask about, 20 at a time.');
    expect(lines, contains(matches(RegExp(r'^Foods 1–20: answered in [\d.]+ s, 1 to look at\.$'))));
    expect(lines.where((l) => l.startsWith('  ') && l.endsWith('→ a drink')).length, 2);
    expect(fixes.length, 2);

    lines.clear();
    batches = 0;
    expect((await tidy.askAi(ai, day, day, log: lines.add)).length, 2, reason: 'the kept answers still suggest');
    expect(batches, 0, reason: 'asked before, so not again');
    expect(lines, ['25 foods were asked about before; using those answers.', 'Nothing new to ask.']);

    await TidyService.forgetAnswers();
    lines.clear();
    await tidy.askAi(ai, day, day, log: lines.add, stopped: () => batches == 1);
    expect(batches, 1);
    expect(lines.last, 'Stopped after 20 foods. Keeping what came back.');

    // Cut short, the next check asks only about the rest.
    lines.clear();
    batches = 0;
    await tidy.askAi(ai, day, day, log: lines.add);
    expect(batches, 1);
    expect(lines.take(2), ['20 foods were asked about before; using those answers.', '5 different foods to ask about, 20 at a time.']);
  });
  test('a meal that is only a restaurant becomes a meal there: a typical meal’s calories, not scored', () async {
    final dtf = await meal('din tai fung', price: 32);
    await meal('Laksa', hour: 19);
    await meal('Milo', hour: 15);
    final fixes = [
      for (final f in (await tidy.check(day, day)).fixes)
        if (f.type == TidyFix.placeType) f,
    ];
    expect([for (final f in fixes) f.label], ['din tai fung → a meal there, dish unknown']);
    await tidy.apply(fixes);
    final saved = (await db.getMealEntry(dtf))!;
    expect(saved.placeOnly, isTrue);
    expect(saved.caloriesWith(const {}), Places.typicalKcal);
    expect((await tidy.check(day, day)).fixes.where((f) => f.type == TidyFix.placeType), isEmpty);
    final log = (await GardenRepository(db).logsInRange(day, day)).single;
    expect(log.diet, DietScore.forDay([('Laksa', null, null), ('Milo', null, null)]), reason: 'not the place');
    expect(Places.isPlace("McDonald's (Jem)"), isTrue);
    expect(Places.isPlace('Fillet o fish'), isFalse);
    expect(Places.isPlace('Wok Hey', also: ['Wok Hey']), isTrue);
  });
  test('a dropped connection is tried again; if it stays down, what came back is kept', () async {
    TidyService.retryWaits = const [Duration.zero, Duration.zero];
    addTearDown(() => TidyService.retryWaits = const [Duration(seconds: 5), Duration(seconds: 15), Duration(seconds: 45)]);
    for (var i = 0; i < 70; i++) {
      await meal('Food $i', minute: i % 60, hour: 8 + i ~/ 60);
    }
    String answer(String user) => jsonEncode([
      for (final _ in user.split('\n')) {'kind': 'drink', 'parts': [], 'brand': null},
    ]);
    var calls = 0;
    // Fails once, then answers the first batch; then the connection is gone.
    final ai = _FakeAi((user) {
      calls++;
      if (calls == 1 || calls > 2) throw const AiException('Couldn’t reach the AI (Connection reset).', canRetry: true);
      return answer(user);
    });
    final lines = <String>[];
    final fixes = await tidy.askAi(ai, day, day, log: lines.add);
    expect(fixes.length, 20, reason: 'the first batch came back');
    expect(lines, contains('Foods 1–20: failed: Couldn’t reach the AI (Connection reset). Trying again in 0 s…'));
    expect(lines.last, startsWith('Three batches in a row failed'));

    // Back online: only the rest is asked.
    final asked = <int>[];
    final back = _FakeAi((user) {
      asked.add(user.split('\n').length);
      return answer(user);
    });
    expect((await tidy.askAi(back, day, day)).length, 70);
    expect(asked, [20, 20, 10]);

    // A refused key stops at once, keeping what there is.
    await TidyService.forgetAnswers();
    lines.clear();
    final refused = _FakeAi((_) => throw const AiException('The provider refused the API key.'));
    expect(await tidy.askAi(refused, day, day, log: lines.add), isEmpty);
    expect(lines.last, 'Foods 1–20: The provider refused the API key. Stopping; what came back is kept.');
  });
  test('one food under names in another order goes to the name used most, keeping what it knew', () async {
    final can = await CatalogRepository(db).saveFood(FoodItem(name: 'Can Coconut Juice', lastPrice: 1.5, brand: 'Pokka'));
    await meal('Coconut Juice Can', hour: 8);
    await meal('Coconut Juice Can', hour: 9);
    final odd = await meal('Can Coconut Juice', hour: 10, foodId: can);
    await meal('Korean BBQ Chicken W/rice', hour: 12);
    await meal('Korean BBQ Chicken with Rice', hour: 13);
    await meal('Korean BBQ Chicken with Rice', hour: 14);
    await meal('Egg Fried Rice', hour: 19);
    final fixes = [
      for (final f in (await tidy.check(day, day)).fixes)
        if (f.type == TidyFix.renameType) f,
    ];
    expect([
      for (final f in fixes) f.label,
    ], unorderedEquals(['Can Coconut Juice → Coconut Juice Can (1 entry)', 'Korean BBQ Chicken W/rice → Korean BBQ Chicken with Rice (1 entry)']));
    expect(TidyService.sameFoodKey('Fried Egg Rice'), TidyService.sameFoodKey('Egg Fried Rice'), reason: 'same words; the user decides');
    expect(TidyService.sameFoodKey('Dumplings Ban Mian'), TidyService.sameFoodKey('ban mian dumpling'));

    await tidy.apply(fixes);
    final saved = (await db.getMealEntry(odd))!;
    expect(saved.name, 'Coconut Juice Can');
    final food = (await CatalogRepository(db).foodById(saved.foodItemId!))!;
    expect((food.name, food.brand, food.lastPrice), ('Coconut Juice Can', 'Pokka', 1.5));
    expect((await CatalogRepository(db).findFood('Can Coconut Juice'))?.name, 'Coconut Juice Can', reason: 'the old name finds it');
    expect([
      for (final f in (await tidy.check(day, day)).fixes)
        if (f.type == TidyFix.renameType) f,
    ], isEmpty);
  });
  test('a name a letter or two off goes to the most used, marked as a maybe', () async {
    for (final (name, n) in [
      ('Mee hoon kuey', 3),
      ('Mee hoon kueh', 1),
      ('Mee hoon kuek', 1),
      ('Brocolli', 1),
      ('Broccoli', 2),
      ('Tang yuan', 2),
      ('Yuan yang', 1),
      ('Kopi O', 2),
      ('Kopi C', 1),
    ]) {
      for (var i = 0; i < n; i++) {
        await meal(name, hour: 8 + i);
      }
    }
    final fixes = [
      for (final f in (await tidy.check(day, day)).fixes)
        if (f.type == TidyFix.renameType) f,
    ];
    expect(
      [for (final f in fixes) (f.label, f.typo)],
      unorderedEquals([
        ('Mee hoon kueh → Mee hoon kuey (1 entry)', true),
        ('Mee hoon kuek → Mee hoon kuey (1 entry)', true),
        ('Brocolli → Broccoli (1 entry)', true),
      ]),
      reason: 'not tang yuan and yuan yang, nor kopi O and C',
    );
    expect(TidyService.typoApart('chiken rice', 'chicken rice'), isTrue);
    expect(TidyService.typoApart('chicken ring', 'chicken wing'), isFalse);
    expect(TidyService.typoApart('2 egg', '3 egg'), isFalse);
  });
  test('the last apply can be undone, unless something changed since', () async {
    final cab = await meal('Grab', hour: 23, price: 11);
    final teh = await meal('Teh Peng', hour: 9);
    final fixes = (await tidy.check(day, day)).fixes;
    expect(await tidy.apply(fixes), fixes.length);
    expect(await db.getMealEntry(cab), isNull, reason: 'the ride left the meals');
    expect((await tidy.lastApply())!.changedSince, isFalse);

    expect(await tidy.undo(), isTrue);
    expect((await db.getMealEntry(cab))!.name, 'Grab');
    expect((await db.getMealEntry(teh))!.kind, MealKind.meal);
    expect(await SpendingRepository(db).inRange(day, day), isEmpty);
    expect(await tidy.lastApply(), isNull, reason: 'only once');

    // Logging after an apply would be lost, so undo is off.
    await tidy.apply((await tidy.check(day, day)).fixes);
    await meal('Laksa', hour: 13);
    expect((await tidy.lastApply())!.changedSince, isTrue);
    expect(await tidy.undo(), isFalse);
    expect((await db.getMealEntry(teh))!.kind, MealKind.drink, reason: 'left as applied');
  });

  test('a cab logged as a meal becomes a cab ride with its fare', () async {
    final cab = await meal('Cab', hour: 23, price: 11);
    await meal('Grab', hour: 8);
    await meal('Fish Ball Noodles Grab', hour: 12, price: 8.8);
    final fixes = [
      for (final f in (await tidy.check(day, day)).fixes)
        if (f.type == TidyFix.rideType) f,
    ];
    expect([for (final f in fixes) f.label], unorderedEquals(['Cab → a cab ride', 'Grab → a cab ride']));
    await tidy.apply(fixes);
    expect(await db.getMealEntry(cab), isNull);
    final rides = await SpendingRepository(db).forDay(day);
    expect([for (final r in rides) (r.label, r.amount, r.category)], unorderedEquals([('Cab', 11.0, SpendingEntry.cab), ('Grab', 0.0, SpendingEntry.cab)]));
    expect(rides.firstWhere((r) => r.label == 'Grab').notes, 'Fare not logged');
    expect((await db.getMealEntriesByDate(day)).single.name, 'Fish Ball Noodles Grab', reason: 'a delivery stays food');
  });
  test('a brand applies to entries with no food yet, or one named in another case', () async {
    final old = await meal('NTU stars', hour: 12);
    await meal('Kaya toast', hour: 8);
    expect((await db.getMealEntry(old))!.foodItemId, isNull, reason: 'logged before the catalog');
    final applied = await tidy.apply([const TidyFix.brand(name: 'NTU stars', brand: 'NTU'), const TidyFix.brand(name: 'kaya toast', brand: 'Ya Kun')]);
    expect(applied, 2);
    final food = await CatalogRepository(db).foodById((await db.getMealEntry(old))!.foodItemId!);
    expect(food!.brand, 'NTU');
    final kaya = (await db.getMealEntriesByDate(day)).firstWhere((m) => m.name == 'Kaya toast');
    expect((await CatalogRepository(db).foodById(kaya.foodItemId!))!.brand, 'Ya Kun');
    expect(
      await tidy.apply([const TidyFix.brand(name: 'NTU stars', brand: 'Other')]),
      0,
      reason: 'already has one',
    );
  });

  test('one suggestion applied can be taken back on its own, unless changed since', () async {
    final chop = await meal('Chicken chop w coleslaw', price: 9);
    final kopi = await meal('Kopi', hour: 15);
    final (n, change) = await tidy.applyOne(TidyFix.split(mealId: chop, name: 'Chicken chop w coleslaw', date: day, parts: ['Chicken chop', 'Coleslaw']));
    expect(n, 1);
    final (_, kind) = await tidy.applyOne(const TidyFix.kind(mealId: 0, name: 'x', kind: 'snack'));
    expect(kind.after, isEmpty, reason: 'nothing to change, nothing to take back');
    expect((await db.getMealEntriesByDate(day)).length, 3);
    expect(await tidy.takeBack(change), isTrue);
    final meals = await db.getMealEntriesByDate(day);
    expect([for (final m in meals) m.name], ['Chicken chop w coleslaw', 'Kopi']);
    expect((await db.getMealEntry(chop))!.price, 9);

    final (_, snack) = await tidy.applyOne(TidyFix.kind(mealId: kopi, name: 'Kopi', date: day, kind: 'drink'));
    await db.updateMealEntry((await db.getMealEntry(kopi))!.copyWith(name: 'Kopi O'));
    expect(await tidy.takeBack(snack), isFalse, reason: 'changed since');
    expect((await db.getMealEntry(kopi))!.name, 'Kopi O');
  });

  test('the AI splits a name into a main with its sides and drinks, tagged; the tags are kept when applied', () async {
    final id = await meal('Kaya toast set w kopi', hour: 8);
    final ai = _FakeAi(
      (user) => jsonEncode([
        {
          'kind': 'snack',
          'parts': [
            {'name': 'kaya toast', 'kind': 'snack'},
            {'name': 'soft boiled eggs', 'kind': 'side'},
            {'name': 'Kopi', 'kind': 'drink'},
          ],
          'brand': null,
        },
      ]),
    );
    final split = (await tidy.askAi(ai, day, day)).firstWhere((f) => f.type == TidyFix.splitType);
    expect(split.kinds, ['snack', 'side', 'drink']);
    expect(split.label, 'Kaya toast set w kopi → Kaya Toast (snack) + Soft Boiled Eggs + Kopi (drink)');

    // The tags survive a round trip and are what Apply uses.
    final fixed = TidyFix.split(mealId: id, name: split.name!, date: day, parts: split.parts, kinds: ['snack', 'side', 'drink']);
    expect(TidyFix.fromJson(fixed.toJson())!.kinds, ['snack', 'side', 'drink']);
    expect(await tidy.apply([fixed]), 1);
    final meals = await db.getMealEntriesByDate(day);
    final main = meals.firstWhere((m) => m.id == id);
    expect((main.name, main.kind), ('Kaya Toast', 'snack'));
    expect(
      {
        for (final m in meals)
          if (m.sideOf == id) m.name: m.kind,
      },
      {'Soft Boiled Eggs': 'snack', 'Kopi': 'drink'},
    );
  });

  test('a split without tags keeps the meal as logged, drinks by name', () {
    const f = TidyFix.split(mealId: 1, name: 'x', parts: ['Chicken Rice', 'Teh Peng', 'Egg']);
    expect(f.splitKinds('meal'), ['meal', 'drink', 'side']);
    expect(f.label, 'x → Chicken Rice + Teh Peng (drink) + Egg');
    expect(
      TidyFix.fromJson({
        'type': 'split',
        'meal': 1,
        'name': 'x',
        'parts': ['A', 'B'],
        'kinds': ['side', 'side'],
      })!.kinds,
      isEmpty,
      reason: 'the first must be the main',
    );
  });

  test('a brand in the name comes out of it and onto the food; a name that is only the brand stays', () async {
    final a = await meal("McDonald's McSpicy");
    await meal("McDonald's McSpicy", hour: 19);
    await meal("McDonald's", hour: 13);
    await CatalogRepository(db).saveFood(FoodItem(name: 'Kaya Toast', brand: 'Killiney'));
    await meal('Killiney kaya toast', hour: 8);
    final fixes = (await tidy.check(day, day)).fixes.where((f) => f.type == TidyFix.brandNameType).toList();
    expect(
      {for (final f in fixes) f.label},
      {"McDonald's McSpicy → McSpicy, from McDonald's (2 entries)", 'Killiney kaya toast → Kaya Toast, from Killiney (1 entry)'},
    );
    expect(await tidy.apply(fixes), 2);
    final m = (await db.getMealEntry(a))!;
    expect(m.name, 'McSpicy');
    expect((await CatalogRepository(db).foodById(m.foodItemId!))!.brand, "McDonald's");
    expect((await CatalogRepository(db).findFood("McDonald's McSpicy"))!.name, 'McSpicy', reason: 'the old name finds it');
    expect([for (final e in await db.getMealEntriesByDate(day)) e.name]..sort(), ['Kaya Toast', "McDonald's", 'McSpicy', 'McSpicy']);
    final round = TidyFix.fromJson(fixes.first.toJson())!;
    expect((round.type, round.mainName, round.brand), (TidyFix.brandNameType, fixes.first.mainName, fixes.first.brand));
  });

  test('the AI\'s brand comes out of the name when it is in it', () async {
    await meal('Old Chang Kee curry puff', hour: 16);
    await meal('Curry puff', hour: 17);
    final ai = _FakeAi(
      (user) => jsonEncode([
        for (final line in user.split('\n')) {'kind': 'snack', 'parts': [], 'brand': line.contains('Old') ? 'Old Chang Kee' : 'Old Chang Kee'},
      ]),
    );
    final fixes = await tidy.askAi(ai, day, day);
    expect(fixes.where((f) => f.type == TidyFix.brandNameType).single.mainName, 'Curry Puff');
    expect(fixes.where((f) => f.type == TidyFix.brandType).single.name, 'Curry puff', reason: 'no brand in that name: the food gets it');
  });

  test('a food logged as different kinds: the odd ones go to the kind it usually is', () async {
    for (var h = 8; h < 12; h++) {
      await db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, h), name: 'Popiah', kind: 'snack'));
    }
    final odd = await meal('popiah', hour: 15);
    await meal('Laksa', hour: 12);
    await db.createMealEntry(MealEntry(date: day, time: DateTime(2026, 10, 14, 13), name: 'Kueh', kind: 'snack'));
    await meal('Kueh', hour: 14);
    final mixed = (await tidy.check(day, day)).fixes.where((f) => f.mixed).toList();
    expect(
      [for (final f in mixed) (f.mealId, f.kind, f.note)],
      [(odd, 'snack', 'Usually a snack: 4 of 5 times')],
      reason: 'Kueh is half and half: no usual kind',
    );
    final round = TidyFix.fromJson(mixed.single.toJson())!;
    expect((round.mixed, round.note), (true, 'Usually a snack: 4 of 5 times'));
    expect(TidyFix.together([...mixed, ...mixed.map((f) => f.onEntry(f))]).length, 1);
  });

  test('a part of a split can be its own entry, not a side', () async {
    final id = await meal('Chicken rice, kopi and curry puff', hour: 12);
    final f = TidyFix.split(
      mealId: id,
      name: 'Chicken rice, kopi and curry puff',
      date: day,
      parts: ['Chicken rice', 'Kopi', 'Curry puff'],
      kinds: ['meal', 'drink', 'own:snack'],
    );
    expect(f.label, 'Chicken rice, kopi and curry puff → Chicken rice + Kopi (drink) + Curry puff (own snack)');
    expect(TidyFix.fromJson(f.toJson())!.kinds, ['meal', 'drink', 'own:snack']);
    expect(await tidy.apply([f]), 1);
    final meals = await db.getMealEntriesByDate(day);
    final puff = meals.firstWhere((m) => m.name == 'Curry Puff');
    expect((puff.sideOf, puff.kind), (null, 'snack'));
    expect(meals.firstWhere((m) => m.name == 'Kopi').sideOf, id);
  });
}

class _FakeAi implements AiClient {
  _FakeAi(this.reply);

  final String Function(String user) reply;

  @override
  Future<String> complete({
    required String system,
    required String user,
    List<AiTool> tools = const [],
    Duration timeout = AiClient.defaultTimeout,
    bool quick = false,
  }) async => reply(user);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
