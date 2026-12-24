import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendmaneja/data/providers.dart';
import 'package:spendmaneja/money/charts.dart';
import 'package:spendmaneja/money/models.dart';

import 'money_fixture.dart';

void main() {
  test('demo data gives the numbers of scenario 1', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.listen(budgetProvider, (_, _) {});
    await container.read(dataProvider.future);
    final m = container.read(budgetProvider).requireValue.money;
    expect([m.pool, m.committed, m.spendable, m.todayLeft, m.weekLeft], [usd(1630), usd(1300), usd(330), usd(30), usd(210)]);
    expect(m.undecidedDeposits.single.txn.amount, usd(-400));
    expect(m.expectedBalance, usd(2710));
    // Six months of bars, with bills left out.
    final months = buildChart(m, ChartRange.month);
    expect(months.every((b) => b.total > usd(200) && b.total < usd(1100)), true, reason: '${months.map((b) => b.total)}');
    // Saving goes back out through the same provider.
    await container.read(repositoryProvider).save([Goal(id: 'x', name: 'Trip', target: usd(10))]);
    await pumpEventQueue();
    expect(container.read(budgetProvider).requireValue.data.goals.length, 3);
  });
}
