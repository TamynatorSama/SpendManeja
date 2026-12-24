/// The money rules: everything the app shows is worked out here, from events.
library;

import 'dart:math';

import 'day.dart';
import 'models.dart';

enum TxnKind {
  /// Counted spending.
  spending,

  /// Paid a planned item. Only the part above the plan counts as spending.
  planned,
  refund,
  deposit,

  /// A card or loan payment from a budget account.
  debtPayment,
  movedToSavings,

  /// Passing on money that wasn't mine.
  passedOn,

  /// Between my own accounts, or a card's own record of a payment.
  transfer,

  /// I said it doesn't count.
  excluded,
}

/// What the rules decided about one transaction.
class TxnView {
  TxnView(this.txn, this.kind, this.category, {required this.history});
  final Txn txn;
  TxnKind kind;
  Category category;

  /// Before the start date: shown in charts, but never changes the pool.
  final bool history;

  /// How much counts as spending.
  int spending = 0;

  /// How much the pool moves.
  int pool = 0;
  String? label;
  Occurrence? occurrence;
  DepositDecision? decision;
  bool fromOwnAccount = false;

  /// The card or loan a payment went to.
  String? debtId;

  bool get undecided => kind == TxnKind.deposit && decision == null && !history;
}

/// One due date of a planned item.
class Occurrence {
  Occurrence({
    required this.itemId,
    required this.kind,
    required this.name,
    required this.type,
    required this.due,
    required this.cycle,
    required this.planned,
  });
  final String itemId, name, type;
  final ItemKind kind;
  final Day due;
  final Month cycle;
  final int planned;

  int covered = 0;
  bool settled = false, skipped = false, byHand = false, assumedPaid = false;
  Txn? txn;
  ItemPayment? payment;
  Day? paidOn;
  int paidAmount = 0;
  int _cardPayments = 0, _handCredit = 0;

  bool get open => !settled && !assumedPaid;
  int get remaining => open ? max(0, planned - covered) : 0;
  String get key => '$itemId@$cycle';
}

class Hold {
  Hold(this.decision, this.txn, this.amount) : left = amount;
  final DepositDecision decision;
  final Txn txn;
  final int amount;

  /// Not yet matched to money going out.
  int left;

  bool get sentByHand => decision.sentOn != null;
  bool get done => sentByHand || left == 0;
  String get name => decision.heldFor.isEmpty ? 'someone' : decision.heldFor;
}

class Money {
  Money._();

  late final Day today, end, weekEnd;
  int pool = 0;
  final views = <TxnView>[];
  final occurrences = <Occurrence>[];
  final holds = <Hold>[];

  /// Unpaid and due by the end date, in date order.
  late final List<Occurrence> commitments;

  /// New charges owed on each card since the start date.
  final owedOnCards = <String, int>{};
  final goalSaved = <String, int>{};
  final ownDebtBalance = <String, int>{};

  int spendingToday = 0;
  int undecided = 0;
  int _markedNotSeen = 0, _pendingIn = 0;
  int _startingNotMine = 0;
  late final Map<String, TxnView> _byId;

  TxnView? view(String txnId) => _byId[txnId];

  int get committed => commitments.fold(0, (s, o) => s + o.remaining);
  int get spendable => pool - committed;
  int get daysLeft => end.difference(today) + 1;
  int get weekDays => weekEnd.difference(today) + 1;
  bool get isShort => spendable < 0;
  int get short => max(0, -spendable);

  /// What today allows. Fixed for the whole day, because today's spending is added back.
  int get share => isShort ? 0 : _wholeDollars(spendable + spendingToday, daysLeft);

  /// What's left of it. Negative when I'm over.
  int get todayLeft => isShort ? 0 : share - spendingToday;
  int get weekLeft => isShort ? 0 : _wholeDollars(spendable * weekDays, daysLeft);
  int get periodLeft => max(0, spendable);

  int get held => holds.where((h) => !h.done).fold(0, (s, h) => s + h.left);
  int get inGoals => goalSaved.values.fold(0, (s, v) => s + v);

  /// What my budget accounts should hold if every number is right.
  int get expectedBalance =>
      pool +
      held +
      inGoals +
      owedOnCards.values.fold<int>(0, (s, v) => s + v) +
      undecided +
      _startingNotMine +
      _markedNotSeen -
      _pendingIn;

