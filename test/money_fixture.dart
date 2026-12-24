import 'package:spendmaneja/money/day.dart';
import 'package:spendmaneja/money/models.dart';

final dec21 = Day(2026, 12, 21);
DateTime at(Day d, [int hour = 12]) => DateTime(d.year, d.month, d.day, hour);
int usd(num dollars) => (dollars * 100).round();

const chase = Account(id: 'chase', bankId: 'b1', bankName: 'Chase', name: 'Chase Checking', kind: AccountKind.checking, inBudget: true);
const regions = Account(id: 'regions', bankId: 'b2', bankName: 'Regions', name: 'Regions Checking', kind: AccountKind.checking, inBudget: true);
const chime = Account(id: 'chime', bankId: 'b3', bankName: 'Chime', name: 'Chime Savings', kind: AccountKind.savings);
const discover = Account(id: 'discover', bankId: 'b4', bankName: 'Discover', name: 'Discover card', kind: AccountKind.card, balance: 184000);
const loan = Account(id: 'loan', bankId: 'b2', bankName: 'Regions', name: 'Personal loan', kind: AccountKind.loan, balance: 320000);

Expense monthly(String name, num amount, int day, {String statement = ''}) =>
    Expense(id: name.toLowerCase(), name: name, amount: usd(amount), dueDay: day, from: dec21, statementName: statement);

/// The starting state of the test scenarios.
BudgetData startingState() => BudgetData(
      settings: Settings(startedAt: at(dec21, 8), startingMine: usd(1630)),
      accounts: const [chase, regions, chime, discover, loan],
      liabilities: [
        Liability(accountId: 'discover', minPayment: usd(75), nextDue: Day(2026, 12, 24), aprBps: 2499),
        Liability(accountId: 'loan', minPayment: usd(125), nextDue: Day(2026, 12, 28), aprBps: 1150),
      ],
      expenses: [
        monthly('Netflix', 18, 23),
        monthly('Phone', 60, 26, statement: 'T-MOBILE'),
        monthly('Internet', 32, 27, statement: 'XFINITY'),
        monthly('Rent', 850, 28),
        monthly('Car insurance', 140, 30, statement: 'GEICO'),
        monthly('Gym', 30, 5),
        monthly('Spotify', 12, 12),
      ],
    );

var _next = 0;
Txn txn(
  String name,
  num amount, {
  String account = 'chase',
  Day? day,
  String? id,
  String? merchant,
  bool pending = false,
  String? pendingId,
  String primary = 'GENERAL_MERCHANDISE',
  String detailed = '',
}) =>
    Txn(
      id: id ?? 't${_next++}',
      accountId: account,
      name: name,
      merchant: merchant,
      amount: usd(amount),
      day: day ?? dec21,
      pending: pending,
      pendingId: pendingId,
      primary: primary,
      detailed: detailed,
    );

extension Build on BudgetData {
  BudgetData withTxns(List<Txn> more) => copyWith(txns: [...txns, ...more]);

  /// Scenario 2: Jordan sends $400, $220 is mine and $180 is for Maya.
  BudgetData jordan({num mine = 220}) => withTxns([
        txn('Zelle payment from JORDAN P', -400, id: 'jordan', primary: 'TRANSFER_IN', detailed: 'TRANSFER_IN_ACCOUNT_TRANSFER'),
      ]).copyWith(decisions: [DepositDecision(txnId: 'jordan', mine: usd(mine), heldFor: mine == 400 ? '' : 'Maya')]);
}

Txn zelle(String to, num amount, {Day? day, String? id}) =>
    txn('Zelle payment to $to', amount, day: day, id: id, primary: 'TRANSFER_OUT', detailed: 'TRANSFER_OUT_ACCOUNT_TRANSFER');
