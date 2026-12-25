import 'dart:async';
import 'dart:convert';

import 'package:spendmaneja/data/local_store.dart';
import 'package:spendmaneja/data/remote.dart';
import 'package:spendmaneja/data/tables.dart';
import 'package:spendmaneja/money/models.dart';

/// Supabase in memory. It stores JSON, like the real one.
class FakeRemote extends Remote {
  FakeRemote({BudgetData? data, this.email}) {
    if (data != null) load(data);
  }

  Map<String, List<Json>> tables = {};
  RemoteFailure? failure;

  /// How long each table takes to load.
  Duration delay = Duration.zero;
  final calls = <(String, Json)>[];
  final _emails = StreamController<String?>.broadcast();

  /// What `sync` answers, in order. The last answer repeats.
  List<Json> syncAnswers = [
    {'more': false, 'ready': true, 'needs_sign_in': false},
  ];
  Json recurring = {'available': false, 'inflow': [], 'outflow': []};
  void Function(FakeRemote)? onExchange;

  void load(BudgetData d) => tables = _copy(tablesFromData(d));
  BudgetData get data => dataFromTables(_copy(tables));

  static Map<String, List<Json>> _copy(Map<String, List<Json>> t) =>
      (jsonDecode(jsonEncode(t)) as Map).map((k, v) => MapEntry(k as String, (v as List).cast<Json>()));

  @override
  String? email;
  @override
  Stream<String?> get emails => _emails.stream;

  void _check() {
    if (failure != null) throw failure!;
  }

  @override
  Future<void> signIn(String email, String password) async {
    _check();
    if (password != 'right') throw const RemoteFailure(FailureKind.other, "That email and password don't match.");
    this.email = email;
    _emails.add(email);
  }

  @override
  Future<void> signOut() async {
    email = null;
    _emails.add(null);
  }

  @override
  Future<List<Json>> fetchAll(TableSpec<Object> table) async {
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    _check();
    return _copy({'x': tables[table.name] ?? []})['x']!;
  }

  bool _same(Json row, Json key) => key.entries.every((e) => row[e.key] == e.value);

  @override
  Future<void> upsert(String table, List<Json> rows) async {
    _check();
    final spec = [...plaidTables, ...myTables].firstWhere((s) => s.name == table);
    final stored = tables[table] ??= [];
    for (final row in _copy({'x': rows})['x']!) {
      final i = stored.indexWhere((r) => _same(r, {for (final k in spec.keys) k: row[k]}));
      i < 0 ? stored.add(row) : stored[i] = {...stored[i], ...row};
    }
  }

  @override
  Future<void> update(String table, Json values, Json key) async {
    _check();
    for (final r in tables[table]!) {
      if (_same(r, key)) r.addAll(values);
    }
  }

  @override
  Future<void> delete(String table, Json key) async {
    _check();
    tables[table]!.removeWhere((r) => _same(r, key));
  }

  @override
  Future<Json> call(String function, [Json body = const {}]) async {
    _check();
    calls.add((function, body));
    switch (function) {
      case 'link-token':
        return {'link_token': 'link-${body['bank_id'] ?? 'new'}'};
      case 'exchange':
        onExchange?.call(this);
        return {'bank_id': 'new'};
      case 'sync':
        return syncAnswers.length > 1 ? syncAnswers.removeAt(0) : syncAnswers.first;
      case 'recurring':
        return recurring;
    }
    return {};
  }
}

class MemoryStore extends LocalStore {
  Map<String, String> tables = {};
  @override
  Future<Map<String, String>> read() async => {...tables};
  @override
  Future<void> write(Map<String, String> t) async => tables.addAll(t);
  @override
  Future<void> clear() async => tables.clear();
}
