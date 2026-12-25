import 'package:flutter/material.dart' show Switch, TextField;
import 'package:flutter_test/flutter_test.dart';
import 'package:spendmaneja/money/day.dart';
import 'package:spendmaneja/money/detect.dart';
import 'package:spendmaneja/money/models.dart';

import 'app_harness.dart';
import 'fake_remote.dart';
import 'money_fixture.dart';
import 'supabase_test.dart' show live;

/// The same charge on [day] of each month.
List<Txn> each(String name, num amount, int day, List<int> months, {String primary = 'ENTERTAINMENT', String detailed = '', String account = 'chase'}) =>
    [for (final m in months) txn(name, amount, day: Day(2026, m, day), primary: primary, detailed: detailed, account: account)];

BudgetData history(List<Txn> txns) => BudgetData(accounts: startingState().accounts, txns: txns);
Detected found(List<Txn> txns, [Day? today]) => detect(history(txns), today ?? dec21);

/// Everything Plaid would send for the scenarios' starting state, before setup.
BudgetData beforeSetup() => BudgetData(
      banks: const [
        Bank(id: 'b1', name: 'Chase', status: BankStatus.ok),
        Bank(id: 'b2', name: 'Regions', status: BankStatus.ok),
        Bank(id: 'b4', name: 'Discover', status: BankStatus.ok),
      ],
      accounts: const [
        Account(id: 'chase', bankId: 'b1', bankName: 'Chase', name: 'Chase Checking', kind: AccountKind.checking, inBudget: true, balance: 113000, available: 113000),
        Account(id: 'regions', bankId: 'b2', bankName: 'Regions', name: 'Regions Checking', kind: AccountKind.checking, inBudget: true, balance: 50000, available: 50000),
        discover,
        loan,
      ],
      liabilities: startingState().liabilities,
      txns: [
        ...each('NETFLIX.COM', 18, 23, [8, 9, 10, 11]),
        ...each('HULU 877-8244858', 9, 15, [8, 9, 10, 11]),
        ...each('T-MOBILE AUTOPAY', 60, 26, [9, 10, 11], primary: 'RENT_AND_UTILITIES', detailed: 'RENT_AND_UTILITIES_TELEPHONE'),
        ...each('XFINITY', 32, 27, [9, 10, 11], primary: 'RENT_AND_UTILITIES', detailed: 'RENT_AND_UTILITIES_INTERNET_AND_CABLE'),
        ...each('RENT PAYMENT', 850, 28, [9, 10, 11], primary: 'RENT_AND_UTILITIES', detailed: 'RENT_AND_UTILITIES_RENT'),
        ...each('GEICO', 140, 30, [9, 10, 11], primary: 'GENERAL_SERVICES', detailed: 'GENERAL_SERVICES_INSURANCE'),
        for (var i = 0; i < 6; i++) txn('ACME PAYROLL', -1500, day: Day(2026, 12, 18) - 14 * i, primary: 'INCOME', detailed: 'INCOME_WAGES'),
        txn('KROGER', 41.20, id: 'today', primary: 'FOOD_AND_DRINK', detailed: 'FOOD_AND_DRINK_GROCERIES'),
      ],
    );

