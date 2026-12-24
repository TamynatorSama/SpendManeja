import 'package:flutter_test/flutter_test.dart';

import 'app_harness.dart';
import 'expenses_test.dart' show field;

void main() {
  testWidgets('Plan shows the parts, and rows list their items', (tester) async {
    await openApp(tester);
    await openTab(tester, 'Plan');
    expect(find.text('−\$1,100'), findsOneWidget);
    expect(find.text('−\$200'), findsOneWidget);
    expect(textIn(tester, 'plan-daily'), r'$30 a day');
    await shot(tester, 'plan');
    expect(find.text('Rent'), findsNothing);
    await tapText(tester, 'Monthly expenses');
    for (final name in ['Netflix', 'Phone', 'Internet', 'Rent', 'Car insurance']) {
      expect(find.text(name), findsOneWidget);
    }
    await shot(tester, 'plan-open');
  });

  testWidgets('held money shows in Plan', (tester) async {
    await openApp(tester);
    await decideJordan(tester);
    await openTab(tester, 'Plan');
    expect(find.text('Holding for Maya'), findsOneWidget);
    expect(textIn(tester, 'plan-daily'), r'$50 a day');
    await tapText(tester, 'I sent it');
    expect(find.text('Holding for Maya'), findsNothing);
  });

  testWidgets('a category budget can use the 3-month average', (tester) async {
    await openApp(tester);
    await openTab(tester, 'Plan');
    await tapText(tester, 'Groceries');
    await shot(tester, 'plan-target');
    await tapText(tester, 'Use it');
    await tapText(tester, 'Save');
    expect(find.text(r'$260.21 of $380'), findsNothing);
    await tapText(tester, 'Groceries');
    await tester.enterText(field('Each month'), '500');
    await tester.pumpAndSettle();
    await tapText(tester, 'Save');
    expect(find.text(r'$260.21 of $500'), findsOneWidget);
    expect(textIn(tester, 'plan-daily'), r'$30 a day');
  });
}
