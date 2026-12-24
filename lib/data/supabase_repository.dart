import 'dart:async';
import 'dart:convert';

import '../money/models.dart';
import 'local_store.dart';
import 'remote.dart';
import 'repository.dart';
import 'tables.dart';

/// Supabase is the source of truth. The phone keeps a copy to open fast and offline.
class SupabaseRepository extends BudgetRepository {
  SupabaseRepository(this.remote, this.store);
  final Remote remote;
  final LocalStore store;
  final _changes = StreamController<BudgetData>.broadcast();
  BudgetData? _data;

  /// What was loaded last.
  BudgetData get data => _data ?? const BudgetData();
  Future<BudgetData>? _opening;
  int _saves = 0;

  /// The local copy, or everything from Supabase the first time.
  Future<BudgetData> open() => _opening ??= _open().onError((Object e, StackTrace s) {
        _opening = null;
        Error.throwWithStackTrace(e, s);
      });

  Future<BudgetData> _open() async {
    final saved = await store.read();
    if (saved.containsKey(settingsTable.name)) {
      return _data = dataFromTables({for (final e in saved.entries) if (!e.key.startsWith('_')) e.key: (jsonDecode(e.value) as List).cast<Json>()});
    }
    await refresh();
    return _data!;
  }

  @override
  Stream<BudgetData> watch() => Stream.multi((out) {
        final sub = _changes.stream.listen(out.add, onDone: out.close);
        out.onCancel = sub.cancel;
        open().then((_) => out.add(_data!), onError: out.addError);
      });

  /// Loads everything from Supabase into the local copy.
  Future<BudgetData> refresh() async {
    while (true) {
      final before = _saves;
      final specs = [...plaidTables, ...myTables];
      final rows = await Future.wait(specs.map(remote.fetchAll));
      // Something was saved while loading, so these rows may be old.
      if (before != _saves) continue;
      final data = dataFromTables({for (final (i, s) in specs.indexed) s.name: rows[i]});
      await _keep(data, tablesFromData(data));
      return data;
    }
  }

  Future<void> _keep(BudgetData data, Map<String, List<Json>> tables) async {
    _data = data;
    if (!_changes.isClosed) _changes.add(data);
    await store.write({for (final e in tables.entries) e.key: jsonEncode(e.value)});
  }

  @override
  Future<void> save(List<Record> records, {List<Record> remove = const []}) async {
    final current = await open();
    final touched = <TableSpec<Object>>{};
    _saves++;
    try {
      for (final a in records.whereType<Account>()) {
        await remote.update('accounts', {'in_budget': a.inBudget}, {'id': a.id});
        touched.add(accountsTable);
      }
      for (final spec in myTables) {
        final rows = [
          for (final r in records)
            if (spec.holds(r)) spec.row(r),
        ];
        if (rows.isNotEmpty) await remote.upsert(spec.name, rows);
        final gone = remove.where((r) => spec.holds(r) && !records.any((x) => spec.holds(x) && x.key == r.key));
        for (final r in gone) {
          await remote.delete(spec.name, spec.key(r));
        }
        if (rows.isNotEmpty || gone.isNotEmpty) touched.add(spec);
      }
    } on RemoteFailure catch (e) {
      throw SaveFailed(e.kind == FailureKind.offline ? "You're offline, so this wasn't saved. Try again when you're connected." : "${e.message} This wasn't saved.");
    } finally {
      _saves++;
    }
    final data = applyChanges(_data ?? current, records, remove);
    await _keep(data, {for (final s in touched) s.name: s.rows(data)});
  }

  /// Forgets the local copy, on sign-out.
  Future<void> forget() => store.clear();

  @override
  void dispose() => _changes.close();
}
