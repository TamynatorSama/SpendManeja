import 'dart:async';

import '../money/models.dart';

/// Everything the app reads and saves.
abstract class BudgetRepository {
  /// The latest data, then every change.
  Stream<BudgetData> watch();

  /// Saves and removes records together. Throws a [SaveFailed] with a message to show.
  Future<void> save(List<Record> records, {List<Record> remove = const []});

  void dispose() {}
}

class SaveFailed implements Exception {
  const SaveFailed(this.message);
  final String message;
  @override
  String toString() => message;
}

List<R> _merge<R extends Record>(List<R> old, List<Record> put, List<Record> remove) {
  final changed = put.whereType<R>().toList();
  final gone = {for (final r in remove.whereType<R>()) r.key, for (final r in changed) r.key};
  if (gone.isEmpty) return old;
  // Keep the order of edited records.
  final byKey = {for (final r in changed) r.key: r};
  return [
    for (final r in old)
      if (!gone.contains(r.key)) r else if (byKey.containsKey(r.key)) byKey.remove(r.key)!,
    ...byKey.values,
  ];
}

/// The data after a save. Shared by every repository, so they behave the same.
BudgetData applyChanges(BudgetData d, List<Record> put, List<Record> remove) => d.copyWith(
      settings: put.whereType<Settings>().lastOrNull,
      accounts: _merge(d.accounts, put, remove),
      overrides: _merge(d.overrides, put, remove),
      decisions: _merge(d.decisions, put, remove),
      expenses: _merge(d.expenses, put, remove),
      oneTimes: _merge(d.oneTimes, put, remove),
      debtPlans: _merge(d.debtPlans, put, remove),
      ownDebts: _merge(d.ownDebts, put, remove),
      payments: _merge(d.payments, put, remove),
      goals: _merge(d.goals, put, remove),
      goalEntries: _merge(d.goalEntries, put, remove),
      adjustments: _merge(d.adjustments, put, remove),
      snapshots: _merge(d.snapshots, put, remove),
      subscriptions: _merge(d.subscriptions, put, remove),
    );

/// Keeps everything in memory. Used by demo mode and tests.
class MemoryRepository extends BudgetRepository {
  MemoryRepository(this.data);
  BudgetData data;
  final _changes = StreamController<BudgetData>.broadcast();

  @override
  Stream<BudgetData> watch() => Stream.multi((out) {
        out.add(data);
        final sub = _changes.stream.listen(out.add, onDone: out.close);
        out.onCancel = sub.cancel;
      });

  @override
  Future<void> save(List<Record> records, {List<Record> remove = const []}) async {
    data = applyChanges(data, records, remove);
    _changes.add(data);
  }

  @override
  void dispose() => _changes.close();
}
