import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'data/background.dart';
import 'data/providers.dart';
import 'data/sync.dart';
import 'screens/activity.dart';
import 'screens/alerts.dart';
import 'screens/debt.dart';
import 'screens/deposit.dart';
import 'screens/expenses.dart';
import 'screens/goals.dart';
import 'screens/home.dart';
import 'screens/plan.dart';
import 'screens/settings.dart';
import 'screens/setup.dart';
import 'screens/sign_in.dart';
import 'ui/nav.dart';
import 'ui/screen.dart';
import 'ui/theme.dart';

Widget _tab(String label) => switch (label) {
      'Home' => const HomeScreen(),
      'Activity' => const ActivityScreen(),
      'Plan' => const PlanScreen(),
      'Goals' => const GoalsScreen(),
      _ => const DebtScreen(),
    };

/// Signed out goes to the sign-in screen, and back Home after signing in.
GoRouter buildRouter(WidgetRef ref, Listenable changes) {
  final root = GlobalKey<NavigatorState>();
  return GoRouter(
    navigatorKey: root,
    refreshListenable: changes,
    redirect: (context, state) {
      final signIn = state.matchedLocation == '/sign-in';
      if (!ref.read(demoModeProvider) && ref.read(signedInProvider) == null) return signIn ? null : '/sign-in';
      // Until setup is finished, every way in leads there.
      // Right after signing in, the old value is still there while the new one loads.
      final loaded = ref.read(dataProvider);
      final data = loaded.isReloading ? null : loaded.value;
      if (data != null && data.settings.startedAt == null) return state.matchedLocation == '/setup' ? null : '/setup';
      return signIn ? '/home' : null;
    },
    initialLocation: '/home',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) =>
            NavShell(index: shell.currentIndex, onSelect: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex), child: shell),
        branches: [
          for (final t in navTabs)
            StatefulShellBranch(routes: [
              GoRoute(
                path: '/${t.label.toLowerCase()}',
                builder: (_, _) => KeyedSubtree(key: ValueKey('screen-${t.label}'), child: _tab(t.label)),
              ),
            ]),
        ],
      ),
      GoRoute(path: '/check', builder: (_, _) => BudgetScreen(back: true, builder: (_, _, b) => [CheckNumbers(b)])),
      GoRoute(path: '/sign-in', builder: (_, _) => const SignInScreen()),
      GoRoute(path: '/setup', builder: (_, _) => const SetupScreen()),
      GoRoute(path: '/debt/:id', builder: (_, s) => DebtDetailScreen(accountId: s.pathParameters['id']!)),
      GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
      GoRoute(path: '/alerts', builder: (_, _) => const AlertsScreen()),
      GoRoute(path: '/expenses', builder: (_, s) => ExpensesScreen(add: s.uri.queryParameters['add'] == '1')),
      GoRoute(path: '/deposit/:id', builder: (_, s) => DepositScreen(txnId: s.pathParameters['id']!)),
    ],
  );
}

class SpendManejaApp extends ConsumerStatefulWidget {
  const SpendManejaApp({super.key});
  @override
  ConsumerState<SpendManejaApp> createState() => _SpendManejaAppState();
}

class _SpendManejaAppState extends ConsumerState<SpendManejaApp> {
  final _access = ValueNotifier(0);
  late final _router = buildRouter(ref, _access);
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () {
      ref.invalidate(todayProvider);
      _sync();
    });
    for (final p in [signedInProvider, demoModeProvider]) {
      ref.listenManual(p, (_, _) {
        _access.value++;
        _sync();
      });
    }
    ref.listenManual(dataProvider.select((d) => d.isReloading || d.value == null ? null : d.value!.settings.startedAt != null), (_, _) => _access.value++);
    _sync();
    if (ref.read(notificationsProvider) case final phone?) {
      phone.onOpen = _open;
      if (phone.launchRoute case final route?) WidgetsBinding.instance.addPostFrameCallback((_) => _open(route));
      if (ref.read(signedInProvider) != null) phone.ask();
      answerBackground(() => ref.read(syncProvider.notifier).syncNow());
    }
  }

  /// Opens what a notification is about, with Home behind it.
  void _open(String route) {
    if (route == '/debt' || route == '/setup') return _router.go(route);
    _router.go('/home');
    _router.push(route);
  }

  void _sync() => Future.microtask(() {
        if (mounted) ref.read(syncProvider.notifier).syncIfOld();
      });

  @override
  void dispose() {
    _lifecycle.dispose();
    _router.dispose();
    _access.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp.router(
        title: 'SpendManeja',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        routerConfig: _router,
      );
}
