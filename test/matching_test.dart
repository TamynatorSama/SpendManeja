import 'package:flutter/widgets.dart' show SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:spendmaneja/data/upkeep.dart';
import 'package:spendmaneja/money/day.dart';
import 'package:spendmaneja/money/engine.dart';
import 'package:spendmaneja/money/models.dart';

import 'app_harness.dart';
import 'fake_remote.dart';
import 'money_fixture.dart';
import 'package:spendmaneja/data/demo.dart';
import 'supabase_test.dart' show live;

void main() {
  final s1 = startingState();
  Money run(BudgetData d, [Day? today]) => computeMoney(d, today ?? dec21);
  bool paid(Money m, String id) => m.commitments.every((c) => c.itemId != id);

  test('expense: by name, or by the name on the statement', () {
    expect(paid(run(s1.withTxns([txn('NETFLIX.COM', 18, day: dec21)])), 'netflix'), true);
    expect(paid(run(s1.withTxns([txn('TMOBILE*AUTO PAY', 60)])), 'phone'), true);
    expect(paid(run(s1.withTxns([txn('VERIZON', 60)])), 'phone'), false);
    expect(paid(run(s1.withTxns([txn('T-MOBILE AUTOPAY', 60)])), 'phone'), true);
  });

  test('expense: amount within 15% or \$5, date within 5 days', () {
    expect(paid(run(s1.withTxns([txn('RENT', 977.50, day: dec21 + 5)]), dec21 + 5), 'rent'), true);
    expect(paid(run(s1.withTxns([txn('RENT', 977.51, day: dec21 + 5)]), dec21 + 5), 'rent'), false);
    expect(paid(run(s1.withTxns([txn('NETFLIX', 23)])), 'netflix'), true);
    expect(paid(run(s1.withTxns([txn('NETFLIX', 23.01)])), 'netflix'), false);
    expect(paid(run(s1.withTxns([txn('XFINITY', 32, day: dec21 + 1)]), dec21 + 1), 'internet'), true);
    expect(paid(run(s1.withTxns([txn('XFINITY', 32, day: dec21)])), 'internet'), false);
  });

  test('scenario 15: rent posts, the number does not move', () {
    final m = run(s1.jordan().withTxns([txn('RENT', 850, day: dec21 + 5)]), dec21 + 5);
    expect([m.pool, m.committed, m.spendable, m.spendingToday], [usd(1000), usd(450), usd(550), 0]);
  });

  test('scenario 9: one-time purchase, and a cheaper one gives money back', () {
    final d = s1.copyWith(oneTimes: [OneTime(id: 'coat', name: 'Coat', amount: usd(88), day: dec21 + 2, statementName: 'NORDSTROM')]);
    expect(run(d.withTxns([txn('NORDSTROM', 95)])).spendable, usd(235));
    expect(run(d.withTxns([txn('NORDSTROM', 80)])).spendable, usd(250));
  });

  test('own debt: the bank transaction lowers the balance once', () {
    final d = s1.copyWith(ownDebts: [OwnDebt(id: 'school', name: 'School', total: usd(900), payment: usd(55), dueDay: 24, from: dec21, statementName: 'NELNET')]);
    final m = run(d.withTxns([txn('NELNET PAYMENT', 55, primary: 'LOAN_PAYMENTS')]));
    expect(m.ownDebtBalance['school'], usd(845));
    expect(m.spendable, usd(275));
    final byHand = d.copyWith(payments: [ItemPayment(itemId: 'school', cycle: Month(2026, 12), planned: usd(55), at: at(dec21))]);
    final both = run(byHand.withTxns([txn('NELNET PAYMENT', 55, primary: 'LOAN_PAYMENTS')]));
    expect([both.ownDebtBalance['school'], both.pool], [usd(845), usd(1630 - 55)]);
  });

  test('card payments and held money', () {
    final card = run(s1.withTxns([txn('DISCOVER E-PAYMENT', 75, primary: 'LOAN_PAYMENTS')]));
    expect(paid(card, 'discover'), true);
    expect(card.spendable, usd(330));
    final held = run(s1.jordan().withTxns([zelle('Maya', 180)]));
    expect([held.held, held.pool], [0, usd(1850)]);
  });

  test('marked paid, then posts later at another amount: counted once', () {
    final d = s1.copyWith(payments: [ItemPayment(itemId: 'rent', cycle: Month(2026, 12), planned: usd(850), at: at(dec21))]);
    final m = run(d.withTxns([txn('RENT', 860, day: dec21 + 7)]), dec21 + 7);
    expect(m.pool, usd(1630 - 860));
    expect(m.spendingToday, usd(10));
  });

  test('one transaction pays one item only', () {
    final d = s1.copyWith(expenses: [monthly('Gym', 30, 22), Expense(id: 'gym2', name: 'Gym', amount: usd(30), dueDay: 23, from: dec21)]);
    final m = run(d.withTxns([txn('GYM', 30)]));
    expect(m.commitments.where((c) => c.name == 'Gym').length, 1);
  });

  test('a saved match survives edits, and is dropped when the transaction goes', () {
    var d = s1.withTxns([txn('RENT', 850, id: 'r', day: dec21 + 5)]);
    final day = dec21 + 5;
    final saved = upkeep(d, run(d, day), at(day)).whereType<ItemPayment>().single;
    expect([saved.itemId, saved.txnId, saved.planned], ['rent', 'r', usd(850)]);
    d = d.copyWith(payments: [saved], expenses: [for (final e in d.expenses) e.id == 'rent' ? monthly('Rent', 2000, 28) : e]);
    expect(run(d, day).view('r')!.spending, 0);
    expect(paid(run(d, day), 'rent'), true);
    // Removing the expense doesn't turn the payment into spending.
    expect(run(d.copyWith(expenses: []), day).view('r')!.kind, TxnKind.planned);
    // The bank takes the transaction back: rent is due again.
    expect(paid(run(d.copyWith(txns: []), day), 'rent'), false);
    // I say it's ordinary spending: rent is due again too.
    final mine = run(d.copyWith(overrides: [const TxnOverride(txnId: 'r', counts: true)]), day);
    expect([mine.view('r')!.spending, paid(mine, 'rent')], [usd(850), false]);
    expect(upkeep(d, run(d, day), at(day)).whereType<ItemPayment>(), isEmpty);
  });

  test('pending transactions are matched but not saved yet', () {
    final d = s1.withTxns([txn('NETFLIX', 18, id: 'p', pending: true)]);
    expect(paid(run(d), 'netflix'), true);
    expect(upkeep(d, run(d), at(dec21)).whereType<ItemPayment>(), isEmpty);
  });

  testWidgets('Check my numbers: match, difference, leave it, adjust', (tester) async {
    await openApp(tester);
    await openTab(tester, 'Plan');
    expect(find.text('Your numbers match your banks.'), findsOneWidget);

    BudgetData off(int cents) => demoData().copyWith(accounts: [
          for (final a in demoData().accounts)
            a.id == 'chase' ? Account(id: a.id, bankId: a.bankId, name: a.name, kind: a.kind, inBudget: true, balance: a.balance + cents, available: a.available! + cents) : a,
        ]);
    final remote = FakeRemote(data: off(4000), email: 'me');
    await tester.pumpWidget(const SizedBox());
    await openApp(tester, overrides: live(remote, MemoryStore()));
    await openTab(tester, 'Plan');
    expect(textIn(tester, 'difference'), r'$40 more than expected');
    await tapText(tester, 'Leave it');
    expect(find.text('You chose to leave this difference.'), findsOneWidget);
    await shot(tester, 'check');
    await tapText(tester, 'Add the difference to my pool');
    expect(find.text('Your numbers match your banks.'), findsOneWidget);
    await openTab(tester, 'Home');
    expect(textIn(tester, 'home-amount'), r'$33'); // 370 ÷ 11
    // The sync saved today's debt total too.
    expect(remote.data.snapshots.last.owed, usd(5040));
  });
}
