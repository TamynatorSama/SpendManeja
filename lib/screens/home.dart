import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/providers.dart';
import '../money/charts.dart';
import '../money/day.dart';
import '../money/engine.dart';
import '../money/format.dart';
import '../money/models.dart';
import '../ui/pictures.dart';
import '../ui/screen.dart';
import '../ui/spending_chart.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'tips.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) => BudgetScreen(
        builder: (context, ref, b) => [
          _Header(b),
          const SizedBox(height: 20),
          _DailyNumber(b.money),
          _IncomingCard(b.money),
          if (b.money.isShort) _ShortCard(b.money),
          _ComingUp(b.money),
          if (b.data.goals.isNotEmpty) _SavingFor(b),
          _ThisMonth(b),
          if (ref.watch(tipsProvider).firstOrNull case final tip?) ...[const SectionTitle('Tip'), TipCard(tip)],
        ],
      );
}

class _Header extends ConsumerWidget {
  const _Header(this.b);
  final Budget b;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = b.money.today;
    final alerts = ref.watch(alertsProvider).length;
    return Row(children: [
      Expanded(child: Text('${weekdayName(today.weekday)}, ${shortDay(today)}', style: T.label)),
      RoundIconButton(
        Icons.notifications_rounded,
        label: alerts == 0 ? 'Alerts' : 'Alerts, ${plural(alerts, 'thing')} to look at',
        dot: alerts > 0,
        onPressed: () => context.push('/alerts'),
      ),
      const SizedBox(width: 8),
      RoundIconButton(Icons.settings_rounded, label: 'Settings', onPressed: () => context.push('/settings')),
    ]);
  }
}

class _DailyNumber extends StatefulWidget {
  const _DailyNumber(this.money);
  final Money money;
  @override
  State<_DailyNumber> createState() => _DailyNumberState();
}

class _DailyNumberState extends State<_DailyNumber> {
  var range = ChartRange.today;
  int? selected;

  @override
  Widget build(BuildContext context) {
    final m = widget.money;
    final buckets = buildChart(m, range);
    final bar = selected == null ? null : buckets[selected!];
    final overToday = range == ChartRange.today && m.todayLeft < 0;
    final (title, amount) = bar != null
        ? (bar.title, bar.total)
        : overToday
            ? ("You're over today's amount by", -m.todayLeft)
            : switch (range) {
                ChartRange.today => ('You can spend today', m.todayLeft),
                ChartRange.week => ('You can spend through ${m.weekEnd == m.today.weekEnd ? 'Sunday' : shortDay(m.weekEnd)}', m.weekLeft),
                ChartRange.month => ('You can spend through ${shortDay(m.end)}', m.periodLeft),
              };
    final chip = bar != null
        ? StatusChip('${formatMoney(bar.over.abs())} ${bar.over > 0 ? 'over' : 'under'}', tone: bar.over > 0 ? ChipTone.bad : ChipTone.good)
        : m.isShort
            ? StatusChip('${formatMoney(m.short)} short', tone: ChipTone.bad)
            : overToday
                ? StatusChip('${formatMoney(-m.todayLeft)} over', tone: ChipTone.bad)
                : const StatusChip('On track', tone: ChipTone.good);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      MergeSemantics(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, key: const ValueKey('home-title'), style: T.w(T.section, 600, C.textBody)),
          Row(children: [
            Expanded(
              child: KeyedSubtree(
                key: const ValueKey('home-amount'),
                // Spending is shown in full; what's left is rounded down.
                child: bar != null || overToday ? _ExactHero(amount) : HeroAmount(amount),
              ),
            ),
            const SizedBox(width: 12),
            KeyedSubtree(key: const ValueKey('home-chip'), child: chip),
          ]),
        ]),
      ),
      const SizedBox(height: 16),
      SpendingChart(buckets: buckets, selected: selected, onSelect: (i) => setState(() => selected = i)),
      const SizedBox(height: 14),
      const ChartLegend(),
      const SizedBox(height: 16),
      Segmented(
        options: const {ChartRange.today: 'Today', ChartRange.week: 'Week', ChartRange.month: 'Month'},
        value: range,
        onChanged: (r) => setState(() {
          range = r;
          selected = null;
        }),
      ),
    ]);
  }
}

