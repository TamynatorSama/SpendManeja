import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import '../data/repository.dart';
import '../money/day.dart';
import '../money/engine.dart';
import '../money/format.dart';
import '../money/models.dart';
import '../ui/pictures.dart';
import '../ui/screen.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

class ExpensesScreen extends ConsumerStatefulWidget {
  const ExpensesScreen({super.key, this.add = false});

  /// Open the add sheet straight away.
  final bool add;
  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> {
  @override
  void initState() {
    super.initState();
    if (widget.add) WidgetsBinding.instance.addPostFrameCallback((_) => showExpenseSheet(context));
  }

  @override
  Widget build(BuildContext context) => BudgetScreen(
        back: true,
        actions: [LinkButton('Add', onPressed: () => showExpenseSheet(context))],
        builder: (context, ref, b) {
          final m = b.money;
          bool mine(Occurrence o) => o.kind == ItemKind.expense || o.kind == ItemKind.oneTime;
          final due = m.commitments.where(mine).toList();
          final month = m.today.inMonth;
          final paid = m.occurrences.where((o) => mine(o) && o.name.isNotEmpty && !o.open && (o.due.inMonth == month || o.paidOn?.inMonth == month)).toList()
            ..sort((a, c) => a.due.compareTo(c.due));
          final total = due.fold(0, (s, o) => s + o.remaining);
          return [
            Text(b.data.settings.planUntil == PlanUntil.endOfMonth ? 'Expenses still to pay this month' : 'Expenses still to pay through ${shortDay(m.end)}', style: T.w(T.section, 600, C.textBody)),
            KeyedSubtree(key: const ValueKey('expenses-total'), child: HeroAmount(total)),
            const SizedBox(height: 16),
            _Calendar(m: m, occurrences: m.occurrences.where(mine).toList()),
            _group(context, 'Every month', due.where((o) => o.kind == ItemKind.expense), m),
            _group(context, 'One time', due.where((o) => o.kind == ItemKind.oneTime), m),
            _group(context, 'Already paid', paid, m),
            if (due.isEmpty && paid.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 24),
                child: Text('No expenses yet. Add rent, bills and subscriptions, and they are held back from your daily number.', style: T.body),
              ),
            const SizedBox(height: 24),
            AppButton('Add expense', onPressed: () => showExpenseSheet(context)),
          ];
        },
      );

  Widget _group(BuildContext context, String title, Iterable<Occurrence> items, Money m) {
    final list = items.toList();
    if (list.isEmpty) return const SizedBox();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionTitle(title),
      AppCard(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(children: [
          for (final (i, o) in list.indexed) ...[
            if (i > 0) const Divider(height: 1, color: C.line, indent: 16, endIndent: 16),
            _ExpenseRow(o, m.today),
          ],
        ]),
      ),
    ]);
  }
}

class _ExpenseRow extends StatelessWidget {
  const _ExpenseRow(this.o, this.today);
  final Occurrence o;
  final Day today;

  @override
  Widget build(BuildContext context) {
    final (status, color) = o.skipped
        ? ('Skipped this month', C.textMuted)
        : !o.open
            ? (o.assumedPaid ? 'Paid before you started' : 'Paid ${o.paidOn == null ? '' : shortDay(o.paidOn!)}', C.textMuted)
            : o.due < today
                ? ('Not seen yet, due ${shortDay(o.due)}', C.dueSoon)
                : (relativeDay(o.due, today), C.textMuted);
    return MergeSemantics(
      child: InkWell(
        onTap: () => showExpenseSheet(context, edit: o),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(children: [
            IconTile(o.open ? typeIcon(o.type) : Icons.check_rounded, ink: o.open ? C.text : C.good),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(o.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.cardTitle),
                Text(status, style: T.caption.copyWith(color: color)),
              ]),
            ),
            const SizedBox(width: 8),
            MoneyText(o.open ? o.remaining : (o.paidAmount > 0 ? o.paidAmount : o.planned), style: o.open ? null : T.w(T.cardTitle, 500, C.textMuted)),
          ]),
        ),
      ),
    );
  }
}