  /// What my budget accounts hold, less what they should hold. Zero before setup.
  late final int difference;

  Iterable<TxnView> get undecidedDeposits => views.where((v) => v.undecided);
}

int _wholeDollars(int cents, int days) => (cents / (days * 100)).floor() * 100;

Day periodEnd(Settings s, Day today) {
  final pay = s.paycheck;
  if (s.planUntil == PlanUntil.nextPayday && pay != null) return pay.after(today) - 1;
  return today.inMonth.last;
}

const _spendingGroups = {
  'FOOD_AND_DRINK',
  'GENERAL_MERCHANDISE',
  'GENERAL_SERVICES',
  'ENTERTAINMENT',
  'HOME_IMPROVEMENT',
  'MEDICAL',
  'PERSONAL_CARE',
  'RENT_AND_UTILITIES',
  'TRANSPORTATION',
  'TRAVEL',
  'BANK_FEES',
  'GOVERNMENT_AND_NON_PROFIT',
};

Category categoryOf(Txn t) {
  if (t.detailed == 'FOOD_AND_DRINK_GROCERIES') return Category.groceries;
  return switch (t.primary) {
    'FOOD_AND_DRINK' => Category.eatingOut,
    'TRANSPORTATION' => Category.transport,
    _ => Category.other,
  };
}

/// Lower case words separated by single spaces.
String cleanName(String s) => s.toLowerCase().replaceAll(RegExp(r"['’]"), '').replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();

final _person = RegExp(r'\b(zelle|venmo|cash ?app|apple cash|paypal)\b');
final _payment = RegExp(r'\b(payment|autopay|epay|pymt|pmt)\b');

/// Wages, in either version of Plaid's categories.
bool _isPay(Txn t) => t.detailed == 'INCOME_WAGES' || t.detailed == 'INCOME_SALARY';

bool _isPersonPayment(Txn t) {
  if (t.detailed == 'TRANSFER_OUT_TRANSFER_OUT_FROM_APPS') return true;
  final text = cleanName('${t.name} ${t.merchant ?? ''}');
  if (text.contains('zelle')) return true;
  return _person.hasMatch(text) && (t.primary == 'TRANSFER_OUT' || t.primary.isEmpty);
}

bool _isCash(Txn t) =>
    t.detailed == 'TRANSFER_OUT_WITHDRAWAL' || (t.primary != 'BANK_FEES' && RegExp(r'\batm\b').hasMatch(cleanName(t.name)));

/// Within 15% or $5, whichever is more.
bool _closeAmount(int actual, int planned) => (actual - planned).abs() * 100 <= max(planned * 15, 500 * 100);

class _Named {
  _Named(String name, String statement)
      : name = cleanName(name),
        statement = cleanName(statement).replaceAll(' ', '');
  final String name, statement;

  bool matches(String text, String merchant) {
    if (statement.isNotEmpty && text.replaceAll(' ', '').contains(statement)) return true;
    if (name.length < 3) return false;
    return ' $text '.contains(' $name ') || (merchant.length >= 3 && ' $name '.contains(' $merchant '));
  }
}

/// Everything I owe: linked cards and loans, plus debts I added.
int totalOwed(BudgetData d, Money m) =>
    d.accounts.where((a) => !a.isDeposit).fold(0, (s, a) => s + max(0, a.balance)) + m.ownDebtBalance.values.fold(0, (s, v) => s + v);

Money computeMoney(BudgetData d, Day today) => _Engine(d, today).run();

class _Engine {
  _Engine(this.d, this.today);
  final BudgetData d;
  final Day today;
  final m = Money._();

  late final accounts = {for (final a in d.accounts) a.id: a};
  late final startedAt = d.settings.startedAt;
  late final Day? start = startedAt == null ? null : Day.of(startedAt!);

  bool _afterStart(DateTime at) => startedAt != null && !at.isBefore(startedAt!);

  bool _isHistory(Txn t) =>
      start == null || t.day < start! || d.settings.baseline.contains(t.id) || d.settings.baseline.contains(t.pendingId);

