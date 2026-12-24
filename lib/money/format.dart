/// Money formatting. Amounts are integer cents everywhere.
library;

import 'day.dart';

String _group(int dollars) {
  final s = dollars.toString();
  final out = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) out.write(',');
    out.write(s[i]);
  }
  return out.toString();
}

/// `$1,234`, `−$5`, and `$12.34` when there are cents to show.
String formatMoney(int cents, {bool plus = false}) {
  final abs = cents.abs();
  final sign = cents < 0 ? '−' : (plus && cents > 0 ? '+' : '');
  final rest = abs % 100;
  final tail = rest == 0 ? '' : '.${rest.toString().padLeft(2, '0')}';
  return '$sign\$${_group(abs ~/ 100)}$tail';
}

/// Rounds down to whole dollars, so the app never says there is more than there is.
int floorDollars(int cents) => (cents / 100).floor() * 100;

/// Whole dollars, rounded down.
String formatWhole(int cents) => formatMoney(floorDollars(cents));

/// Reads what someone typed, like `1,234.5`, into cents. Null if it isn't an amount.
int? parseMoney(String text) {
  final t = text.replaceAll(RegExp(r'[\s,$]'), '');
  final m = RegExp(r'^(\d{0,9})(?:\.(\d{0,2}))?$').firstMatch(t);
  if (m == null || (m[1]!.isEmpty && (m[2] ?? '').isEmpty)) return null;
  final dollars = m[1]!.isEmpty ? 0 : int.parse(m[1]!);
  return dollars * 100 + int.parse((m[2] ?? '').padRight(2, '0'));
}

const _months = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

String monthName(int month) => _months[month - 1];
String shortMonth(int month) => _months[month - 1].substring(0, 3);
String weekdayName(int weekday) => _weekdays[weekday - 1];

/// `Dec 31`
String shortDay(Day d) => '${shortMonth(d.month)} ${d.day}';

/// `Thu, Dec 17`
String dayLabel(Day d) => '${weekdayName(d.weekday).substring(0, 3)}, ${shortDay(d)}';

/// `Today`, `Yesterday` or `Thu, Dec 17`.
String relativeDay(Day d, Day today) => switch (d.difference(today)) {
      0 => 'Today',
      1 => 'Tomorrow',
      -1 => 'Yesterday',
      _ => dayLabel(d),
    };

/// `Dec 7 – 13`, or `Nov 30 – Dec 6`.
String dayRange(Day a, Day b) => a.inMonth == b.inMonth ? '${shortDay(a)} – ${b.day}' : '${shortDay(a)} – ${shortDay(b)}';

String ordinal(int n) {
  final suffix = (n % 100 >= 11 && n % 100 <= 13) ? 'th' : switch (n % 10) { 1 => 'st', 2 => 'nd', 3 => 'rd', _ => 'th' };
  return '$n$suffix';
}

String plural(int n, String one, [String? many]) => '$n ${n == 1 ? one : many ?? '${one}s'}';
