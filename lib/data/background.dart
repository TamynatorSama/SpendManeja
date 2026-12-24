import 'dart:async';
import 'dart:isolate';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:workmanager/workmanager.dart';

import 'local_store.dart';
import 'notifications.dart';
import 'remote.dart';
import 'repository.dart';
import 'supabase_repository.dart';
import 'sync.dart';

const _port = 'spendmaneja.sync';
final _online = Constraints(networkType: NetworkType.connected);

/// Every few hours. Android decides exactly when.
Future<void> scheduleSync() async {
  await Workmanager().initialize(backgroundMain);
  await Workmanager().registerPeriodicTask('sync', 'sync', frequency: const Duration(hours: 4), constraints: _online, existingWorkPolicy: ExistingPeriodicWorkPolicy.update);
}

/// Setup is waiting for my history. Keeps trying after I leave the app.
Future<void> syncLater() => Workmanager().registerOneOffTask(
      'history',
      'history',
      initialDelay: const Duration(minutes: 2),
      constraints: _online,
      existingWorkPolicy: ExistingWorkPolicy.replace,
      backoffPolicy: BackoffPolicy.linear,
      backoffPolicyDelay: const Duration(minutes: 2),
    );

@pragma('vm:entry-point')
void backgroundMain() {
  Workmanager().executeTask((task, _) async {
    WidgetsFlutterBinding.ensureInitialized();
    final ready = await _askApp() ?? await _syncAlone();
    // Returning false makes Android try again. The periodic task comes back by itself.
    return ready || task != 'history';
  });
}

/// While the app is running it does the sync. Two sessions refreshing one sign-in could end it.
/// Null when the app isn't there.
Future<bool?> _askApp() async {
  final app = IsolateNameServer.lookupPortByName(_port);
  if (app == null) return null;
  final answers = ReceivePort();
  final queue = StreamIterator(answers);
  try {
    app.send(answers.sendPort);
    if (!await queue.moveNext().timeout(const Duration(seconds: 3))) return null;
  } on TimeoutException {
    answers.close();
    return null;
  }
  try {
    await queue.moveNext().timeout(const Duration(minutes: 5));
    return queue.current as bool;
  } on TimeoutException {
    return false;
  } finally {
    answers.close();
  }
}

/// The app's side of [_askApp].
void answerBackground(Future<bool> Function() sync) {
  final port = ReceivePort();
  IsolateNameServer.removePortNameMapping(_port);
  IsolateNameServer.registerPortWithName(port.sendPort, _port);
  port.listen((message) async {
    final reply = message as SendPort..send(true);
    reply.send(await sync());
  });
}

Future<bool> _syncAlone() async {
  if (!SupabaseRemote.configured) return true;
  final remote = await SupabaseRemote.start();
  if (remote.email == null) return true;
  final store = DriftStore();
  final repository = SupabaseRepository(remote, store);
  try {
    final ready = await syncEverything(repository, DateTime.now());
    await announce(repository, ready, await PhoneNotifications.start());
    return ready;
  } on RemoteFailure {
    return false;
  } on SaveFailed {
    return false;
  } finally {
    repository.dispose();
    await store.close();
  }
}
