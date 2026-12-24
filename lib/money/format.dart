/// Money formatting. Amounts are integer cents everywhere.
library;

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
