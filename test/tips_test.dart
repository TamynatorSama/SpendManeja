import 'package:flutter/material.dart' show TextField;
import 'package:flutter_test/flutter_test.dart';
import 'package:spendmaneja/data/demo.dart';
import 'package:spendmaneja/money/day.dart';
import 'package:spendmaneja/money/engine.dart';
import 'package:spendmaneja/money/models.dart';
import 'package:spendmaneja/money/tips.dart';

import 'app_harness.dart';
import 'fake_remote.dart';
import 'money_fixture.dart';
import 'setup_test.dart' show each;
import 'supabase_test.dart' show live;

final pay = Paycheck(name: 'Acme', amount: usd(1500), next: dec21 + 14, everyDays: 14);
BudgetData withPay(BudgetData d) => d.copyWith(settings: d.settings.copyWith(paycheck: pay));

void main() {
  test(r'$1,500 every 2 weeks gives $342', () {
    expect(suggestedSaving(mine: usd(1500), monthlyExpenses: usd(1142), monthlyDebt: usd(200), paychecksPerYear: 26, dailySpending: usd(31.30), days: 14), usd(342));
    expect(suggestedSaving(mine: usd(500), monthlyExpenses: usd(1142), monthlyDebt: usd(200), paychecksPerYear: 26, dailySpending: usd(31.30), days: 14), 0);
  });

  test('the same numbers, worked out from data', () {
    // $31.30 a day for the 90 days before today.
    final d = withPay(startingState()).withTxns([
      for (var i = 1; i <= 90; i++) txn('SHOP $i', 31.30, day: dec21 - i, primary: 'FOOD_AND_DRINK'),
      txn('ACME PAYROLL', -1500, id: 'pay', primary: 'INCOME'),
    ]).copyWith(decisions: [DepositDecision(txnId: 'pay', mine: usd(1500))]);
    final m = computeMoney(d, dec21);
    expect(averageDailySpending(d, m), usd(31.30));
    expect(savingFrom(d, m, usd(1500)), usd(342));
    expect(currentSaving(d, m)!.amount, usd(342));
    // What I've already saved from it isn't suggested again.
    final saved = d.copyWith(goals: [Goal(id: 'g', name: 'Trip', target: usd(1000))], goalEntries: [GoalEntry(id: 'e', goalId: 'g', amount: usd(300), at: at(dec21))]);
    expect(currentSaving(saved, computeMoney(saved, dec21))!.amount, usd(42));
    expect(savingFrom(startingState(), m, usd(1500)), null, reason: 'no paycheck known');
  });

  test('tip: a category above its 3-month average', () {
    List<Txn> food(num perMonth, num now) => [
          for (final month in [9, 10, 11]) txn('KROGER', perMonth, day: Day(2026, month, 10), primary: 'FOOD_AND_DRINK', detailed: 'FOOD_AND_DRINK_GROCERIES'),
          txn('KROGER', now, day: Day(2026, 12, 10), primary: 'FOOD_AND_DRINK', detailed: 'FOOD_AND_DRINK_GROCERIES'),
        ];
    Tip? tip(num a, num b) => categoryTip(computeMoney(startingState().withTxns(food(a, b)), dec21));
    expect(tip(200, 260)!.text, r"You've spent $260 on groceries this month. That's $60 more than your 3-month average.");
    expect(tip(200, 205), null);
    expect(tip(200, 100), null);
  });

  test('tip: a subscription price increase', () {
    final d = startingState().withTxns([...each('SPOTIFY', 15, 12, [8, 9, 10, 11]), ...each('SPOTIFY', 17, 12, [12])]);
    expect(priceTips(d, computeMoney(d, dec21)).single.text, r"Spotify went up from $15 to $17 in December. That's $24 more a year.");
    final old = startingState().withTxns([...each('SPOTIFY', 15, 12, [6, 7]), ...each('SPOTIFY', 17, 12, [8, 9, 10, 11, 12])]);
    expect(priceTips(old, computeMoney(old, dec21)), isEmpty);
  });

  test('tip: the yearly cost of subscriptions', () {
    final d = startingState().copyWith(expenses: [
      for (final e in startingState().expenses)
        Expense(id: e.id, name: e.name, amount: e.amount, dueDay: e.dueDay, from: e.from, type: const {'netflix', 'spotify'}.contains(e.id) ? 'Subscription' : 'Other'),
    ]);
    expect(yearlyTip(d, computeMoney(d, dec21))!.text, r'Your 2 subscriptions cost $360 a year.');
    expect(yearlyTip(d.copyWith(expenses: []), computeMoney(d, dec21)), null);
  });

  test('tip: when a goal would be finished', () {
    final d = withPay(startingState()).withTxns([
      for (var i = 1; i <= 90; i++) txn('SHOP $i', 31.30, day: dec21 - i),
      txn('ACME PAYROLL', -1500, id: 'pay', primary: 'INCOME'),
    ]).copyWith(decisions: [DepositDecision(txnId: 'pay', mine: usd(1500))], goals: [Goal(id: 'g', name: 'Trip', target: usd(1000))]);
    final t = goalTip(d, computeMoney(d, dec21))!;
    // $342 now, on Jan 4 and on Jan 18.
    expect([t.text, t.save], [r'Saving $342 each payday would finish Trip by January 2027.', usd(342)]);
  });

  testWidgets('one tip on Home, dismissed for good, and Save it after a deposit', (tester) async {
    // Few bills and payday tomorrow, so there's something to save.
    final few = demoData().copyWith(
      expenses: [Expense(id: 'n', name: 'Netflix', type: 'Subscription', amount: usd(18), dueDay: 23, from: dec21)],
      debtPlans: const [DebtPlan(accountId: 'discover', payment: 0), DebtPlan(accountId: 'loan', payment: 0)],
    );
    final remote = FakeRemote(
      data: few.copyWith(settings: few.settings.copyWith(paycheck: Paycheck(name: 'Acme', amount: usd(1500), next: dec21 + 1, everyDays: 14))),
      email: 'me',
    );
    final store = MemoryStore();
    await openApp(tester, overrides: live(remote, store));
    final tips = tester.widgetList(find.text('Dismiss')).length;
    expect(tips, 1);
    expect(find.text('An estimate, not financial advice.'), findsOneWidget);
    await tester.ensureVisible(find.text('Dismiss'));
    await shot(tester, 'tip');
    await tapText(tester, 'Dismiss');
    expect(store.tables['_dismissed_tips'], isNotNull);
    await openTab(tester, 'Plan');
    await tester.ensureVisible(find.text('Check my numbers'));
    await shot(tester, 'plan-tips');
    await openTab(tester, 'Home');
    await tapText(tester, 'Choose');
    await tapText(tester, r'Add $400 to my budget');
    await shot(tester, 'deposit-saving');
    expect(find.textContaining('You could save about'), findsOneWidget);
    await tapText(tester, 'Save it');
    expect(find.byType(TextField), findsWidgets);
    await shot(tester, 'save-suggested');
  });
}
