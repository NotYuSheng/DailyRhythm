import 'package:daily_rhythm/features/meals/presentation/screens/sides_editor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('sides are added one at a time, removed with their cross, or tapped from other foods', (tester) async {
    List<String>? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showDialog<List<String>>(
              context: context,
              builder: (_) => SidesEditor(
                food: 'Fish and chips',
                sides: const ['Fries'],
                known: const ['Coleslaw', 'Fries', 'Salad'],
                tidy: (s) => s[0].toUpperCase() + s.substring(1),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('What Fish and chips comes with'), findsOneWidget);
    expect(find.widgetWithText(ActionChip, 'Fries'), findsNothing, reason: 'already a side');

    await tester.enterText(find.byType(TextField), 'tartare sauce');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'lemon');
    await tester.tap(find.byTooltip('Add'));
    await tester.pump();
    await tester.tap(find.widgetWithText(ActionChip, 'Coleslaw'));
    await tester.pump();
    await tester.tap(find.byTooltip('Remove Fries'));
    await tester.pump();
    // Typed but not added: Done adds it.
    await tester.enterText(find.byType(TextField), 'peas');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(result, ['Tartare sauce', 'Lemon', 'Coleslaw', 'Peas']);
  });
}
