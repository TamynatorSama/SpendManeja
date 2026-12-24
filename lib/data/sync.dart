import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../money/day.dart';
import '../money/engine.dart';
import '../money/models.dart';
import 'notifications.dart';
import 'providers.dart';
import 'remote.dart';
import 'repository.dart';
import 'supabase_repository.dart';
import 'upkeep.dart';

class SyncState {
  const SyncState({this.busy = false, this.failure});
  final bool busy;
  final RemoteFailure? failure;
}

/// Asks the Edge Functions to sync each bank, then reloads the data.
class SyncController extends Notifier<SyncState> {
  Future<bool>? _running;
  DateTime? _last;

  @override
  SyncState build() {
    ref.watch(repositoryProvider);
    _running = null;
    _last = null;
    return const SyncState();
  }

  /// Syncs unless it just did.
  Future<void> syncIfOld() async {
    if (_last != null && DateTime.now().difference(_last!) < const Duration(minutes: 15)) return;
    await syncNow();
  }

  /// True when every bank answered. A second call while one runs joins it.
  Future<bool> syncNow() => _running ??= _sync().whenComplete(() => _running = null);

  Future<bool> _sync() async {
    final repository = ref.read(repositoryProvider);
    if (repository is! SupabaseRepository) return true;
    state = const SyncState(busy: true);
    try {
      final ready = await syncEverything(repository, ref.read(nowProvider)());
      _last = DateTime.now();
      // On screen, the bell already shows what's new. The phone notifies only when I'm not looking.
      final looking = WidgetsBinding.instance.lifecycleState != AppLifecycleState.paused && WidgetsBinding.instance.lifecycleState != AppLifecycleState.hidden;
      await announce(repository, ready, looking ? null : ref.read(notificationsProvider));
      if (ref.mounted) state = const SyncState();
      return ready;
    } on RemoteFailure catch (e) {
      if (ref.mounted) state = SyncState(failure: e);
    } on SaveFailed catch (e) {
      if (ref.mounted) state = SyncState(failure: RemoteFailure(FailureKind.other, e.message));
    }
    return false;
  }
}

/// Syncs every bank, reloads, and saves new matches. The app and the background task both use it.
Future<bool> syncEverything(SupabaseRepository repository, DateTime now) async {
  final banks = (await repository.refresh()).banks;
  final ready = await syncBanks(repository.remote, [for (final b in banks) b.id]);
  final data = await repository.refresh();
  final records = upkeep(data, computeMoney(data, Day.of(now)), now);
  if (records.isNotEmpty) await repository.save(records);
  return ready;
}

/// Calls `sync` for each bank until there's no more. True when Plaid has every bank's full history.
Future<bool> syncBanks(Remote remote, List<String> bankIds) async {
  final results = await Future.wait(bankIds.map((id) async {
    // A bank with two years of history needs a handful of calls. The limit stops a runaway loop.
    for (var i = 0; i < 60; i++) {
      final r = await remote.call('sync', {'bank_id': id});
      if (r['needs_sign_in'] == true) return true;
      if (r['more'] != true) return r['ready'] == true;
    }
    return false;
  }));
  return results.every((ready) => ready);
}

final syncProvider = NotifierProvider<SyncController, SyncState>(SyncController.new);

/// The bank that has waited longest, for "Updated 3 hours ago".
DateTime? lastSynced(BudgetData d) {
  final times = [for (final b in d.banks) ?b.syncedAt]..sort();
  return times.firstOrNull;
}

String ago(DateTime then, DateTime now) {
  final d = now.difference(then);
  if (d.inMinutes < 1) return 'just now';
  if (d.inMinutes < 60) return '${d.inMinutes} ${d.inMinutes == 1 ? 'minute' : 'minutes'} ago';
  if (d.inHours < 24) return '${d.inHours} ${d.inHours == 1 ? 'hour' : 'hours'} ago';
  return '${d.inDays} ${d.inDays == 1 ? 'day' : 'days'} ago';
}
