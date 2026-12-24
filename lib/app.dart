import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'data/providers.dart';
import 'screens/activity.dart';
import 'screens/debt.dart';
import 'screens/deposit.dart';
import 'screens/expenses.dart';
import 'screens/goals.dart';
import 'screens/home.dart';
import 'screens/plan.dart';
import 'screens/settings.dart';
import 'ui/nav.dart';
import 'ui/theme.dart';

Widget _tab(String label) => switch (label) {
      'Home' => const HomeScreen(),
      'Activity' => const ActivityScreen(),
      'Plan' => const PlanScreen(),
      'Goals' => const GoalsScreen(),
      _ => const DebtScreen(),
    };

GoRouter buildRouter() {
  final root = GlobalKey<NavigatorState>();
  return GoRouter(
    navigatorKey: root,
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
      GoRoute(path: '/debt/:id', builder: (_, s) => DebtDetailScreen(accountId: s.pathParameters['id']!)),
      GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
      GoRoute(path: '/alerts', builder: (_, _) => const Scaffold(body: _Placeholder('Alerts'))),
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
  late final _router = buildRouter();
  late final _lifecycle = AppLifecycleListener(onResume: () => ref.invalidate(todayProvider));

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _router.dispose();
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

class _Placeholder extends StatelessWidget {
  const _Placeholder(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(padding: const EdgeInsets.all(D.margin), child: Text(title, style: T.title)),
      );
}