  Money run() {
    m.today = today;
    m.end = periodEnd(d.settings, today);
    m.weekEnd = minDay(today.weekEnd, m.end);
    m._startingNotMine = d.settings.startingNotMine;

    // 1. A posted transaction replaces its pending one.
    final replaced = {for (final t in d.txns) ?t.pendingId};
    final txns = [
      for (final t in d.txns)
        if (!replaced.contains(t.id) && accounts.containsKey(t.accountId)) t,
    ]..sort((a, b) {
        final byDay = a.day.compareTo(b.day);
        if (byDay != 0) return byDay;
        // On the same day, card activity comes before the payment that covers it.
        final byKind = _rank(a).compareTo(_rank(b));
        return byKind != 0 ? byKind : a.id.compareTo(b.id);
      });

    final overrides = {for (final o in d.overrides) o.txnId: o};
    final decisions = {for (final x in d.decisions) x.txnId: x};
    TxnOverride? overrideOf(Txn t) => overrides[t.id] ?? overrides[t.pendingId];
    DepositDecision? decisionOf(Txn t) => decisions[t.id] ?? decisions[t.pendingId];

    final pairs = _pairTransfers(txns, overrideOf);
    final debtFor = _findDebtPayments(txns, pairs, overrideOf);
    _buildOccurrences(txns, {
      for (final t in txns)
        if (overrideOf(t)?.counts == null) ...{t.id, ?t.pendingId},
    });
    final matched = _matchPlanned(txns, pairs, debtFor, overrideOf);

    if (startedAt != null) m.pool += d.settings.startingMine;

    for (final t in txns) {
      final account = accounts[t.accountId]!;
      final override = overrideOf(t);
      final v = TxnView(t, TxnKind.transfer, override?.category ?? categoryOf(t), history: _isHistory(t));
      _sort(v, account, override, pairs[t], debtFor[t], matched[t], decisionOf(t));
      if (!v.history) {
        m.pool += v.pool;
        if (t.pending && t.amount < 0 && account.isBudget && (v.kind == TxnKind.deposit || v.kind == TxnKind.refund)) {
          m._pendingIn += -t.amount;
        }
        if (v.undecided) m.undecided += -t.amount;
      }
      m.views.add(v);
    }
    m._byId = {
      for (final v in m.views) ...{v.txn.id: v, if (v.txn.pendingId != null) v.txn.pendingId!: v},
    };
    // On the day of setup, what I'd already bought is inside the starting amount.
    m.spendingToday = m.views.where((v) => v.txn.day == today && !v.history).fold(0, (s, v) => s + max(0, v.spending));

    _payByHand();
    _goalsAndAdjustments();
    _ownDebtBalances();

    for (final h in m.holds) {
      if (h.sentByHand) m._markedNotSeen += h.left;
    }
    // A card payment that met the planned amount settles the cycle once its due date has passed.
    for (final o in m.occurrences) {
      if (o.kind == ItemKind.linkedDebt && o.open && o.due < today && o._cardPayments >= o.planned) o.settled = true;
    }
    final actual = d.accounts.where((a) => a.isBudget).fold(0, (s, a) => s + (a.available ?? a.balance));
    m.difference = startedAt == null ? 0 : actual - m.expectedBalance;
    m.commitments = m.occurrences.where((o) => o.due <= m.end && o.remaining > 0).toList()
      ..sort((a, b) {
        final byDay = a.due.compareTo(b.due);
        return byDay != 0 ? byDay : a.name.compareTo(b.name);
      });
    return m;
  }

  int _rank(Txn t) => accounts[t.accountId]!.kind == AccountKind.card ? 0 : (t.amount < 0 ? 1 : 2);

