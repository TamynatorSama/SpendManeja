/// Finds subscriptions, bills and the paycheck in past transactions.
library;

import 'day.dart';
import 'engine.dart';
import 'format.dart';
import 'models.dart';

enum Cadence { weekly, monthly, yearly }

class Recurring {
  Recurring({
    required this.id,
    required this.name,
    required this.type,
    required this.cadence,
    required this.charges,
    required this.history,
    this.habit = false,
    bool ended = false,
    required Day today,
  }) {
    hint = _hint(this, today, ended);
  }

  /// The cleaned-up merchant name.
  final String id;
  final String name;

  /// Like `Rent` or `Subscription`.
  final String type;
  final Cadence cadence;

  /// Oldest first.
  final List<Txn> charges;

  /// Totals of the last 12 months, oldest first.
  final List<int> history;
  late final String? hint;

  /// Ask "Is this a subscription?"
  final bool habit;

  bool get isBill => type != 'Subscription';
  int get amount => charges.last.amount;
  Day get lastDay => charges.last.day;
  Day get nextDay => switch (cadence) {
        Cadence.weekly => lastDay + 7,
        Cadence.monthly => (lastDay.inMonth + 1).on(lastDay.day),
        Cadence.yearly => (lastDay.inMonth + 12).on(lastDay.day),
      };
  int get perMonth => switch (cadence) { Cadence.weekly => amount * 52 ~/ 12, Cadence.monthly => amount, Cadence.yearly => amount ~/ 12 };
  int get perYear => switch (cadence) { Cadence.weekly => amount * 52, Cadence.monthly => amount * 12, Cadence.yearly => amount };
}

/// A recurring stream from Plaid.
class PlaidStream {
  const PlaidStream({required this.name, required this.frequency, required this.status, required this.txnIds, this.lastDay, this.nextDay, this.amount = 0});
  final String name, frequency, status;
  final List<String> txnIds;
  final Day? lastDay, nextDay;
  final int amount;
}

typedef Detected = ({List<Recurring> subscriptions, List<Recurring> bills, Paycheck? paycheck});

/// Uses Plaid's streams when they're available, and looks for patterns itself otherwise.
Detected detect(BudgetData d, Day today, {({List<PlaidStream> outflow, List<PlaidStream> inflow})? plaid}) {
  final views = computeMoney(d, today).views;
  final deposit = {for (final a in d.accounts) if (a.isDeposit) a.id};
  // Paying a card or loan is a debt payment, planned under Debt.
  bool paysDebt(Txn t) => t.detailed == 'LOAN_PAYMENTS_CREDIT_CARD_PAYMENT' || t.primary == 'LOAN_PAYMENTS' && !deposit.contains(t.accountId);
  final out = [
    for (final v in views)
      if ((v.kind == TxnKind.spending && v.label == null || v.kind == TxnKind.planned) && !v.txn.pending && !paysDebt(v.txn)) v.txn,
  ];
  final income = [
    for (final v in views)
      if (v.kind == TxnKind.deposit && !v.fromOwnAccount && !v.txn.pending && !_isInterest('${v.txn.detailed} ${v.txn.name}')) v.txn,
  ];
  final found = plaid == null || plaid.outflow.isEmpty ? _findOut(out, today) : _fromPlaid(plaid.outflow, out, today);
  found.sort((a, b) => b.perYear.compareTo(a.perYear));
  return (
    subscriptions: [for (final r in found) if (!r.isBill) r],
    bills: [for (final r in found) if (r.isBill) r],
    paycheck: (plaid == null ? null : _plaidPaycheck(plaid.inflow, today)) ?? _findPaycheck(income, today),
  );
}

bool _isInterest(String text) => RegExp(r'interest|\bintr?st\b|dividend', caseSensitive: false).hasMatch(text);

/// `NETFLIX.COM 8842` and `Netflix.com` are the same merchant.
String merchantKey(Txn t) {
  final words = cleanName(t.title).split(' ').where((w) => !RegExp(r'\d').hasMatch(w) && !const {'com', 'inc', 'llc', 'www', 'the', 'co'}.contains(w));
  return words.take(3).join(' ');
}

Map<String, List<Txn>> _group(List<Txn> txns) {
  final groups = <String, List<Txn>>{};
  for (final t in txns) {
    final key = merchantKey(t);
    if (key.isNotEmpty) (groups[key] ??= []).add(t);
  }
  for (final g in groups.values) {
    g.sort((a, b) => a.day.compareTo(b.day));
  }
  return groups;
}

