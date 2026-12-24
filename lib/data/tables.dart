import '../money/day.dart';
import '../money/models.dart';

typedef Json = Map<String, dynamic>;

/// How one kind of record is stored in its Supabase table.
class TableSpec<R> {
  const TableSpec(this.name, {required this.keys, required this.toRow, required this.fromRow, required this.read});
  final String name;
  final List<String> keys;
  final Json Function(R) toRow;
  final R Function(Json) fromRow;
  final List<R> Function(BudgetData) read;

  bool holds(Object record) => record is R;
  Json row(Object record) => toRow(record as R);
  Json key(Object record) => {for (final e in row(record).entries) if (keys.contains(e.key)) e.key: e.value};
  List<Json> rows(BudgetData d) => [for (final r in read(d)) toRow(r)];
  List<R> parse(Map<String, List<Json>> tables) => [for (final r in tables[name] ?? const <Json>[]) fromRow(r)];
}

Day? _day(Object? v) => v == null ? null : Day.parse(v as String);
DateTime _time(Object v) => DateTime.parse(v as String).toLocal();
String _utc(DateTime t) => t.toUtc().toIso8601String();
E? _enum<E extends Enum>(List<E> values, Object? name) => values.where((v) => v.name == name).firstOrNull;

final banksTable = TableSpec<Bank>(
  'banks',
  keys: const ['id'],
  read: (d) => d.banks,
  toRow: (b) => {
    'id': b.id,
    'name': b.name,
    'status': b.status == BankStatus.ok ? 'ok' : 'needs_sign_in',
    'synced_at': b.syncedAt == null ? null : _utc(b.syncedAt!),
  },
  fromRow: (r) => Bank(
    id: r['id'],
    name: r['name'],
    status: r['status'] == 'ok' ? BankStatus.ok : BankStatus.needsSignIn,
    syncedAt: r['synced_at'] == null ? null : _time(r['synced_at']),
  ),
);

final accountsTable = TableSpec<Account>(
  'accounts',
  keys: const ['id'],
  read: (d) => d.accounts,
  toRow: (a) => {
    'id': a.id,
    'bank_id': a.bankId,
    'name': a.name,
    'mask': a.mask,
    'kind': a.kind.name,
    'balance': a.balance,
    'available': a.available,
    'in_budget': a.inBudget,
  },
  fromRow: (r) => Account(
    id: r['id'],
    bankId: r['bank_id'],
    name: r['name'],
    mask: r['mask'],
    kind: _enum(AccountKind.values, r['kind'])!,
    balance: r['balance'],
    available: r['available'],
    inBudget: r['in_budget'],
  ),
);

final transactionsTable = TableSpec<Txn>(
  'transactions',
  keys: const ['id'],
  read: (d) => d.txns,
  toRow: (t) => {
    'id': t.id,
    'account_id': t.accountId,
    'amount': t.amount,
    'day': '${t.day}',
    'name': t.name,
    'merchant': t.merchant,
    'pending': t.pending,
    'pending_id': t.pendingId,
    'primary_category': t.primary,
    'detailed_category': t.detailed,
  },
  fromRow: (r) => Txn(
    id: r['id'],
    accountId: r['account_id'],
    amount: r['amount'],
    day: Day.parse(r['day']),
    name: r['name'],
    merchant: r['merchant'],
    pending: r['pending'],
    pendingId: r['pending_id'],
    primary: r['primary_category'],
    detailed: r['detailed_category'],
  ),
);

final liabilitiesTable = TableSpec<Liability>(
  'liabilities',
  keys: const ['account_id'],
  read: (d) => d.liabilities,
  toRow: (l) => {'account_id': l.accountId, 'apr_bps': l.aprBps, 'min_payment': l.minPayment, 'next_due': l.nextDue?.toString()},
  fromRow: (r) => Liability(accountId: r['account_id'], aprBps: r['apr_bps'], minPayment: r['min_payment'], nextDue: _day(r['next_due'])),
);

