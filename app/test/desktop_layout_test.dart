// Desktop / wide-window layout (lib/app/desktop_layout.dart): side rail instead of the floating bar, pages
// centred at a readable width, tab keys, Enter-to-translate, Ctrl+C copy. The phone layout is unchanged below
// 900 px. (The tests run on Linux, where isDesktop is true, so the desktop keys are live here.)
import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/desktop_layout.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/core/platform/desktop.dart';
import 'package:crimson_noir/features/translator/translator_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<void> frames(WidgetTester t, [int n = 15]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<TestEnv> bootAt(WidgetTester tester, String location, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  late TestEnv env;
  await tester.runAsync(() async => env = await buildTestEnv());
  await tester.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: location)));
  await frames(tester);
  return env;
}

void main() {
  debugHostOs = null; // the real host (flutter_test_config.dart makes the other tests Android)
  setUp(TranslatorController.resetShared);

  testWidgets('wide window: side rail, no floating bar, page width capped', (tester) async {
    await bootAt(tester, '/', const Size(1600, 1000));
    expect(find.byType(SideRail), findsOneWidget);
    expect(find.byKey(const Key('nav-indicator')), findsNothing);
    // the rail sits on the right (RTL) and the page is centred at most kContentMaxWidth wide
    final rail = tester.getRect(find.byType(SideRail));
    expect(rail.right, 1600);
    final frame = tester.getRect(find.byType(DesktopFrame).first);
    expect(frame.width, lessThanOrEqualTo(1600 - rail.width));
    final page = tester.getRect(find.byType(Scaffold).at(1));
    expect(page.width, lessThanOrEqualTo(kContentMaxWidth + 0.5));
    expect(tester.takeException(), isNull);
  });

  testWidgets('phone-sized window keeps the floating bottom bar', (tester) async {
    await bootAt(tester, '/', const Size(420, 860));
    expect(find.byType(SideRail), findsNothing);
    expect(find.byKey(const Key('nav-indicator')), findsOneWidget);
  });

  testWidgets('rail switches tabs; Ctrl+3 / Ctrl+4 switch by keyboard', (tester) async {
    await bootAt(tester, '/', const Size(1400, 900));
    await tester.tap(find.descendant(of: find.byType(SideRail), matching: find.text('مترجم')));
    await frames(tester);
    expect(find.byKey(const Key('translator-input')), findsOneWidget);
    if (isDesktop) {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await frames(tester);
      expect(find.byKey(const Key('translator-input')), findsNothing);
    }
  });

  testWidgets('every rail page opens without layout errors at desktop size', (tester) async {
    for (final e in railMore) {
      await bootAt(tester, e.route!, const Size(1366, 768));
      await frames(tester, 10);
      expect(tester.takeException(), isNull, reason: e.route);
      await tester.pumpWidget(const SizedBox());
      await frames(tester, 2);
    }
  });

  testWidgets('desktop: Enter translates, Shift+Enter does not; Ctrl+C copies the translation', (tester) async {
    final env = await bootAt(tester, '/translator', const Size(1400, 900));
    String? clip;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') clip = (call.arguments as Map)['text'] as String?;
      return null;
    });
    await tester.enterText(find.byKey(const Key('translator-input')), 'こんにちは');
    await frames(tester, 2);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await frames(tester, 2);
    expect(env.api.translateCalls, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await frames(tester, 20);
    expect(env.api.translateCalls.single.text, 'こんにちは');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await frames(tester, 2);
    expect(clip, isNotNull);
    expect(clip, isNotEmpty);
  }, skip: !isDesktop);

  test('native library paths per platform', () {
    final vv = NativeLibs.path('voicevox_core');
    expect(vv, endsWith(isDesktop ? (vv.endsWith('.dll') ? 'voicevox_core.dll' : 'libvoicevox_core.so') : 'libvoicevox_core.so'));
  });
}