  /// 2. Same amount out of one of my accounts and into another within 5 days.
  Map<Txn, Txn> _pairTransfers(List<Txn> txns, TxnOverride? Function(Txn) overrideOf) {
    final incoming = <int, List<Txn>>{};
    for (final t in txns) {
      if (t.amount < 0 && accounts[t.accountId]!.isDeposit && !_spendingGroups.contains(t.primary) && !_isPay(t)) {
        (incoming[-t.amount] ??= []).add(t);
      }
    }
    final pairs = <Txn, Txn>{};
    for (final t in txns) {
      if (t.amount <= 0 || !accounts[t.accountId]!.isDeposit) continue;
      if (_spendingGroups.contains(t.primary) || overrideOf(t)?.counts != null) continue;
      Txn? best;
      for (final c in incoming[t.amount] ?? const <Txn>[]) {
        final gap = c.day.difference(t.day).abs();
        if (c.accountId == t.accountId || pairs.containsKey(c) || gap > 5) continue;
        if (best == null || gap < best.day.difference(t.day).abs()) best = c;
      }
      if (best != null) {
        pairs[t] = best;
        pairs[best] = t;
      }
    }
    return pairs;
  }

  bool _isCardPaymentRecord(Txn t) =>
      t.primary == 'LOAN_PAYMENTS' || t.primary == 'LOAN_DISBURSEMENTS' || t.primary == 'TRANSFER_IN' || (_payment.hasMatch(cleanName(t.name)) && !_spendingGroups.contains(t.primary));

  /// Which linked card or loan each payment from checking went to.
  Map<Txn, Account> _findDebtPayments(List<Txn> txns, Map<Txn, Txn> pairs, TxnOverride? Function(Txn) overrideOf) {
    final debts = d.accounts.where((a) => !a.isDeposit).toList();
    if (debts.isEmpty) return {};
    final records = <int, List<Txn>>{};
    for (final t in txns) {
      final kind = accounts[t.accountId]!.kind;
      if (t.amount < 0 && (kind == AccountKind.loan || (kind == AccountKind.card && _isCardPaymentRecord(t)))) {
        (records[-t.amount] ??= []).add(t);
      }
    }
    final used = <Txn>{};
    final found = <Txn, Account>{};
    for (final t in txns) {
      if (t.amount <= 0 || !accounts[t.accountId]!.isBudget || pairs.containsKey(t) || overrideOf(t)?.counts != null) continue;
      if (_spendingGroups.contains(t.primary) || _isPersonPayment(t) || _isCash(t)) continue;
      final text = cleanName('${t.name} ${t.merchant ?? ''}');
      final named = _debtNamed(debts, text);
      Txn? best;
      for (final r in records[t.amount] ?? const <Txn>[]) {
        final gap = r.day.difference(t.day).abs();
        if (gap > 5 || used.contains(r)) continue;
        if (named != null && named.id != r.accountId) continue;
        if (best == null || gap < best.day.difference(t.day).abs()) best = r;
      }
      if (best != null) {
        used.add(best);
        found[t] = accounts[best.accountId]!;
      } else if (named != null && (t.primary == 'LOAN_PAYMENTS' || _payment.hasMatch(text))) {
        // The other side may not have arrived yet, so go by the name.
        found[t] = named;
      }
    }
    return found;
  }

  Account? _debtNamed(List<Account> debts, String text) {
    final joined = text.replaceAll(' ', '');
    Account? byBank;
    for (final a in debts) {
      if (a.mask.isNotEmpty && ' $text '.contains(' ${a.mask} ')) return a;
      final first = cleanName(a.name).split(' ').first;
      final bank = cleanName(a.bankName).replaceAll(' ', '');
      if ((first.length > 3 && ' $text '.contains(' $first ')) || (bank.isNotEmpty && joined.contains(bank))) byBank ??= a;
    }
    return byBank;
  }

