import 'package:daily_rhythm/features/learning/data/learning_entry.dart';
import 'package:daily_rhythm/features/learning/data/learning_repository.dart';
import 'package:daily_rhythm/features/learning/presentation/add_learning_screen.dart';
import 'package:daily_rhythm/features/learning/presentation/learning_kinds_screen.dart';
import 'package:daily_rhythm/shared/services/database/database_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_database.dart';

void main() {
  late DatabaseService db;
  setUp(() async => db = await openTestDatabase());
  tearDown(closeTestDatabase);
  final day = DateTime(2026, 11, 20);

  // A new app each time: saving pops the only route.
  Widget app(Widget screen) => ProviderScope(key: UniqueKey(), child: MaterialApp(home: screen));

  Finder field(String label) => find.widgetWithText(TextField, label);

  testWidgets('one line is enough; the rest is kept when given', (tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(AddLearningScreen(date: day)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(find.text('Say what you learnt, in a line'), findsOneWidget);

    await tester.enterText(field('What I learnt'), 'SQLite ALTER TABLE can\'t drop a column before 3.35');
    await tester.enterText(field('Topic (optional)'), 'Databases');
    await tester.tap(find.widgetWithText(ChoiceChip, 'Deliberate'));
    await tester.tap(find.widgetWithText(ChoiceChip, '30m'));
    tester.widget<Slider>(find.byType(Slider)).onChanged!(7);
    await tester.pump();
    expect(find.textContaining('A real stretch'), findsOneWidget);
    await tester.tap(find.text('Reflect on it'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Now what?'), 'Keep migrations additive');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final saved = (await LearningRepository(db).forDay(day)).single;
    expect(
      (saved.topic, saved.how, saved.minutes, saved.rpe, saved.soWhat, saved.nowWhat),
      ('Databases', LearningHow.deliberate, 30, 7, null, 'Keep migrations additive'),
    );
    expect(await LearningRepository(db).topics(), ['Databases']);
  });

  testWidgets('a kind is picked, a new one added there, and kinds renamed and deleted', (tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(AddLearningScreen(date: day)));
    await tester.pumpAndSettle();
    // The starting kinds.
    for (final k in ['Technical', 'People', 'Know-how', 'Life', 'Creative', 'Language']) {
      expect(find.widgetWithText(ChoiceChip, k), findsOneWidget);
    }
    await tester.enterText(field('What I learnt'), 'Ask before advising');
    await tester.tap(find.widgetWithText(ChoiceChip, 'People'));
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect((await LearningRepository(db).forDay(day)).single.kind, 'People');

    // A new kind, added from the entry and picked.
    await tester.pumpWidget(app(AddLearningScreen(date: day)));
    await tester.pumpAndSettle();
    await tester.enterText(field('What I learnt'), 'Index the foreign key');
    await tester.tap(find.byTooltip('New kind of learning'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Databases');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final kinds = LearningKindRepository(db);
    expect((await kinds.all()).last, 'Databases');
    expect([for (final e in await LearningRepository(db).forDay(day)) e.kind], ['People', 'Databases']);

    // Renaming carries to its entries; deleting leaves them with no kind.
    await tester.pumpWidget(app(const LearningKindsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('1 entry'), findsNWidgets(2));
    await tester.tap(find.byTooltip('Rename People'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Soft skills');
    await tester.tap(find.widgetWithText(TextButton, 'Rename'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Delete Databases'));
    await tester.pumpAndSettle();
    expect(find.text('1 entry keeps everything else, with no kind.'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect([for (final e in await LearningRepository(db).forDay(day)) e.kind], ['Soft skills', null]);
    expect(await kinds.all(), ['Technical', 'Soft skills', 'Know-how', 'Life', 'Creative', 'Language']);
    // Names are one per kind, whatever the case.
    expect(await kinds.add('technical'), isFalse);
  });
}
