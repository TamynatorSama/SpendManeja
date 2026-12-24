import 'day.dart';

/// Something I enter or decide, saved under a key.
abstract interface class Record {
  String get key;
}

enum AccountKind { checking, savings, card, loan }

class Account implements Record {
  @override
  String get key => id;
  const Account({
    required this.id,
    required this.bankId,
    required this.name,
    required this.kind,
    this.bankName = '',
    this.mask = '',
    this.inBudget = false,
    this.balance = 0,
    this.available,
  });
  final String id, bankId, name, bankName, mask;
  final AccountKind kind;

  /// Only meaningful for checking and savings.
  final bool inBudget;

  /// For cards and loans this is what is owed.
  final int balance;
  final int? available;

  Account withBudget(bool on) => Account(
        id: id,
        bankId: bankId,
        bankName: bankName,
        name: name,
        mask: mask,
        kind: kind,
        inBudget: on,
        balance: balance,
        available: available,
      );

  bool get isDeposit => kind == AccountKind.checking || kind == AccountKind.savings;
  bool get isBudget => isDeposit && inBudget;
}

/// A bank transaction. Like Plaid's, [amount] is positive for money going out.
class Txn {
  const Txn({
    required this.id,
    required this.accountId,
    required this.amount,
    required this.day,
    required this.name,
    this.merchant,
    this.pending = false,
    this.pendingId,
    this.primary = '',
    this.detailed = '',
  });
  final String id, accountId, name;
  final int amount;
  final Day day;
  final String? merchant, pendingId;
  final bool pending;

  /// Plaid's personal finance category.
  final String primary, detailed;

  String get title => merchant == null || merchant!.isEmpty ? name : merchant!;
}

enum Category {
  groceries('Groceries'),
  eatingOut('Eating out'),
  transport('Transport'),
  other('Other');

  const Category(this.label);
  final String label;
}

/// My own changes to a transaction. They always win over the rules.
class TxnOverride implements Record {
  @override
  String get key => txnId;
  const TxnOverride({required this.txnId, this.counts, this.category});
  final String txnId;
  final bool? counts;
  final Category? category;
}

class DepositDecision implements Record {
  @override
  String get key => txnId;
  const DepositDecision({required this.txnId, required this.mine, this.heldFor = '', this.sentOn});
  final String txnId, heldFor;
  final int mine;

  /// Set when I tapped "I sent it".
  final Day? sentOn;
}

enum ItemKind { expense, oneTime, linkedDebt, ownDebt }

/// A bill that comes back every month on [dueDay].
class Expense implements Record {
  @override
  String get key => id;
  const Expense({
    required this.id,
    required this.name,
    required this.amount,
    required this.dueDay,
    required this.from,
    this.type = 'Other',
    this.statementName = '',
  });
  final String id, name, type, statementName;
  final int amount, dueDay;

  /// Occurrences due before this day count as already paid.
  final Day from;
}

class OneTime implements Record {
  @override
  String get key => id;
  const OneTime({
    required this.id,
    required this.name,
    required this.amount,
    required this.day,
    this.type = 'Other',
    this.statementName = '',
  });
  final String id, name, type, statementName;
  final int amount;
  final Day day;
}

/// What the bank says about a card or loan. Any field can be missing.
class Liability {
  const Liability({required this.accountId, this.aprBps, this.minPayment, this.nextDue});
  final String accountId;

  /// APR in hundredths of a percent.
  final int? aprBps, minPayment;
  final Day? nextDue;
}

/// My planned payment for a linked card or loan. Null fields use the bank's.
class DebtPlan implements Record {
  @override
  String get key => accountId;
  const DebtPlan({required this.accountId, this.payment, this.dueDay});
  final String accountId;
  final int? payment, dueDay;
}

