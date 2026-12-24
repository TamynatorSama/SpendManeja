import 'package:flutter/material.dart' show Key, SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:spendmaneja/data/demo.dart';
import 'package:spendmaneja/data/notifications.dart';
import 'package:spendmaneja/data/supabase_repository.dart';
import 'package:spendmaneja/money/alerts.dart';
import 'package:spendmaneja/money/day.dart';
import 'package:spendmaneja/money/engine.dart';
import 'package:spendmaneja/money/models.dart';

import 'app_harness.dart';
import 'fake_remote.dart';
import 'money_fixture.dart';
import 'supabase_test.dart' show live;

SubscriptionDecision cancelledHulu([SubscriptionStatus status = SubscriptionStatus.cancelled]) =>
    SubscriptionDecision(id: 'hulu', name: 'Hulu', status: status, amount: usd(9), decidedOn: dec21 - 5);

void main() {
  // The budget accounts hold what's expected, so only the case under test alerts.
  BudgetData base() => startingState().copyWith(accounts: [
        const Account(id: 'chase', bankId: 'b1', bankName: 'Chase', name: 'Chase Checking', kind: AccountKind.checking, inBudget: true, balance: 163000),
        ...startingState().accounts.skip(1),
      ]);
  List<Alert> run(BudgetData d, [Day? today]) {
    final m = computeMoney(d, today ?? dec21);
    return [for (final a in findAlerts(d, m)) if (a.kind != AlertKind.numbers) a];
  }

  test('nothing to say', () => expect(findAlerts(base(), computeMoney(base(), dec21)), isEmpty));

  test('a new charge from a cancelled subscription creates an alert', () {
    final d = base().copyWith(subscriptions: [cancelledHulu()]).withTxns([txn('HULU 877-8244858', 9, id: 'h')]);
    final a = run(d).single;
    expect([a.kind, a.id, a.title], [AlertKind.cancelled, 'cancelled-h', 'Hulu charged you again']);
    expect(run(base().copyWith(subscriptions: [cancelledHulu(SubscriptionStatus.paying)]).withTxns([txn('HULU', 9)])), isEmpty);
    // The charge from before I cancelled doesn't count.
    expect(run(base().copyWith(subscriptions: [cancelledHulu()]).withTxns([txn('HULU', 9, day: dec21 - 6)])), isEmpty);
  });

  test('a deposit, a payment due tomorrow, a bank and a difference', () {
    expect(run(base().withTxns([zelle('Jordan', -400)])).single.kind, AlertKind.deposit);
    expect(run(base(), dec21 + 1).map((a) => a.id), ['due-netflix@2026-12']);
    expect(run(base().copyWith(banks: const [Bank(id: 'b1', name: 'Chase', status: BankStatus.needsSignIn)])).single.kind, AlertKind.bank);
    final off = base().withTxns([txn('SHOP', 40)]);
    final a = findAlerts(off, computeMoney(off, dec21)).single;
    expect([a.kind, a.route], [AlertKind.numbers, '/check']);
    final left = off.copyWith(settings: off.settings.copyWith(leftDifference: 4000));
    expect(findAlerts(left, computeMoney(left, dec21)), isEmpty);
  });

  test('the phone notifies once for each, and says when setup can go on', () async {
    final store = MemoryStore();
    final remote = FakeRemote(data: demoData(), email: 'me');
    final repository = SupabaseRepository(remote, store);
    await repository.open();
    await announce(repository, true, null);
    expect(await store.readSet('_notified'), contains('deposit-jordan'));
    // This phone's own lists don't get in the way of the data.
    expect((await SupabaseRepository(remote, store).open()).expenses.length, 7);

    final fresh = SupabaseRepository(FakeRemote(data: const BudgetData(banks: [Bank(id: 'b', name: 'Chase', status: BankStatus.ok)])), MemoryStore());
    await fresh.open();
    expect(phoneAlerts(fresh, false), isEmpty);
    expect(phoneAlerts(fresh, true).single.route, '/setup');
  });

  testWidgets('the bell list: open one, and answer a cancelled subscription', (tester) async {
    final start = demoData().copyWith(subscriptions: [cancelledHulu()]).withTxns([txn('HULU', 9, id: 'h')]);
    for (final (button, status, expenses) in [('Got it', SubscriptionStatus.cancelled, 7), ("I'm still paying", SubscriptionStatus.paying, 8)]) {
      final remote = FakeRemote(data: start, email: 'me');
      await openApp(tester, overrides: live(remote, MemoryStore()));
      await tester.tap(find.bySemanticsLabel(RegExp('^Alerts')));
      await tester.pumpAndSettle();
      await shot(tester, 'alerts');
      await tapText(tester, button);
      expect(find.text('Hulu charged you again'), findsNothing);
      expect(remote.data.subscriptions.single.status, status);
      expect(remote.data.expenses.length, expenses);
      await tapText(tester, 'Choose');
      expect(find.text('How much of this is yours?'), findsOneWidget);
      await tester.pumpWidget(const SizedBox(key: Key('closed')));
    }
  });
}