  /// [matchable] are the transactions that can pay an item. If the bank removed one, or I said
  /// whether it counts, the item it paid is open again.
  void _buildOccurrences(List<Txn> txns, Set<String> matchable) {
    final stored = {
      for (final p in d.payments)
        if (p.txnId == null || matchable.contains(p.txnId)) p.key: p,
    };
    final lastMonth = maxDay(m.end, today).inMonth + 1;
    final firstDay = minDay(today, start ?? today);
    final firstMonth = (txns.isEmpty ? firstDay : minDay(txns.first.day, firstDay)).inMonth;

    void add(Occurrence o, {Day? from}) {
      final p = stored[o.key];
      if (p != null) {
        o
          ..payment = p
          ..skipped = p.skipped
          ..byHand = !p.skipped && p.txnId == null
          ..settled = true;
      } else if (start == null || (from != null && o.due < from) || o.due < start!) {
        o.assumedPaid = true;
      }
      m.occurrences.add(o);
    }

    void monthly(String id, ItemKind kind, String name, String type, int dueDay, int amount, {required Day from, bool past = true}) {
      final first = past ? firstMonth : from.inMonth;
      for (var c = first; c <= lastMonth; c += 1) {
        final due = c.on(dueDay);
        if (!past && due < from) continue;
        // Keep the planned amount from when it was settled.
        final planned = stored['$id@$c']?.planned ?? amount;
        if (planned <= 0) continue;
        add(Occurrence(itemId: id, kind: kind, name: name, type: type, due: due, cycle: c, planned: planned), from: from);
      }
    }

    for (final e in d.expenses) {
      monthly(e.id, ItemKind.expense, e.name, e.type, e.dueDay, e.amount, from: e.from);
    }
    for (final o in d.oneTimes) {
      final c = o.day.inMonth;
      add(Occurrence(itemId: o.id, kind: ItemKind.oneTime, name: o.name, type: o.type, due: o.day, cycle: c, planned: stored['${o.id}@$c']?.planned ?? o.amount));
    }
    final liabilities = {for (final l in d.liabilities) l.accountId: l};
    final plans = {for (final p in d.debtPlans) p.accountId: p};
    for (final a in d.accounts.where((a) => !a.isDeposit)) {
      final l = liabilities[a.id], p = plans[a.id];
      final amount = p?.payment ?? l?.minPayment, due = p?.dueDay ?? l?.nextDue?.day;
      if (amount == null || due == null) continue;
      // The bank's next due date tells which cycles are still ahead at the start.
      var from = start ?? today;
      if (p?.dueDay == null && l?.nextDue != null && l!.nextDue! > from && l.nextDue!.difference(from) > 31) from = l.nextDue!;
      monthly(a.id, ItemKind.linkedDebt, a.name, a.kind == AccountKind.card ? 'Card' : 'Loan', due, amount, from: from, past: a.kind == AccountKind.loan);
    }
    for (final o in d.ownDebts) {
      if (o.payment == null || o.payment! <= 0) continue;
      var left = o.total;
      for (var c = o.from.inMonth; c <= lastMonth; c += 1) {
        final due = c.on(o.dueDay ?? 31);
        if (due < o.from) continue;
        final p = stored['${o.id}@$c'];
        final planned = p?.planned ?? min(o.payment!, left);
        if (planned <= 0) break;
        if (p == null || !p.skipped) left -= planned;
        add(Occurrence(itemId: o.id, kind: ItemKind.ownDebt, name: o.name, type: o.type, due: due, cycle: c, planned: planned), from: o.from);
      }
    }
    // Settled items that were removed since. Their transactions stay matched.
    final known = {for (final o in m.occurrences) o.key};
    for (final p in stored.values) {
      if (known.contains(p.key)) continue;
      add(Occurrence(itemId: p.itemId, kind: ItemKind.expense, name: '', type: 'Other', due: Day.of(p.at), cycle: p.cycle, planned: p.planned));
    }
  }