/// A debt my bank doesn't show.
class OwnDebt implements Record {
  @override
  String get key => id;
  const OwnDebt({
    required this.id,
    required this.name,
    required this.total,
    required this.from,
    this.type = 'Other',
    this.aprBps,
    this.payment,
    this.dueDay,
    this.statementName = '',
  });
  final String id, name, type, statementName;

  /// What I owed before any payment recorded in the app.
  final int total;
  final int? aprBps, payment, dueDay;
  final Day from;
}

/// One settled occurrence of a planned item.
class ItemPayment implements Record {
  const ItemPayment({
    required this.itemId,
    required this.cycle,
    required this.planned,
    required this.at,
    this.txnId,
    this.skipped = false,
  });
  final String itemId;
  final Month cycle;

  /// What was held back for it when it was settled.
  final int planned;
  final DateTime at;

  /// The bank transaction that paid it, or null when marked paid by hand.
  final String? txnId;

  /// Skipped for this month: nothing was paid.
  final bool skipped;

  @override
  String get key => '$itemId@$cycle';
}

class Goal implements Record {
  @override
  String get key => id;
  const Goal({required this.id, required this.name, required this.target, this.by, this.position = 0});
  final String id, name;
  final int target, position;
  final Day? by;
}

/// Money put into a goal (positive) or taken out (negative).
class GoalEntry implements Record {
  @override
  String get key => id;
  const GoalEntry({required this.id, required this.goalId, required this.amount, required this.at});
  final String id, goalId;
  final int amount;
  final DateTime at;
}

class Adjustment implements Record {
  @override
  String get key => id;
  const Adjustment({required this.id, required this.amount, required this.at});
  final String id;
  final int amount;
  final DateTime at;
}

enum PlanUntil { endOfMonth, nextPayday }

class Paycheck {
  const Paycheck({required this.name, required this.amount, required this.next, required this.everyDays});
  final String name;
  final int amount;
  final Day next;

  /// 7, 14, 15 (twice a month) or 30 (monthly).
  final int everyDays;

  Day _step(Day d) {
    switch (everyDays) {
      case 30:
        return (d.inMonth + 1).on(next.day);
      case 15:
        final early = next.day > 15 ? next.day - 15 : next.day;
        return d.day <= 15 && d.day < early + 15 ? d.inMonth.on(early + 15) : (d.inMonth + 1).on(early);
      default:
        return d + everyDays;
    }
  }

  /// The first payday after [today].
  Day after(Day today) {
    var d = next;
    while (d <= today) {
      d = _step(d);
    }
    return d;
  }

  double get perYear => switch (everyDays) { 7 => 52, 14 => 26, 15 => 24, 30 => 12, _ => 365 / everyDays };
}

class Settings implements Record {
  @override
  String get key => 'settings';
  const Settings({
    this.startedAt,
    this.startingMine = 0,
    this.startingNotMine = 0,
    this.baseline = const {},
    this.planUntil = PlanUntil.endOfMonth,
    this.paycheck,
    this.targets = const {},
    this.leftDifference = 0,
  });

  /// When I finished setup. Null until then.
  final DateTime? startedAt;
  final int startingMine, startingNotMine;

  /// Transactions already inside the starting balance on the day setup finished.
  final Set<String> baseline;
  final PlanUntil planUntil;
  final Paycheck? paycheck;
  final Map<Category, int> targets;

  /// The difference in Check my numbers that I chose to leave.
  final int leftDifference;

  Settings copyWith({
    DateTime? startedAt,
    int? startingMine,
    int? startingNotMine,
    Set<String>? baseline,
    PlanUntil? planUntil,
    Paycheck? paycheck,
    Map<Category, int>? targets,
    int? leftDifference,
  }) =>
      Settings(
        startedAt: startedAt ?? this.startedAt,
        startingMine: startingMine ?? this.startingMine,
        startingNotMine: startingNotMine ?? this.startingNotMine,
        baseline: baseline ?? this.baseline,
        planUntil: planUntil ?? this.planUntil,
        paycheck: paycheck ?? this.paycheck,
        targets: targets ?? this.targets,
        leftDifference: leftDifference ?? this.leftDifference,
      );
}

