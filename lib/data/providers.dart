import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../money/day.dart';
import '../money/engine.dart';
import '../money/models.dart';
import 'demo.dart';
import 'local_store.dart';
import 'remote.dart';
import 'repository.dart';
import 'supabase_repository.dart';

/// Supabase, or null when the app was built without its URL and key.
final remoteProvider = Provider<Remote?>((ref) => null);
final localStoreProvider = Provider<LocalStore>((ref) => DriftStore());

/// Who is signed in.
class SignedIn extends Notifier<String?> {
  @override
  String? build() {
    final remote = ref.watch(remoteProvider);
    if (remote == null) return null;
    final sub = remote.emails.listen((e) => state = e);
    ref.onDispose(sub.cancel);
    return remote.email;
  }
}

final signedInProvider = NotifierProvider<SignedIn, String?>(SignedIn.new);

/// Demo data, in debug builds only.
class DemoMode extends Notifier<bool> {
  @override
  bool build() => kDebugMode && ref.watch(remoteProvider) == null;
  void set(bool on) => state = on && kDebugMode;
}

final demoModeProvider = NotifierProvider<DemoMode, bool>(DemoMode.new);

final repositoryProvider = Provider<BudgetRepository>((ref) {
  final demo = ref.watch(demoModeProvider);
  final remote = ref.watch(remoteProvider);
  final BudgetRepository repository = !demo && remote != null && ref.watch(signedInProvider) != null
      ? SupabaseRepository(remote, ref.watch(localStoreProvider))
      : MemoryRepository(demo ? demoData() : const BudgetData());
  ref.onDispose(repository.dispose);
  return repository;
});

// Retrying is up to me, with the Retry button.
final dataProvider = StreamProvider<BudgetData>((ref) => ref.watch(repositoryProvider).watch(), retry: (_, _) => null);

/// The current time. Demo mode is always Dec 21, 2026.
final nowProvider = Provider<DateTime Function()>((ref) => ref.watch(demoModeProvider) ? () => demoNow : DateTime.now);

/// Invalidate this to notice that a new day has started.
final todayProvider = Provider<Day>((ref) => Day.of(ref.watch(nowProvider)()));

typedef Budget = ({BudgetData data, Money money});

/// Every screen reads its numbers from here, so they always agree.
final budgetProvider = Provider<AsyncValue<Budget>>((ref) {
  final today = ref.watch(todayProvider);
  return ref.watch(dataProvider).whenData((d) => (data: d, money: computeMoney(d, today)));
});

var _lastId = 0;

/// A short id that sorts by time.
String newId() {
  final now = DateTime.now().microsecondsSinceEpoch;
  _lastId = now > _lastId ? now : _lastId + 1;
  return _lastId.toRadixString(36);
}
