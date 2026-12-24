import 'dart:math';

import '../money/day.dart';
import '../money/models.dart';

/// Demo mode always takes place on this day, so its numbers never drift.
final demoNow = DateTime(2026, 12, 21, 12);

const _d = 100;

/// The starting state of the test scenarios, plus six months of history.
BudgetData demoData() {
  final start = Day(2026, 12, 21);
  final startedAt = DateTime(2026, 12, 21, 8);
  Expense e(String id, String name, String type, int amount, int day, String statement) =>
      Expense(id: id, name: name, type: type, amount: amount * _d, dueDay: day, from: start, statementName: statement);
  final synced = demoNow.subtract(const Duration(minutes: 4));
  return BudgetData(
    settings: Settings(
      startedAt: startedAt,
      startingMine: 1630 * _d,
      paycheck: Paycheck(name: 'Northline Studio', amount: 2900 * _d, next: Day(2027, 1, 8), everyDays: 30),
      targets: const {Category.groceries: 380 * _d, Category.eatingOut: 180 * _d, Category.transport: 140 * _d, Category.other: 200 * _d},
    ),
    banks: [
      Bank(id: 'b-chase', name: 'Chase', syncedAt: synced),
      Bank(id: 'b-regions', name: 'Regions', syncedAt: synced),
      Bank(id: 'b-chime', name: 'Chime', syncedAt: synced),
      Bank(id: 'b-discover', name: 'Discover', syncedAt: synced),
    ],
    accounts: const [
      Account(id: 'chase', bankId: 'b-chase', bankName: 'Chase', name: 'Chase Checking', mask: '4021', kind: AccountKind.checking, inBudget: true, balance: 221000, available: 221000),
      Account(id: 'regions', bankId: 'b-regions', bankName: 'Regions', name: 'Regions Checking', mask: '7718', kind: AccountKind.checking, inBudget: true, balance: 50000, available: 50000),
      Account(id: 'chime', bankId: 'b-chime', bankName: 'Chime', name: 'Chime Savings', mask: '0093', kind: AccountKind.savings, balance: 64000, available: 64000),
      Account(id: 'discover', bankId: 'b-discover', bankName: 'Discover', name: 'Discover card', mask: '5530', kind: AccountKind.card, balance: 184000),
      Account(id: 'loan', bankId: 'b-regions', bankName: 'Regions', name: 'Personal loan', mask: '2207', kind: AccountKind.loan, balance: 320000),
    ],
    liabilities: [
      Liability(accountId: 'discover', aprBps: 2499, minPayment: 75 * _d, nextDue: Day(2026, 12, 24)),
      Liability(accountId: 'loan', aprBps: 1150, minPayment: 125 * _d, nextDue: Day(2026, 12, 28)),
    ],
    expenses: [
      e('netflix', 'Netflix', 'Subscription', 18, 23, ''),
      e('phone', 'Phone', 'Phone', 60, 26, 'T-MOBILE'),
      e('internet', 'Internet', 'Utilities', 32, 27, 'XFINITY'),
      e('rent', 'Rent', 'Rent', 850, 28, 'MAPLE COURT'),
      e('insurance', 'Car insurance', 'Insurance', 140, 30, 'GEICO'),
      e('gym', 'Gym', 'Other', 30, 5, 'PLANET FITNESS'),
      e('spotify', 'Spotify', 'Subscription', 12, 12, ''),
    ],
    goals: const [
      Goal(id: 'emergency', name: 'Emergency Fund', target: 1000 * _d),
      Goal(id: 'moving', name: 'Moving Fund', target: 1500 * _d, position: 1),
    ],
    goalEntries: [
      GoalEntry(id: 'g1', goalId: 'emergency', amount: 300 * _d, at: DateTime(2026, 10, 9, 12)),
      GoalEntry(id: 'g2', goalId: 'emergency', amount: 120 * _d, at: DateTime(2026, 11, 9, 12)),
      GoalEntry(id: 'g3', goalId: 'moving', amount: 260 * _d, at: DateTime(2026, 11, 20, 12)),
    ],
    snapshots: [
      for (final (i, owed) in const [6010, 5820, 5640, 5410, 5220, 5040].indexed)
        DebtSnapshot(day: i == 5 ? start : (Month(2026, 7) + i).last, owed: owed * _d),
    ],
    txns: _history(start),
  );
}

