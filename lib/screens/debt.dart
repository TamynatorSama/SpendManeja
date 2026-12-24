import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/providers.dart';
import '../data/repository.dart';
import '../money/amortize.dart';
import '../money/day.dart';
import '../money/engine.dart';
import '../money/format.dart';
import '../money/models.dart';
import '../ui/pictures.dart';
import '../ui/screen.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'expenses.dart' show effectLine;

/// Everything I owe: linked cards and loans, plus debts I added.
int totalOwed(BudgetData d, Money m) =>
    d.accounts.where((a) => !a.isDeposit).fold(0, (s, a) => s + max(0, a.balance)) + m.ownDebtBalance.values.fold(0, (s, v) => s + v);

/// The payment to show for a debt: the first one still open, otherwise the last settled one this month.
Occurrence? currentPayment(Money m, String id) {
  final all = m.occurrences.where((o) => o.itemId == id).toList()..sort((a, b) => a.due.compareTo(b.due));
  final open = all.where((o) => o.open).firstOrNull;
  final paid = all.where((o) => !o.open && !o.assumedPaid && o.due.inMonth == m.today.inMonth).lastOrNull;
  return open != null && (open.due <= m.end || paid == null) ? open : paid ?? open;
}

({String label, ChipTone tone})? debtStatus(Occurrence? o, Day today) {
  if (o == null) return null;
  if (!o.open) return (label: o.skipped ? 'Skipped' : 'Paid', tone: ChipTone.good);
  final days = o.due.difference(today);
  if (days < 0) return (label: 'Overdue', tone: ChipTone.overdue);
  if (days <= 3) return (label: 'Due soon', tone: ChipTone.dueSoon);
  return (label: 'Scheduled', tone: ChipTone.neutral);
}

String formatApr(int bps) => '${(bps / 100).toStringAsFixed(bps % 100 == 0 ? 0 : 2)}% APR';

class DebtScreen extends StatelessWidget {
  const DebtScreen({super.key});

  @override
  Widget build(BuildContext context) => BudgetScreen(
        builder: (context, ref, b) {
          final m = b.money;
          final linked = b.data.accounts.where((a) => !a.isDeposit).toList();
          final due = m.commitments.where((o) => o.kind == ItemKind.linkedDebt || o.kind == ItemKind.ownDebt).toList();
          final dueTotal = due.fold(0, (s, o) => s + o.remaining);
          final late = due.where((o) => o.due < m.today).length;
          final total = totalOwed(b.data, m);
          return [
            Text('You owe', style: T.w(T.section, 600, C.textBody)),
            Row(children: [
              Expanded(child: KeyedSubtree(key: const ValueKey('debt-total'), child: HeroAmount(total))),
              const SizedBox(width: 12),
              late > 0 ? StatusChip('$late overdue', tone: ChipTone.bad) : StatusChip(total == 0 ? 'Debt free' : 'On track', tone: ChipTone.good),
            ]),
            const SizedBox(height: 16),
            _OwedChart(snapshots: b.data.snapshots, today: m.today, total: total),
            const SizedBox(height: 16),
            Text(dueTotal == 0 ? 'Nothing due by ${shortDay(m.end)}' : '${formatMoney(dueTotal)} due by ${shortDay(m.end)}', style: T.tabular(T.section)),
            const SizedBox(height: 12),
            for (final a in linked) ...[_LinkedDebtCard(a, b), const SizedBox(height: 12)],
            if (linked.isEmpty) Text('No cards or loans are linked yet.', style: T.body),
            SectionTitle('Added by you', action: 'Add debt', onAction: () => showDebtSheet(context)),
            if (b.data.ownDebts.isEmpty)
              Text("Add debts your bank doesn't show, like school or money you owe a person.", style: T.body)
            else
              for (final d in b.data.ownDebts) ...[_OwnDebtCard(d, b), const SizedBox(height: 12)],
          ];
        },
      );
}

class _OwedChart extends StatelessWidget {
  const _OwedChart({required this.snapshots, required this.today, required this.total});
  final List<DebtSnapshot> snapshots;
  final Day today;
  final int total;