  Map<Txn, Occurrence> _matchPlanned(
    List<Txn> txns,
    Map<Txn, Txn> pairs,
    Map<Txn, Account> debtFor,
    TxnOverride? Function(Txn) overrideOf,
  ) {
    final result = <Txn, Occurrence>{};
    void link(Txn t, Occurrence o) {
      result[t] = o;
      o
        ..txn = t
        ..settled = true
        ..assumedPaid = false
        ..paidOn = t.day
        ..paidAmount = t.amount;
    }

    final byTxn = <String, Occurrence>{
      for (final o in m.occurrences)
        if (o.payment?.txnId != null) o.payment!.txnId!: o,
    };
    for (final t in txns) {
      if (overrideOf(t)?.counts != null) continue;
      final o = byTxn[t.id] ?? byTxn[t.pendingId];
      if (o != null) link(t, o);
    }

    final names = <String, _Named>{
      for (final e in d.expenses) e.id: _Named(e.name, e.statementName),
      for (final o in d.oneTimes) o.id: _Named(o.name, o.statementName),
      for (final o in d.ownDebts) o.id: _Named(o.name, o.statementName),
    };
    final open = <String, List<Occurrence>>{};
    for (final o in m.occurrences) {
      if (names.containsKey(o.itemId) && !o.skipped && o.payment?.txnId == null) (open[o.itemId] ??= []).add(o);
    }
    for (final t in txns) {
      if (result.containsKey(t) || pairs.containsKey(t) || debtFor.containsKey(t) || t.amount <= 0) continue;
      final account = accounts[t.accountId]!;
      if (!(account.isBudget || account.kind == AccountKind.card) || overrideOf(t)?.counts != null) continue;
      final text = cleanName('${t.name} ${t.merchant ?? ''}');
      final merchant = cleanName(t.merchant ?? '');
      final history = _isHistory(t);
      Occurrence? best;
      var bestGap = 6;
      for (final e in open.entries) {
        if (!names[e.key]!.matches(text, merchant)) continue;
        for (final o in e.value) {
          if (o.txn != null || (history && o.kind != ItemKind.expense) || !_closeAmount(t.amount, o.planned)) continue;
          var gap = o.due.difference(t.day).abs();
          if (o.byHand) gap = min(gap, Day.of(o.payment!.at).difference(t.day).abs());
          if (gap < bestGap) {
            best = o;
            bestGap = gap;
          }
        }
      }
      if (best != null) link(t, best);
    }
    return result;
  }

  void _sort(TxnView v, Account account, TxnOverride? override, Txn? pair, Account? debt, Occurrence? item, DepositDecision? decision) {
    final t = v.txn;
    final isCard = account.kind == AccountKind.card;
    if (!account.isBudget && !isCard) {
      // Loan accounts' own records, and accounts outside the budget.
      v.label = pair != null && t.amount < 0 && accounts[pair.accountId]!.isBudget ? 'Moved to savings' : null;
      return;
    }
    void owe(int amount) {
      if (isCard && !v.history) m.owedOnCards[account.id] = (m.owedOnCards[account.id] ?? 0) + amount;
    }

    void spend(int amount) {
      v
        ..kind = TxnKind.spending
        ..spending = amount
        ..pool = -t.amount;
      owe(t.amount);
    }

    if (override?.counts == false) {
      v.kind = TxnKind.excluded;
      return;
    }
    if (override?.counts == true && t.amount > 0) return spend(t.amount);

    if (pair != null) {
      final other = accounts[pair.accountId]!;
      if (other.isBudget) return;
      if (t.amount > 0) {
        v
          ..kind = TxnKind.movedToSavings
          ..label = 'Moved to savings'
          ..pool = -t.amount;
        return;
      }
      v.fromOwnAccount = true;
      return _deposit(v, decision);
    }

    if (t.amount < 0) {
      if (isCard) {
        if (_isCardPaymentRecord(t)) return;
        v
          ..kind = TxnKind.refund
          ..spending = t.amount
          ..pool = -t.amount;
        return owe(t.amount);
      }
      if (_spendingGroups.contains(t.primary) && decision == null) {
        v
          ..kind = TxnKind.refund
          ..spending = t.amount
          ..pool = -t.amount;
        return;
      }
      return _deposit(v, decision);
    }

    if (debt != null) return _payDebt(v, debt);

    if (item != null) {
      final extra = max(0, t.amount - item.planned);
      v
        ..kind = TxnKind.planned
        ..occurrence = item
        ..spending = extra
        ..pool = -t.amount;
      return owe(t.amount);
    }

    if (!isCard && _isCash(t)) v.label = 'Cash';
    if (!isCard && _isPersonPayment(t)) {
      v.label = 'Sent to someone';
      final passedOn = v.history ? 0 : _matchHeld(t);
      if (passedOn == t.amount) {
        v.kind = TxnKind.passedOn;
        v.label = 'Passed on';
        return;
      }
      v
        ..kind = TxnKind.spending
        ..spending = t.amount - passedOn
        ..pool = -(t.amount - passedOn);
      return;
    }
    spend(t.amount);
  }

  /// 8. Money coming in waits until I say how much is mine.
  void _deposit(TxnView v, DepositDecision? decision) {
    final amount = -v.txn.amount;
    v
      ..kind = TxnKind.deposit
      ..decision = decision;
    if (decision == null || v.history) return;
    final mine = decision.mine.clamp(0, amount);
    v.pool = mine;
    if (mine < amount) m.holds.add(Hold(decision, v.txn, amount - mine));
  }

