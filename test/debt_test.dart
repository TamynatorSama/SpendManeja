import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendmaneja/money/amortize.dart';

import 'app_harness.dart';
import 'expenses_test.dart' show field;

void main() {
  test('amortization, worked out by hand', () {
    // $1,000 at 12% a year (1% a month), paying $500 a month:
    // month 1: + $10.00 interest - $500 = $510.00
    // month 2: + $5.10 interest - $500 = $15.10
    // month 3: + $0.15 interest, and the last $15.25 is paid.
    expect(payoff(balance: 100000, aprBps: 1200, payment: 50000), (months: 3, interest: 1525));
    // $10 of interest a month is never covered by a $10 payment.
    expect(payoff(balance: 100000, aprBps: 1200, payment: 1000), null);
    expect(payoff(balance: 90000, aprBps: 0, payment: 30000), (months: 3, interest: 0));
    expect(payoff(balance: 0, aprBps: 1200, payment: 1000), (months: 0, interest: 0));
  });

  testWidgets('adding a school debt and paying it', (tester) async {
    await openApp(tester);
    await openTab(tester, 'Debt');
    expect(textIn(tester, 'debt-total'), r'$5,040');
    expect(find.text(r'$200 due by Dec 31'), findsOneWidget);
    await shot(tester, 'debt');
    await tapText(tester, 'Add debt');
    await tester.enterText(field('Who you owe'), 'School');
    await tester.enterText(field('Total you owe'), '900');
    await tester.enterText(field('Monthly payment'), '55');
    await tester.enterText(field('Due day'), '29');
    await tester.pumpAndSettle();
    expect(textIn(tester, 'effect'), r'This takes you from $30 to $25 a day through Dec 31.');
    await shot(tester, 'debt-sheet');
    await tapText(tester, 'Save');
    expect(textIn(tester, 'debt-total'), r'$5,940');
    expect(find.text(r'$255 due by Dec 31'), findsOneWidget);
    await openTab(tester, 'Home');
    expect(textIn(tester, 'home-amount'), r'$25');

    await openTab(tester, 'Debt');
    await tapText(tester, 'I paid it');
    expect(find.text(r'$845'), findsOneWidget);
    expect(textIn(tester, 'debt-total'), r'$5,885');
    await shot(tester, 'debt-paid');
    await openTab(tester, 'Home');
    expect(textIn(tester, 'home-amount'), r'$25');
    await openTab(tester, 'Debt');
    await tapText(tester, 'Undo');
    expect(find.text(r'$900'), findsOneWidget);

    // Editing the balance keeps what I typed; removing frees the payment.
    await tapText(tester, 'School');
    await tester.enterText(field('Total you owe'), '700');
    await tester.pumpAndSettle();
    await tapText(tester, 'Save');
    expect(find.text(r'$700'), findsOneWidget);
    await tapText(tester, 'School');
    await tapText(tester, 'Remove');
    expect(textIn(tester, 'debt-total'), r'$5,040');
  });

  testWidgets('card details, extra payments and a changed plan', (tester) async {
    await openApp(tester);
    await openTab(tester, 'Debt');
    await tapText(tester, 'Discover card 5530');
    expect(find.text(r'$75 on Dec 24'), findsOneWidget);
    expect(find.text('24.99% APR'), findsOneWidget);
    await tester.ensureVisible(find.byType(Slider));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Slider), const Offset(60, 0));
    await tester.pumpAndSettle();
    expect(find.text('You save'), findsOneWidget);
    await shot(tester, 'debt-detail');
    await tapText(tester, 'Change');
    await tester.enterText(field('Each month'), '100');
    await tester.pumpAndSettle();
    await tapText(tester, 'Save');
    expect(find.text(r'$100 on Dec 24'), findsOneWidget);
    await tapText(tester, 'I paid it');
    expect(find.text('Undo payment'), findsOneWidget);
  });
}