bool _within20(Iterable<Txn> t) {
  final amounts = t.map((x) => x.amount.abs()).toList()..sort();
  return amounts.last * 10 <= amounts.first * 12;
}

/// Sets of charges with amounts within 20% of each other, largest set first.
List<List<Txn>> _byAmount(List<Txn> charges) {
  final sorted = [...charges]..sort((a, b) => a.amount.abs().compareTo(b.amount.abs()));
  final sets = <List<Txn>>[];
  for (var i = 0; i < sorted.length; i++) {
    if (sets.isNotEmpty && sets.last.contains(sorted[i])) continue;
    final from = sorted[i].amount.abs();
    sets.add([for (final t in sorted.skip(i)) if (t.amount.abs() * 10 <= from * 12) t]..sort((a, b) => a.day.compareTo(b.day)));
  }
  return sets..sort((a, b) => b.length.compareTo(a.length));
}

int _monthsBetween(Day a, Day b) {
  final months = ((b.difference(a)) / 30.4).round();
  if (months < 1) return 0;
  return ((a.inMonth + months).on(a.day).difference(b)).abs() <= 4 ? months : 0;
}

/// Three or more charges a month apart. One skipped month in between is allowed.
bool _isMonthly(List<Txn> t) {
  if (t.length < 3 || !_within20(t)) return false;
  var run = 1, best = 1;
  for (var i = 1; i < t.length; i++) {
    final gap = _monthsBetween(t[i - 1].day, t[i].day);
    if (gap == 0 || gap > 2) return false;
    run = gap == 1 ? run + 1 : 1;
    if (run > best) best = run;
  }
  return best >= 3;
}

bool _isEvery(List<Txn> t, int days, int slack, int atLeast) {
  if (t.length < atLeast) return false;
  for (var i = 1; i < t.length; i++) {
    if ((t[i].day.difference(t[i - 1].day) - days).abs() > slack) return false;
  }
  return true;
}

List<Recurring> _findOut(List<Txn> out, Day today) {
  final found = <Recurring>[];
  _group(out).forEach((id, all) {
    for (final charges in _byAmount(all)) {
      // Older charges at a very different rhythm shouldn't hide a current pattern.
      final recent = charges.where((t) => today.difference(t.day) <= 400).toList();
      if (_isMonthly(recent)) {
        if (today.difference(recent.last.day) <= 75) found.add(_recurring(id, Cadence.monthly, recent, today));
        return;
      }
    }
    final lately = all.where((t) => today.difference(t.day) <= 60).toList();
    if (_isEvery(lately, 7, 1, 4) && today.difference(lately.last.day) <= 21) {
      found.add(_recurring(id, Cadence.weekly, lately, today));
      return;
    }
    // A shop I visit often can have two purchases a year apart by chance.
    if (all.length <= 3 && _isEvery(all, 365, 10, 2) && _within20(all) && today.difference(all.last.day) <= 400) {
      found.add(_recurring(id, Cadence.yearly, all, today));
    }
  });
  return found;
}

final _bundles = RegExp(r'\b(apple|google|paypal|amazon)\b');

Recurring _recurring(String id, Cadence cadence, List<Txn> charges, Day today, {bool early = false, bool ended = false}) {
  final last = charges.last;
  final habit = early || cadence == Cadence.weekly || !_within20(charges.length > 3 ? charges.skip(charges.length - 3) : charges);
  return Recurring(
    id: id,
    name: last.title == last.title.toUpperCase() ? _titleCase(id) : last.title,
    type: _typeOf(last),
    cadence: cadence,
    charges: charges,
    history: [
      for (var i = 11; i >= 0; i--) charges.where((t) => t.day.inMonth == today.inMonth - i).fold(0, (s, t) => s + t.amount),
    ],
    habit: habit,
    ended: ended,
    today: today,
  );
}

String? _hint(Recurring r, Day today, bool ended) {
  if (r.cadence != Cadence.weekly && (ended || r.nextDay + 4 < today)) return 'No charge in ${monthName(r.nextDay.month)}. Did you cancel it?';
  for (var i = r.charges.length - 1; i > 0; i--) {
    final now = r.charges[i], before = r.charges[i - 1];
    if (now.amount == before.amount) continue;
    if (now.amount > before.amount && !r.habit) return 'It went up from ${formatMoney(before.amount)} in ${monthName(now.day.month)}.';
    break;
  }
  final bundle = _bundles.firstMatch(r.id)?[1];
  if (bundle != null) {
    final name = bundle == 'paypal' ? 'PayPal' : bundle[0].toUpperCase() + bundle.substring(1);
    return '$name can put several subscriptions in one charge.';
  }
  return r.habit ? 'This could just be a habit.' : null;
}

