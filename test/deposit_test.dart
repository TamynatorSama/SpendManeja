import 'package:flutter_test/flutter_test.dart';

import 'app_harness.dart';
import 'expenses_test.dart' show field;

void main() {
  testWidgets('part of a deposit is mine, then I send the rest', (tester) async {
    await openApp(tester);
    await tapText(tester, 'Choose');
    await tapText(tester, 'Part of it');
    await tester.enterText(field('Yours'), '220');
    await tester.enterText(field('The rest is for'), 'Maya');
    await tester.pumpAndSettle();
    await shot(tester, 'deposit');
    await tapText(tester, r'Add $220 to my budget');
    expect(find.text(r'$220 is in your budget'), findsOneWidget);
    await shot(tester, 'deposit-saved');
    await tapText(tester, 'Done');
    expect(textIn(tester, 'home-amount'), r'$50');
    expect(textIn(tester, 'incoming-card'), contains(r'$180 to pass on'));
    await shot(tester, 'home-held');
    await tapText(tester, 'I sent it');
    expect(textIn(tester, 'incoming-card'), contains('Passed on'));
    expect(textIn(tester, 'home-amount'), r'$50');
    await tapText(tester, 'Undo');
    expect(textIn(tester, 'incoming-card'), contains(r'$180 to pass on'));
  });

  testWidgets('a decision can be changed later', (tester) async {
    await openApp(tester);
    await tapText(tester, 'Choose');
    await tapText(tester, r'Add $400 to my budget');
    await tapText(tester, 'Done');
    expect(textIn(tester, 'home-amount'), r'$66');
    await tapText(tester, 'Change');
    await tapText(tester, 'Part of it');
    await tester.enterText(field('Yours'), '0');
    await tester.pumpAndSettle();
    await tapText(tester, "None of it's mine");
    await tapText(tester, 'Done');
    expect(textIn(tester, 'home-amount'), r'$30');
  });
}
