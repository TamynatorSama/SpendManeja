/// What the Home chart and category rows show.
library;

import 'dart:math';

import 'day.dart';
import 'engine.dart';
import 'format.dart';
import 'models.dart';

enum ChartRange { today, week, month }

class Bucket {
  Bucket({required this.from, required this.to, required this.label, required this.title, required this.spent, required this.target, this.left});
  final Day from, to;

  /// Under the bar, like `Thu`.
  final String label;

  /// Shown when the bar is tapped, like `You spent on Thu, Dec 17`.
  final String title;
  final Map<Category, int> spent;
  final int target;

  /// Room left, on the current bucket only.
  final int? left;

  int get total => spent.values.fold(0, (s, v) => s + v);
  int get over => total - target;
}

/// Counted spending by category, less refunds. Never below zero.
Map<Category, int> spentBetween(Money m, Day from, Day to) {
  final r = {for (final c in Category.values) c: 0};
  for (final v in m.views) {
    if (v.spending != 0 && v.txn.day >= from && v.txn.day <= to) r[v.category] = r[v.category]! + v.spending;
  }
  return r.map((k, v) => MapEntry(k, max(0, v)));
}

/// Purchases on one day. Refunds are left out, as they are in today's number.
Map<Category, int> _spentOn(Money m, Day day) {
  final r = {for (final c in Category.values) c: 0};
  for (final v in m.views) {
    if (v.spending > 0 && v.txn.day == day) r[v.category] = r[v.category]! + v.spending;
  }
  return r;
}

int _sum(Map<Category, int> m) => m.values.fold(0, (s, v) => s + v);

List<Bucket> buildChart(Money m, ChartRange range) {
  final today = m.today;
  switch (range) {
    case ChartRange.today:
      return [
        for (var i = 6; i >= 0; i--)
          () {
            final d = today - i;
            return Bucket(
              from: d,
              to: d,
              label: i == 0 ? 'Today' : weekdayName(d.weekday).substring(0, 3),
              title: i == 0 ? 'You spent today' : 'You spent on ${dayLabel(d)}',
              spent: _spentOn(m, d),
              target: m.share,
              left: i == 0 ? max(0, m.todayLeft) : null,
            );
          }(),
      ];
    case ChartRange.week:
      final target = _sum(spentBetween(m, today.weekStart, today)) + m.weekLeft;
      return [
        for (var i = 4; i >= 0; i--)
          () {
            final from = today.weekStart - i * 7;
            return Bucket(
              from: from,
              to: from + 6,
              label: i == 0 ? 'This week' : shortDay(from),
              title: i == 0 ? 'You spent this week' : 'You spent ${dayRange(from, from + 6)}',
              spent: spentBetween(m, from, from + 6),
              target: target,
              left: i == 0 ? m.weekLeft : null,
            );
          }(),
      ];
    case ChartRange.month:
      final target = _sum(spentBetween(m, today.inMonth.first, today)) + m.periodLeft;
      return [
        for (var i = 5; i >= 0; i--)
          () {
            final c = today.inMonth - i;
            return Bucket(
              from: c.first,
              to: c.last,
              label: shortMonth(c.month),
              title: i == 0 ? 'You spent this month' : 'You spent in ${monthName(c.month)}',
              spent: spentBetween(m, c.first, c.last),
              target: target,
              left: i == 0 ? m.periodLeft : null,
            );
          }(),
      ];
  }
}

/// Average counted spending over the last three full months.
Map<Category, int> threeMonthAverage(Money m) {
  final months = [for (var i = 1; i <= 3; i++) m.today.inMonth - i].where((c) => m.views.isNotEmpty && m.views.first.txn.day <= c.last).toList();
  if (months.isEmpty) return {for (final c in Category.values) c: 0};
  final all = [for (final c in months) spentBetween(m, c.first, c.last)];
  return {for (final c in Category.values) c: all.fold(0, (s, x) => s + x[c]!) ~/ months.length};
}
