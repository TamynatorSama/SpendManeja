import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendmaneja/data/demo.dart';
import 'package:spendmaneja/money/models.dart';

import 'alerts_test.dart' show cancelledHulu;
import 'app_harness.dart';
import 'fake_remote.dart';
import 'money_fixture.dart';
import 'setup_test.dart' show beforeSetup;
import 'supabase_test.dart' show live;

const long = 'Transcontinental Neighborhood Cooperative Membership and Services Association';
const _big = 1234567;

/// Demo data with long names and amounts in the hundreds of thousands.
BudgetData stress() {
  final d = demoData();
  int up(int cents) => cents * 137;
  return d.copyWith(
    settings: d.settings.copyWith(paycheck: Paycheck(name: long, amount: up(150000), next: dec21 + 4, everyDays: 14), leftDifference: 5),
    banks: [for (final b in d.banks) Bank(id: b.id, name: '${b.name} $long', status: b.id == d.banks.first.id ? BankStatus.needsSignIn : BankStatus.ok, syncedAt: b.syncedAt)],
    accounts: [
      for (final a in d.accounts)
        Account(id: a.id, bankId: a.bankId, bankName: long, name: '${a.name} $long', mask: a.mask, kind: a.kind, inBudget: a.inBudget, balance: up(a.balance), available: a.available == null ? null : up(a.available!)),
    ],
    txns: [for (final t in d.txns) Txn(id: t.id, accountId: t.accountId, amount: t.amount.abs() > 30000 ? up(t.amount) : t.amount, day: t.day, name: '${t.name} $long', merchant: t.merchant == null ? null : '${t.merchant} $long', pending: t.pending, primary: t.primary, detailed: t.detailed)],
    expenses: [for (final e in d.expenses) Expense(id: e.id, name: '${e.name} $long', type: e.type, amount: up(e.amount), dueDay: e.dueDay, from: e.from)],
    ownDebts: [OwnDebt(id: 'own', name: long, type: 'School', total: _big * 10, payment: up(5500), dueDay: 22, from: dec21)],
    goals: [for (final g in d.goals) Goal(id: g.id, name: '${g.name} $long', target: up(g.target), by: g.by, position: g.position)],
    subscriptions: [cancelledHulu()],
  ).withTxns([txn('HULU $long', 98765.43, id: 'h')]);
}

Future<void> _scroll(WidgetTester tester) async {
  final lists = find.byType(Scrollable).evaluate().where((e) => axisDirectionToAxis((e.widget as Scrollable).axisDirection) == Axis.vertical);
  for (var i = 0; i < 6 && lists.isNotEmpty; i++) {
    await tester.drag(find.byWidget(lists.first.widget), const Offset(0, -500), warnIfMissed: false);
    await tester.pumpAndSettle();
  }
}

/// Opens every screen and sheet. An overflow anywhere fails the test.
Future<void> _tour(WidgetTester tester, String name, Future<void> Function() check) async {
  Future<void> look(String screen) async {
    await shot(tester, '$name-$screen');
    await check();
    await _scroll(tester);
    await shot(tester, '$name-$screen-end');
    await check();
  }

  Future<void> back() async {
    await tester.tap(find.text('Back').last);
    await tester.pumpAndSettle();
  }

  await look('home');
  for (final icon in ['Settings', 'Alerts']) {
    await openTab(tester, 'Plan');
    await openTab(tester, 'Home');
    await tester.ensureVisible(find.bySemanticsLabel(RegExp('^$icon')).first);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel(RegExp('^$icon')).first);
    await tester.pumpAndSettle();
    await look(icon.toLowerCase());
    await back();
  }
  for (final tab in ['Activity', 'Plan', 'Goals', 'Debt']) {
    await openTab(tester, tab);
    await look(tab.toLowerCase());
  }
  await openTab(tester, 'Goals');
  await tapText(tester, 'Add money');
  await look('save-sheet');
  await tapText(tester, 'Cancel');
  await openTab(tester, 'Plan');
  await tapText(tester, 'Add or edit expenses');
  await look('expenses');
}

void main() {
  testWidgets('long names and large amounts fit at 360 px and 1.3 text', (tester) async {
    final remote = FakeRemote(data: stress(), email: 'someone.with.a.very.long.address@example-university.edu');
    await openApp(tester, size: const Size(360, 740), textScale: 1.3, overrides: live(remote, MemoryStore()));
    await _tour(tester, 'stress', () async {});
  });

  testWidgets('setup fits at 360 px and 1.3 text', (tester) async {
    final d = beforeSetup();
    final remote = FakeRemote(
      data: d.copyWith(txns: [for (final t in d.txns) Txn(id: t.id, accountId: t.accountId, amount: t.amount * 137, day: t.day, name: t.name, merchant: '${t.name} $long', primary: t.primary, detailed: t.detailed)]),
      email: 'me',
    );
    await openApp(tester, size: const Size(360, 740), textScale: 1.3, overrides: live(remote, MemoryStore()));
    for (final (i, button) in ['Continue', 'Continue', 'Continue', 'Still paying', 'I cancelled it', 'Continue', 'Continue', 'Skip'].indexed) {
      await shot(tester, 'stress-setup-$i');
      await tapText(tester, button);
    }
    await shot(tester, 'stress-setup-8');
    expect(find.text('Go to my budget'), findsOneWidget);
  });

  testWidgets('no transactions, goals, debts or expenses', (tester) async {
    final d = demoData();
    final empty = BudgetData(settings: d.settings, banks: d.banks, accounts: [d.accounts.first]);
    await openApp(tester, overrides: live(FakeRemote(data: empty, email: 'me'), MemoryStore()));
    for (final tab in ['Home', 'Activity', 'Plan', 'Goals', 'Debt']) {
      await openTab(tester, tab);
      await shot(tester, 'empty-${tab.toLowerCase()}');
    }
  });

  testWidgets('labels, tap targets and contrast', (tester) async {
    final semantics = tester.ensureSemantics();
    await openApp(tester);
    await _tour(tester, 'a11y', () async {
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await expectLater(tester, meetsGuideline(const MinimumTapTargetGuideline(size: Size(44, 44), link: '')));
    });
    // On a tall screen nothing scrolls under the floating nav, where covered text looks low in contrast.
    await tester.pumpWidget(const SizedBox());
    await openApp(tester, size: const Size(412, 3200));
    await _tour(tester, 'tall', () => expectLater(tester, meetsGuideline(textContrastGuideline)));
    semantics.dispose();
  });
}
