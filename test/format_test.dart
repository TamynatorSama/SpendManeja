import 'package:flutter_test/flutter_test.dart';
import 'package:spendmaneja/money/format.dart';

void main() {
  test('money formatting', () {
    expect(formatMoney(123400), r'$1,234');
    expect(formatMoney(-500), '−\$5');
    expect(formatMoney(1234), r'$12.34');
    expect(formatMoney(123456789), r'$1,234,567.89');
    expect(formatMoney(5, plus: true), r'+$0.05');
    expect(formatWhole(2999), r'$29');
    expect(formatWhole(-50), '−\$1');
  });
  test('money parsing', () {
    expect(parseMoney('1,234.5'), 123450);
    expect(parseMoney(r'$18'), 1800);
    expect(parseMoney('.75'), 75);
    expect(parseMoney(''), null);
    expect(parseMoney('abc'), null);
    expect(parseMoney('-5'), null);
  });
}
