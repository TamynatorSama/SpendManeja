import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/providers.dart';
import '../data/sync.dart';
import '../money/alerts.dart';
import '../money/charts.dart';
import '../money/day.dart';
import '../money/engine.dart';
import '../money/format.dart';
import '../money/models.dart';
import '../money/tips.dart';
import '../ui/pictures.dart';
import '../ui/screen.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'home.dart' show setSent;
import 'tips.dart';

typedef _Row = ({String title, Color color, int amount, List<({String name, String note, int amount})> items});

class PlanScreen extends StatelessWidget {
  const PlanScreen({super.key});

  @override
  Widget build(BuildContext context) => BudgetScreen(
        builder: (context, ref, b) {
          final m = b.money;
          final goals = goalsSince(b.data, m.today);
          final rows = _rows(b, goals);
          final budget = m.pool + goals;
          return [
            Text('Your plan', style: T.title),
            const SizedBox(height: 8),
            Text(
              m.isShort
                  ? 'You have ${formatMoney(m.pool)}, but ${formatMoney(m.committed)} is due through ${shortDay(m.end)}.'
                  : 'Your number is what you have, less what is still due through ${shortDay(m.end)}, split over the days left.',
              style: T.body,
            ),
            const SizedBox(height: 20),
            _PlanBar(rows: rows.skip(1).toList(), left: m.periodLeft),
            const SizedBox(height: 16),
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(children: [
                for (final (i, r) in rows.indexed) ...[
                  if (i > 0) const Divider(height: 1, color: C.line, indent: 16, endIndent: 16),
                  _PlanRow(r, amount: i == 0 ? budget : -r.amount),
                ],
              ]),
            ),
            const SizedBox(height: 12),
            AppButton('Add or edit expenses', kind: ButtonKind.secondary, onPressed: () => context.push('/expenses')),
            const SizedBox(height: 20),
            _Summary(m),
            for (final h in m.holds.where((h) => !h.done)) _HeldCard(h),
            if (currentSaving(b.data, b.money) case final s?) ...[
              const SizedBox(height: 12),
              SavingCard(amount: s.amount, of: 'your ${formatMoney(s.deposit.decision!.mine)} from ${s.deposit.txn.title}'),
            ],
            CategoryBudgets(b),
            TipList(ref.watch(tipsProvider)),
            if (b.data.settings.startedAt != null) CheckNumbers(b),
            if (lastSynced(b.data) case final last?) ...[
              const SizedBox(height: 20),
              Text('Banks updated ${ago(last, ref.read(nowProvider)())}', textAlign: TextAlign.center, style: T.caption),
            ],
          ];
        },
      );

  List<_Row> _rows(Budget b, int goals) {
    final m = b.money;
    List<({String name, String note, int amount})> due(bool Function(Occurrence) test) => [
          for (final o in m.commitments.where(test)) (name: o.name, note: o.due < m.today ? 'Not seen yet' : relativeDay(o.due, m.today), amount: o.remaining),
        ];
    int sum(List<({String name, String note, int amount})> l) => l.fold(0, (s, x) => s + x.amount);
    final monthly = due((o) => o.kind == ItemKind.expense);
    final once = due((o) => o.kind == ItemKind.oneTime);
    final debts = due((o) => o.kind == ItemKind.linkedDebt || o.kind == ItemKind.ownDebt);
    return [
      (title: 'In your budget', color: C.accent, amount: m.pool + goals, items: _inBudget(b, goals)),
      (title: 'Monthly expenses', color: C.planMonthly, amount: sum(monthly), items: monthly),
      (title: 'One-time purchases', color: C.planOneTime, amount: sum(once), items: once),
      (title: 'Debt payments', color: C.planDebt, amount: sum(debts), items: debts),
      (
        title: 'Saved for goals',
        color: C.planGoals,
        amount: goals,
        items: [
          for (final g in b.data.goals)
            if (goalsSince(b.data, m.today, g.id) != 0) (name: g.name, note: 'This month', amount: goalsSince(b.data, m.today, g.id)),
        ],
      ),
    ];
  }

  /// Where the pool comes from. The lines always add up to the row's total.
  List<({String name, String note, int amount})> _inBudget(Budget b, int goals) {
    final m = b.money, s = b.data.settings;
    if (s.startedAt == null) return const [];
    int pool(Set<TxnKind> kinds) => m.views.where((v) => !v.history && kinds.contains(v.kind)).fold(0, (t, v) => t + v.pool);
    final lines = [
      (name: 'Starting amount', note: 'On ${shortDay(Day.of(s.startedAt!))}', amount: s.startingMine),
      (name: 'Money that came in', note: 'Your part', amount: pool({TxnKind.deposit})),
      (name: 'Refunds', note: '', amount: pool({TxnKind.refund})),
      (name: 'Spending', note: '', amount: pool({TxnKind.spending})),
      (name: 'Moved to savings', note: '', amount: pool({TxnKind.movedToSavings})),
    ];
    final rest = m.pool + goals - lines.fold<int>(0, (t, l) => t + l.amount);
    return [
      for (final l in [...lines, (name: 'Paid bills, debts and adjustments', note: '', amount: rest)])
        if (l.amount != 0) l,
    ];
  }
}

