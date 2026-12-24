import 'dart:async';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'tables.dart';

enum FailureKind { offline, paused, signedOut, other }

/// A problem reaching Supabase, with a message to show. Never holds request details.
class RemoteFailure implements Exception {
  const RemoteFailure(this.kind, [this._message]);
  final FailureKind kind;
  final String? _message;

  String get message =>
      _message ??
      switch (kind) {
        FailureKind.offline => "You're offline. Changes need a connection.",
        FailureKind.paused => "Can't reach your data. Your Supabase project may be paused. You can resume it from the Supabase Dashboard.",
        FailureKind.signedOut => 'Your sign-in has ended. Sign in again from Settings.',
        FailureKind.other => 'Something went wrong. Try again in a moment.',
      };

  @override
  String toString() => message;
}

/// Everything the app asks of Supabase. Tests use an in-memory version.
abstract class Remote {
  /// Who is signed in, or null.
  String? get email;
  Stream<String?> get emails;
  Future<void> signIn(String email, String password);
  Future<void> signOut();

  Future<List<Json>> fetchAll(TableSpec<Object> table);
  Future<void> upsert(String table, List<Json> rows);
  Future<void> update(String table, Json values, Json key);
  Future<void> delete(String table, Json key);

  /// Calls an Edge Function.
  Future<Json> call(String function, [Json body = const {}]);
}

class SupabaseRemote extends Remote {
  SupabaseRemote._(this._client);
  final SupabaseClient _client;

  /// Set at build time. Only these two values go into the app.
  static const url = String.fromEnvironment('SUPABASE_URL');
  static const _key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  static bool get configured => url.isNotEmpty && _key.isNotEmpty;

  static Future<SupabaseRemote> start() async {
    await Supabase.initialize(
      url: url,
      publishableKey: _key,
      debug: false,
      authOptions: FlutterAuthClientOptions(localStorage: _SecureSession(), detectSessionInUri: false),
    );
    return SupabaseRemote._(Supabase.instance.client);
  }

  @override
  String? get email => _client.auth.currentUser?.email;

  @override
  Stream<String?> get emails => _client.auth.onAuthStateChange.map((s) => s.session?.user.email).handleError((_) {});

  @override
  Future<void> signIn(String email, String password) => _guard(() async {
        try {
          await _client.auth.signInWithPassword(email: email, password: password);
        } on AuthApiException catch (e) {
          throw RemoteFailure(FailureKind.other, e.code == 'invalid_credentials' ? "That email and password don't match." : null);
        }
      });

  @override
  Future<void> signOut() => _client.auth.signOut(scope: SignOutScope.local);

  @override
  Future<List<Json>> fetchAll(TableSpec<Object> table) => _guard(() async {
        const page = 1000;
        final rows = <Json>[];
        while (true) {
          var query = _client.from(table.name).select().order(table.keys.firstOrNull ?? 'user_id');
          for (final k in table.keys.skip(1)) {
            query = query.order(k);
          }
          final part = await query.range(rows.length, rows.length + page - 1);
          rows.addAll(part);
          if (part.length < page) return rows;
        }
      });

  @override
  Future<void> upsert(String table, List<Json> rows) => _guard(() => _client.from(table).upsert(rows));

  @override
  Future<void> update(String table, Json values, Json key) => _guard(() => _client.from(table).update(values).match(key.cast<String, Object>()));

  @override
  Future<void> delete(String table, Json key) => _guard(() => _client.from(table).delete().match(key.cast<String, Object>()));

  @override
  Future<Json> call(String function, [Json body = const {}]) => _guard(() async {
        final r = await _client.functions.invoke(function, body: body);
        return (r.data as Map).cast<String, dynamic>();
      });

  Future<R> _guard<R>(Future<R> Function() action) async {
    try {
      return await action().timeout(const Duration(seconds: 160));
    } on RemoteFailure {
      rethrow;
    } on FunctionException catch (e) {
      if (e.status == 401) throw const RemoteFailure(FailureKind.signedOut);
      if (e.status >= 520) throw const RemoteFailure(FailureKind.paused);
      throw const RemoteFailure(FailureKind.other);
    } on PostgrestException catch (e) {
      if (e.code == 'PGRST301' || e.code == 'PGRST303' || e.code == '42501') throw const RemoteFailure(FailureKind.signedOut);
      if ((int.tryParse(e.code ?? '') ?? 0) >= 520) throw const RemoteFailure(FailureKind.paused);
      throw const RemoteFailure(FailureKind.other);
    } on AuthRetryableFetchException {
      throw RemoteFailure(await _unreachable());
    } on AuthException {
      throw const RemoteFailure(FailureKind.signedOut);
    } on Exception {
      // Sockets, DNS and timeouts all end up here.
      throw RemoteFailure(await _unreachable());
    }
  }

  /// Offline, or online with a project that doesn't answer?
  Future<FailureKind> _unreachable() async {
    try {
      final found = await InternetAddress.lookup('supabase.com').timeout(const Duration(seconds: 5));
      return found.isEmpty ? FailureKind.offline : FailureKind.paused;
    } on Exception {
      return FailureKind.offline;
    }
  }
}

/// Keeps the Supabase session in the phone's secure storage.
class _SecureSession extends LocalStorage {
  static const _name = 'supabase_session';
  final _storage = const FlutterSecureStorage();
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> hasAccessToken() async => await accessToken() != null;
  @override
  Future<String?> accessToken() async {
    try {
      return await _storage.read(key: _name);
    } on Exception {
      // Unreadable after a restore to another phone: sign in again.
      return null;
    }
  }

  @override
  Future<void> removePersistedSession() => _storage.delete(key: _name);
  @override
  Future<void> persistSession(String persistSessionString) => _storage.write(key: _name, value: persistSessionString);
}
