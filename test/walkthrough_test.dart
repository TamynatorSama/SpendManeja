import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendmaneja/data/tables.dart';

import 'app_harness.dart';
import 'expenses_test.dart' show field;
import 'fake_remote.dart';
import 'money_fixture.dart';
import 'setup_test.dart' show beforeSetup;
import 'supabase_test.dart' show live;

void main() {
  testWidgets('from a fresh install to a reinstall, every screen agrees after every step', (tester) async {
    final remote = FakeRemote(email: 'me')..load(beforeSetup());
    await openApp(tester, overrides: live(remote, MemoryStore()));

    /// The same numbers on Home, Plan, Expenses and Debt.
    Future<void> agree({required int daily, required int expenses, required int owed, required int debtDue}) async {
      await openTab(tester, 'Home');
      expect(textIn(tester, 'home-amount'), '\$$daily');
      await openTab(tester, 'Plan');
      expect(textIn(tester, 'plan-daily'), contains('\$$daily'));
      expect(find.text('Your numbers match your banks.'), findsOneWidget);
      await tapText(tester, 'Add or edit expenses');
      expect(textIn(tester, 'expenses-total').replaceAll(',', ''), '\$$expenses');
      await tapText(tester, 'Back');
      await openTab(tester, 'Debt');
      expect(textIn(tester, 'debt-total').replaceAll(',', ''), '\$$owed');
      expect(find.text('\$$debtDue due by Dec 31'), findsOneWidget);
    }

    for (final button in ['Continue', 'Continue', 'Continue', 'Still paying', 'I cancelled it', 'Continue', 'Continue', 'Skip', 'Go to my budget']) {
      await tapText(tester, button);
    }
    await agree(daily: 30, expenses: 1100, owed: 5040, debtDue: 200);

    // $400 arrives, and $220 of it is mine.
    remote.tables['transactions']!.add(transactionsTable.row(zelle('Jordan', -400, id: 'jordan')));
    remote.tables['accounts']!.first.update('available', (v) => (v as int) + 40000);
    await openTab(tester, 'Home');
    await tester.ensureVisible(find.bySemanticsLabel('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Settings'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Sync now');
    await tapText(tester, 'Back');
    await decideJordan(tester);
    await agree(daily: 50, expenses: 1100, owed: 5040, debtDue: 200);

    await openTab(tester, 'Home');
    await tapText(tester, 'Add expense');
    await tester.enterText(field('Name'), 'Hulu');
    await tester.enterText(field('Amount'), '11');
    await tester.enterText(field('Day of the month'), '29');
    await tester.pumpAndSettle();
    await tapText(tester, 'Save');
    await tapText(tester, 'Back');
    await agree(daily: 49, expenses: 1111, owed: 5040, debtDue: 200);

    await openTab(tester, 'Home');
    await tapText(tester, 'Add expense');
    await tapText(tester, 'One time');
    await tester.enterText(field('Name'), 'Coat');
    await tester.enterText(field('Amount'), '88');
    await tester.tap(find.byKey(const ValueKey('pick-date')));
    await tester.pumpAndSettle();
    await tapText(tester, '23', last: true);
    await tapText(tester, 'OK');
    expect(tester.testTextInput.isVisible, false, reason: 'the keyboard would cover Save');
    await tapText(tester, 'Save');
    await tapText(tester, 'Back');
    await agree(daily: 41, expenses: 1199, owed: 5040, debtDue: 200);

    await openTab(tester, 'Goals');
    await tapText(tester, 'Add goal');
    await tester.enterText(field('Name'), 'Trip');
    await tester.enterText(field('Target'), '300');
    await tester.pumpAndSettle();
    await tapText(tester, 'Save', last: true);
    await tapText(tester, 'Add money');
    await tester.enterText(field('Trip'), '30');
    await tester.pumpAndSettle();
    await tapText(tester, r'Save $30');
    expect(find.text(r'$30'), findsWidgets);
    await agree(daily: 38, expenses: 1199, owed: 5040, debtDue: 200);

    await tapText(tester, 'Add debt');
    await tester.enterText(field('Who you owe'), 'School');
    await tester.enterText(field('Total you owe'), '900');
    await tester.enterText(field('Monthly payment'), '55');
    await tester.enterText(field('Due day'), '29');
    await tester.pumpAndSettle();
    await tapText(tester, 'Save');
    await agree(daily: 33, expenses: 1199, owed: 5940, debtDue: 255);

    await tapText(tester, 'I paid it');
    // The bank shows the payment later. Until then the account holds $55 more than expected.
    remote.tables['transactions']!.add(transactionsTable.row(txn('SCHOOL PAYMENT', 55, id: 'school-payment', primary: 'LOAN_PAYMENTS')));
    remote.tables['accounts']!.first.update('available', (v) => (v as int) - 5500);
    await openTab(tester, 'Home');
    await tester.ensureVisible(find.bySemanticsLabel('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Settings'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Sync now');
    await tapText(tester, 'Back');
    await agree(daily: 33, expenses: 1199, owed: 5885, debtDue: 200);

    // A new phone: nothing stored, not signed in.
    await tester.pumpWidget(const SizedBox());
    remote.email = null;
    remote.calls.clear();
    await openApp(tester, overrides: live(remote, MemoryStore()));
    await tapText(tester, 'Get started');
    await tester.enterText(find.byType(TextField).first, 'me@example.com');
    await tester.enterText(find.byType(TextField).last, 'right');
    await tester.pumpAndSettle();
    await tapText(tester, 'Sign in', last: true);
    await agree(daily: 33, expenses: 1199, owed: 5885, debtDue: 200);
    expect(remote.calls.map((c) => c.$1).toSet(), {'sync'});
  });
}
