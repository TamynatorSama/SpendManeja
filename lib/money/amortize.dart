/// How long a balance takes to pay off, month by month, with no new purchases.
library;

typedef Payoff = ({int months, int interest});

/// Null when the payment never pays it off (within 100 years).
Payoff? payoff({required int balance, required int aprBps, required int payment}) {
  var left = balance, interest = 0;
  for (var month = 1; month <= 1200; month++) {
    if (left <= 0) return (months: month - 1, interest: interest);
    final charge = (left * aprBps / 120000).round();
    if (payment <= charge) return null;
    interest += charge;
    left += charge - payment;
  }
  return left <= 0 ? (months: 1200, interest: interest) : null;
}
