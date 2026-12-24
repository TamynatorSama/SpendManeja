import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendmaneja/app.dart';
import 'package:spendmaneja/ui/nav.dart';

void main() {
  testWidgets('tapping each tab shows its screen and its label', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: SpendManejaApp()));
    await tester.pumpAndSettle();
    for (final tab in navTabs) {
      await tester.tap(find.byKey(ValueKey('nav-${tab.label}')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('screen-${tab.label}')), findsOneWidget);
      final nav = find.byType(FloatingNav);
      expect(find.descendant(of: nav, matching: find.byType(Text)), findsOneWidget);
      expect(find.descendant(of: nav, matching: find.text(tab.label)), findsOneWidget);
    }
  });
}