void main() {
  group('detection', () {
    test('monthly: 3 or more, within 4 days and 20%', () {
      final r = found([
        txn('NETFLIX.COM', 18, day: Day(2026, 9, 23)),
        txn('NETFLIX.COM', 18, day: Day(2026, 10, 26)),
        txn('NETFLIX.COM', 18, day: Day(2026, 11, 23)),
      ]).subscriptions.single;
      expect([r.cadence, r.amount, r.nextDay, r.hint, r.habit], [Cadence.monthly, usd(18), Day(2026, 12, 23), null, false]);
      expect([r.perMonth, r.perYear], [usd(18), usd(216)]);
      expect(found(each('NETFLIX.COM', 18, 23, [10, 11])).subscriptions, isEmpty);
      expect(found([txn('SHOP', 10, day: Day(2026, 9, 3)), txn('SHOP', 25, day: Day(2026, 10, 3)), txn('SHOP', 70, day: Day(2026, 11, 3))]).subscriptions, isEmpty);
    });

    test('weekly: 4 or more', () {
      List<Txn> weeks(int n) => [for (var i = 0; i < n; i++) txn('CAR WASH CLUB', 12, day: dec21 - 2 - 7 * i)];
      expect(found(weeks(5)).subscriptions.single.cadence, Cadence.weekly);
      expect(found(weeks(3)).subscriptions, isEmpty);
    });

    test('yearly: 2 or more', () {
      final r = found([txn('COSTCO MEMBERSHIP', 65, day: Day(2025, 2, 10)), txn('COSTCO MEMBERSHIP', 65, day: Day(2026, 2, 12))]).subscriptions.single;
      expect([r.cadence, r.nextDay, r.perYear], [Cadence.yearly, Day(2027, 2, 12), usd(65)]);
    });

    test('price change', () {
      final r = found([...each('SPOTIFY', 15, 12, [6, 7]), ...each('SPOTIFY', 17, 12, [8, 9, 10, 11, 12])]).subscriptions.single;
      expect(r.hint, r'It went up from $15 in August.');
    });

    test('missing charge', () {
      final r = found(each('HULU', 9, 15, [8, 9, 10]), Day(2026, 11, 28)).subscriptions.single;
      expect(r.hint, 'No charge in November. Did you cancel it?');
    });

    test('habit', () {
      final r = found([for (var i = 0; i < 6; i++) txn('BLUE DOOR COFFEE', 5 + i % 2 * 0.75, day: dec21 - 1 - 7 * i, primary: 'FOOD_AND_DRINK')]).subscriptions.single;
      expect([r.habit, r.hint], [true, 'This could just be a habit.']);
    });

    test('bundles', () {
      expect(found(each('APPLE.COM/BILL', 10, 5, [9, 10, 11, 12])).subscriptions.single.hint, 'Apple can put several subscriptions in one charge.');
    });

    test('bills and the paycheck', () {
      final d = detect(beforeSetup(), dec21);
      expect(d.bills.map((r) => r.type).toSet(), {'Rent', 'Insurance', 'Phone', 'Utilities'});
      expect(d.subscriptions.map((r) => r.amount), [usd(18), usd(9)]);
      expect([d.paycheck!.amount, d.paycheck!.everyDays, d.paycheck!.next], [usd(1500), 14, Day(2027, 1, 1)]);
    });

    test('interest is not a paycheck, and paying a card is not a subscription', () {
      final d = found([
        ...each('INTRST PYMNT', -4.22, 5, [9, 10, 11, 12], primary: 'TRANSFER_IN'),
        ...each('AUTOMATIC PAYMENT - THANK', 2078.50, 19, [9, 10, 11], account: 'discover', primary: 'LOAN_PAYMENTS', detailed: 'LOAN_PAYMENTS_OTHER_PAYMENT'),
        // A lender I haven't linked is still a monthly bill.
        ...each('TOYOTA FINANCIAL', 310, 9, [10, 11, 12], primary: 'LOAN_PAYMENTS', detailed: 'LOAN_PAYMENTS_CAR_PAYMENT'),
      ]);
      expect([d.paycheck, d.subscriptions.length, d.bills.single.name], [null, 0, 'Toyota Financial']);
    });

    test("Plaid's streams win when there are any", () {
      final txns = each('GYM', 30, 5, [11, 12]);
      final d = detect(history(txns), dec21, plaid: (
        outflow: [PlaidStream(name: 'Gym', frequency: 'MONTHLY', status: 'EARLY_DETECTION', txnIds: [for (final t in txns) t.id])],
        inflow: [PlaidStream(name: 'Acme', frequency: 'BIWEEKLY', status: 'MATURE', txnIds: const [], lastDay: dec21 - 3, amount: usd(1500))],
      ));
      expect(d.subscriptions.single.habit, true);
      expect([d.paycheck!.next, d.paycheck!.everyDays], [dec21 + 11, 14]);
      final ended = detect(history(txns), dec21, plaid: (outflow: [PlaidStream(name: 'Gym', frequency: 'MONTHLY', status: 'TOMBSTONED', txnIds: [txns.last.id])], inflow: const []));
      expect(ended.subscriptions.single.hint, contains('Did you cancel it?'));
    });
  });

  testWidgets('setup with mocked Plaid data ends on the expected daily number', (tester) async {
    final remote = FakeRemote(data: const BudgetData(), email: 'me')..onExchange = (r) => r.load(beforeSetup());
    await openApp(tester, overrides: live(remote, MemoryStore(), link: (_) async => (publicToken: 'p', bankName: 'Chase')));
    expect(find.text('Connect your banks'), findsOneWidget);
    await tapText(tester, 'Connect');
    expect(find.text('Connected'), findsNWidgets(3));
    await shot(tester, 'setup-banks');
    await tapText(tester, 'Continue');
    await shot(tester, 'setup-accounts');
    await tapText(tester, 'Continue');
    expect(find.text("Here's what we found"), findsOneWidget);
    await shot(tester, 'setup-found');
    await tapText(tester, 'Continue');
    expect(find.text(r'$18'), findsNothing);
    await shot(tester, 'setup-sort');
    await tapText(tester, 'Still paying');
    await tapText(tester, 'I cancelled it');
    expect(find.text('Your bills and paycheck'), findsOneWidget);
    await shot(tester, 'setup-confirm');
    await tapText(tester, 'Continue');
    expect(find.text(r'Your checking accounts hold $1,630'), findsOneWidget);
    await tapText(tester, 'Part of it');
    await tester.enterText(find.byType(TextField).first, '1630');
    await tester.pumpAndSettle();
    await shot(tester, 'setup-start');
    await tapText(tester, 'Continue');
    await tapText(tester, 'Skip');
    expect(textIn(tester, 'setup-amount'), r'$30');
    expect(find.textContaining('for new charges'), findsOneWidget);
    await shot(tester, 'setup-done');
    await tapText(tester, 'Go to my budget');
    expect(textIn(tester, 'home-amount'), r'$30');

    final saved = remote.data;
    expect(saved.expenses.length, 5);
    expect(saved.subscriptions.map((s) => s.status), containsAll([SubscriptionStatus.paying, SubscriptionStatus.cancelled]));
    expect(saved.settings.baseline, {'today'});
    expect(saved.settings.paycheck!.amount, usd(1500));

    // Again, from Settings: it asks first, and doubles nothing.
    await tester.tap(find.bySemanticsLabel('Settings'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Run setup again');
    expect(find.text('Run setup again?'), findsOneWidget);
    await tapText(tester, 'Run setup again', last: true);
    await tapText(tester, 'Continue');
    await tapText(tester, 'Continue');
    await tapText(tester, 'Continue');
    await tapText(tester, 'Still paying');
    await tapText(tester, 'I cancelled it');
    await tester.tap(find.byType(Switch).last);
    await tester.pumpAndSettle();
    await tapText(tester, 'Continue');
    await tapText(tester, 'Continue');
    await tapText(tester, 'Skip');
    await tapText(tester, 'Go to my budget');
    expect(remote.data.expenses.length, 4);
    expect(remote.data.settings.startingMine, usd(1630));
  });
}