final settingsTable = TableSpec<Settings>(
  'settings',
  // One row per person, found by the signed-in user.
  keys: const [],
  read: (d) => [d.settings],
  toRow: (s) => {
    'started_at': s.startedAt == null ? null : _utc(s.startedAt!),
    'starting_mine': s.startingMine,
    'starting_not_mine': s.startingNotMine,
    'baseline': s.baseline.toList(),
    'plan_until': s.planUntil.name,
    'paycheck_name': s.paycheck?.name,
    'paycheck_amount': s.paycheck?.amount,
    'paycheck_next': s.paycheck?.next.toString(),
    'paycheck_every_days': s.paycheck?.everyDays,
    'left_difference': s.leftDifference,
    'targets': {for (final e in s.targets.entries) e.key.name: e.value},
  },
  fromRow: (r) => Settings(
    startedAt: r['started_at'] == null ? null : _time(r['started_at']),
    startingMine: r['starting_mine'],
    startingNotMine: r['starting_not_mine'],
    baseline: {...(r['baseline'] as List).cast<String>()},
    planUntil: _enum(PlanUntil.values, r['plan_until']) ?? PlanUntil.endOfMonth,
    paycheck: r['paycheck_next'] == null
        ? null
        : Paycheck(name: r['paycheck_name'] ?? '', amount: r['paycheck_amount'] ?? 0, next: Day.parse(r['paycheck_next']), everyDays: r['paycheck_every_days'] ?? 14),
    leftDifference: r['left_difference'],
    targets: {
      for (final e in (r['targets'] as Map).entries)
        if (_enum(Category.values, e.key) != null) _enum(Category.values, e.key)!: e.value as int,
    },
  ),
);

final overridesTable = TableSpec<TxnOverride>(
  'txn_overrides',
  keys: const ['txn_id'],
  read: (d) => d.overrides,
  toRow: (o) => {'txn_id': o.txnId, 'counts': o.counts, 'category': o.category?.name},
  fromRow: (r) => TxnOverride(txnId: r['txn_id'], counts: r['counts'], category: _enum(Category.values, r['category'])),
);

final decisionsTable = TableSpec<DepositDecision>(
  'deposit_decisions',
  keys: const ['txn_id'],
  read: (d) => d.decisions,
  toRow: (x) => {'txn_id': x.txnId, 'mine': x.mine, 'held_for': x.heldFor, 'sent_on': x.sentOn?.toString()},
  fromRow: (r) => DepositDecision(txnId: r['txn_id'], mine: r['mine'], heldFor: r['held_for'], sentOn: _day(r['sent_on'])),
);

final expensesTable = TableSpec<Expense>(
  'expenses',
  keys: const ['id'],
  read: (d) => d.expenses,
  toRow: (e) => {'id': e.id, 'name': e.name, 'type': e.type, 'amount': e.amount, 'due_day': e.dueDay, 'from_day': '${e.from}', 'statement_name': e.statementName},
  fromRow: (r) => Expense(
    id: r['id'],
    name: r['name'],
    type: r['type'],
    amount: r['amount'],
    dueDay: r['due_day'],
    from: Day.parse(r['from_day']),
    statementName: r['statement_name'],
  ),
);

final oneTimesTable = TableSpec<OneTime>(
  'one_times',
  keys: const ['id'],
  read: (d) => d.oneTimes,
  toRow: (o) => {'id': o.id, 'name': o.name, 'type': o.type, 'amount': o.amount, 'day': '${o.day}', 'statement_name': o.statementName},
  fromRow: (r) => OneTime(id: r['id'], name: r['name'], type: r['type'], amount: r['amount'], day: Day.parse(r['day']), statementName: r['statement_name']),
);

final debtPlansTable = TableSpec<DebtPlan>(
  'debt_plans',
  keys: const ['account_id'],
  read: (d) => d.debtPlans,
  toRow: (p) => {'account_id': p.accountId, 'payment': p.payment, 'due_day': p.dueDay},
  fromRow: (r) => DebtPlan(accountId: r['account_id'], payment: r['payment'], dueDay: r['due_day']),
);

final ownDebtsTable = TableSpec<OwnDebt>(
  'own_debts',
  keys: const ['id'],
  read: (d) => d.ownDebts,
  toRow: (o) => {
    'id': o.id,
    'name': o.name,
    'type': o.type,
    'total': o.total,
    'apr_bps': o.aprBps,
    'payment': o.payment,
    'due_day': o.dueDay,
    'from_day': '${o.from}',
    'statement_name': o.statementName,
  },
  fromRow: (r) => OwnDebt(
    id: r['id'],
    name: r['name'],
    type: r['type'],
    total: r['total'],
    aprBps: r['apr_bps'],
    payment: r['payment'],
    dueDay: r['due_day'],
    from: Day.parse(r['from_day']),
    statementName: r['statement_name'],
  ),
);

final paymentsTable = TableSpec<ItemPayment>(
  'item_payments',
  keys: const ['item_id', 'cycle'],
  read: (d) => d.payments,
  toRow: (p) => {'item_id': p.itemId, 'cycle': '${p.cycle}', 'planned': p.planned, 'at': _utc(p.at), 'txn_id': p.txnId, 'skipped': p.skipped},
  fromRow: (r) => ItemPayment(itemId: r['item_id'], cycle: Month.parse(r['cycle']), planned: r['planned'], at: _time(r['at']), txnId: r['txn_id'], skipped: r['skipped']),
);