  /// 7. Money to a person goes against what I hold for someone first.
  int _matchHeld(Txn t) {
    final text = ' ${cleanName('${t.name} ${t.merchant ?? ''}')} ';
    bool named(Hold h) {
      final n = cleanName(h.decision.heldFor).split(' ').first;
      return n.length > 1 && text.contains(' $n ');
    }

    final candidates = [
      for (final h in m.holds)
        if (h.left > 0 &&
            (!h.sentByHand ||
                (h.decision.sentOn!.difference(t.day).abs() <= 5 && (named(h) || _closeAmount(t.amount, h.left)))))
          h,
    ];
    candidates.sort((a, b) => (named(a) ? 0 : 1) - (named(b) ? 0 : 1));
    var left = t.amount;
    for (final h in candidates) {
      final part = min(left, h.left);
      h.left -= part;
      left -= part;
      if (left == 0) break;
    }
    return t.amount - left;
  }

  /// 4 and 5. Paying a card covers new charges first; anything beyond pays the old balance.
  void _payDebt(TxnView v, Account debt) {
    final t = v.txn;
    v
      ..kind = TxnKind.debtPayment
      ..debtId = debt.id
      ..label = 'Payment to ${debt.name}';
    if (v.history) return;
    final isCard = debt.kind == AccountKind.card;
    final owed = isCard ? max(0, m.owedOnCards[debt.id] ?? 0) : 0;
    final covers = min(owed, t.amount);
    if (covers > 0) m.owedOnCards[debt.id] = m.owedOnCards[debt.id]! - covers;
    var beyond = t.amount - covers;

    final cycles = m.occurrences.where((o) => o.itemId == debt.id && !o.skipped).toList();
    // Already taken out of the pool when I marked it paid.
    for (final o in cycles.where((o) => o.byHand)) {
      final near = min(o.due.difference(t.day).abs(), Day.of(o.payment!.at).difference(t.day).abs());
      if (near > 10 || !_afterStart(o.payment!.at)) continue;
      if (o.txn == null) o._handCredit = o.planned;
      final credit = min(beyond, o._handCredit);
      o
        .._handCredit -= credit
        ..txn = t
        ..paidOn = t.day;
      beyond -= credit;
      m._markedNotSeen -= credit;
      v.occurrence = o;
    }
    v.pool = -beyond;
    for (final o in cycles.where((o) => o.open && o.due.difference(t.day).abs() <= 31)) {
      o._cardPayments += t.amount;
      o
        ..covered += beyond
        ..txn = t
        ..paidOn = t.day
        ..paidAmount += t.amount;
      v.occurrence = o;
      if (o.covered >= o.planned || (!isCard && _closeAmount(o.covered, o.planned))) o.settled = true;
      break;
    }
  }

  void _payByHand() {
    for (final o in m.occurrences.where((o) => o.byHand)) {
      final at = o.payment!.at;
      if (o.kind != ItemKind.linkedDebt && o.txn != null) continue;
      o
        ..paidOn ??= Day.of(at)
        ..paidAmount = o.planned;
      if (!_afterStart(at)) continue;
      m.pool -= o.planned;
      m._markedNotSeen += o.planned;
    }
  }

  void _goalsAndAdjustments() {
    for (final g in d.goals) {
      m.goalSaved[g.id] = 0;
    }
    for (final e in d.goalEntries) {
      if (m.goalSaved.containsKey(e.goalId)) m.goalSaved[e.goalId] = m.goalSaved[e.goalId]! + e.amount;
      if (_afterStart(e.at)) m.pool -= e.amount;
    }
    for (final a in d.adjustments) {
      if (_afterStart(a.at)) m.pool += a.amount;
    }
  }

  void _ownDebtBalances() {
    for (final o in d.ownDebts) {
      final paid = m.occurrences.where((x) => x.itemId == o.id && x.settled && !x.skipped).fold(0, (s, x) => s + x.paidAmount);
      m.ownDebtBalance[o.id] = max(0, o.total - paid);
    }
  }
}
