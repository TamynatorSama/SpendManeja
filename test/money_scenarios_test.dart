import 'package:flutter_test/flutter_test.dart';
import 'package:spendmaneja/money/day.dart';
import 'package:spendmaneja/money/engine.dart';
import 'package:spendmaneja/money/models.dart';

import 'money_fixture.dart';

void main() {
  final s1 = startingState();
  final s2 = s1.jordan();
  Money run(BudgetData d, [Day? today]) => computeMoney(d, today ?? dec21);

  void expectMoney(Money m, {num? pool, num? spendable, num? today, num? week, num? held}) {
    if (pool != null) expect(m.pool, usd(pool), reason: 'pool');
    if (spendable != null) expect(m.spendable, usd(spendable), reason: 'spendable');
    if (today != null) expect(m.todayLeft, usd(today), reason: 'today');
    if (week != null) expect(m.weekLeft, usd(week), reason: 'week');
    if (held != null) expect(m.held, usd(held), reason: 'held');
  }

  test('1. starting state', () {
    final m = run(s1);
    expect(m.daysLeft, 11);
    expect(m.weekDays, 7);
    expect(m.committed, usd(1300));
    expectMoney(m, pool: 1630, spendable: 330, today: 30, week: 210);
  });

  test('2. part of a deposit is mine', () {
    expectMoney(run(s2), pool: 1850, spendable: 550, today: 50, week: 350, held: 180);
  });

  test('3. sending Maya her money is not spending', () {
    final m = run(s2.withTxns([zelle('Maya', 180)]));
    expectMoney(m, today: 50, held: 0);
    expect(m.spendingToday, 0);
  });

  test('4. sending Maya more than I held', () {
    final m = run(s2.withTxns([zelle('Maya', 200, id: 'z')]));
    expectMoney(m, today: 30, held: 0);
    expect(m.view('z')!.spending, usd(20));
    expect(m.view('z')!.label, 'Sent to someone');
  });

  test('5. putting money in goals', () {
    final m = run(s2.copyWith(
      goals: [Goal(id: 'e', name: 'Emergency Fund', target: usd(1000)), Goal(id: 'm', name: 'Moving Fund', target: usd(1500))],
      goalEntries: [
        GoalEntry(id: '1', goalId: 'e', amount: usd(80), at: at(dec21)),
        GoalEntry(id: '2', goalId: 'm', amount: usd(30), at: at(dec21)),
      ],
    ));
    expectMoney(m, spendable: 440, today: 40, week: 280);
  });

  test('6. all of a deposit is mine', () {
    expectMoney(run(s1.jordan(mine: 400)), spendable: 730, today: 66, held: 0);
  });

  test('7. adding Hulu', () {
    expectMoney(run(s1.copyWith(expenses: [...s1.expenses, monthly('Hulu', 11, 29)])), spendable: 319, today: 29);
  });

  final s8 = s1.copyWith(oneTimes: [
    OneTime(id: 'coat', name: 'Coat', type: 'Shopping', amount: usd(88), day: Day(2026, 12, 23), statementName: 'NORDSTROM'),
  ]);
  test('8. planning a coat', () => expectMoney(run(s8), spendable: 242, today: 22));

  test('9. the coat costs more than planned', () {
    final m = run(s8.withTxns([txn('NORDSTROM #0412', 95, id: 'coat-t')]));
    expectMoney(m, pool: 1630 - 95, spendable: 235);
    expect(m.commitments.where((c) => c.itemId == 'coat'), isEmpty);
    expect(m.view('coat-t')!.spending, usd(7));
  });

  final s10 = s1.copyWith(ownDebts: [
    OwnDebt(id: 'school', name: 'School', type: 'School', total: usd(900), payment: usd(55), dueDay: 29, from: dec21),
  ]);
  test('10. adding a school debt', () {
    final m = run(s10);
    expectMoney(m, spendable: 275, today: 25);
    expect(m.ownDebtBalance['school'], usd(900));
  });

  test('11. I paid it', () {
    final m = run(s10.copyWith(payments: [
      ItemPayment(itemId: 'school', cycle: Month(2026, 12), planned: usd(55), at: at(dec21)),
    ]));
    expect(m.ownDebtBalance['school'], usd(845));
    expectMoney(m, today: 25, spendable: 275);
  });

  test('12. spending \$18 today', () {
    final d = s2.withTxns([txn('TARGET', 18)]);
    expectMoney(run(d), today: 32);
    final tomorrow = run(d, dec21 + 1);
    expect(tomorrow.spendable, usd(532));
    expect(tomorrow.share, usd(53));
  });

  test('13. spending \$80 today', () {
    final d = s2.withTxns([txn('TARGET', 80)]);
    expectMoney(run(d), today: -30);
    expect(run(d, dec21 + 1).share, usd(47));
  });

  test('14. rent goes up to \$2,000', () {
    final m = run(s2.copyWith(expenses: [for (final e in s2.expenses) e.id == 'rent' ? monthly('Rent', 2000, 28) : e]));
    expect(m.spendable, usd(-600));
    expect(m.short, usd(600));
    expectMoney(m, today: 0, week: 0);
    expect(m.periodLeft, 0);
  });

  test('15. rent posts', () {
    final day = Day(2026, 12, 26);
    final m = run(s2.withTxns([txn('RENT PAYMENT', 850, day: day, primary: 'RENT_AND_UTILITIES')]), day);
    expect(m.committed, usd(450));
    expectMoney(m, pool: 1000, spendable: 550);
    expect(m.spendingToday, 0);
  });

  test('16. card purchase, then a card payment', () {
    final groceries = txn('KROGER', 46.18, account: 'discover', primary: 'FOOD_AND_DRINK', detailed: 'FOOD_AND_DRINK_GROCERIES');
    expect(run(s1.withTxns([groceries])).pool, usd(1630 - 46.18));
    final m = run(s1.withTxns([
      groceries,
      txn('DISCOVER E-PAYMENT', 121.18, id: 'pay', primary: 'LOAN_PAYMENTS', detailed: 'LOAN_PAYMENTS_CREDIT_CARD_PAYMENT'),
      txn('INTERNET PAYMENT - THANK YOU', -121.18, account: 'discover', primary: 'LOAN_PAYMENTS'),
    ]));
    expect(m.view('pay')!.pool, usd(-75));
    expect(m.owedOnCards['discover'], 0);
    expect(m.commitments.where((c) => c.itemId == 'discover'), isEmpty);
    expectMoney(m, pool: 1630 - 46.18 - 75, spendable: 283.82);
    expect(m.spendingToday, usd(46.18));
  });

  List<Txn> move(String to) => [
        txn('Online transfer', 100, id: 'out', primary: 'TRANSFER_OUT', detailed: 'TRANSFER_OUT_ACCOUNT_TRANSFER'),
        txn('Transfer in', -100, id: 'in', account: to, day: dec21 + 2, primary: 'TRANSFER_IN'),
      ];

  test('17. between two budget accounts', () {
    final m = run(s1.withTxns(move('regions')));
    expectMoney(m, pool: 1630, spendable: 330, today: 30, week: 210);
    expect(m.undecidedDeposits, isEmpty);
  });

  test('18. moved to savings', () {
    final m = run(s1.withTxns(move('chime')));
    expectMoney(m, pool: 1530, spendable: 230);
    expect(m.view('out')!.label, 'Moved to savings');
    expect(m.view('out')!.spending, 0);
  });

  test('19. a refund', () {
    final m = run(s1.withTxns([txn('TARGET', -15, id: 'r')]));
    expectMoney(m, pool: 1645, spendable: 345);
    expect(m.view('r')!.kind, TxnKind.refund);
    expect(m.view('r')!.category, Category.other);
    expect(m.view('r')!.spending, usd(-15));
  });

  test('20. pending to posted', () {
    final m = run(s1.withTxns([
      txn('COFFEE', 12.34, id: 'p', pending: true, primary: 'FOOD_AND_DRINK'),
      txn('COFFEE', 14.34, pendingId: 'p', primary: 'FOOD_AND_DRINK'),
    ]));
    expectMoney(m, pool: 1630 - 14.34);
    expect(m.spendingToday, usd(14.34));
  });

  test('21. plan until next payday', () {
    final m = run(s1.copyWith(
      settings: s1.settings.copyWith(
        planUntil: PlanUntil.nextPayday,
        paycheck: Paycheck(name: 'Work', amount: usd(1500), next: Day(2027, 1, 8), everyDays: 14),
      ),
    ));
    expect(m.end, Day(2027, 1, 7));
    expect(m.daysLeft, 18);
    expect(m.commitments.last.itemId, 'gym');
    expectMoney(m, spendable: 300, today: 16, week: 116);
  });
}