enum SubscriptionStatus { paying, cancelled, notSubscription }

/// What I said about a subscription found in my history. Cancelled ones are watched for new charges.
class SubscriptionDecision implements Record {
  const SubscriptionDecision({required this.id, required this.name, required this.status, required this.amount, required this.decidedOn});

  /// The cleaned-up merchant name.
  final String id;
  final String name;
  final SubscriptionStatus status;
  final int amount;
  final Day decidedOn;
  @override
  String get key => id;
}

enum BankStatus { ok, needsSignIn }

/// A linked bank. Its access token never reaches the app.
class Bank {
  const Bank({required this.id, required this.name, this.status = BankStatus.ok, this.syncedAt});
  final String id, name;
  final BankStatus status;
  final DateTime? syncedAt;
}

/// Total owed at the end of a day.
class DebtSnapshot implements Record {
  @override
  String get key => day.toString();
  const DebtSnapshot({required this.day, required this.owed});
  final Day day;
  final int owed;
}

/// Everything the app reads.
class BudgetData {
  const BudgetData({
    this.settings = const Settings(),
    this.accounts = const [],
    this.txns = const [],
    this.liabilities = const [],
    this.overrides = const [],
    this.decisions = const [],
    this.expenses = const [],
    this.oneTimes = const [],
    this.debtPlans = const [],
    this.ownDebts = const [],
    this.payments = const [],
    this.goals = const [],
    this.goalEntries = const [],
    this.adjustments = const [],
    this.banks = const [],
    this.snapshots = const [],
    this.subscriptions = const [],
  });
  final Settings settings;
  final List<Account> accounts;
  final List<Txn> txns;
  final List<Liability> liabilities;
  final List<TxnOverride> overrides;
  final List<DepositDecision> decisions;
  final List<Expense> expenses;
  final List<OneTime> oneTimes;
  final List<DebtPlan> debtPlans;
  final List<OwnDebt> ownDebts;
  final List<ItemPayment> payments;
  final List<Goal> goals;
  final List<GoalEntry> goalEntries;
  final List<Adjustment> adjustments;
  final List<Bank> banks;
  final List<DebtSnapshot> snapshots;
  final List<SubscriptionDecision> subscriptions;

  BudgetData copyWith({
    Settings? settings,
    List<Account>? accounts,
    List<Txn>? txns,
    List<Liability>? liabilities,
    List<TxnOverride>? overrides,
    List<DepositDecision>? decisions,
    List<Expense>? expenses,
    List<OneTime>? oneTimes,
    List<DebtPlan>? debtPlans,
    List<OwnDebt>? ownDebts,
    List<ItemPayment>? payments,
    List<Goal>? goals,
    List<GoalEntry>? goalEntries,
    List<Adjustment>? adjustments,
    List<Bank>? banks,
    List<DebtSnapshot>? snapshots,
    List<SubscriptionDecision>? subscriptions,
  }) =>
      BudgetData(
        settings: settings ?? this.settings,
        accounts: accounts ?? this.accounts,
        txns: txns ?? this.txns,
        liabilities: liabilities ?? this.liabilities,
        overrides: overrides ?? this.overrides,
        decisions: decisions ?? this.decisions,
        expenses: expenses ?? this.expenses,
        oneTimes: oneTimes ?? this.oneTimes,
        debtPlans: debtPlans ?? this.debtPlans,
        ownDebts: ownDebts ?? this.ownDebts,
        payments: payments ?? this.payments,
        goals: goals ?? this.goals,
        goalEntries: goalEntries ?? this.goalEntries,
        adjustments: adjustments ?? this.adjustments,
        banks: banks ?? this.banks,
        snapshots: snapshots ?? this.snapshots,
        subscriptions: subscriptions ?? this.subscriptions,
      );
}