String _titleCase(String s) => s.split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');

String _typeOf(Txn t) {
  if (t.detailed.contains('INSURANCE')) return 'Insurance';
  if (t.detailed.endsWith('TELEPHONE')) return 'Phone';
  if (t.detailed.endsWith('_RENT')) return 'Rent';
  if (t.primary == 'RENT_AND_UTILITIES') return 'Utilities';
  if (t.primary == 'LOAN_PAYMENTS') return 'Other';
  return 'Subscription';
}

List<Recurring> _fromPlaid(List<PlaidStream> streams, List<Txn> out, Day today) {
  final byId = {for (final t in out) t.id: t};
  final found = <Recurring>[];
  for (final s in streams) {
    final cadence = switch (s.frequency) { 'WEEKLY' => Cadence.weekly, 'MONTHLY' => Cadence.monthly, 'ANNUALLY' => Cadence.yearly, _ => null };
    // Transfers and debt payments aren't in [out], so their streams drop out here.
    final charges = [for (final id in s.txnIds) ?byId[id]]..sort((a, b) => a.day.compareTo(b.day));
    if (cadence == null || charges.isEmpty || today.difference(charges.last.day) > (cadence == Cadence.yearly ? 400 : 75)) continue;
    found.add(_recurring(merchantKey(charges.last), cadence, charges, today, early: s.status == 'EARLY_DETECTION', ended: s.status == 'TOMBSTONED'));
  }
  return found;
}

Paycheck? _plaidPaycheck(List<PlaidStream> inflow, Day today) {
  Paycheck? best;
  for (final s in inflow) {
    final days = switch (s.frequency) { 'WEEKLY' => 7, 'BIWEEKLY' => 14, 'SEMI_MONTHLY' => 15, 'MONTHLY' => 30, _ => 0 };
    if (days == 0 || s.status == 'TOMBSTONED' || s.lastDay == null || _isInterest(s.name)) continue;
    best = _larger(best, _paycheck(s.name, s.amount, s.lastDay!, days, today, next: s.nextDay));
  }
  return best;
}

Paycheck? _findPaycheck(List<Txn> income, Day today) {
  Paycheck? best;
  _group(income).forEach((id, all) {
    final recent = all.where((t) => today.difference(t.day) <= 190).toList();
    if (recent.length < 3 || today.difference(recent.last.day) > 45) return;
    final days = _payRhythm(recent);
    if (days == 0) return;
    final last = recent.last;
    best = _larger(best, _paycheck(last.title == last.title.toUpperCase() ? _titleCase(id) : last.title, -last.amount, last.day, days, today));
  });
  return best;
}

int _payRhythm(List<Txn> t) {
  if (_isEvery(t, 7, 2, 3)) return 7;
  if (_isEvery(t, 14, 2, 3)) {
    // Every two weeks keeps its weekday. Twice a month doesn't.
    final gaps = [for (var i = 1; i < t.length; i++) t[i].day.difference(t[i - 1].day)];
    if (gaps.where((g) => g == 14).length * 2 >= gaps.length) return 14;
  }
  if (_isEvery(t, 15, 3, 3)) return 15;
  for (var i = 1; i < t.length; i++) {
    if (_monthsBetween(t[i - 1].day, t[i].day) != 1) return 0;
  }
  return 30;
}

Paycheck _paycheck(String name, int amount, Day last, int days, Day today, {Day? next}) {
  final from = Paycheck(name: name, amount: amount, next: last, everyDays: days);
  return Paycheck(name: name, amount: amount, next: next != null && next > today ? next : from.after(today), everyDays: days);
}

Paycheck _larger(Paycheck? a, Paycheck b) => a == null || b.amount * b.perYear > a.amount * a.perYear ? b : a;

/// `Every 2 weeks`
String payRhythm(int everyDays) => switch (everyDays) { 7 => 'Every week', 14 => 'Every 2 weeks', 15 => 'Twice a month', 30 => 'Every month', _ => 'Every $everyDays days' };

/// Whether an expense I already have is this recurring charge.
bool cleanMatches(Expense e, Recurring r) {
  final name = cleanName(e.name), statement = cleanName(e.statementName).replaceAll(' ', '');
  final text = cleanName('${r.charges.last.name} ${r.charges.last.merchant ?? ''}');
  if (statement.isNotEmpty) return text.replaceAll(' ', '').contains(statement);
  return name.length >= 3 && ' $text '.contains(' $name ');
}
