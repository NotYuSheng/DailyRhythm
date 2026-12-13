import 'package:daily_rhythm/features/garden/presentation/screens/activities_screen.dart';
import 'package:daily_rhythm/features/tags/data/models/tag.dart';
import 'package:daily_rhythm/features/tags/presentation/screens/tags_screen.dart';
import 'package:daily_rhythm/features/tags/presentation/tag_icons.dart';
import 'package:daily_rhythm/shared/models/activity_entry.dart';
import 'package:daily_rhythm/shared/services/database/database_service.dart';
import 'package:daily_rhythm/shared/utils/date_utils.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/test_database.dart';

void main() {
  late DatabaseService db;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await openTestDatabase();
  });
  tearDown(closeTestDatabase);

  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(child: MaterialApp(home: screen)));
    await tester.pumpAndSettle();
  }

  test('a picked icon wins over the one the name suggests', () {
    expect(tagIcon(Tag(name: 'Haircut', emoji: 'tag', category: '')), Icons.content_cut);
    expect(tagIcon(Tag(name: 'Haircut', emoji: '${pickedIconPrefix}spa', category: '')), Icons.spa_outlined);
    expect(tagIcon(Tag(name: 'Pottery', emoji: '${pickedIconPrefix}nonsense', category: '')), Icons.local_activity_outlined,
        reason: 'an unknown pick falls back');
  });

  testWidgets('a new tag can be given an icon, and set back to automatic', (tester) async {
    await pump(tester, const Scaffold(body: SizedBox()));
    showTagSheet(tester.element(find.byType(Scaffold)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Pottery');
    await tester.tap(find.bySemanticsLabel('art icon'));
    await tester.pump();
    expect(find.text('Your pick'), findsOneWidget);
    await tester.ensureVisible(find.text('Add tag'));
    await tester.tap(find.text('Add tag'));
    await tester.pumpAndSettle();
    final pottery = (await db.getAllTags()).singleWhere((t) => t.name == 'Pottery');
    expect(pottery.emoji, '${pickedIconPrefix}art');

    showTagSheet(tester.element(find.byType(Scaffold)), tag: pottery);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Auto'));
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect((await db.getAllTags()).singleWhere((t) => t.name == 'Pottery').emoji, 'tag');
  });

  testWidgets('tags picked on many recent days come first and stand out; usual ones for the weekday, not ticked, are asked about', (tester) async {
    final tags = {for (final t in await db.getAllTags()) t.name: t.id!};
    final today = dayOf(DateTime.now());
    for (var i = 1; i <= 20; i++) {
      final day = today.subtract(Duration(days: i));
      await db.createActivityEntry(ActivityEntry(date: day, timestamp: day, tagId: tags['Video Games']!));
    }
    // Draw on the same weekday as today, each of the last 6 weeks.
    for (var w = 1; w <= 6; w++) {
      final day = today.subtract(Duration(days: 7 * w));
      await db.createActivityEntry(ActivityEntry(date: day, timestamp: day, tagId: tags['Draw']!));
    }
    await pump(tester, ActivitiesScreen(day: today));
    final order = [for (final c in tester.widgetList<ChoiceChip>(find.byType(ChoiceChip))) ((c.label as Text).data)];
    expect(order.indexOf('Video Games'), lessThan(order.indexOf('Watch Videos')), reason: 'used on 20 of the last 56 days: first in its group');
    ChoiceChip chip(String name) => tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, name));
    expect(chip('Video Games').backgroundColor, isNotNull, reason: 'frequent ones stand out');
    expect(chip('Draw').backgroundColor, isNull);

    expect(find.textContaining('Draw isn’t ticked'), findsOneWidget);
    expect(find.textContaining('Video Games'), findsOneWidget, reason: 'every day, but not on most of this weekday');
    await tester.ensureVisible(find.text('Draw'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Draw'));
    await tester.pumpAndSettle();
    expect(find.textContaining('isn’t ticked'), findsNothing, reason: 'gone once it is');
  });

  test('a group can be deleted for one kind, and moved', () async {
    await db.createTag(Tag(name: 'Pottery', emoji: 'tag', category: 'Crafts'));
    await db.createTag(Tag(name: 'Knitting', emoji: 'tag', category: 'Crafts'));
    await db.moveTagsToGroup(const [], 'Crafts');
    expect(await db.deleteGroup('Crafts', TagKind.activity), 2);
    final tags = {for (final t in await db.getAllTags()) t.name: t.category};
    expect((tags['Pottery'], tags['Knitting']), (DatabaseService.defaultGroup, DatabaseService.defaultGroup));
    expect([for (final c in await db.getAllTagCategories()) c.name], isNot(contains('Crafts')), reason: 'nothing uses it now');

    List<String> names(List<TagCategory> cs) => [for (final c in cs) c.name];
    final before = names(await db.getAllTagCategories());
    final shown = [for (final n in before) if (n == 'Work' || n == 'Hobby') n];
    await db.moveGroup(shown[1], -1, shown);
    final after = names(await db.getAllTagCategories());
    expect(after.indexOf(shown[1]), lessThan(after.indexOf(shown[0])));
  });

  testWidgets('a new tag goes into a group made from the dropdown', (tester) async {
    await pump(tester, const Scaffold(body: SizedBox()));
    showTagSheet(tester.element(find.byType(Scaffold)));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Bank');
    await tester.ensureVisible(find.byType(DropdownButtonFormField<String>));
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New group…').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Name').last, 'Errands');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add tag'));
    await tester.tap(find.text('Add tag'));
    await tester.pumpAndSettle();
    expect((await db.getAllTags()).singleWhere((t) => t.name == 'Bank').category, 'Errands');
  });
}
