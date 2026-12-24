import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_harness.dart';

Finder field(String label) => find.descendant(
      of: find.byWidgetPredicate((w) => w is Semantics && w.properties.label == label),
      matching: find.byType(TextField),
    );

void main() {
  testWidgets('adding Hulu changes Home to \$29', (tester) async {
    await openApp(tester);
    await tapText(tester, 'Add expense');
    await tester.enterText(field('Name'), 'Hulu');
    await tester.enterText(field('Amount'), '11');
    await tester.enterText(field('Day of the month'), '29');
    await tester.pumpAndSettle();
    expect(textIn(tester, 'effect'), r'This takes you from $30 to $29 a day through Dec 31.');
    await shot(tester, 'expense-sheet');
    await tapText(tester, 'Save');
    expect(textIn(tester, 'expenses-total'), r'$1,111');
    await shot(tester, 'expenses');
    await tapText(tester, 'Back');
    expect(textIn(tester, 'home-amount'), r'$29');
    expect(find.text('Hulu'), findsOneWidget);
  });

  testWidgets('planning a coat changes Home to \$22, and a past date is refused', (tester) async {
    await openApp(tester);
    await tapText(tester, 'Add expense');
    await tapText(tester, 'One time');
    await tester.enterText(field('Name'), 'Coat');
    await tester.enterText(field('Amount'), '88');
    await tester.tap(find.byKey(const ValueKey('pick-date')));
    await tester.pumpAndSettle();
    await tapText(tester, '10', last: true);
    await tapText(tester, 'OK');
    await tapText(tester, 'Save');
    expect(find.text('That day has passed. Pick today or a later day.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pick-date')));
    await tester.pumpAndSettle();
    await tapText(tester, '23', last: true);
    await tapText(tester, 'OK');
    await tapText(tester, 'Save');
    await tapText(tester, 'Back');
    expect(textIn(tester, 'home-amount'), r'$22');
    expect(find.text('Coat'), findsOneWidget);
  });

  testWidgets('mark paid, undo, skip and remove', (tester) async {
    await openApp(tester);
    await tapText(tester, 'Netflix');
    Future<void> openNetflix() => tapText(tester, 'Netflix');
    await openNetflix();
    await tapText(tester, 'Mark paid');
    expect(textIn(tester, 'expenses-total'), r'$1,082');
    await openNetflix();
    await tapText(tester, 'Not paid yet');
    expect(textIn(tester, 'expenses-total'), r'$1,100');
    await openNetflix();
    await tapText(tester, 'Skip this month');
    expect(find.text('Skipped this month'), findsOneWidget);
    await openNetflix();
    await tapText(tester, 'Remove');
    expect(find.text('Netflix'), findsNothing);
    await tapText(tester, 'Back');
    expect(textIn(tester, 'home-amount'), r'$31');
  });
}
