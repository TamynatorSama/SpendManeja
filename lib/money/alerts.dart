import 'detect.dart';
import 'engine.dart';
import 'format.dart';
import 'models.dart';

enum AlertKind { deposit, cancelled, due, bank, numbers }

/// Something that needs me. The bell and the phone's notifications show the same ones.
class Alert {
  const Alert(this.kind, {required this.id, required this.title, required this.body, required this.route, this.subscription, this.txn, this.bankId});
  final AlertKind kind;

  /// Stays the same while the alert is about the same thing, so the phone notifies once.
  final String id;
  final String title, body, route;
  final SubscriptionDecision? subscription;
  final Txn? txn;
  final String? bankId;
}

/// More than $1 off, and not a difference I already chose to leave.
bool numbersDiffer(BudgetData d, Money m) => m.difference.abs() > 100 && (m.difference - d.settings.leftDifference).abs() > 100;

List<Alert> findAlerts(BudgetData d, Money m) {
  if (d.settings.startedAt == null) return const [];
  return [
    for (final b in d.banks)
      if (b.status == BankStatus.needsSignIn)
        Alert(AlertKind.bank, id: 'bank-${b.id}', title: '${b.name} needs you to sign in again', body: 'New transactions wait until you do.', route: '/settings', bankId: b.id),
    for (final v in m.undecidedDeposits)
      Alert(
        AlertKind.deposit,
        id: 'deposit-${v.txn.pendingId ?? v.txn.id}',
        title: '${formatMoney(-v.txn.amount)} came in',
        body: 'Is it all yours?',
        route: '/deposit/${v.txn.id}',
      ),
    for (final s in d.subscriptions)
      if (s.status == SubscriptionStatus.cancelled)
        if (_chargedAgain(m, s) case final t?)
          Alert(
            AlertKind.cancelled,
            id: 'cancelled-${t.pendingId ?? t.id}',
            title: '${s.name} charged you again',
            body: '${formatMoney(t.amount)} on ${shortDay(t.day)}. You said you cancelled it.',
            route: '/alerts',
            subscription: s,
            txn: t,
          ),
    for (final o in m.commitments)
      if (o.due == m.today + 1)
        Alert(
          AlertKind.due,
          id: 'due-${o.key}',
          title: '${o.name} is due tomorrow',
          body: '${formatMoney(o.remaining)}, already held back from your number.',
          route: o.kind == ItemKind.linkedDebt || o.kind == ItemKind.ownDebt ? '/debt' : '/expenses',
        ),
    if (numbersDiffer(d, m))
      Alert(
        AlertKind.numbers,
        id: 'numbers-${m.difference}',
        title: "Your numbers don't match your banks",
        body: '${formatMoney(m.difference.abs())} ${m.difference > 0 ? 'more' : 'less'} than expected.',
        route: '/check',
      ),
  ];
}

Txn? _chargedAgain(Money m, SubscriptionDecision s) {
  final charges = [
    for (final v in m.views)
      if (v.txn.amount > 0 && v.txn.day > s.decidedOn && merchantKey(v.txn) == s.id) v.txn,
  ];
  return charges.lastOrNull;
}