final goalsTable = TableSpec<Goal>(
  'goals',
  keys: const ['id'],
  read: (d) => d.goals,
  toRow: (g) => {'id': g.id, 'name': g.name, 'target': g.target, 'by_day': g.by?.toString(), 'position': g.position},
  fromRow: (r) => Goal(id: r['id'], name: r['name'], target: r['target'], by: _day(r['by_day']), position: r['position']),
);

final goalEntriesTable = TableSpec<GoalEntry>(
  'goal_entries',
  keys: const ['id'],
  read: (d) => d.goalEntries,
  toRow: (e) => {'id': e.id, 'goal_id': e.goalId, 'amount': e.amount, 'at': _utc(e.at)},
  fromRow: (r) => GoalEntry(id: r['id'], goalId: r['goal_id'], amount: r['amount'], at: _time(r['at'])),
);

final adjustmentsTable = TableSpec<Adjustment>(
  'adjustments',
  keys: const ['id'],
  read: (d) => d.adjustments,
  toRow: (a) => {'id': a.id, 'amount': a.amount, 'at': _utc(a.at)},
  fromRow: (r) => Adjustment(id: r['id'], amount: r['amount'], at: _time(r['at'])),
);

final snapshotsTable = TableSpec<DebtSnapshot>(
  'debt_snapshots',
  keys: const ['day'],
  read: (d) => d.snapshots,
  toRow: (s) => {'day': '${s.day}', 'owed': s.owed},
  fromRow: (r) => DebtSnapshot(day: Day.parse(r['day']), owed: r['owed']),
);

final subscriptionsTable = TableSpec<SubscriptionDecision>(
  'subscription_decisions',
  keys: const ['id'],
  read: (d) => d.subscriptions,
  toRow: (s) => {'id': s.id, 'name': s.name, 'status': s.status.name, 'amount': s.amount, 'decided_on': '${s.decidedOn}'},
  fromRow: (r) => SubscriptionDecision(
    id: r['id'],
    name: r['name'],
    status: _enum(SubscriptionStatus.values, r['status'])!,
    amount: r['amount'],
    decidedOn: Day.parse(r['decided_on']),
  ),
);

/// Filled by the Edge Functions from Plaid.
final plaidTables = <TableSpec<Object>>[banksTable, accountsTable, transactionsTable, liabilitiesTable];

/// What I enter or decide. Settings come last, so a half-saved setup never counts as finished.
final myTables = <TableSpec<Object>>[
  overridesTable,
  decisionsTable,
  expensesTable,
  oneTimesTable,
  debtPlansTable,
  ownDebtsTable,
  paymentsTable,
  goalsTable,
  goalEntriesTable,
  adjustmentsTable,
  snapshotsTable,
  subscriptionsTable,
  settingsTable,
];

BudgetData dataFromTables(Map<String, List<Json>> t) {
  final banks = banksTable.parse(t);
  final names = {for (final b in banks) b.id: b.name};
  return BudgetData(
    settings: settingsTable.parse(t).firstOrNull ?? const Settings(),
    banks: banks,
    accounts: [
      for (final a in accountsTable.parse(t))
        Account(
          id: a.id,
          bankId: a.bankId,
          bankName: names[a.bankId] ?? '',
          name: a.name,
          mask: a.mask,
          kind: a.kind,
          inBudget: a.inBudget,
          balance: a.balance,
          available: a.available,
        ),
    ],
    txns: transactionsTable.parse(t),
    liabilities: liabilitiesTable.parse(t),
    overrides: overridesTable.parse(t),
    decisions: decisionsTable.parse(t),
    expenses: expensesTable.parse(t),
    oneTimes: oneTimesTable.parse(t),
    debtPlans: debtPlansTable.parse(t),
    ownDebts: ownDebtsTable.parse(t),
    payments: paymentsTable.parse(t),
    goals: goalsTable.parse(t)..sort((a, b) => a.position.compareTo(b.position)),
    goalEntries: goalEntriesTable.parse(t),
    adjustments: adjustmentsTable.parse(t),
    snapshots: snapshotsTable.parse(t),
    subscriptions: subscriptionsTable.parse(t),
  );
}

Map<String, List<Json>> tablesFromData(BudgetData d) => {for (final s in [...plaidTables, ...myTables]) s.name: s.rows(d)};

/// Everything I've entered, for "Export my data".
Json exportData(BudgetData d, DateTime now) => {
      'app': 'SpendManeja',
      'exported_at': _utc(now),
      'amounts': 'integer cents',
      for (final s in myTables) s.name: s.rows(d),
      'budget_accounts': [
        for (final a in d.accounts)
          if (a.isBudget) {'id': a.id, 'bank': a.bankName, 'name': a.name, 'mask': a.mask},
      ],
    };
