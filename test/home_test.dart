import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'app_harness.dart';

void main() {
  testWidgets('the toggle shows today, this week and the rest of the month', (tester) async {
    await openApp(tester);
    expect(textIn(tester, 'home-title'), 'You can spend today');
    expect(textIn(tester, 'home-amount'), r'$30');
    expect(textIn(tester, 'home-chip'), 'On track');
    await shot(tester, 'home');
    await tapText(tester, 'Week');
    expect(textIn(tester, 'home-title'), 'You can spend through Sunday');
    expect(textIn(tester, 'home-amount'), r'$210');
    await shot(tester, 'home-week');
    await tapText(tester, 'Month');
    expect(textIn(tester, 'home-title'), 'You can spend through Dec 31');
    expect(textIn(tester, 'home-amount'), r'$330');
    await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -1200));
    await tester.pumpAndSettle();
    await shot(tester, 'home-bottom');
  });

  testWidgets('tapping a bar changes the title and chip, tapping again clears it', (tester) async {
    await openApp(tester);
    await tester.tap(find.byKey(const ValueKey('bar-2')));
    await tester.pumpAndSettle();
    expect(textIn(tester, 'home-title'), 'You spent on Thu, Dec 17');
    expect(textIn(tester, 'home-chip'), matches(r'^\$[\d.]+ (over|under)$'));
    await shot(tester, 'home-bar');
    await tester.tap(find.byKey(const ValueKey('bar-2')));
    await tester.pumpAndSettle();
    expect(textIn(tester, 'home-title'), 'You can spend today');
    expect(textIn(tester, 'home-chip'), 'On track');
  });
}
