/// A calendar day with no time or zone, so day arithmetic is always exact.
class Day implements Comparable<Day> {
  const Day._(this._n);

  /// Out-of-range days roll over, like DateTime.
  factory Day(int year, int month, [int day = 1]) => Day._(DateTime.utc(year, month, day).millisecondsSinceEpoch ~/ _ms);

  /// The day on this phone's calendar.
  factory Day.of(DateTime t) {
    final l = t.toLocal();
    return Day(l.year, l.month, l.day);
  }

  factory Day.parse(String s) {
    final p = s.substring(0, 10).split('-');
    return Day(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
  }

  static const _ms = 86400000;
  final int _n;

  DateTime get _utc => DateTime.fromMillisecondsSinceEpoch(_n * _ms, isUtc: true);
  int get year => _utc.year;
  int get month => _utc.month;
  int get day => _utc.day;

  /// Monday is 1, Sunday is 7.
  int get weekday => _utc.weekday;

  Day operator +(int days) => Day._(_n + days);
  Day operator -(int days) => Day._(_n - days);
  int difference(Day other) => _n - other._n;

  bool operator <(Day o) => _n < o._n;
  bool operator <=(Day o) => _n <= o._n;
  bool operator >(Day o) => _n > o._n;
  bool operator >=(Day o) => _n >= o._n;

  Month get inMonth => Month(year, month);
  Day get weekStart => this - (weekday - 1);
  Day get weekEnd => this + (7 - weekday);

  DateTime toDateTime() => DateTime(year, month, day);

  @override
  int compareTo(Day other) => _n.compareTo(other._n);
  @override
  bool operator ==(Object other) => other is Day && other._n == _n;
  @override
  int get hashCode => _n.hashCode;
  @override
  String toString() =>
      '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
}

Day minDay(Day a, Day b) => a < b ? a : b;
Day maxDay(Day a, Day b) => a > b ? a : b;

/// A calendar month. Also the billing cycle of a monthly item.
class Month implements Comparable<Month> {
  const Month._(this._n);
  factory Month(int year, int month) => Month._(year * 12 + month - 1);
  factory Month.parse(String s) => Month(int.parse(s.substring(0, 4)), int.parse(s.substring(5, 7)));

  final int _n;
  int get year => _n ~/ 12;
  int get month => _n % 12 + 1;
  Day get first => Day(year, month, 1);
  Day get last => Day(year, month + 1, 0);

  /// Day 31 becomes the last day in shorter months.
  Day on(int dayOfMonth) => minDay(first + (dayOfMonth.clamp(1, 31) - 1), last);

  Month operator +(int months) => Month._(_n + months);
  Month operator -(int months) => Month._(_n - months);
  bool operator <=(Month o) => _n <= o._n;

  @override
  int compareTo(Month other) => _n.compareTo(other._n);
  @override
  bool operator ==(Object other) => other is Month && other._n == _n;
  @override
  int get hashCode => _n.hashCode;
  @override
  String toString() => '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}';
}
