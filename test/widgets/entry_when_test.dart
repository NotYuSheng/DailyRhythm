import 'package:daily_rhythm/features/spending/presentation/add_cab_screen.dart';
import 'package:daily_rhythm/features/spending/presentation/add_spending_screen.dart';
import 'package:daily_rhythm/shared/models/spending_entry.dart';
import 'package:daily_rhythm/shared/services/database/database_service.dart';
import 'package:daily_rhythm/shared/services/database/repositories/spending_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_database.dart';

void main() {
  late DatabaseService db;
  setUp(() async => db = await openTestDatabase());
  tearDown(closeTestDatabase);
  final day = DateTime(2026, 11, 20);

  Widget app(Widget screen) => ProviderScope(child: MaterialApp(home: screen));

  testWidgets('a cab ride has no time unless one is added', (tester) async {
    await tester.pumpWidget(app(AddCabScreen(date: day)));
    await tester.pumpAndSettle();
    expect(find.text('Add time'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Fare'), '12');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final ride = (await SpendingRepository(db).forDay(day)).single;
    expect((ride.amount, ride.time), (12.0, null));
  });

  testWidgets('an event can move to another day, keeping its time', (tester) async {
    final repo = SpendingRepository(db);
    await repo.save(SpendingEntry(date: day, time: DateTime(2026, 11, 20, 19, 30), label: 'Farewell dinner', amount: 40, currency: 'SGD', category: SpendingEntry.event));
    final entry = (await repo.forDay(day)).single;
    await tester.pumpWidget(app(AddSpendingScreen(entry: entry)));
    await tester.pumpAndSettle();
    expect(find.text('19:30'), findsOneWidget);
    await tester.tap(find.text('Fri 20 Nov'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('19'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(await repo.forDay(day), isEmpty);
    final moved = (await repo.forDay(DateTime(2026, 11, 19))).single;
    expect((moved.label, moved.time), ('Farewell dinner', DateTime(2026, 11, 19, 19, 30)));
  });
}
