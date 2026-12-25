import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/background.dart';
import '../data/providers.dart';
import '../data/remote.dart';
import '../data/sync.dart';
import '../money/day.dart';
import '../money/detect.dart';
import '../money/format.dart';
import '../money/models.dart';
import '../ui/pictures.dart';
import '../ui/screen.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'debt.dart' show showDebtSheet;
import 'expenses.dart' show showExpenseSheet;
import 'settings.dart' show BudgetAccountList;

enum _Step { banks, accounts, loading, found, sort, confirm, starting, debts, done }

/// First-time setup, after signing in. Also runs again from Settings.
class SetupScreen extends ConsumerStatefulWidget {
  const SetupScreen({super.key});
  @override
  ConsumerState<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends ConsumerState<SetupScreen> {
  var step = _Step.banks;
  bool busy = false, slow = false;

  Detected found = (subscriptions: [], bills: [], paycheck: null);
  final answers = <String, SubscriptionStatus>{};
  int card = 0;
  final skippedBills = <String>{};
  bool usePaycheck = true;

  bool all = true;
  final mine = TextEditingController();
  final payments = <String, TextEditingController>{}, dueDays = <String, TextEditingController>{};

  @override
  void dispose() {
    for (final c in [mine, ...payments.values, ...dueDays.values]) {
      c.dispose();
    }
    super.dispose();
  }

  void go(_Step s) => setState(() => step = s);

  @override
  Widget build(BuildContext context) {
    final budget = ref.watch(budgetProvider);
    final b = budget.value;
    if (b == null) {
      return Scaffold(body: SafeArea(child: budget.hasError ? ErrorPanel(error: budget.error, onRetry: () => ref.invalidate(dataProvider)) : const LoadingPanel()));
    }
    if (step == _Step.done) return _done(b);
    final again = b.data.settings.startedAt != null;
    final (body, action) = switch (step) {
      _Step.banks => _banks(b),
      _Step.accounts => _accounts(b),
      _Step.loading => _loading(),
      _Step.found => _found(),
      _Step.sort => _sort(),
      _Step.confirm => _confirm(),
      _Step.starting => _starting(b),
      _Step.debts => _debts(b),
      _Step.done => (const <Widget>[], const SizedBox()),
    };
    final previous = _previous;
    return PopScope(
      canPop: previous == null,
      onPopInvokedWithResult: (popped, _) => popped || previous == null ? null : previous(),
      child: Scaffold(
        body: SafeArea(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: 52,
              child: previous != null
                  ? BackBar(onBack: previous)
                  : again
                      ? BackBar(label: 'Cancel', onBack: () => context.canPop() ? context.pop() : context.go('/home'))
                      : null,
            ),
            Expanded(
              child: SingleChildScrollView(
                key: ValueKey(step),
                padding: const EdgeInsets.fromLTRB(D.margin, 4, D.margin, 20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: body),
              ),
            ),
            Padding(padding: const EdgeInsets.fromLTRB(D.margin, 8, D.margin, 16), child: action),
          ]),
        ),
      ),
    );
  }

  VoidCallback? get _previous => switch (step) {
        _Step.accounts => () => go(_Step.banks),
        _Step.found => () => go(_Step.accounts),
        _Step.sort => () => card == 0 ? go(_Step.found) : setState(() => card--),
        _Step.confirm => () => setState(() {
              if (found.subscriptions.isEmpty) {
                step = _Step.found;
              } else {
                step = _Step.sort;
                card = found.subscriptions.length - 1;
              }
            }),
        _Step.starting => () => go(_Step.confirm),
        _Step.debts => () => go(_Step.starting),
        _ => null,
      };

  List<Widget> _title(String title, String body) => [
        Text(title, style: T.title),
        const SizedBox(height: 10),
        Text(body, style: T.body),
        const SizedBox(height: 24),
      ];

  // 2. Connect banks.
  (List<Widget>, Widget) _banks(Budget b) {
    const suggested = ['Chase', 'Capital One', 'Discover', 'Regions', 'Chime'];
    final linked = b.data.banks;
    bool has(String name) => linked.any((x) => x.name.toLowerCase().contains(name.toLowerCase()));
    final live = ref.watch(remoteProvider) != null && !ref.watch(demoModeProvider);
    Future<void> connect() async {
      setState(() => busy = true);
      await connectBank(context, ref);
      if (mounted) setState(() => busy = false);
    }

    return (
      [
        ..._title('Connect your banks', 'You sign in with your bank through Plaid. SpendManeja can read your accounts, but it can never move money.'),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Column(children: [
            for (final x in linked) _bankRow(x.name, const StatusChip('Connected', tone: ChipTone.good)),
            for (final name in suggested)
              if (!has(name))
                _bankRow(name, AppButton('Connect', kind: ButtonKind.secondary, height: 44, expand: false, onPressed: live && !busy ? connect : null)),
            _bankRow('Another bank', AppButton('Connect', kind: ButtonKind.secondary, height: 44, expand: false, onPressed: live && !busy ? connect : null)),
          ]),
        ),
        const SizedBox(height: 14),
        Text("Discover cards are moving to Capital One. If yours isn't under Discover, link it through Capital One.", style: T.caption),
      ],
      AppButton('Continue', busy: busy, onPressed: linked.isEmpty ? null : () => go(_Step.accounts)),
    );
  }

  Widget _bankRow(String name, Widget trailing) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          const IconTile(Icons.account_balance_rounded),
          const SizedBox(width: 12),
          Expanded(child: Text(name, style: T.cardTitle)),
          trailing,
        ]),
      );

  // 3. Choose budget accounts.
  (List<Widget>, Widget) _accounts(Budget b) {
    final accounts = b.data.accounts.where((a) => a.isDeposit).toList();
    return (
      [
        ..._title('Which accounts do you spend from?', 'Spending from these changes your daily number. Your cards always count.'),
        if (accounts.isEmpty)
          Text('No checking or savings accounts were found. Go back and connect one.', style: T.body)
        else
          BudgetAccountList(accounts, onChanged: (a, on) => saveRecords(context, ref, [a.withBudget(on)])),
      ],
      AppButton('Continue', onPressed: accounts.any((a) => a.inBudget) ? _load : null),
    );
  }

  // 4. Loading.
  Future<void> _load() async {
    setState(() {
      step = _Step.loading;
      slow = false;
    });
    final sync = ref.read(syncProvider.notifier);
    unawaited(ref.read(notificationsProvider)?.ask() ?? Future.value());
    // Plaid can take a few minutes to collect two years of history.
    final deadline = DateTime.now().add(const Duration(minutes: 5));
    while (mounted && step == _Step.loading) {
      if (await sync.syncNow()) break;
      if (!mounted || step != _Step.loading) return;
      if (!slow && ref.read(notificationsProvider) != null) unawaited(syncLater());
      setState(() => slow = true);
      if (DateTime.now().isAfter(deadline)) return;
      await Future<void>.delayed(const Duration(seconds: 6));
    }
    if (mounted && step == _Step.loading) await _look();
  }

  Future<void> _look() async {
    final b = ref.read(budgetProvider).requireValue;
    final plaid = await _plaidStreams(b.data);
    if (!mounted) return;
    setState(() {
      found = detect(b.data, b.money.today, plaid: plaid);
      for (final s in b.data.subscriptions) {
        answers.putIfAbsent(s.id, () => s.status);
      }
      card = 0;
      step = _Step.found;
    });
  }

  /// Plaid's recurring streams, or null unless every bank has them.
  Future<({List<PlaidStream> outflow, List<PlaidStream> inflow})?> _plaidStreams(BudgetData d) async {
    final remote = ref.read(remoteProvider);
    if (remote == null || ref.read(demoModeProvider)) return null;
    try {
      final answers = await Future.wait([for (final b in d.banks) remote.call('recurring', {'bank_id': b.id})]);
      if (answers.isEmpty || answers.any((a) => a['available'] != true)) return null;
      List<PlaidStream> read(String side) => [
            for (final a in answers)
              for (final s in (a[side] as List).cast<Map>())
                PlaidStream(
                  name: s['name'] ?? '',
                  frequency: s['frequency'] ?? '',
                  status: s['status'] ?? '',
                  txnIds: (s['transaction_ids'] as List).cast<String>(),
                  lastDay: s['last_day'] == null ? null : Day.parse(s['last_day']),
                  nextDay: s['next_day'] == null ? null : Day.parse(s['next_day']),
                  amount: s['last_amount'] ?? 0,
                ),
          ];
      return (outflow: read('outflow'), inflow: read('inflow'));
    } on RemoteFailure {
      return null;
    }
  }

  (List<Widget>, Widget) _loading() {
    final failure = ref.watch(syncProvider).failure;
    return (
      [
        ..._title(
          'Looking through your last 2 years',
          failure?.message ?? (slow ? 'Your bank is still sending its history. You can leave the app, and it keeps going.' : 'Finding your paycheck, bills and subscriptions.'),
        ),
        Semantics(
          label: 'Loading',
          child: Column(children: [
            for (var i = 0; i < 6; i++) const Padding(padding: EdgeInsets.only(bottom: 12), child: Skeleton(height: 64)),
          ]),
        ),
      ],
      failure != null
          ? AppButton('Retry', onPressed: _load)
          : slow
              ? AppButton("Continue with what's here", kind: ButtonKind.secondary, onPressed: _look)
              : const SizedBox(height: D.buttonHeight),
    );
  }

  // 5. What was found.
  (List<Widget>, Widget) _found() {
    final subs = found.subscriptions.length;
    return (
      [
        ..._title("Here's what we found", subs == 0 ? 'Check the bills and paycheck next.' : 'Next, go through the subscriptions one at a time.'),
        _count(Icons.play_circle_rounded, subs, 'possible subscription'),
        const SizedBox(height: 12),
        _count(Icons.receipt_rounded, found.bills.length, 'monthly bill'),
        const SizedBox(height: 12),
        _count(Icons.payments_rounded, found.paycheck == null ? 0 : 1, 'paycheck'),
      ],
      AppButton('Continue', onPressed: () => go(subs == 0 ? _Step.confirm : _Step.sort)),
    );
  }

  Widget _count(IconData icon, int n, String what) => AppCard(
        child: Row(children: [
          IconTile(icon),
          const SizedBox(width: 14),
          Text('$n', style: T.tabular(T.title)),
          const SizedBox(width: 12),
          Expanded(child: Text(plural(n, what).replaceFirst('$n ', ''), style: T.cardTitle)),
        ]),
      );

  // 6. Sort subscriptions.
  (List<Widget>, Widget) _sort() {
    final r = found.subscriptions[card];
    void answer(SubscriptionStatus s) => setState(() {
          answers[r.id] = s;
          card + 1 < found.subscriptions.length ? card++ : step = _Step.confirm;
        });
    final per = switch (r.cadence) { Cadence.weekly => 'a week', Cadence.monthly => 'a month', Cadence.yearly => 'a year' };
    final peak = r.history.fold(1, max);
    return (
      [
        Semantics(
          label: '${card + 1} of ${found.subscriptions.length}',
          child: ProgressBar(value: (card + 1) / found.subscriptions.length, color: C.accent, height: 8),
        ),
        const SizedBox(height: 20),
        Text(r.habit ? 'Is this a subscription?' : 'Do you still pay for this?', style: T.title),
        const SizedBox(height: 24),
        Stack(clipBehavior: Clip.none, alignment: Alignment.bottomCenter, children: [
          // The cards still to come peek out below.
          for (var i = min(2, found.subscriptions.length - card - 1); i > 0; i--)
            Positioned(
              bottom: -10.0 * i,
              left: 14.0 * i,
              right: 14.0 * i,
              child: Container(
                height: 80,
                decoration: BoxDecoration(color: Color.lerp(C.surface, C.background, 0.3 * i), borderRadius: BorderRadius.circular(D.cardRadius)),
              ),
            ),
          AppCard(
            radius: 32,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(r.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.section),
              const SizedBox(height: 4),
              Text('Last charge ${shortDay(r.lastDay)}, ${r.lastDay.year}', style: T.caption),
              const SizedBox(height: 14),
              Text.rich(TextSpan(children: [
                TextSpan(text: formatMoney(r.amount), style: T.tabular(T.title)),
                TextSpan(text: '  $per', style: T.body),
              ])),
              const SizedBox(height: 16),
              Semantics(
                label: 'Charges in the last 12 months: ${r.history.where((x) => x > 0).length} months',
                child: SizedBox(
                  height: 56,
                  child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    for (final (i, x) in r.history.indexed) ...[
                      if (i > 0) const SizedBox(width: 6),
                      Expanded(
                        child: Container(
                          height: x == 0 ? 4 : max(8, 56 * x / peak),
                          decoration: BoxDecoration(color: x == 0 ? C.line : C.chart, borderRadius: BorderRadius.circular(x == 0 ? 2 : 5)),
                        ),
                      ),
                    ],
                  ]),
                ),
              ),
              if (r.hint != null) ...[
                const SizedBox(height: 16),
                Text(r.hint!, style: T.w(T.body, 500, C.dueSoon)),
              ],
            ]),
          ),
        ]),
        const SizedBox(height: 28),
      ],
      Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AppButton('Still paying', onPressed: () => answer(SubscriptionStatus.paying)),
        const SizedBox(height: 10),
        AppButton('I cancelled it', kind: ButtonKind.secondary, onPressed: () => answer(SubscriptionStatus.cancelled)),
        LinkButton('Not a subscription', onPressed: () => answer(SubscriptionStatus.notSubscription)),
      ]),
    );
  }

  // 7. Confirm bills and paycheck.
  (List<Widget>, Widget) _confirm() {
    final pay = found.paycheck;
    return (
      [
        ..._title('Your bills and paycheck', 'Turn off anything that is wrong. You can add more later.'),
        if (pay != null)
          AppCard(
            color: C.accent,
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(pay.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: T.w(T.cardTitle, 600, C.text)),
                  FittedBox(fit: BoxFit.scaleDown, child: MoneyText(pay.amount, style: T.title)),
                  Text('${payRhythm(pay.everyDays)}, next on ${shortDay(pay.next)}', style: T.w(T.body, 500, C.text)),
                ]),
              ),
              Semantics(
                label: 'Use this paycheck',
                child: Switch(
                  value: usePaycheck,
                  onChanged: (v) => setState(() => usePaycheck = v),
                  activeThumbColor: C.accent,
                  activeTrackColor: C.text,
                  inactiveTrackColor: C.accentDeep,
                ),
              ),
            ]),
          )
        else
          Text('No regular paycheck was found.', style: T.body),
        const SectionTitle('Monthly bills'),
        if (found.bills.isEmpty)
          Text('No bills were found. You can add rent and others at the end.', style: T.body)
        else
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Column(children: [
              for (final r in found.bills)
                SwitchRow(
                  leading: IconTile(typeIcon(r.type)),
                  title: r.name,
                  subtitle: '${formatMoney(r.amount)}, ${r.cadence == Cadence.yearly ? 'next ${shortDay(r.nextDay)}' : 'on the ${ordinal(r.lastDay.day)}'}',
                  value: !skippedBills.contains(r.id),
                  onChanged: (on) => setState(() => on ? skippedBills.remove(r.id) : skippedBills.add(r.id)),
                ),
            ]),
          ),
      ],
      AppButton('Continue', onPressed: () => go(_Step.starting)),
    );
  }

  /// What the budget accounts hold, less money already set aside in goals.
  int _held(Budget b) => b.data.accounts.where((a) => a.isBudget).fold(0, (s, a) => s + (a.available ?? a.balance)) - b.money.inGoals;

  // 8. Starting amount.
  (List<Widget>, Widget) _starting(Budget b) {
    final held = max(0, _held(b));
    final part = all ? held : parseMoney(mine.text);
    final debts = b.data.accounts.where((a) => !a.isDeposit && a.balance > 0).toList();
    final liabilities = {for (final l in b.data.liabilities) l.accountId: l};
    final plans = {for (final p in b.data.debtPlans) p.accountId: p};
    for (final a in debts) {
      final amount = plans[a.id]?.payment ?? liabilities[a.id]?.minPayment;
      payments.putIfAbsent(a.id, () => TextEditingController(text: amount == null ? '' : formatMoney(amount).replaceAll(RegExp(r'[$,]'), '')));
      dueDays.putIfAbsent(a.id, () => TextEditingController(text: '${plans[a.id]?.dueDay ?? liabilities[a.id]?.nextDue?.day ?? ''}'));
    }
    final tooMuch = part != null && part > held;
    return (
      [
        Text('Your checking accounts hold ${formatMoney(held)}', style: T.label),
        const SizedBox(height: 6),
        Text('How much of that is yours to spend?', style: T.title),
        if (b.money.inGoals > 0) ...[const SizedBox(height: 8), Text('This leaves out ${formatMoney(b.money.inGoals)} in your goals.', style: T.body)],
        const SizedBox(height: 20),
        Segmented(options: const {true: 'All of it', false: 'Part of it'}, value: all, onChanged: (v) => setState(() => all = v)),
        const SizedBox(height: 20),
        if (all)
          HeroAmount(held)
        else ...[
          AppField(
            label: 'Yours',
            controller: mine,
            money: true,
            fill: C.surface,
            onChanged: (_) => setState(() {}),
            error: tooMuch ? 'Your accounts hold ${formatMoney(held)}.' : null,
          ),
          if (held > 0)
            Slider(
              value: (part ?? 0).clamp(0, held).toDouble(),
              max: held.toDouble(),
              semanticFormatterCallback: (v) => formatWhole(v.round()),
              onChanged: (v) => setState(() => mine.text = formatMoney(v.round() >= held ? held : floorDollars(v.round())).replaceAll(RegExp(r'[$,]'), '')),
            ),
          if (part != null && !tooMuch) Text('Not yours: ${formatMoney(held - part)}', style: T.tabular(T.w(T.body, 500, C.held))),
        ],
        if (debts.isNotEmpty) ...[
          const SectionTitle('Balances you already owe'),
          Text('Choose what you plan to pay each month. New purchases are counted when you make them.', style: T.body),
          const SizedBox(height: 12),
          for (final a in debts) ...[
            AppCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(child: Text(a.name, style: T.cardTitle)),
                  const SizedBox(width: 8),
                  MoneyText(a.balance),
                ]),
                const SizedBox(height: 12),
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(child: AppField(label: 'Payment', controller: payments[a.id], money: true, hint: 'Each month', onChanged: (_) => setState(() {}))),
                  const SizedBox(width: 12),
                  Expanded(child: AppField(label: 'Due day', controller: dueDays[a.id], digits: true, hint: '1 to 31', onChanged: (_) => setState(() {}))),
                ]),
                if (liabilities[a.id]?.minPayment == null) ...[
                  const SizedBox(height: 8),
                  Text("Your bank didn't share a payment amount.", style: T.caption),
                ],
              ]),
            ),
            const SizedBox(height: 12),
          ],
        ],
      ],
      AppButton('Continue', onPressed: part == null || tooMuch ? null : () => go(_Step.debts)),
    );
  }

  // 9. Debts the bank doesn't show.
  (List<Widget>, Widget) _debts(Budget b) {
    final debts = b.data.ownDebts;
    return (
      [
        ..._title("Any debts your bank doesn't show?", 'School, a person, medical bills or a car, for example.'),
        for (final d in debts) ...[
          AppCard(
            onTap: () => showDebtSheet(context, edit: d),
            child: Row(children: [
              IconTile(typeIcon(d.type)),
              const SizedBox(width: 12),
              Expanded(child: Text(d.name, style: T.cardTitle)),
              MoneyText(b.money.ownDebtBalance[d.id] ?? d.total),
            ]),
          ),
          const SizedBox(height: 12),
        ],
        AppButton('Add debt', kind: ButtonKind.secondary, onPressed: () => showDebtSheet(context)),
      ],
      AppButton(debts.isEmpty ? 'Skip' : 'Finish', busy: busy, onPressed: () => _finish(b)),
    );
  }

  List<Recurring> get _kept => [
        for (final r in found.subscriptions) if (answers[r.id] == SubscriptionStatus.paying) r,
        for (final r in found.bills) if (!skippedBills.contains(r.id)) r,
      ];

  Future<void> _finish(Budget b) async {
    setState(() => busy = true);
    final d = b.data, now = ref.read(nowProvider)(), today = b.money.today;
    final held = max(0, _held(b));
    final part = all ? held : parseMoney(mine.text)!.clamp(0, held);
    final records = <Record>[];
    for (final r in _kept) {
      // Running setup again updates what it finds instead of adding it twice.
      if (r.cadence == Cadence.monthly) {
        final old = d.expenses.where((e) => e.id == 'found-${r.id}' || cleanMatches(e, r)).firstOrNull;
        records.add(Expense(
          id: old?.id ?? 'found-${r.id}',
          name: old?.name ?? r.name,
          type: old?.type ?? r.type,
          amount: r.amount,
          dueDay: r.lastDay.day,
          // From the first charge, so past ones aren't taken for everyday spending.
          from: old?.from ?? r.charges.first.day,
          statementName: old?.statementName ?? '',
        ));
      } else if (r.cadence == Cadence.yearly && r.nextDay >= today) {
        records.add(OneTime(id: 'found-${r.id}', name: r.name, type: 'Other', amount: r.amount, day: r.nextDay));
      }
    }
    for (final r in found.subscriptions) {
      final status = answers[r.id];
      if (status != null) records.add(SubscriptionDecision(id: r.id, name: r.name, status: status, amount: r.amount, decidedOn: today));
    }
    final liabilities = {for (final l in d.liabilities) l.accountId: l};
    for (final e in payments.entries) {
      final amount = parseMoney(e.value.text), day = int.tryParse(dueDays[e.key]!.text);
      final l = liabilities[e.key];
      final validDay = day != null && day >= 1 && day <= 31 ? day : null;
      if (amount == l?.minPayment && validDay == l?.nextDue?.day) continue;
      records.add(DebtPlan(accountId: e.key, payment: amount == l?.minPayment ? null : amount, dueDay: validDay == l?.nextDue?.day ? null : validDay));
    }
    records.add(Settings(
      startedAt: now,
      startingMine: part,
      startingNotMine: _held(b) - part,
      // Already inside the balance above. Pending deposits aren't, so they still need a decision.
      baseline: {for (final t in d.txns) if (t.day >= today && !(t.pending && t.amount < 0)) t.id},
      planUntil: d.settings.planUntil,
      paycheck: usePaycheck ? found.paycheck : null,
      targets: d.settings.targets,
    ));
    // An expense I turned off, or a subscription I cancelled, goes away.
    final dropped = {
      for (final r in found.subscriptions) if (answers[r.id] != SubscriptionStatus.paying) r,
      for (final r in found.bills) if (skippedBills.contains(r.id)) r,
    };
    final remove = <Record>[for (final e in d.expenses) if (dropped.any((r) => e.id == 'found-${r.id}' || cleanMatches(e, r))) e];
    final ok = await saveRecords(context, ref, records, remove: remove);
    if (!mounted) return;
    setState(() {
      busy = false;
      if (ok) step = _Step.done;
    });
  }

  // 10. Done.
  Widget _done(Budget b) {
    final subs = [for (final r in found.subscriptions) if (answers[r.id] == SubscriptionStatus.paying) r];
    final bills = [for (final r in found.bills) if (!skippedBills.contains(r.id)) r];
    final cancelled = [for (final r in found.subscriptions) if (answers[r.id] == SubscriptionStatus.cancelled) r.name];
    int sum(Iterable<int> x) => x.fold(0, (s, v) => s + v);
    final m = b.money;
    return Scaffold(
      backgroundColor: C.accent,
      body: SafeArea(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(D.margin, 48, D.margin, 20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(m.isShort ? "You're short by" : 'You can spend', style: T.w(T.section, 600, C.text)),
                KeyedSubtree(key: const ValueKey('setup-amount'), child: HeroAmount(m.isShort ? m.short : max(0, m.todayLeft))),
                Text(m.isShort ? 'through ${shortDay(m.end)}' : 'today, and about the same each day through ${shortDay(m.end)}.', style: T.w(T.cardTitle, 500, C.text)),
                const SizedBox(height: 28),
                AppCard(
                  color: C.accentDeep,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    _sum('Subscriptions', '${formatMoney(sum(subs.map((r) => r.perMonth)))} a month'),
                    _sum('In a year', '${formatMoney(sum(subs.map((r) => r.perYear)))} a year'),
                    _sum('Bills', '${formatMoney(sum(bills.map((r) => r.perMonth)))} a month'),
                    if (cancelled.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text('Watching ${cancelled.join(', ')} for new charges.', style: T.w(T.body, 500, C.text)),
                    ],
                  ]),
                ),
              ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(D.margin, 8, D.margin, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              AppButton('Go to my budget', onPressed: () => context.go('/home')),
              const SizedBox(height: 12),
              AppButton('Add one we missed', kind: ButtonKind.accent, onPressed: () => showExpenseSheet(context)),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _sum(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        // Goes to a second line when large text leaves no room.
        child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 12, children: [
          Text(label, style: T.w(T.body, 500, C.text)),
          Text(value, style: T.tabular(T.w(T.cardTitle, 700))),
        ]),
      );
}
