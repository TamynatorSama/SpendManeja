import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:spendmaneja/money/day.dart';
import 'package:spendmaneja/money/engine.dart';
import 'package:spendmaneja/money/models.dart';

import 'money_fixture.dart';

void main() {
  final s1 = startingState();
  Money run(BudgetData d, [Day? today]) => computeMoney(d, today ?? dec21);

  test('no data', () {
    final m = run(const BudgetData());
    expect([m.pool, m.spendable, m.todayLeft, m.weekLeft, m.held, m.expectedBalance], everyElement(0));
    expect(m.commitments, isEmpty);
  });

  test('negative spendable shows zero and what is short', () {
    final m = run(s1.copyWith(settings: s1.settings.copyWith(startingMine: usd(1000))));
    expect([m.share, m.todayLeft, m.weekLeft, m.periodLeft], everyElement(0));
    expect(m.short, usd(300));
    expect(m.commitments, isNotEmpty);
  });

  test('last day of the period', () {
    final m = run(s1.copyWith(expenses: [], liabilities: []), Day(2026, 12, 31));
    expect(m.daysLeft, 1);
    expect([m.todayLeft, m.weekLeft, m.periodLeft], everyElement(usd(1630)));
  });

  test('plan until: end of month, payday, and payday without a paycheck', () {
    final pay = Paycheck(name: 'Work', amount: 1, next: Day(2026, 12, 11), everyDays: 14);
    expect(periodEnd(const Settings(), dec21), Day(2026, 12, 31));
    expect(periodEnd(Settings(planUntil: PlanUntil.nextPayday, paycheck: pay), dec21), Day(2026, 12, 24));
    expect(periodEnd(Settings(planUntil: PlanUntil.nextPayday, paycheck: pay), Day(2026, 12, 25)), Day(2027, 1, 7));
    expect(periodEnd(const Settings(planUntil: PlanUntil.nextPayday), dec21), Day(2026, 12, 31));
  });

  test('twice-a-month and monthly paydays', () {
    final twice = Paycheck(name: '', amount: 1, next: Day(2026, 1, 15), everyDays: 15);
    expect(twice.after(Day(2026, 1, 15)), Day(2026, 1, 30));
    expect(twice.after(Day(2026, 1, 30)), Day(2026, 2, 15));
    expect(twice.after(Day(2026, 2, 15)), Day(2026, 2, 28));
    expect(twice.after(Day(2026, 2, 28)), Day(2026, 3, 15));
    final monthly = Paycheck(name: '', amount: 1, next: Day(2026, 1, 31), everyDays: 30);
    expect(monthly.after(Day(2026, 2, 1)), Day(2026, 2, 28));
    expect(monthly.after(Day(2026, 2, 28)), Day(2026, 3, 31));
  });

  test('an unpaid expense stays held after its due date, until skipped', () {
    final late = Day(2027, 1, 3);
    final m = run(s1, late);
    final netflix = m.commitments.firstWhere((c) => c.itemId == 'netflix');
    expect(netflix.due, Day(2026, 12, 23));
    final skipped = run(
      s1.copyWith(payments: [ItemPayment(itemId: 'netflix', cycle: Month(2026, 12), planned: usd(18), at: at(late), skipped: true)]),
      late,
    );
    expect(skipped.committed, m.committed - usd(18));
    expect(skipped.pool, m.pool);
  });

  test('due day 31 falls on the last day of short months', () {
    final d = s1.copyWith(liabilities: [], expenses: [monthly('Late', 10, 31)]);
    expect(run(d, Day(2027, 2, 1)).commitments.last.due, Day(2027, 2, 28));
  });

  test('an undecided deposit waits', () {
    final m = run(s1.withTxns([txn('ACME PAYROLL', -1500, primary: 'INCOME', detailed: 'INCOME_WAGES')]));
    expect(m.pool, usd(1630));
    expect(m.undecidedDeposits.length, 1);
    expect(m.undecided, usd(1500));
  });

  test('money from savings into the budget needs a decision', () {
    final m = run(s1.withTxns([
      txn('Transfer', 100, account: 'chime', primary: 'TRANSFER_OUT'),
      txn('Transfer', -100, id: 'in', primary: 'TRANSFER_IN'),
    ]));
    expect(m.view('in')!.undecided, true);
    expect(m.view('in')!.fromOwnAccount, true);
  });

  test('sent by hand, then the transaction shows up', () {
    final d = s1.jordan().copyWith(decisions: [DepositDecision(txnId: 'jordan', mine: usd(220), heldFor: 'Maya', sentOn: dec21)]);
    expect(run(d).held, 0);
    final m = run(d.withTxns([zelle('Maya', 180, day: dec21 + 1, id: 'z')]), dec21 + 1);
    expect(m.view('z')!.kind, TxnKind.passedOn);
    expect(m.pool, usd(1850));
    // Money to someone else later is ordinary spending.
    final other = run(d.withTxns([zelle('Sam', 40, day: dec21 + 1, id: 'z')]), dec21 + 1);
    expect(other.view('z')!.spending, usd(40));
  });

  test('cash, fees and money to a person are counted', () {
    final m = run(s1.withTxns([
      txn('ATM WITHDRAWAL', 40, id: 'atm', primary: 'TRANSFER_OUT', detailed: 'TRANSFER_OUT_WITHDRAWAL'),
      txn('MONTHLY FEE', 12, primary: 'BANK_FEES'),
      zelle('Sam', 25, id: 'sam'),
    ]));
    expect(m.view('atm')!.label, 'Cash');
    expect(m.view('sam')!.label, 'Sent to someone');
    expect(m.spendingToday, usd(77));
  });

  test('a loan payment settles its commitment and the loan record is ignored', () {
    final m = run(s1.withTxns([
      txn('REGIONS LOAN PAYMENT', 125, id: 'pay', primary: 'LOAN_PAYMENTS'),
      txn('PAYMENT RECEIVED', -125, account: 'loan', primary: 'LOAN_PAYMENTS'),
    ]));
    expect(m.pool, usd(1505));
    expect(m.spendable, usd(330));
    expect(m.spendingToday, 0);
    expect(m.undecidedDeposits, isEmpty);
  });

  test('paying a card only for new charges leaves the pool alone', () {
    final m = run(s1.withTxns([
      txn('KROGER', 200, account: 'discover', primary: 'FOOD_AND_DRINK'),
      txn('DISCOVER E-PAYMENT', 150, primary: 'LOAN_PAYMENTS'),
    ]));
    expect(m.pool, usd(1430));
    expect(m.owedOnCards['discover'], usd(50));
  });

  test('my own changes win over the rules', () {
    final d = s1.withTxns([txn('TARGET', 30, id: 't')]);
    expect(run(d.copyWith(overrides: [const TxnOverride(txnId: 't', counts: false)])).pool, usd(1630));
    final m = run(d.copyWith(overrides: [const TxnOverride(txnId: 't', category: Category.groceries)]));
    expect(m.view('t')!.category, Category.groceries);
    expect(m.pool, usd(1600));
  });

  test('marked paid by hand, then posts: counted once', () {
    final paid = s1.copyWith(payments: [ItemPayment(itemId: 'netflix', cycle: Month(2026, 12), planned: usd(18), at: at(dec21))]);
    expect(run(paid).pool, usd(1612));
    expect(run(paid).spendable, usd(330));
    final posted = run(paid.withTxns([txn('NETFLIX.COM', 18, day: Day(2026, 12, 23))]), Day(2026, 12, 23));
    expect(posted.pool, usd(1612));
    expect(posted.spendingToday, 0);
  });

  test('card payment marked paid by hand, then posts: counted once', () {
    final paid = s1.copyWith(payments: [ItemPayment(itemId: 'discover', cycle: Month(2026, 12), planned: usd(75), at: at(dec21))]);
    expect(run(paid).pool, usd(1555));
    final posted = run(paid.withTxns([txn('DISCOVER E-PAYMENT', 75, day: dec21 + 2, primary: 'LOAN_PAYMENTS')]), dec21 + 2);
    expect(posted.pool, usd(1555));
    expect(posted.spendable, usd(330));
  });

  test('transactions before the start date, or already in the starting balance, are history', () {
    final d = s1.withTxns([
      txn('TARGET', 50, day: dec21 - 1, id: 'old'),
      txn('TARGET', 20, id: 'morning'),
    ]);
    final m = run(d.copyWith(settings: d.settings.copyWith(baseline: {'morning'})));
    expect(m.pool, usd(1630));
    expect(m.view('old')!.history, true);
    expect(m.view('old')!.spending, usd(50));
  });

  test('expected balance follows the bank through every kind of event', () {
    // The bank: 1630 mine + 200 not mine.
    var d = s1.copyWith(settings: s1.settings.copyWith(startingNotMine: usd(200)));
    expect(run(d).expectedBalance, usd(1830));
    d = d.jordan().withTxns([
      txn('ACME PAYROLL', -1000, primary: 'INCOME'),
      txn('KROGER', 60, account: 'discover', primary: 'FOOD_AND_DRINK'),
      txn('TARGET', 25),
      txn('DISCOVER E-PAYMENT', 100, primary: 'LOAN_PAYMENTS'),
      zelle('Maya', 100),
    ]).copyWith(
      goals: [Goal(id: 'g', name: 'G', target: 1)],
      goalEntries: [GoalEntry(id: '1', goalId: 'g', amount: usd(50), at: at(dec21))],
      payments: [ItemPayment(itemId: 'netflix', cycle: Month(2026, 12), planned: usd(18), at: at(dec21))],
    );
    expect(run(d).expectedBalance, usd(1830 + 400 + 1000 - 25 - 100 - 100));
  });

  test('lib/money has no Flutter imports', () {
    for (final f in Directory('lib/money').listSync().whereType<File>()) {
      expect(f.readAsStringSync(), isNot(contains('package:flutter')), reason: f.path);
    }
  });
}