class _ExactHero extends StatelessWidget {
  const _ExactHero(this.cents);
  final int cents;
  @override
  Widget build(BuildContext context) {
    final text = formatMoney(cents);
    return FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(text, style: T.hero_(text)));
  }
}

/// The newest deposit: needs a decision, all added, holding for someone, or passed on.
class _IncomingCard extends ConsumerWidget {
  const _IncomingCard(this.m);
  final Money m;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final open = m.undecidedDeposits.toList();
    final Widget card;
    if (open.isNotEmpty) {
      final v = open.last;
      card = _card(
        context,
        color: C.accent,
        title: '${formatMoney(-v.txn.amount)} came in',
        body: v.fromOwnAccount ? 'From your own account. Is it all yours?' : 'Is it all yours?',
        extra: open.length > 1 ? '+${open.length - 1} more' : null,
        ink: C.text,
        action: 'Choose',
        onAction: () => context.push('/deposit/${v.txn.id}'),
      );
    } else {
      final waiting = m.holds.where((h) => !h.done).lastOrNull;
      final latest = m.views.where((v) => v.kind == TxnKind.deposit && v.decision != null && !v.history && m.today.difference(v.txn.day) <= 7).lastOrNull;
      if (waiting == null && latest == null) return const SizedBox();
      final hold = waiting ?? m.holds.where((h) => h.txn == latest!.txn).firstOrNull;
      if (hold == null) {
        card = _card(
          context,
          title: '${formatMoney(latest!.pool)} is in your budget',
          body: 'All of it is yours.',
          action: 'Change',
          onAction: () => context.push('/deposit/${latest.txn.id}'),
        );
      } else if (!hold.done) {
        card = _card(
          context,
          color: C.heldFill,
          title: '${formatMoney(hold.left)} to pass on',
          body: 'For ${hold.name}, not yours',
          ink: C.held,
          action: 'I sent it',
          onAction: () => setSent(context, ref, hold, true),
          onTap: () => context.push('/deposit/${hold.txn.id}'),
        );
      } else {
        card = _card(
          context,
          title: 'Passed on',
          body: '${formatMoney(hold.amount)} went to ${hold.name}',
          action: hold.sentByHand ? 'Undo' : null,
          onAction: () => setSent(context, ref, hold, false),
          onTap: () => context.push('/deposit/${hold.txn.id}'),
        );
      }
    }
    return Padding(key: const ValueKey('incoming-card'), padding: const EdgeInsets.only(top: 20), child: card);
  }

  Widget _card(
    BuildContext context, {
    Color color = C.surface,
    required String title,
    required String body,
    String? extra,
    Color ink = C.text,
    String? action,
    VoidCallback? onAction,
    VoidCallback? onTap,
  }) =>
      AppCard(
        color: color,
        onTap: onTap,
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: T.tabular(T.w(T.section, 700, ink))),
              const SizedBox(height: 2),
              Text(extra == null ? body : '$body  $extra', style: T.w(T.body, 400, color == C.surface ? C.textBody : C.text)),
            ]),
          ),
          if (action != null) ...[
            const SizedBox(width: 12),
            AppButton(action, onPressed: onAction, kind: color == C.surface ? ButtonKind.secondary : ButtonKind.primary, height: 44, expand: false),
          ],
        ]),
      );
}

/// "I sent it" and its undo.
Future<bool> setSent(BuildContext context, WidgetRef ref, Hold hold, bool sent) {
  final d = hold.decision;
  return saveRecords(context, ref, [
    DepositDecision(txnId: d.txnId, mine: d.mine, heldFor: d.heldFor, sentOn: sent ? ref.read(todayProvider) : null),
  ]);
}

class _ShortCard extends StatelessWidget {
  const _ShortCard(this.m);
  final Money m;
  @override
  Widget build(BuildContext context) {
    final biggest = [...m.commitments]..sort((a, b) => b.remaining.compareTo(a.remaining));
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: AppCard(
        color: C.badFill,
        onTap: () => context.push('/expenses'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text("You're ${formatMoney(m.short)} short through ${shortDay(m.end)}", style: T.w(T.section, 700, C.bad)),
          const SizedBox(height: 6),
          Text('${formatMoney(m.committed)} is still due:', style: T.w(T.body, 400, C.text)),
          for (final o in biggest.take(4)) Text('${o.name} ${formatMoney(o.remaining)}', style: T.tabular(T.w(T.body, 400, C.text))),
        ]),
      ),
    );
  }
}