const _palette = [C.planOneTime, C.chart, C.groceries, C.eatingOut, C.other, C.held, C.link];

class _Calendar extends StatelessWidget {
  const _Calendar({required this.m, required this.occurrences});
  final Money m;
  final List<Occurrence> occurrences;

  @override
  Widget build(BuildContext context) {
    final month = m.today.inMonth;
    final byDay = <int, List<Occurrence>>{};
    for (final o in occurrences.where((o) => o.due.inMonth == month)) {
      (byDay[o.due.day] ??= []).add(o);
    }
    final ids = {for (final o in occurrences) o.itemId}.toList();
    final lead = month.first.weekday - 1;
    final weeks = ((lead + month.last.day) / 7).ceil();
    return AppCard(
      padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
      child: Column(children: [
        Text('${monthName(month.month)} ${month.year}', style: T.cardTitle),
        const SizedBox(height: 10),
        ExcludeSemantics(
          child: Row(children: [
            for (final d in 'MTWTFSS'.split('')) Expanded(child: Text(d, textAlign: TextAlign.center, style: T.small)),
          ]),
        ),
        for (var w = 0; w < weeks; w++)
          Row(children: [
            for (var i = 0; i < 7; i++) Expanded(child: _day(month, w * 7 + i - lead + 1, byDay, ids)),
          ]),
      ]),
    );
  }

