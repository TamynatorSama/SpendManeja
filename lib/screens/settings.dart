import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../money/format.dart';
import '../money/models.dart';
import '../ui/screen.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => BudgetScreen(
        back: true,
        builder: (context, ref, b) => [
          Text('Settings', style: T.title),
          _PlanUntil(b),
          if (kDebugMode) const _Demo(),
        ],
      );
}

class _PlanUntil extends ConsumerWidget {
  const _PlanUntil(this.b);
  final Budget b;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = b.data.settings;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionTitle('Plan until'),
      Segmented(
        options: const {PlanUntil.endOfMonth: 'End of month', PlanUntil.nextPayday: 'Next payday'},
        value: s.planUntil,
        onChanged: (v) => saveRecords(context, ref, [s.copyWith(planUntil: v)]),
      ),
      const SizedBox(height: 8),
      Text(
        s.planUntil == PlanUntil.nextPayday && s.paycheck == null
            ? "No paycheck found yet, so this uses the end of the month."
            : 'Your money has to last through ${shortDay(b.money.end)}.',
        style: T.caption,
      ),
    ]);
  }
}

class _Demo extends ConsumerWidget {
  const _Demo();
  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SectionTitle('Debug'),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: SwitchRow(
            title: 'Demo data',
            subtitle: 'Sample numbers on Dec 21, 2026',
            value: ref.watch(demoModeProvider),
            onChanged: ref.read(demoModeProvider.notifier).set,
          ),
        ),
      ]);
}