class _ComingUp extends StatelessWidget {
  const _ComingUp(this.m);
  final Money m;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SectionTitle('Coming up', action: 'Add expense', onAction: () => context.push('/expenses?add=1')),
        if (m.commitments.isEmpty)
          AppCard(child: Text('Nothing left to pay through ${shortDay(m.end)}.', style: T.body))
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final (i, o) in m.commitments.indexed) ...[
                  if (i > 0) const SizedBox(width: 12),
                  _DueCard(o, m.today),
                ],
              ]),
            ),
          ),
      ]);
}

class _DueCard extends StatelessWidget {
  const _DueCard(this.o, this.today);
  final Occurrence o;
  final Day today;

  @override
  Widget build(BuildContext context) {
    final debt = o.kind == ItemKind.linkedDebt || o.kind == ItemKind.ownDebt;
    final ink = debt ? C.background : C.text;
    return SizedBox(
      width: 156,
      child: AppCard(
        color: debt ? C.cardDebt : C.surface,
        padding: const EdgeInsets.all(16),
        onTap: () => debt ? context.go('/debt') : context.push('/expenses'),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          IconTile(typeIcon(o.type), size: 40, color: debt ? C.cardDebtShape : C.raised, ink: ink),
          const SizedBox(height: 14),
          const Spacer(),
          Text(o.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.w(T.cardTitle, 600, ink)),
          MoneyText(o.remaining, style: T.w(T.section, 700, ink)),
          const SizedBox(height: 2),
          Text(
            o.due < today ? 'Not seen yet' : relativeDay(o.due, today),
            style: T.w(T.caption, 500, debt ? C.background : o.due < today ? C.dueSoon : C.textMuted),
          ),
        ]),
      ),
    );
  }
}

class _SavingFor extends StatelessWidget {
  const _SavingFor(this.b);
  final Budget b;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const SectionTitle('Saving for'),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          clipBehavior: Clip.none,
          child: Row(children: [
            for (final (i, g) in b.data.goals.indexed) ...[
              if (i > 0) const SizedBox(width: 12),
              SizedBox(
                width: 216,
                child: AppCard(
                  color: C.goals[i % 4].card,
                  padding: const EdgeInsets.all(16),
                  onTap: () => context.go('/goals'),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    PictureView(pictureFor(g), color: C.goals[i % 4].accent, shade: C.goals[i % 4].track, size: 56),
                    const SizedBox(height: 12),
                    Text(g.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: T.cardTitle),
                    MoneyText(b.money.goalSaved[g.id] ?? 0, style: T.w(T.section, 700, C.goals[i % 4].accent)),
                    Text('of ${formatMoney(g.target)}', style: T.tabular(T.w(T.caption, 400, C.textBody))),
                    const SizedBox(height: 10),
                    ProgressBar(value: g.target == 0 ? 0 : (b.money.goalSaved[g.id] ?? 0) / g.target, color: C.goals[i % 4].accent, track: C.goals[i % 4].track),
                  ]),
                ),
              ),
            ],
          ]),
        ),
      ]);
}

class _ThisMonth extends StatelessWidget {
  const _ThisMonth(this.b);
  final Budget b;

  @override
  Widget build(BuildContext context) {
    final m = b.money;
    final spent = spentBetween(m, m.today.inMonth.first, m.today.inMonth.last);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionTitle('This month'),
      AppCard(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(children: [
          for (final (i, c) in Category.values.indexed) ...[
            if (i > 0) const Divider(height: 1, color: C.line),
            MergeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(children: [
                  IconTile(categoryIcon(c), color: categoryColor(c)),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.label, style: T.cardTitle),
                      _leftText(b.data.settings.targets[c], spent[c]!),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  MoneyText(spent[c]!),
                ]),
              ),
            ),
          ],
        ]),
      ),
    ]);
  }

  Widget _leftText(int? target, int spent) => target == null
      ? Text('No budget set', style: T.caption)
      : Text(
          spent > target ? '${formatMoney(spent - target)} over' : '${formatWhole(target - spent)} left of ${formatMoney(target)}',
          style: T.tabular(T.caption).copyWith(color: spent > target ? C.bad : null),
        );
}