List<Txn> _history(Day start) {
  final random = Random(7);
  final txns = <Txn>[];
  var n = 0;
  void add(Day day, String merchant, int cents, String account, String primary, [String detailed = '', String? name]) {
    if (day >= start) return;
    txns.add(Txn(id: 'h${n++}', accountId: account, amount: cents, day: day, name: name ?? merchant.toUpperCase(), merchant: merchant, primary: primary, detailed: detailed));
  }

  int cents(int low, int high) => low * 100 + random.nextInt((high - low) * 100);
  for (var c = Month(2026, 7); c <= Month(2026, 12); c += 1) {
    add(c.on(8), 'Northline Studio', -2900 * _d, 'chase', 'INCOME', 'INCOME_WAGES', 'NORTHLINE STUDIO PAYROLL');
    add(c.on(5), 'Planet Fitness', 30 * _d, 'chase', 'PERSONAL_CARE');
    add(c.on(12), 'Spotify', 12 * _d, 'discover', 'ENTERTAINMENT');
    add(c.on(23), 'Netflix', 18 * _d, 'discover', 'ENTERTAINMENT', '', 'NETFLIX.COM');
    add(c.on(26), 'T-Mobile', 60 * _d, 'chase', 'RENT_AND_UTILITIES', 'RENT_AND_UTILITIES_TELEPHONE');
    add(c.on(27), 'Xfinity', 32 * _d, 'chase', 'RENT_AND_UTILITIES', 'RENT_AND_UTILITIES_INTERNET_AND_CABLE');
    add(c.on(28), 'Maple Court Apartments', 850 * _d, 'chase', 'RENT_AND_UTILITIES', 'RENT_AND_UTILITIES_RENT');
    add(c.on(30), 'Geico', 140 * _d, 'chase', 'GENERAL_SERVICES', 'GENERAL_SERVICES_INSURANCE');
    add(c.on(24), 'Discover', 210 * _d, 'chase', 'LOAN_PAYMENTS', 'LOAN_PAYMENTS_CREDIT_CARD_PAYMENT', 'DISCOVER E-PAYMENT');
    add(c.on(25), 'Discover', -210 * _d, 'discover', 'LOAN_PAYMENTS', '', 'INTERNET PAYMENT - THANK YOU');
    add(c.on(28), 'Regions', 125 * _d, 'regions', 'LOAN_PAYMENTS', '', 'REGIONS LOAN PAYMENT');
    add(c.on(15), 'Chase', 200 * _d, 'chase', 'TRANSFER_OUT', '', 'ONLINE TRANSFER TO REGIONS');
    add(c.on(16), 'Regions', -200 * _d, 'regions', 'TRANSFER_IN', '', 'TRANSFER FROM CHASE');
  }
  const cafes = ['Blue Door Coffee', 'Chipotle', 'Pho Saigon', 'Shake Shack'];
  const shops = ['Target', 'Walgreens', 'Amazon', 'Goodwill'];
  for (var d = Day(2026, 7, 1); d < start; d += 1) {
    if (d.weekday == 6) add(d, random.nextBool() ? 'Kroger' : 'Aldi', cents(48, 92), 'discover', 'FOOD_AND_DRINK', 'FOOD_AND_DRINK_GROCERIES');
    if (d.weekday == 3) add(d, 'Trader Joe\'s', cents(12, 28), 'chase', 'FOOD_AND_DRINK', 'FOOD_AND_DRINK_GROCERIES');
    if (random.nextInt(10) < 4) add(d, cafes[random.nextInt(4)], cents(5, 22), random.nextBool() ? 'discover' : 'chase', 'FOOD_AND_DRINK', 'FOOD_AND_DRINK_RESTAURANT');
    if (d.weekday == 1) add(d, 'Shell', cents(18, 34), 'chase', 'TRANSPORTATION', 'TRANSPORTATION_GAS');
    if (random.nextInt(10) < 1) add(d, 'Lyft', cents(8, 19), 'discover', 'TRANSPORTATION');
    if (random.nextInt(10) < 2) add(d, shops[random.nextInt(4)], cents(8, 44), 'discover', 'GENERAL_MERCHANDISE');
  }
  txns.add(Txn(
    id: 'jordan',
    accountId: 'chase',
    amount: -400 * _d,
    day: start,
    name: 'Zelle payment from JORDAN P',
    merchant: 'Jordan P',
    primary: 'TRANSFER_IN',
    detailed: 'TRANSFER_IN_ACCOUNT_TRANSFER',
  ));
  return txns;
}
