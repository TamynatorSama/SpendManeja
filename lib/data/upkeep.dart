import '../money/day.dart';
import '../money/engine.dart';
import '../money/models.dart';

/// Records to save after a sync: new matches, so later edits to an item can't undo them,
/// and today's debt total for the 6-month chart.
List<Record> upkeep(BudgetData d, Money m, DateTime now) {
  if (d.settings.startedAt == null) return const [];
  final owed = totalOwed(d, m);
  final today = Day.of(now);
  return [
    for (final v in m.views)
      if (v.occurrence case final o? when v.kind == TxnKind.planned && !v.history && !v.txn.pending && o.payment?.txnId == null)
        ItemPayment(itemId: o.itemId, cycle: o.cycle, planned: o.planned, at: o.payment?.at ?? now, txnId: v.txn.id),
    if (owed > 0 || d.snapshots.isNotEmpty)
      if (!d.snapshots.any((s) => s.day == today && s.owed == owed)) DebtSnapshot(day: today, owed: owed),
  ];
}
