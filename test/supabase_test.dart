import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart' show Key, TextField;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:spendmaneja/data/demo.dart';
import 'package:spendmaneja/data/link.dart';
import 'package:spendmaneja/data/local_store.dart';
import 'package:spendmaneja/data/providers.dart';
import 'package:spendmaneja/data/remote.dart';
import 'package:spendmaneja/data/repository.dart';
import 'package:spendmaneja/data/supabase_repository.dart';
import 'package:spendmaneja/data/sync.dart';
import 'package:spendmaneja/data/tables.dart';
import 'package:spendmaneja/money/day.dart';
import 'package:spendmaneja/money/engine.dart';
import 'package:spendmaneja/money/models.dart';
import 'package:spendmaneja/screens/settings.dart';

import 'app_harness.dart';
import 'fake_remote.dart';
import 'money_fixture.dart';

List<Override> live(FakeRemote remote, MemoryStore store, {OpenLink? link}) => [
      remoteProvider.overrideWithValue(remote),
      localStoreProvider.overrideWithValue(store),
      nowProvider.overrideWithValue(() => demoNow),
      if (link != null) openLinkProvider.overrideWithValue(link),
    ];

void main() {
  test('every record survives the trip to Supabase and back', () {
    final d = demoData().jordan().copyWith(
      overrides: [const TxnOverride(txnId: 'a', counts: false, category: Category.transport)],
      decisions: [DepositDecision(txnId: 'jordan', mine: 22000, heldFor: 'Maya', sentOn: dec21)],
      oneTimes: [OneTime(id: 'o', name: 'Coat', type: 'Shopping', amount: 8800, day: Day(2026, 12, 23), statementName: 'N')],
      debtPlans: [const DebtPlan(accountId: 'discover', payment: 10000, dueDay: 3)],
      ownDebts: [OwnDebt(id: 's', name: 'School', type: 'School', total: 90000, from: dec21, payment: 5500, dueDay: 29, aprBps: 450)],
      payments: [ItemPayment(itemId: 's', cycle: Month(2026, 12), planned: 5500, at: demoNow, txnId: 't')],
      adjustments: [Adjustment(id: 'x', amount: -500, at: demoNow)],
    );
    final wire = (jsonDecode(jsonEncode(tablesFromData(d))) as Map).map((k, v) => MapEntry(k as String, (v as List).cast<Json>()));
    final back = dataFromTables(wire);
    expect(jsonEncode(tablesFromData(back)), jsonEncode(tablesFromData(d)));
    expect(back.accounts.first.bankName, 'Chase');
    final a = computeMoney(d, dec21), b = computeMoney(back, dec21);
    expect([b.pool, b.spendable, b.held, b.expectedBalance], [a.pool, a.spendable, a.held, a.expectedBalance]);
  });

  test('the drift store keeps, replaces and clears', () async {
    final store = DriftStore(NativeDatabase.memory());
    expect(await store.read(), isEmpty);
    await store.write({'a': '1', 'b': '2'});
    await store.write({'a': '3'});
    expect(await store.read(), {'a': '3', 'b': '2'});
    await store.clear();
    expect(await store.read(), isEmpty);
    await store.close();
  });

  test('saving goes to Supabase first, then to the local copy', () async {
    final remote = FakeRemote(data: demoData(), email: 'me'), store = MemoryStore();
    final repository = SupabaseRepository(remote, store);
    await repository.open();
    await repository.save([monthly('Hulu', 11, 29)]);
    expect(remote.data.expenses.length, 8);
    expect(store.tables['expenses'], contains('Hulu'));
    await repository.save([demoData().accounts[2].withBudget(true)], remove: [demoData().expenses.first]);
    expect(remote.data.expenses.length, 7);
    expect(remote.data.accounts[2].inBudget, true);

    remote.failure = const RemoteFailure(FailureKind.offline);
    await expectLater(repository.save([monthly('Max', 11, 29)]), throwsA(isA<SaveFailed>()));
    expect(store.tables['expenses'], isNot(contains('Max')));
    // A new start opens from the local copy, without Supabase.
    final offline = await SupabaseRepository(remote, store).open();
    expect(offline.expenses.map((e) => e.name), contains('Hulu'));
  });

  test('sync calls each bank until there is no more', () async {
    final remote = FakeRemote(email: 'me')
      ..syncAnswers = [
        {'more': true, 'ready': false, 'needs_sign_in': false},
        {'more': true, 'ready': false, 'needs_sign_in': false},
        {'more': false, 'ready': true, 'needs_sign_in': false},
      ];
    expect(await syncBanks(remote, ['b1']), true);
    expect(remote.calls.length, 3);
  });

  group('transactions shaped like Plaid sends them', () {
    // Rows as the sync function writes them, with version 2 categories.
    Json row(String id, String account, int amount, String name, String primary, String detailed, {String day = '2026-12-21', bool pending = false, String? pendingId}) => {
          'id': id,
          'account_id': account,
          'amount': amount,
          'day': day,
          'name': name,
          'merchant': null,
          'pending': pending,
          'pending_id': pendingId,
          'primary_category': primary,
          'detailed_category': detailed,
        };
    Money run(List<Json> rows) {
      final tables = tablesFromData(startingState());
      tables['transactions'] = rows;
      tables['banks'] = [
        for (final (id, name) in [('b1', 'Chase'), ('b2', 'Regions'), ('b3', 'Chime'), ('b4', 'Discover')]) {'id': id, 'name': name, 'status': 'ok', 'synced_at': null},
      ];
      return computeMoney(dataFromTables(tables), dec21);
    }

    test('16. card purchase and card payment', () {
      final m = run([
        row('1', 'discover', 4618, 'KROGER #482 AUSTIN TX', 'FOOD_AND_DRINK', 'FOOD_AND_DRINK_GROCERIES'),
        row('2', 'chase', 12118, 'DISCOVER E-PAYMENT 4390 WEB ID: 2510020270', 'LOAN_PAYMENTS', 'LOAN_PAYMENTS_CREDIT_CARD_PAYMENT'),
        row('3', 'discover', -12118, 'INTERNET PAYMENT - THANK YOU', 'LOAN_DISBURSEMENTS', 'LOAN_DISBURSEMENTS_OTHER_DISBURSEMENT', day: '2026-12-22'),
      ]);
      expect(m.spendable, 28382);
      expect(m.commitments.any((c) => c.itemId == 'discover'), false);
    });
    test('17. between budget accounts', () {
      final m = run([
        row('1', 'chase', 10000, 'Online Transfer to REGIONS', 'TRANSFER_OUT', 'TRANSFER_OUT_ACCOUNT_TRANSFER'),
        row('2', 'regions', -10000, 'JPMorgan Chase Ext Trnsfr', 'TRANSFER_IN', 'TRANSFER_IN_ACCOUNT_TRANSFER', day: '2026-12-23'),
      ]);
      expect([m.pool, m.undecided], [163000, 0]);
    });
    test('18. to savings', () {
      final m = run([
        row('1', 'chase', 10000, 'CHIME TRANSFER', 'TRANSFER_OUT', 'TRANSFER_OUT_SAVINGS'),
        row('2', 'chime', -10000, 'Transfer from Chase', 'TRANSFER_IN', 'TRANSFER_IN_SAVINGS'),
      ]);
      expect(m.spendable, 23000);
      expect(m.view('1')!.label, 'Moved to savings');
    });
    test('19. refund', () {
      final m = run([row('1', 'chase', -1500, 'TARGET 00012', 'GENERAL_MERCHANDISE', 'GENERAL_MERCHANDISE_SUPERSTORES')]);
      expect(m.spendable, 34500);
      expect(m.view('1')!.spending, -1500);
    });
    test('20. pending to posted', () {
      final m = run([
        row('p', 'chase', 1234, 'BLUE DOOR COFFEE', 'FOOD_AND_DRINK', 'FOOD_AND_DRINK_COFFEE', pending: true),
        row('q', 'chase', 1434, 'BLUE DOOR COFFEE', 'FOOD_AND_DRINK', 'FOOD_AND_DRINK_COFFEE', pendingId: 'p'),
      ]);
      expect(m.pool, 163000 - 1434);
    });
    test('money sent through an app, without the app in the name', () {
      final m = run([row('1', 'chase', 2500, 'ACH TRANSFER 0221', 'TRANSFER_OUT', 'TRANSFER_OUT_TRANSFER_OUT_FROM_APPS')]);
      expect(m.view('1')!.label, 'Sent to someone');
    });
  });

  testWidgets('sign in, see my data, export it and sign out', (tester) async {
    final remote = FakeRemote(data: demoData()), store = MemoryStore();
    String? exported;
    await openApp(tester, overrides: [...live(remote, store), shareFileProvider.overrideWithValue((_, text) async => exported = text)]);
    await shot(tester, 'welcome');
    await tapText(tester, 'Get started');
    await tester.enterText(find.byType(TextField).first, 'me@example.com');
    await tester.enterText(find.byType(TextField).last, 'wrong');
    await tester.pumpAndSettle();
    await tapText(tester, 'Sign in', last: true);
    expect(find.text("That email and password don't match."), findsOneWidget);
    await shot(tester, 'sign-in');
    await tester.enterText(find.byType(TextField).last, 'right');
    await tester.pumpAndSettle();
    await tapText(tester, 'Sign in', last: true);
    expect(textIn(tester, 'home-amount'), r'$30');
    expect(remote.calls.where((c) => c.$1 == 'sync').length, 4);

    await tester.tap(find.bySemanticsLabel('Settings'));
    await tester.pumpAndSettle();
    await shot(tester, 'settings');
    await tapText(tester, 'Export my data');
    final json = jsonDecode(exported!) as Map;
    expect((json['expenses'] as List).length, 7);
    expect(json.containsKey('transactions'), false);
    await tapText(tester, 'Sign out');
    expect(find.text('Get started'), findsOneWidget);
    expect(store.tables, isEmpty);
  });

  testWidgets('signing in with a slow connection goes Home, not to setup', (tester) async {
    final remote = FakeRemote(data: demoData())..delay = const Duration(seconds: 2);
    await openApp(tester, overrides: live(remote, MemoryStore()));
    await tapText(tester, 'Get started');
    await tester.enterText(find.byType(TextField).first, 'me@example.com');
    await tester.enterText(find.byType(TextField).last, 'right');
    await tester.pump();
    await tester.tap(find.text('Sign in').last);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Connect your banks'), findsNothing);
    expect(find.byKey(const Key('home-amount')), findsNothing, reason: 'nothing to show yet');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('Connect your banks'), findsNothing);
    expect(textIn(tester, 'home-amount'), r'$30');
  });

  testWidgets('offline: opens from the local copy, read-only', (tester) async {
    final remote = FakeRemote(data: demoData(), email: 'me'), store = MemoryStore();
    await SupabaseRepository(remote, store).open();
    remote.failure = const RemoteFailure(FailureKind.offline);
    await openApp(tester, overrides: live(remote, store));
    expect(textIn(tester, 'home-amount'), r'$30');
    expect(textIn(tester, 'status-banner'), contains("You're offline. Updated 4 minutes ago"));
    await shot(tester, 'offline');
    await tapText(tester, 'Choose');
    await tapText(tester, r'Add $400 to my budget');
    expect(find.textContaining("this wasn't saved"), findsOneWidget);
    await tapText(tester, 'Cancel');
    expect(textIn(tester, 'home-amount'), r'$30');
    remote.failure = null;
    await tapText(tester, 'Retry');
    expect(find.byKey(const Key('status-banner')), findsNothing);
  });

  testWidgets('a paused project says so, and Retry works', (tester) async {
    final remote = FakeRemote(data: demoData(), email: 'me')..failure = const RemoteFailure(FailureKind.paused);
    await openApp(tester, overrides: live(remote, MemoryStore()));
    expect(find.textContaining('may be paused'), findsOneWidget);
    await shot(tester, 'paused');
    remote.failure = null;
    await tapText(tester, 'Retry');
    expect(textIn(tester, 'home-amount'), r'$30');
  });

  testWidgets('add a bank, and sign in to one again', (tester) async {
    final remote = FakeRemote(data: demoData(), email: 'me');
    final row = remote.tables['banks']!.first;
    row['status'] = 'needs_sign_in';
    final opened = <String>[];
    await openApp(
      tester,
      overrides: live(remote, MemoryStore(), link: (token) async {
        opened.add(token);
        return (publicToken: 'public', bankName: 'Capital One');
      }),
    );
    expect(textIn(tester, 'status-banner'), contains('Sign in again to Chase'));
    row['status'] = 'ok';
    await tapText(tester, 'Sign in');
    expect(find.byKey(const Key('status-banner')), findsNothing);
    expect(remote.calls.any((c) => c.$1 == 'exchange'), false);
    await tester.tap(find.bySemanticsLabel('Settings'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Add a bank');
    expect(opened, ['link-b-chase', 'link-new']);
    expect(remote.calls.singleWhere((c) => c.$1 == 'exchange').$2, {'public_token': 'public', 'name': 'Capital One'});
  });
}
