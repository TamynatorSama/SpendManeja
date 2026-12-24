import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'ui/nav.dart';
import 'ui/theme.dart';

GoRouter buildRouter() => GoRouter(
      initialLocation: '/home',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (context, state, shell) =>
              NavShell(index: shell.currentIndex, onSelect: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex), child: shell),
          branches: [
            for (final t in navTabs)
              StatefulShellBranch(routes: [
                GoRoute(path: '/${t.label.toLowerCase()}', builder: (_, _) => _Placeholder(t.label)),
              ]),
          ],
        ),
      ],
    );

class SpendManejaApp extends StatefulWidget {
  const SpendManejaApp({super.key});
  @override
  State<SpendManejaApp> createState() => _SpendManejaAppState();
}

class _SpendManejaAppState extends State<SpendManejaApp> {
  late final _router = buildRouter();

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
        child: Padding(
          padding: const EdgeInsets.all(D.margin),
          child: Text(title, key: ValueKey('screen-$title'), style: T.title),
        ),
      );
}
