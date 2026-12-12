import 'package:daily_rhythm/features/metrics/data/services/fun_facts_service.dart';
import 'package:daily_rhythm/features/metrics/presentation/screens/fact_detail_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a row of several days opens to list them, newest first', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: FactDetailScreen(
        detail: FactDetail(
          title: 'Your exercise',
          rows: [FactRow(label: 'Run', sub: 'On 2 days', dates: [DateTime(2026, 11, 3), DateTime(2026, 11, 20)])],
        ),
      ),
    ));
    expect(find.text('Fri 20 Nov 2026'), findsNothing);
    await tester.tap(find.text('Run'));
    await tester.pumpAndSettle();
    final shown = [for (final w in tester.widgetList<Text>(find.textContaining('Nov 2026'))) w.data];
    expect(shown, ['Fri 20 Nov 2026', 'Tue 3 Nov 2026']);
    expect(find.byTooltip('Open Fri 20 Nov 2026'), findsOneWidget);
  });
}