/// Money put into goals this month, less money taken out.
int goalsSince(BudgetData d, Day today, [String? goalId]) {
  final started = d.settings.startedAt;
  return d.goalEntries
      .where((e) => (goalId == null || e.goalId == goalId) && Day.of(e.at) >= today.inMonth.first && (started == null || !e.at.isBefore(started)))
      .fold(0, (s, e) => s + e.amount);
}

class _PlanBar extends StatelessWidget {
  const _PlanBar({required this.rows, required this.left});
  final List<_Row> rows;
  final int left;

  @override
  Widget build(BuildContext context) {
    final parts = [
      for (final r in rows)
        if (r.amount > 0) (r.color, r.amount, r.title),
      if (left > 0) (C.accent, left, 'Yours to spend'),
    ];
    if (parts.isEmpty) return const SizedBox();
    return Semantics(
      label: 'Your money: ${parts.map((p) => '${p.$3} ${formatMoney(p.$2)}').join(', ')}',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: SizedBox(
          height: 56,
          child: Row(children: [
            for (final (i, p) in parts.indexed) ...[
              if (i > 0) const SizedBox(width: 3),
              Expanded(flex: p.$2, child: ColoredBox(color: p.$1, child: const SizedBox.expand())),
            ],
          ]),
        ),
      ),
    );
  }
}

class _PlanRow extends StatefulWidget {
  const _PlanRow(this.row, {required this.amount});
  final _Row row;
  final int amount;
  @override
  State<_PlanRow> createState() => _PlanRowState();
}

class _PlanRowState extends State<_PlanRow> {
  bool open = false;

  @override
  Widget build(BuildContext context) {
    final r = widget.row;
    return Column(children: [
      Semantics(
        button: true,
        expanded: open,
        child: InkWell(
          onTap: () => setState(() => open = !open),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(children: [
                Container(width: 12, height: 12, decoration: BoxDecoration(color: r.color, borderRadius: BorderRadius.circular(4))),
                const SizedBox(width: 12),
                Expanded(child: Text(r.title, style: T.cardTitle)),
                const SizedBox(width: 8),
                MoneyText(widget.amount),
                const SizedBox(width: 6),
                AnimatedRotation(
                  turns: open ? 0.5 : 0,
                  duration: D.motionOf(context),
                  child: const Icon(Icons.expand_more_rounded, color: C.textMuted, size: 22),
                ),
              ]),
            ),
          ),
        ),
      ),
      if (open)
        Padding(
          padding: const EdgeInsets.fromLTRB(40, 0, 44, 12),
          child: Column(children: [
            if (r.items.isEmpty) Align(alignment: Alignment.centerLeft, child: Text('Nothing here right now.', style: T.caption)),
            for (final item in r.items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(item.name, style: T.w(T.body, 500, C.text)),
                      if (item.note.isNotEmpty) Text(item.note, style: T.caption),
                    ]),
                  ),
                  const SizedBox(width: 8),
                  MoneyText(item.amount, style: T.w(T.body, 500, C.textBody)),
                ]),
              ),
          ]),
        ),
    ]);
  }
}

class _Summary extends StatelessWidget {
  const _Summary(this.m);
  final Money m;

  @override
  Widget build(BuildContext context) => AppCard(
        color: C.accent,
        radius: D.heroRadius,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            m.isShort ? '${formatMoney(m.short)} short' : '${formatWhole(m.periodLeft)} over ${plural(m.daysLeft, 'day')}',
            style: T.tabular(T.w(T.cardTitle, 600, C.text)),
          ),
          const SizedBox(height: 4),
          Text('${formatWhole(m.share)} a day', key: const ValueKey('plan-daily'), style: T.tabular(T.title)),
          const SizedBox(height: 4),
          Text('This week ${formatWhole(m.weekLeft)}', style: T.tabular(T.w(T.cardTitle, 500, C.text))),
        ]),
      );
}

class _HeldCard extends ConsumerWidget {
  const _HeldCard(this.h);
  final Hold h;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: AppCard(
          color: C.heldFill,
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Holding for ${h.name}', style: T.w(T.cardTitle, 600, C.text)),
                MoneyText(h.left, style: T.w(T.section, 700, C.held)),
              ]),
            ),
            AppButton('I sent it', height: 44, expand: false, onPressed: () => setSent(context, ref, h, true)),
          ]),
        ),
      );
}

/// Targets per category. For information only.
class CategoryBudgets extends StatelessWidget {
  const CategoryBudgets(this.b, {super.key});
  final Budget b;

