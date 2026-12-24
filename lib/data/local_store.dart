import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

/// The phone's copy of the latest data, so the app opens fast and works offline.
/// Names starting with `_` are lists that only this phone needs, like dismissed tips.
abstract class LocalStore {
  Future<Map<String, String>> read();
  Future<void> write(Map<String, String> tables);
  Future<void> clear();

  Future<Set<String>> readSet(String name) async => {...?(jsonDecode((await read())[name] ?? 'null') as List?)?.cast<String>()};
  Future<void> writeSet(String name, Set<String> values) => write({name: jsonEncode([...values])});
}

/// One row per Supabase table, holding its rows as JSON.
class DriftStore extends LocalStore {
  DriftStore([QueryExecutor? executor]) : _db = _Database(executor ?? driftDatabase(name: 'spendmaneja'));
  final _Database _db;

  @override
  Future<Map<String, String>> read() async => {
        for (final r in await _db.customSelect('select name, body from cache').get()) r.read<String>('name'): r.read<String>('body'),
      };

  @override
  Future<void> write(Map<String, String> tables) => _db.transaction(() async {
        for (final e in tables.entries) {
          await _db.customStatement('insert or replace into cache (name, body) values (?, ?)', [e.key, e.value]);
        }
      });

  @override
  Future<void> clear() => _db.customStatement('delete from cache');

  Future<void> close() => _db.close();
}

class _Database extends GeneratedDatabase {
  _Database(super.executor);
  @override
  Iterable<TableInfo> get allTables => const [];
  @override
  int get schemaVersion => 1;
  @override
  MigrationStrategy get migration =>
      MigrationStrategy(onCreate: (m) => customStatement('create table cache (name text primary key, body text not null)'));
}
