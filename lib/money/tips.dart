/// Savings suggestion and tips. Estimates only, all worked out here.
library;

import 'dart:math';

import 'charts.dart';
import 'day.dart';
import 'detect.dart';
import 'engine.dart';
import 'format.dart';
import 'models.dart';

/// What's left of a paycheck after its share of the bills, everyday spending and a $100 cushion.
int suggestedSaving({required int mine, required int monthlyExpenses, required int monthlyDebt, required double paychecksPerYear, required int dailySpending, required int days}) {
  final left = mine - (monthlyExpenses + monthlyDebt) * 12 / paychecksPerYear - dailySpending * days - 10000;
  return floorDollars(max(0, left.floor()));
}

int averageDailySpending(BudgetData d, Money m) {
  final first = d.txns.fold(m.today, (Day f, t) => minDay(f, t.day));
  // With less than 90 days of history, use what there is.
  final days = min(90, max(1, m.today.difference(first)));
  return spentBetween(m, m.today - days, m.today - 1).values.fold(0, (int s, v) => s + v) ~/ days;
}

/// What I could save of a deposit whose [mine] part is mine. Null without a known paycheck.
/// Never more than I have to spend, because saving that would leave me short.
int? savingFrom(BudgetData d, Money m, int mine) {
  final pay = d.settings.paycheck;
  if (pay == null || mine <= 0) return null;
  final own = d.ownDebts.where((o) => (m.ownDebtBalance[o.id] ?? o.total) > 0).fold(0, (int s, o) => s + (o.payment ?? 0));
  final plans = {for (final p in d.debtPlans) p.accountId: p.payment};
  final minimums = {for (final l in d.liabilities) l.accountId: l.minPayment};
  final linked = d.accounts.where((a) => !a.isDeposit && a.balance > 0).fold(0, (int s, a) => s + (plans[a.id] ?? minimums[a.id] ?? 0));
  final x = suggestedSaving(
    mine: mine,
    monthlyExpenses: d.expenses.fold(0, (int s, e) => s + e.amount),
    monthlyDebt: own + linked,
    paychecksPerYear: pay.perYear,
    dailySpending: averageDailySpending(d, m),
    days: pay.after(m.today).difference(m.today),
  );
  return min(x, floorDollars(max(0, m.spendable)));
}

/// The newest deposit I've decided on since the last payday, for Plan.
({TxnView deposit, int amount})? currentSaving(BudgetData d, Money m) {
  final pay = d.settings.paycheck;
  if (pay == null) return null;
  final since = pay.after(m.today) - pay.everyDays;
  final v = m.views.where((v) => !v.history && (v.decision?.mine ?? 0) > 0 && v.txn.day >= since).lastOrNull;
  if (v == null) return null;
  // Goal money I've put aside since then already counts.
  final saved = d.goalEntries.where((e) => Day.of(e.at) >= v.txn.day).fold(0, (int s, e) => s + e.amount);
  final left = savingFrom(d, m, v.decision!.mine)! - max<int>(0, saved);
  return left < 100 ? null : (deposit: v, amount: left);
}

class Tip {
  const Tip({required this.id, required this.text, required this.action, required this.route, this.saveTo, this.save});

  /// Changes when the tip has something new to say, so a dismissed one can come back.
  final String id;
  final String text, action, route;
  final Goal? saveTo;
  final int? save;
}

List<Tip> findTips(BudgetData d, Money m) => d.settings.startedAt == null ? const [] : [...priceTips(d, m), ?categoryTip(m), ?goalTip(d, m), ?yearlyTip(d, m)];

/// The category furthest above its 3-month average.
Tip? categoryTip(Money m) {
  final average = threeMonthAverage(m);
  final month = m.today.inMonth;
  final spent = spentBetween(m, month.first, m.today);
  int over(Category c) => spent[c]! - average[c]!;
  final c = Category.values.where((c) => average[c]! > 0 && over(c) >= 1000 && over(c) * 10 >= average[c]!).fold<Category?>(null, (a, b) => a == null || over(b) > over(a) ? b : a);
  if (c == null) return null;
  return Tip(
    id: 'category-${c.name}-$month',
    text: "You've spent ${formatMoney(spent[c]!)} on ${c.label.toLowerCase()} this month. That's ${formatMoney(over(c))} more than your 3-month average.",
    action: 'See transactions',
    route: '/activity',
  );
}

/// Subscriptions that cost more than they did, for 60 days after the change.
List<Tip> priceTips(BudgetData d, Money m) => [
      for (final r in detect(d, m.today).subscriptions)
        if (!r.habit && !d.subscriptions.any((s) => s.id == r.id && s.status != SubscriptionStatus.paying))
          if (_increase(r, m.today) case final c?)
            Tip(
              id: 'price-${r.id}-${c.now.day}',
              text: "${r.name} went up from ${formatMoney(c.before)} to ${formatMoney(c.now.amount)} in ${monthName(c.now.day.month)}. "
                  "That's ${formatMoney(_perYear(r, c.now.amount - c.before))} more a year.",
              action: 'Review expenses',
              route: '/expenses',
            ),
    ];

({int before, Txn now})? _increase(Recurring r, Day today) {
  for (var i = r.charges.length - 1; i > 0; i--) {
    final now = r.charges[i], before = r.charges[i - 1].amount;
    if (now.amount > before && today.difference(now.day) <= 60) return (before: before, now: now);
    if (now.amount != before) return null;
  }
  return null;
}

int _perYear(Recurring r, int amount) => switch (r.cadence) { Cadence.weekly => amount * 52, Cadence.monthly => amount * 12, Cadence.yearly => amount };

Tip? yearlyTip(BudgetData d, Money m) {
  final subs = d.expenses.where((e) => e.type == 'Subscription').toList();
  if (subs.isEmpty) return null;
  final year = subs.fold(0, (s, e) => s + e.amount * 12);
  return Tip(
    id: 'subscriptions-$year',
    text: 'Your ${plural(subs.length, 'subscription')} ${subs.length == 1 ? 'costs' : 'cost'} ${formatMoney(year)} a year.',
    action: 'Review expenses',
    route: '/expenses',
  );
}

/// When the first unfinished goal would be done, saving the suggested amount every payday.
Tip? goalTip(BudgetData d, Money m) {
  final saving = currentSaving(d, m);
  final goal = d.goals.where((g) => (m.goalSaved[g.id] ?? 0) < g.target).firstOrNull;
  if (saving == null || goal == null) return null;
  var left = goal.target - (m.goalSaved[goal.id] ?? 0) - saving.amount;
  var day = m.today;
  // A goal that takes over 10 years isn't worth a tip.
  for (var i = 0; left > 0; i++, left -= saving.amount) {
    if (i == 520) return null;
    day = d.settings.paycheck!.after(day);
  }
  if (day.difference(m.today) > 3650) return null;
  return Tip(
    id: 'goal-${goal.id}-${saving.deposit.txn.id}',
    text: 'Saving ${formatMoney(saving.amount)} each payday would finish ${goal.name} by ${monthName(day.month)} ${day.year}.',
    action: 'Save ${formatMoney(saving.amount)}',
    route: '/goals',
    saveTo: goal,
    save: saving.amount,
  );
}
