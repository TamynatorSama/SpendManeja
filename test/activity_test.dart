import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendmaneja/money/engine.dart';
import 'package:spendmaneja/money/models.dart';

import 'app_harness.dart';
import 'money_fixture.dart';

void main() {
  test('my changes are kept when a pending transaction posts', () {
    final pending = txn('COFFEE', 12, id: 'p', pending: true, primary: 'FOOD_AND_DRINK');
    final posted = txn('COFFEE', 14, id: 'x', pendingId: 'p', primary: 'FOOD_AND_DRINK');
    final d = startingState().copyWith(overrides: [const TxnOverride(txnId: 'p', category: Category.other)]);
    expect(computeMoney(d.withTxns([pending]), dec21).view('p')!.category, Category.other);
    // Plaid may drop the pending one before or after the posted one arrives.
    for (final txns in [[pending, posted], [posted]]) {
      expect(computeMoney(d.withTxns(txns), dec21).view('x')!.category, Category.other);
    }
    final off = startingState().copyWith(overrides: [const TxnOverride(txnId: 'p', counts: false)]);
    expect(computeMoney(off.withTxns([posted]), dec21).pool, usd(1630));
    final decided = startingState().withTxns([txn('PAY', -100, id: 'y', pendingId: 'q', primary: 'INCOME')]);
    expect(computeMoney(decided.copyWith(decisions: [DepositDecision(txnId: 'q', mine: usd(60))]), dec21).pool, usd(1690));
  });

  testWidgets('search, filters, details and deciding on a deposit', (tester) async {
    await openApp(tester);
    await openTab(tester, 'Activity');
    expect(find.text('Today'), findsOneWidget);
    expect(find.text(r'+$400'), findsOneWidget);
    await shot(tester, 'activity');

    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('Nothing matches "zzz".'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'kroger');
    await tester.pumpAndSettle();
    expect(find.text('Kroger'), findsWidgets);
    expect(find.text('Aldi'), findsNothing);

    await tapText(tester, 'Kroger', last: false);
    await shot(tester, 'activity-sheet');
    await tapText(tester, 'Transport');
    expect(find.text('Transport, Discover card'), findsOneWidget);
    await tapText(tester, 'Count as spending');
    expect(find.text('Not counted'), findsOneWidget);
    await tapText(tester, 'Count as spending');
    expect(find.text('Not counted'), findsNothing);
    await tapText(tester, 'Done');

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Money in');
    expect(find.text('Northline Studio'), findsWidgets);
    expect(find.text('Kroger'), findsNothing);
    await tapText(tester, 'Jordan P');
    expect(find.text('How much of this is yours?'), findsOneWidget);
    await tapText(tester, r'Add $400 to my budget');
    await tapText(tester, 'Done');
    expect(find.text('All yours, Chase Checking'), findsOneWidget);
  });
}
