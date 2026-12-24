import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:spendmaneja/app.dart';

final _boundary = GlobalKey();

/// Opens the whole app, on demo data unless overridden.
Future<void> openApp(WidgetTester tester, {Size size = const Size(412, 915), double textScale = 1, List<Override> overrides = const []}) async {
  await tester.runAsync(() async {
    await (FontLoader('Geist')..addFont(rootBundle.load('assets/fonts/Geist-Variable.ttf'))).load();
    final icons = File('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (icons.existsSync()) {
      await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())))).load();
    }
  });
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(RepaintBoundary(key: _boundary, child: ProviderScope(overrides: overrides, child: const SpendManejaApp())));
  await tester.pumpAndSettle();
}

/// Writes a PNG of the screen when SHOTS names a folder.
Future<void> shot(WidgetTester tester, String name) async {
  final dir = Platform.environment['SHOTS'];
  if (dir == null) return;
  await tester.runAsync(() async {
    final image = await (_boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary).toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
  });
}

/// The text inside the widget with this key.
String textIn(WidgetTester tester, String key) => tester
    .widgetList<Text>(find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(Text), matchRoot: true))
    .map((t) => t.data ?? '')
    .join(' ');

Future<void> tapText(WidgetTester tester, String text, {bool last = false}) async {
  final f = last ? find.text(text).last : find.text(text).first;
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> openTab(WidgetTester tester, String label) async {
  await tester.tap(find.byKey(ValueKey('nav-$label')));
  await tester.pumpAndSettle();
}

/// Scenario 2, through the app: $220 of Jordan's $400 is mine, the rest is for Maya.
Future<void> decideJordan(WidgetTester tester) async {
  await tapText(tester, 'Choose');
  await tapText(tester, 'Part of it');
  await tester.enterText(find.byType(TextField).first, '220');
  await tester.enterText(find.byType(TextField).last, 'Maya');
  await tester.pumpAndSettle();
  await tapText(tester, r'Add $220 to my budget');
  await tapText(tester, 'Done');
}