  @override
  Widget build(BuildContext context) {
    final month = b.money.today.inMonth;
    final spent = spentBetween(b.money, month.first, month.last);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionTitle('Category budgets'),
      Text("These are only a guide. They don't change your daily number.", style: T.caption),
      const SizedBox(height: 12),
      AppCard(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(children: [
          for (final (i, c) in Category.values.indexed) ...[
            if (i > 0) const Divider(height: 1, color: C.line, indent: 16, endIndent: 16),
            _row(context, c, spent[c]!, b.data.settings.targets[c]),
          ],
        ]),
      ),
    ]);
  }

  Widget _row(BuildContext context, Category c, int spent, int? target) => MergeSemantics(
        child: InkWell(
          onTap: () => showAppSheet<void>(context, (_) => _TargetSheet(c, b)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Icon(categoryIcon(c), size: 20, color: categoryColor(c)),
                const SizedBox(width: 10),
                Expanded(child: Text(c.label, style: T.cardTitle)),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    target == null ? 'Set a budget' : '${formatMoney(spent)} of ${formatMoney(target)}',
                    textAlign: TextAlign.right,
                    style: T.tabular(T.w(T.caption, 500, target == null ? C.link : (spent > target ? C.bad : C.textBody))),
                  ),
                ),
              ]),
              if (target != null) ...[
                const SizedBox(height: 10),
                ProgressBar(value: target == 0 ? 1 : spent / target, color: categoryColor(c)),
              ],
            ]),
          ),
        ),
      );
}

class _TargetSheet extends ConsumerStatefulWidget {
  const _TargetSheet(this.category, this.b);
  final Category category;
  final Budget b;
  @override
  ConsumerState<_TargetSheet> createState() => _TargetSheetState();
}

class _TargetSheetState extends ConsumerState<_TargetSheet> {
  late final average = floorDollars(threeMonthAverage(widget.b.money)[widget.category]!);
  late final amount = TextEditingController(text: _plain(widget.b.data.settings.targets[widget.category] ?? average));

  static String _plain(int cents) => cents == 0 ? '' : formatMoney(cents).replaceAll(RegExp(r'[$,]'), '');

  @override
  void dispose() {
    amount.dispose();
    super.dispose();
  }

  Future<void> _save(int? cents) async {
    final s = widget.b.data.settings;
    final targets = {...s.targets}..remove(widget.category);
    if (cents != null) targets[widget.category] = cents;
    if (await saveRecords(context, ref, [s.copyWith(targets: targets)]) && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SheetHeader('${widget.category.label} budget'),
        AppField(label: 'Each month', controller: amount, money: true, onChanged: (_) => setState(() {})),
        const SizedBox(height: 12),
        if (average > 0)
          Row(children: [
            Expanded(child: Text('Your 3-month average is ${formatMoney(average)}.', style: T.body)),
            LinkButton('Use it', onPressed: () => setState(() => amount.text = _plain(average))),
          ])
        else
          Text('Not enough history to suggest an amount yet.', style: T.body),
        const SizedBox(height: 16),
        AppButton('Save', onPressed: parseMoney(amount.text) == null ? null : () => _save(parseMoney(amount.text))),
        if (widget.b.data.settings.targets[widget.category] != null) LinkButton('Remove this budget', onPressed: () => _save(null)),
      ]);
}


class CheckNumbers extends ConsumerWidget {
  const CheckNumbers(this.b, {super.key});
  final Budget b;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = b.money, off = m.difference;
    final differs = off.abs() > 100;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionTitle('Check my numbers'),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _line('Your budget accounts hold', m.expectedBalance + off),
          const SizedBox(height: 8),
          _line('SpendManeja expects', m.expectedBalance),
          const SizedBox(height: 12),
          if (!differs)
            Row(children: [
              const Icon(Icons.check_circle_rounded, color: C.good, size: 20),
              const SizedBox(width: 8),
              Expanded(child: Text('Your numbers match your banks.', style: T.w(T.body, 500, C.text))),
            ])
          else ...[
            Text('${formatMoney(off.abs())} ${off > 0 ? 'more' : 'less'} than expected', key: const ValueKey('difference'), style: T.tabular(T.w(T.cardTitle, 700, off > 0 ? C.good : C.bad))),
            const SizedBox(height: 4),
            Text(
              numbersDiffer(b.data, b.money)
                  ? "This can happen when an account isn't linked, cash was paid in, a transaction hasn't posted yet, or you marked spending as not counting."
                  : 'You chose to leave this difference.',
              style: T.body,
            ),
            const SizedBox(height: 16),
            AppButton(
              off > 0 ? 'Add the difference to my pool' : 'Take the difference out of my pool',
              onPressed: () => saveRecords(context, ref, [Adjustment(id: newId(), amount: off, at: ref.read(nowProvider)())]),
            ),
            if (numbersDiffer(b.data, b.money)) LinkButton('Leave it', onPressed: () => saveRecords(context, ref, [b.data.settings.copyWith(leftDifference: off)])),
          ],
        ]),
      ),
    ]);
  }

  Widget _line(String label, int cents) => Row(children: [
        Expanded(child: Text(label, style: T.label)),
        const SizedBox(width: 8),
        MoneyText(cents),
      ]);
}