  @override
  Widget build(BuildContext context) {
    final bars = [
      for (var i = 5; i >= 0; i--)
        () {
          final month = today.inMonth - i;
          if (i == 0) return (month, total);
          final inMonth = snapshots.where((s) => s.day.inMonth == month).toList()..sort((a, b) => a.day.compareTo(b.day));
          return (month, inMonth.lastOrNull?.owed);
        }(),
    ];
    return Semantics(
      label: 'Total owed by month: ${bars.where((x) => x.$2 != null).map((x) => '${monthName(x.$1.month)} ${formatMoney(x.$2!)}').join(', ')}',
      excludeSemantics: true,
      child: Column(children: [
        SizedBox(height: 120, width: double.infinity, child: CustomPaint(painter: _OwedPainter([for (final x in bars) x.$2]))),
        const SizedBox(height: 8),
        Row(children: [
          for (final (i, x) in bars.indexed)
            Expanded(
              child: Text(shortMonth(x.$1.month), textAlign: TextAlign.center, style: T.small.copyWith(color: i == 5 ? C.text : null)),
            ),
        ]),
      ]),
    );
  }
}

class _OwedPainter extends CustomPainter {
  const _OwedPainter(this.values);
  final List<int?> values;

  @override
  void paint(Canvas canvas, Size size) {
    final peak = values.fold(1, (m, v) => max(m, v ?? 0));
    final slot = size.width / values.length;
    final width = min(44.0, slot * 0.7);
    for (final (i, v) in values.indexed) {
      final x = slot * i + (slot - width) / 2;
      final h = v == null ? 4.0 : max(4.0, size.height * v / peak);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(x, size.height - h, width, h), Radius.circular(v == null ? 2 : 9)),
        Paint()..color = v == null ? C.line : (i == values.length - 1 ? C.cardDebt : C.selected),
      );
    }
  }

  @override
  bool shouldRepaint(_OwedPainter old) => true;
}

class _LinkedDebtCard extends StatelessWidget {
  const _LinkedDebtCard(this.a, this.b);
  final Account a;
  final Budget b;

  @override
  Widget build(BuildContext context) {
    final isCard = a.kind == AccountKind.card;
    final ink = isCard ? C.background : C.text;
    final o = currentPayment(b.money, a.id);
    final status = debtStatus(o, b.money.today);
    final apr = b.data.liabilities.where((l) => l.accountId == a.id).firstOrNull?.aprBps;
    return AppCard(
      color: isCard ? C.cardDebt : C.loan,
      radius: 32,
      padding: EdgeInsets.zero,
      onTap: () => context.push('/debt/${a.id}'),
      child: Stack(children: [
        CardShapes(color: isCard ? C.cardDebtShape : C.loanShape),
        Padding(
          padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('${a.name}${a.mask.isEmpty ? '' : ' ${a.mask}'}', style: T.w(T.cardTitle, 700, ink))),
              if (status != null) StatusChip(status.label, tone: status.tone),
            ]),
            const SizedBox(height: 18),
            MoneyText(a.balance, style: T.title.copyWith(color: ink)),
            const SizedBox(height: 4),
            Text(
              [if (apr != null) formatApr(apr), _paymentLine(o)].join(', '),
              style: T.tabular(T.w(T.body, 500, ink)),
            ),
          ]),
        ),
      ]),
    );
  }
}

String _paymentLine(Occurrence? o) => o == null
    ? "Your bank didn't share a payment amount"
    : o.open
        ? '${formatMoney(o.remaining)} due ${shortDay(o.due)}'
        : 'paid ${o.paidOn == null ? 'this month' : shortDay(o.paidOn!)}';