  Widget _day(Month month, int day, Map<int, List<Occurrence>> byDay, List<String> ids) {
    if (day < 1 || day > month.last.day) return const SizedBox(height: 46);
    final items = byDay[day] ?? const <Occurrence>[];
    final isToday = m.today == month.on(day);
    return Semantics(
      label: [
        '${monthName(month.month)} $day',
        if (isToday) 'today',
        for (final o in items) '${o.name}, ${o.open ? 'due' : 'paid'}',
      ].join(', '),
      excludeSemantics: true,
      child: SizedBox(
        height: 46,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: isToday ? BoxDecoration(shape: BoxShape.circle, border: Border.all(color: C.text, width: 2)) : null,
            child: FittedBox(child: Text('$day', style: T.tabular(T.w(T.caption, isToday ? 700 : 500, items.isEmpty && !isToday ? C.textMuted : C.text)))),
          ),
          SizedBox(
            height: 8,
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              for (final o in items.take(4))
                Container(
                  width: 7,
                  height: 7,
                  margin: const EdgeInsets.symmetric(horizontal: 1),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: o.open ? _palette[ids.indexOf(o.itemId) % _palette.length] : C.navBorder,
                  ),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}

const monthlyTypes = ['Rent', 'Subscription', 'Phone', 'Insurance', 'Utilities', 'Other'];
const oneTimeTypes = ['Shopping', 'Travel', 'Gift', 'Health', 'Car', 'Other'];

Future<void> showExpenseSheet(BuildContext context, {Occurrence? edit}) => showAppSheet(context, (_) => _ExpenseSheet(edit));

class _ExpenseSheet extends ConsumerStatefulWidget {
  const _ExpenseSheet(this.edit);
  final Occurrence? edit;
  @override
  ConsumerState<_ExpenseSheet> createState() => _ExpenseSheetState();
}

class _ExpenseSheetState extends ConsumerState<_ExpenseSheet> {
  late final BudgetData data = ref.read(budgetProvider).requireValue.data;
  late final Expense? expense = data.expenses.where((e) => e.id == widget.edit?.itemId).firstOrNull;
  late final OneTime? oneTime = data.oneTimes.where((e) => e.id == widget.edit?.itemId).firstOrNull;
  late final String id = widget.edit?.itemId ?? newId();
  late bool monthly = oneTime == null;
  late String type = expense?.type ?? oneTime?.type ?? 'Subscription';
  late final name = TextEditingController(text: expense?.name ?? oneTime?.name);
  late final amount = TextEditingController(text: _plain(expense?.amount ?? oneTime?.amount));
  late final day = TextEditingController(text: '${expense?.dueDay ?? ''}');
  late final statement = TextEditingController(text: expense?.statementName ?? oneTime?.statementName);
  late Day? date = oneTime?.day;
  String? error;
  bool saving = false;

  static String _plain(int? cents) => cents == null ? '' : formatMoney(cents).replaceAll(RegExp(r'[$,]'), '');

  @override
  void dispose() {
    for (final c in [name, amount, day, statement]) {
      c.dispose();
    }
    super.dispose();
  }

  Day get today => ref.read(todayProvider);

  /// The record as typed so far, or null when something is missing.
  Record? get _record {
    final cents = parseMoney(amount.text) ?? 0;
    final title = name.text.trim().isEmpty ? type : name.text.trim();
    if (cents <= 0) return null;
    if (monthly) {
      final d = int.tryParse(day.text) ?? 0;
      if (d < 1 || d > 31) return null;
      return Expense(id: id, name: title, type: type, amount: cents, dueDay: d, from: expense?.from ?? today, statementName: statement.text.trim());
    }
    if (date == null) return null;
    return OneTime(id: id, name: title, type: type, amount: cents, day: date!, statementName: statement.text.trim());
  }

  bool get _pastDate => !monthly && date != null && date! < today && date != oneTime?.day;

  List<Record> get _replaced => [
        if (monthly && oneTime != null) oneTime!,
        if (!monthly && expense != null) expense!,
      ];

  Future<void> _save() async {
    final record = _record;
    String? problem;
    if ((parseMoney(amount.text) ?? 0) <= 0) {
      problem = 'Enter an amount.';
    } else if (_pastDate) {
      problem = 'That day has passed. Pick today or a later day.';
    } else if (record == null) {
      problem = monthly ? 'Enter the day of the month, from 1 to 31.' : 'Pick a day.';
    }
    if (problem != null) return setState(() => error = problem);
    setState(() => saving = true);
    final ok = await saveRecords(context, ref, [record!], remove: _replaced);
    if (!mounted) return;
    ok ? Navigator.of(context).pop() : setState(() => saving = false);
  }

  Future<void> _settle(List<Record> save, [List<Record> remove = const []]) async {
    if (await saveRecords(context, ref, save, remove: remove) && mounted) Navigator.of(context).pop();
  }

  Future<void> _pickDate() async {
    // Otherwise the keyboard comes back afterwards and covers Save.
    FocusManager.instance.primaryFocus?.unfocus();
    final picked = await showDatePicker(
      context: context,
      initialDate: (date ?? today).toDateTime(),
      firstDate: minDay(today.inMonth.first, date ?? today).toDateTime(),
      lastDate: (today + 730).toDateTime(),
      currentDate: today.toDateTime(),
    );
    if (picked != null) {
      setState(() {
        date = Day(picked.year, picked.month, picked.day);
        error = _pastDate ? 'That day has passed. Pick today or a later day.' : null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final types = monthly ? monthlyTypes : oneTimeTypes;
    final o = widget.edit;
    void refresh(String _) => setState(() => error = null);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SheetHeader(o == null ? 'Add expense' : 'Edit expense'),
      Segmented(
        track: C.background,
        options: const {true: 'Every month', false: 'One time'},
        value: monthly,
        onChanged: (v) => setState(() {
          monthly = v;
          error = null;
          if (!(v ? monthlyTypes : oneTimeTypes).contains(type)) type = v ? 'Subscription' : 'Shopping';
        }),
      ),
      const SizedBox(height: 16),
      for (var row = 0; row < 2; row++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            for (final (i, t) in types.skip(row * 3).take(3).indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(child: _TypeTile(t, selected: t == type, onTap: () => setState(() => type = t))),
            ],
          ]),
        ),
      const SizedBox(height: 8),
      AppField(label: 'Name', controller: name, hint: type, onChanged: refresh),
      const SizedBox(height: 14),
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: AppField(label: 'Amount', controller: amount, money: true, onChanged: refresh)),
        const SizedBox(width: 12),
        Expanded(
          child: monthly
              ? AppField(label: 'Day of the month', controller: day, digits: true, hint: '1 to 31', onChanged: refresh)
              : _DateField(date: date, onTap: _pickDate),
        ),
      ]),
      const SizedBox(height: 14),
      AppField(label: 'Name on statement (optional)', controller: statement, hint: 'What your bank writes', onChanged: refresh),
      const SizedBox(height: 14),
      if (error != null)
        Semantics(liveRegion: true, child: Text(error!, style: T.w(T.body, 500, C.bad)))
      else
        Semantics(liveRegion: true, child: Text(_effect(), key: const ValueKey('effect'), style: T.tabular(T.body))),
      if (o != null && !o.assumedPaid) ...[
        const SizedBox(height: 14),
        if (o.open)
          Row(children: [
            Expanded(
              child: AppButton('Mark paid', kind: ButtonKind.secondary, height: 48, onPressed: () => _settle([ItemPayment(itemId: o.itemId, cycle: o.cycle, planned: o.planned, at: ref.read(nowProvider)())])),
            ),
            if (o.kind == ItemKind.expense) ...[
              const SizedBox(width: 8),
              Expanded(
                child: AppButton(
                  'Skip this month',
                  kind: ButtonKind.secondary,
                  height: 48,
                  onPressed: () => _settle([ItemPayment(itemId: o.itemId, cycle: o.cycle, planned: o.planned, at: ref.read(nowProvider)(), skipped: true)]),
                ),
              ),
            ],
          ])
        else if (o.skipped || o.byHand)
          AppButton(o.skipped ? "Don't skip it" : 'Not paid yet', kind: ButtonKind.secondary, height: 48, onPressed: () => _settle(const [], [o.payment!])),
      ],
      const SizedBox(height: 16),
      Row(children: [
        if (o != null) ...[
          Expanded(
            child: AppButton(
              'Remove',
              color: C.badFill,
              textColor: C.bad,
              onPressed: () => _settle(const [], [?expense, ?oneTime]),
            ),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(child: AppButton('Save', busy: saving, onPressed: _save)),
      ]),
    ]);
  }

  String _effect() {
    final before = ref.read(budgetProvider).requireValue.money;
    final record = _record;
    if (record == null || _pastDate) return 'Enter an amount and a day to see what it changes.';
    final after = computeMoney(applyChanges(data, [record], _replaced), today);
    return effectLine(before, after);
  }
}

/// `This takes you from $30 to $29 a day through Dec 31.`
String effectLine(Money before, Money after) {
  final through = 'through ${shortDay(after.end)}';
  if (after.isShort) return 'This leaves you ${formatMoney(after.short)} short $through.';
  if (after.share == before.share) return 'You keep ${formatWhole(after.share)} a day $through.';
  return 'This takes you from ${formatWhole(before.share)} to ${formatWhole(after.share)} a day $through.';
}

class _TypeTile extends StatelessWidget {
  const _TypeTile(this.type, {required this.selected, required this.onTap});
  final String type;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        child: Material(
          color: selected ? C.text : C.background,
          borderRadius: BorderRadius.circular(D.inputRadius),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
              child: Column(children: [
                Icon(typeIcon(type), size: 24, color: selected ? C.background : C.textBody),
                const SizedBox(height: 6),
                FittedBox(fit: BoxFit.scaleDown, child: Text(type, style: T.w(T.small, 600, selected ? C.background : C.textBody))),
              ]),
            ),
          ),
        ),
      );
}

class _DateField extends StatelessWidget {
  const _DateField({required this.date, required this.onTap});
  final Day? date;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Day', style: T.w(T.caption, 500, C.textSoft)),
        const SizedBox(height: 8),
        Semantics(
          button: true,
          child: Material(
            color: C.background,
            borderRadius: BorderRadius.circular(D.inputRadius),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const ValueKey('pick-date'),
              onTap: onTap,
              child: Container(
                constraints: const BoxConstraints(minHeight: D.inputHeight),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                alignment: Alignment.centerLeft,
                child: Text(date == null ? 'Pick a day' : dayLabel(date!), style: T.w(T.cardTitle, 500, date == null ? C.textMuted : C.text)),
              ),
            ),
          ),
        ),
      ]);
}
