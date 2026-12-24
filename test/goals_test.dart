import 'package:flutter_test/flutter_test.dart';

import 'app_harness.dart';
import 'expenses_test.dart' show field;

void main() {
  testWidgets('saving into two goals changes Home to \$40', (tester) async {
    await openApp(tester);
    await decideJordan(tester);
    await openTab(tester, 'Goals');
    await shot(tester, 'goals');
    await tapText(tester, 'Save');
    await tester.enterText(field('Emergency Fund'), '80');
    await tester.enterText(field('Moving Fund'), '30');
    await tester.pumpAndSettle();
    expect(textIn(tester, 'effect'), r'This takes you from $50 to $40 a day through Dec 31.');
    await shot(tester, 'goals-save');
    await tapText(tester, r'Save $110');
    expect(find.text(r'$500'), findsOneWidget);
    await shot(tester, 'goals-after');
    await openTab(tester, 'Plan');
    expect(find.text('−\$110'), findsOneWidget);
    await openTab(tester, 'Home');
    expect(textIn(tester, 'home-amount'), r'$40');
  });

  testWidgets('percent, history, taking out, adding and deleting a goal', (tester) async {
    await openApp(tester);
    await openTab(tester, 'Goals');
    await tapText(tester, 'Add money');
    await tapText(tester, 'Percent');
    await tester.enterText(field('Emergency Fund'), '10');
    await tester.pumpAndSettle();
    await tapText(tester, r'Save $33');
    expect(find.text(r'$453'), findsOneWidget);
    await tapText(tester, 'History');
    await tapText(tester, 'Take money out');
    await tester.enterText(field('Emergency Fund'), '33');
    await tester.pumpAndSettle();
    await tapText(tester, r'Take out $33');
    expect(find.text(r'$420'), findsOneWidget);

    await tapText(tester, 'Add goal');
    await tester.enterText(field('Name'), 'Trip');
    await tester.enterText(field('Target'), '300');
    await tester.pumpAndSettle();
    await tapText(tester, 'Save', last: true);
    expect(find.text('Trip'), findsOneWidget);

    // Deleting a goal gives its money back.
    await tapText(tester, 'Edit');
    await tapText(tester, 'Delete');
    expect(find.textContaining('goes back into your budget'), findsOneWidget);
    await tapText(tester, 'Delete');
    expect(find.text('Emergency Fund'), findsNothing);
    await openTab(tester, 'Home');
    expect(textIn(tester, 'home-amount'), r'$68'); // (330 + 420) ÷ 11
  });
}