class _OwnDebtCard extends ConsumerWidget {
  const _OwnDebtCard(this.d, this.b);
  final OwnDebt d;
  final Budget b;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final o = currentPayment(b.money, d.id);
    final status = debtStatus(o, b.money.today);
    final canPay = o != null && o.open;
    final canUndo = o != null && o.byHand;
    return AppCard(
      onTap: () => showDebtSheet(context, edit: d),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          IconTile(typeIcon(d.type)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(d.name, style: T.cardTitle),
              Text(o == null ? 'No payment planned' : _paymentLine(o).replaceFirst('paid', 'Paid'), style: T.tabular(T.caption)),
            ]),
          ),
          const SizedBox(width: 8),
          MoneyText(b.money.ownDebtBalance[d.id] ?? 0, style: T.w(T.section, 700)),
        ]),
        if (status != null) ...[
          const SizedBox(height: 14),
          Row(children: [
            StatusChip(status.label, tone: status.tone),
            const Spacer(),
            if (canPay)
              AppButton(
                'I paid it',
                height: 44,
                expand: false,
                onPressed: () => saveRecords(context, ref, [ItemPayment(itemId: d.id, cycle: o.cycle, planned: o.planned, at: ref.read(nowProvider)())]),
              ),
            if (canUndo) AppButton('Undo', kind: ButtonKind.secondary, height: 44, expand: false, onPressed: () => saveRecords(context, ref, const [], remove: [o.payment!])),
          ]),
        ],
      ]),
    );
  }
}

const debtTypes = ['School', 'A person', 'Medical', 'Car', 'Loan', 'Other'];

Future<void> showDebtSheet(BuildContext context, {OwnDebt? edit}) => showAppSheet(context, (_) => _DebtSheet(edit));

class _DebtSheet extends ConsumerStatefulWidget {
  const _DebtSheet(this.edit);
  final OwnDebt? edit;
  @override
  ConsumerState<_DebtSheet> createState() => _DebtSheetState();
}

class _DebtSheetState extends ConsumerState<_DebtSheet> {
  late final Budget b = ref.read(budgetProvider).requireValue;
  late final OwnDebt? edit = widget.edit;

  /// Payments already recorded, so an edited balance stays what I typed.
  late final int paid = edit == null ? 0 : edit!.total - (b.money.ownDebtBalance[edit!.id] ?? edit!.total);
  late String type = edit?.type ?? 'School';
  late final name = TextEditingController(text: edit?.name);
  late final total = TextEditingController(text: edit == null ? '' : _plain(edit!.total - paid));
  late final payment = TextEditingController(text: _plain(edit?.payment));
  late final day = TextEditingController(text: '${edit?.dueDay ?? ''}');
  late final apr = TextEditingController(text: edit?.aprBps == null ? '' : '${edit!.aprBps! / 100}');
  late final String id = edit?.id ?? newId();
  String? error;

  static String _plain(int? cents) => cents == null ? '' : formatMoney(cents).replaceAll(RegExp(r'[$,]'), '');

  @override
  void dispose() {
    for (final c in [name, total, payment, day, apr]) {
      c.dispose();
    }
    super.dispose();
  }

  OwnDebt? get _record {
    final cents = parseMoney(total.text);
    final pay = parseMoney(payment.text);
    final due = int.tryParse(day.text);
    final rate = double.tryParse(apr.text);
    if (cents == null || (cents == 0 && edit == null)) return null;
    if (due != null && (due < 1 || due > 31)) return null;
    return OwnDebt(
      id: id,
      name: name.text.trim().isEmpty ? type : name.text.trim(),
      type: type,
      total: cents + paid,
      from: edit?.from ?? b.money.today,
      payment: pay == 0 ? null : pay,
      dueDay: due,
      aprBps: rate == null ? null : (rate * 100).round(),
      statementName: edit?.statementName ?? '',
    );
  }

