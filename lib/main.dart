import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'data/background.dart';
import 'data/notifications.dart';
import 'data/providers.dart';
import 'data/remote.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SupabaseRemote? remote;
  PhoneNotifications? phone;
  if (SupabaseRemote.configured) {
    remote = await SupabaseRemote.start();
    phone = await PhoneNotifications.start();
    await scheduleSync();
  }
  runApp(ProviderScope(
    overrides: [remoteProvider.overrideWithValue(remote), notificationsProvider.overrideWithValue(phone)],
    child: const SpendManejaApp(),
  ));
}
