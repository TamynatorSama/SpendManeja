import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/providers.dart';
import '../money/alerts.dart';
import '../money/models.dart';
import '../ui/pictures.dart';
import '../ui/screen.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

class AlertsScreen extends StatelessWidget {
  const AlertsScreen({super.key});

  @override
  Widget build(BuildContext context) => BudgetScreen(
        back: true,
        builder: (context, ref, b) {
          final alerts = ref.watch(alertsProvider);
          return [
            Text('Alerts', style: T.title),
            const SizedBox(height: 20),
            if (alerts.isEmpty) Text("Nothing needs you right now. Deposits, payments due tomorrow and bank problems show up here.", style: T.body),
            for (final a in alerts) ...[_AlertCard(a), const SizedBox(height: 12)],
          ];
        },
      );
}

class _AlertCard extends ConsumerWidget {
  const _AlertCard(this.a);
  final Alert a;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void open() => a.route == '/debt' ? context.go(a.route) : context.push(a.route);
    final icon = switch (a.kind) {
      AlertKind.deposit => Icons.payments_rounded,
      AlertKind.cancelled => Icons.replay_rounded,
      AlertKind.due => Icons.event_rounded,
      AlertKind.bank => Icons.lock_rounded,
      AlertKind.numbers => Icons.balance_rounded,
    };
    final (label, action) = switch (a.kind) {
      AlertKind.deposit => ('Choose', open),
      AlertKind.due => ('See it', open),
      AlertKind.numbers => ('Check my numbers', open),
      AlertKind.bank => ('Sign in', () => signInAgain(context, ref, a.bankId!)),
      AlertKind.cancelled => ("I'm still paying", () => _stillPaying(context, ref)),
    };
    return AppCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IconTile(icon),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: T.cardTitle),
              const SizedBox(height: 2),
              Text(a.body, style: T.body),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: AppButton(label, kind: ButtonKind.secondary, height: 48, onPressed: action)),
          if (a.kind == AlertKind.cancelled) ...[
            const SizedBox(width: 10),
            Expanded(child: AppButton('Got it', kind: ButtonKind.secondary, height: 48, onPressed: () => saveRecords(context, ref, [_decided(SubscriptionStatus.cancelled)]))),
          ],
        ]),
      ]),
    );
  }

  /// Charges up to this one are dealt with. A later one alerts again.
  SubscriptionDecision _decided(SubscriptionStatus status) =>
      SubscriptionDecision(id: a.subscription!.id, name: a.subscription!.name, status: status, amount: a.txn!.amount, decidedOn: a.txn!.day);

  Future<void> _stillPaying(BuildContext context, WidgetRef ref) async {
    final ok = await saveRecords(context, ref, [
      Expense(id: 'found-${a.subscription!.id}', name: a.subscription!.name, type: 'Subscription', amount: a.txn!.amount, dueDay: a.txn!.day.day, from: a.txn!.day),
      _decided(SubscriptionStatus.paying),
    ]);
    if (ok && context.mounted) showMessage(context, '${a.subscription!.name} is back in your expenses.');
  }
}