  Future<void> _save() async {
    final r = _record;
    if (r == null) {
      return setState(() => error = (parseMoney(total.text) ?? 0) == 0 ? 'Enter how much you owe.' : 'Enter a day from 1 to 31, or leave it empty.');
    }
    if (await saveRecords(context, ref, [r]) && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    void refresh(String _) => setState(() => error = null);
    final r = _record;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SheetHeader(edit == null ? 'Add debt' : 'Edit debt'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final t in debtTypes)
          ChoicePill(t, icon: typeIcon(t), selected: t == type, fill: C.background, onTap: () => setState(() => type = t)),
      ]),
      const SizedBox(height: 16),
      AppField(label: 'Who you owe', controller: name, hint: type, onChanged: refresh),
      const SizedBox(height: 14),
      AppField(label: 'Total you owe', controller: total, money: true, onChanged: refresh),
      const SizedBox(height: 14),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: AppField(label: 'Monthly payment', controller: payment, money: true, hint: 'Optional', onChanged: refresh)),
        const SizedBox(width: 12),
        Expanded(child: AppField(label: 'Due day', controller: day, digits: true, hint: 'Optional', onChanged: refresh)),
      ]),
      const SizedBox(height: 14),
      AppField(
        label: 'Interest rate',
        controller: apr,
        hint: 'Optional',
        suffix: '% a year',
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        onChanged: refresh,
      ),
      const SizedBox(height: 14),
      if (error != null)
        Text(error!, style: T.w(T.body, 500, C.bad))
      else if (r != null)
        Text(effectLine(b.money, computeMoney(applyChanges(b.data, [r], const []), b.money.today)), key: const ValueKey('effect'), style: T.tabular(T.body)),
      const SizedBox(height: 16),
      Row(children: [
        if (edit != null) ...[
          Expanded(
            child: AppButton('Remove', color: C.badFill, textColor: C.bad, onPressed: () async {
              if (await saveRecords(context, ref, const [], remove: [edit!]) && context.mounted) Navigator.of(context).pop();
            }),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(child: AppButton('Save', onPressed: _save)),
      ]),
    ]);
  }
}

class DebtDetailScreen extends StatelessWidget {
  const DebtDetailScreen({super.key, required this.accountId});
  final String accountId;

  @override
  Widget build(BuildContext context) => BudgetScreen(
        back: true,
        builder: (context, ref, b) {
          final a = b.data.accounts.where((a) => a.id == accountId).firstOrNull;
          if (a == null) return [Text('This account is no longer linked.', style: T.body)];
          final l = b.data.liabilities.where((l) => l.accountId == a.id).firstOrNull;
          final o = currentPayment(b.money, a.id);
          final status = debtStatus(o, b.money.today);
          final plan = b.data.debtPlans.where((p) => p.accountId == a.id).firstOrNull;
          final payment = plan?.payment ?? l?.minPayment;
          final history = b.money.views.where((v) => v.debtId == a.id).toList().reversed.take(12).toList();
          return [
            Text(a.name, style: T.title),
            const SizedBox(height: 12),
            Text('Balance', style: T.label),
            HeroAmount(a.balance),
            Text(l?.aprBps == null ? "Your bank didn't share the interest rate" : formatApr(l!.aprBps!), style: T.body),
            const SizedBox(height: 20),
            AppCard(
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(o != null && !o.open ? 'This payment' : 'Next payment', style: T.caption),
                    Text(
                      o == null ? "Your bank didn't share a payment amount" : '${formatMoney(o.open ? o.remaining : o.planned)} on ${shortDay(o.due)}',
                      style: T.tabular(T.w(T.cardTitle, 700)),
                    ),
                    if (status != null) ...[const SizedBox(height: 8), StatusChip(status.label, tone: status.tone)],
                  ]),
                ),
                const SizedBox(width: 8),
                AppButton(
                  o == null ? 'Enter it' : 'Change',
                  kind: ButtonKind.secondary,
                  height: 44,
                  expand: false,
                  onPressed: () => showAppSheet<void>(context, (_) => _PaymentSheet(a, plan, l)),
                ),
              ]),
            ),
            if (o != null && (o.open || o.byHand)) ...[
              const SizedBox(height: 12),
              AppButton(
                o.open ? 'I paid it' : 'Undo payment',
                kind: ButtonKind.secondary,
                onPressed: () => o.open
                    ? saveRecords(context, ref, [ItemPayment(itemId: a.id, cycle: o.cycle, planned: o.planned, at: ref.read(nowProvider)())])
                    : saveRecords(context, ref, const [], remove: [o.payment!]),
              ),
            ],
            if (l?.aprBps != null && payment != null && payment > 0 && a.balance > 0) ExtraPaymentCard(balance: a.balance, aprBps: l!.aprBps!, payment: payment, today: b.money.today),
            const SectionTitle('Payment history'),
            if (history.isEmpty)
              Text('No payments seen yet.', style: T.body)
            else
              AppCard(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Column(children: [
                  for (final v in history)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Row(children: [
                        Expanded(child: Text('${shortDay(v.txn.day)}, ${v.txn.day.year}', style: T.body)),
                        MoneyText(v.txn.amount),
                      ]),
                    ),
                ]),
              ),
          ];
        },
      );
}

