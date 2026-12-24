import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'data/providers.dart';
import 'data/remote.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final remote = SupabaseRemote.configured ? await SupabaseRemote.start() : null;
  runApp(ProviderScope(overrides: [remoteProvider.overrideWithValue(remote)], child: const SpendManejaApp()));
}
