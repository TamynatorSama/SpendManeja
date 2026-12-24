import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/providers.dart';
import '../money/format.dart';
import '../money/tips.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'goals.dart' show showSaveSheet;

const _estimate = 'An estimate, not financial advice.';

/// "You could save about $342 of this."
class SavingCard extends ConsumerWidget {
  const SavingCard({super.key, required this.amount, required this.of, this.dark = false});
  final int amount;
  final String of;
  final bool dark;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppCard(
        color: dark ? C.accentDeep : C.surface,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('You could save about ${formatMoney(amount)} of $of.', style: T.cardTitle),
          const SizedBox(height: 4),
          Text(_estimate, style: T.caption.copyWith(color: dark ? C.text : null)),
          const SizedBox(height: 12),
          AppButton('Save it', kind: ButtonKind.secondary, height: 48, onPressed: () {
            final goals = ref.read(budgetProvider).value?.data.goals ?? const [];
            // Without a goal there's nowhere to put it yet.
            goals.isEmpty ? context.go('/goals') : showSaveSheet(context, suggested: amount);
          }),
        ]),
      );
}

class TipCard extends ConsumerWidget {
  const TipCard(this.tip, {super.key, this.label = true});
  final Tip tip;
  final bool label;

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(right: 8), child: Text(tip.text, style: T.w(T.body, 500, C.text))),
          if (label) ...[const SizedBox(height: 4), Text(_estimate, style: T.caption)],
          Wrap(alignment: WrapAlignment.spaceBetween, children: [
            LinkButton(tip.action, onPressed: () {
              if (tip.save != null) {
                showSaveSheet(context, goal: tip.saveTo, suggested: tip.save!);
              } else {
                tip.route == '/activity' ? context.go(tip.route) : context.push(tip.route);
              }
            }),
            LinkButton('Dismiss', color: C.textSoft, onPressed: () => ref.read(dismissedTipsProvider.notifier).dismiss(tip.id)),
          ]),
        ]),
      );
}

class TipList extends StatelessWidget {
  const TipList(this.tips, {super.key});
  final List<Tip> tips;

  @override
  Widget build(BuildContext context) => tips.isEmpty
      ? const SizedBox()
      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SectionTitle('Tips'),
          Text('Estimates from your own numbers, not financial advice.', style: T.caption),
          const SizedBox(height: 12),
          for (final (i, t) in tips.indexed) ...[if (i > 0) const SizedBox(height: 12), TipCard(t, label: false)],
        ]);
}