class ExtraPaymentCard extends StatefulWidget {
  const ExtraPaymentCard({super.key, required this.balance, required this.aprBps, required this.payment, required this.today});
  final int balance, aprBps, payment;
  final Day today;
  @override
  State<ExtraPaymentCard> createState() => _ExtraPaymentCardState();
}

class _ExtraPaymentCardState extends State<ExtraPaymentCard> {
  double extra = 0;

  @override
  Widget build(BuildContext context) {
    final cents = extra.round() * 100;
    final base = payoff(balance: widget.balance, aprBps: widget.aprBps, payment: widget.payment);
    final now = payoff(balance: widget.balance, aprBps: widget.aprBps, payment: widget.payment + cents);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionTitle('What if you paid more?'),
      AppCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${formatMoney(widget.payment)} + ${formatMoney(cents)} extra a month', style: T.tabular(T.cardTitle)),
          Slider(
            value: extra,
            max: 200,
            divisions: 40,
            semanticFormatterCallback: (v) => '${formatMoney(v.round() * 100)} extra a month',
            onChanged: (v) => setState(() => extra = v),
          ),
          if (now == null)
            Text("This payment doesn't cover the interest, so the balance would never go away.", style: T.w(T.body, 500, C.bad))
          else ...[
            _line('Paid off', () {
              final m = widget.today.inMonth + now.months;
              return '${monthName(m.month)} ${m.year}';
            }()),
            const SizedBox(height: 8),
            _line('Total interest', formatMoney(now.interest)),
            if (base != null && cents > 0) ...[
              const SizedBox(height: 8),
              _line('You save', '${formatMoney(base.interest - now.interest)} and ${plural(base.months - now.months, 'month')}'),
            ],
          ],
          const SizedBox(height: 12),
          Text('An estimate, with no new purchases.', style: T.caption),
        ]),
      ),
    ]);
  }

  Widget _line(String label, String value) => Row(children: [
        Text(label, style: T.label),
        const SizedBox(width: 12),
        Expanded(child: Text(value, textAlign: TextAlign.right, style: T.tabular(T.w(T.cardTitle, 700)))),
      ]);
}

class _PaymentSheet extends ConsumerStatefulWidget {
  const _PaymentSheet(this.account, this.plan, this.liability);
  final Account account;
  final DebtPlan? plan;
  final Liability? liability;
  @override
  ConsumerState<_PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends ConsumerState<_PaymentSheet> {
  late final amount = TextEditingController(text: _DebtSheetState._plain(widget.plan?.payment ?? widget.liability?.minPayment));
  late final day = TextEditingController(text: '${widget.plan?.dueDay ?? widget.liability?.nextDue?.day ?? ''}');

  @override
  void dispose() {
    amount.dispose();
    day.dispose();
    super.dispose();
  }

  Future<void> _done(List<Record> save, [List<Record> remove = const []]) async {
    if (await saveRecords(context, ref, save, remove: remove) && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final cents = parseMoney(amount.text), d = int.tryParse(day.text);
    final minimum = widget.liability?.minPayment;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SheetHeader('${widget.account.name} payment'),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: AppField(label: 'Each month', controller: amount, money: true, onChanged: (_) => setState(() {}))),
        const SizedBox(width: 12),
        Expanded(child: AppField(label: 'Due day', controller: day, digits: true, hint: '1 to 31', onChanged: (_) => setState(() {}))),
      ]),
      const SizedBox(height: 12),
      Text(minimum == null ? "Your bank didn't share a payment amount." : "Your bank's minimum is ${formatMoney(minimum)}.", style: T.tabular(T.body)),
      const SizedBox(height: 16),
      AppButton(
        'Save',
        onPressed: cents == null || d == null || d < 1 || d > 31
            ? null
            : () => _done([DebtPlan(accountId: widget.account.id, payment: cents == minimum ? null : cents, dueDay: d == widget.liability?.nextDue?.day ? null : d)]),
      ),
      if (widget.plan != null && minimum != null) LinkButton("Use the bank's minimum", onPressed: () => _done(const [], [widget.plan!])),
    ]);
  }
}
