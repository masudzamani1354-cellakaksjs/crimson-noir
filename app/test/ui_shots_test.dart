// Phone-sized screenshots of the key screens (home, translator result, academy, writing, settings,
// reports) rendered with the real fonts, written as PNG files for design review.
// Skipped unless CN_SCREENSHOTS=1. Output folder: CN_SHOTS_DIR (default build/ui_shots), file
// prefix: CN_SHOTS_PREFIX (default "shot_").
//   CN_SCREENSHOTS=1 CN_SHOTS_DIR=../../ui_shots CN_SHOTS_PREFIX=after_ flutter test test/ui_shots_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:crimson_noir/features/dictionary/user_store.dart';
import 'package:crimson_noir/features/translator/translator_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<void> _loadFont(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

Future<void> _frames(WidgetTester t, [int n = 12]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  final on = Platform.environment['CN_SCREENSHOTS'] == '1';
  final dir = Platform.environment['CN_SHOTS_DIR'] ?? 'build/ui_shots';
  final prefix = Platform.environment['CN_SHOTS_PREFIX'] ?? 'shot_';

  setUpAll(() async {
    if (!on) return;
    await _loadFont('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Medium.ttf', 'assets/fonts/Vazirmatn-Bold.ttf']);
    await _loadFont('NotoSansJP', ['assets/fonts/NotoSansJP-Regular.ttf', 'assets/fonts/NotoSansJP-Bold.ttf']);
    await _loadFont('MaterialIcons', [
      '${Platform.environment['FLUTTER_ROOT'] ?? '/workspace/tools/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    final asset = File('assets/db/dict.sqlite.gz');
    if (asset.existsSync()) {
      final d = Directory.systemTemp.createTempSync('cn_shots');
      final f = File('${d.path}/dict.sqlite')..writeAsBytesSync(gzip.decode(asset.readAsBytesSync()));
      DictDb.debugUse(DictDb.openFile(f.path));
    }
    Directory(dir).createSync(recursive: true);
  });
  setUp(() {
    TranslatorController.resetShared();
    UserStore.debugUse(UserStore.inMemory());
  });

  Future<void> shot(WidgetTester t, String route, String name, {Future<void> Function()? act}) async {
    const size = Size(393, 851);
    const dpr = 2.0;
    t.view.physicalSize = size * dpr;
    t.view.devicePixelRatio = dpr;
    t.view.viewPadding = const FakeViewPadding(top: 24 * dpr, bottom: 24 * dpr);
    t.view.padding = const FakeViewPadding(top: 24 * dpr, bottom: 24 * dpr);
    addTearDown(t.view.reset);
    await t.runAsync(() async => buildTestEnv());
    await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: route)));
    await _frames(t, 25);
    if (act != null) await act();
    await _frames(t, 30);
    final img = await captureImage(find.byType(MaterialApp).evaluate().first);
    await t.runAsync(() async {
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$dir/$prefix$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  Future<void> translate(WidgetTester t, String text) async {
    await t.enterText(find.byKey(const Key('translator-input')), text);
    await _frames(t, 3);
    final b = find.byKey(const Key('translate-button'));
    await t.runAsync(() => Scrollable.ensureVisible(t.element(b), alignment: 0.15));
    await _frames(t, 3);
    await t.tap(b);
    await _frames(t, 25);
    FocusManager.instance.primaryFocus?.unfocus();
    await _frames(t, 3);
    final anchor = find.byKey(const Key('copy-all'));
    final target = anchor.evaluate().isNotEmpty ? anchor : b;
    if (target.evaluate().isNotEmpty) await t.runAsync(() => Scrollable.ensureVisible(t.element(target), alignment: 0.1));
  }

  Future<void> openSheet(WidgetTester t, String key) async {
    await translate(t, 'お金がないので、今日は家で本を読みます。猫が好きです。');
    await _frames(t, 10);
    await t.tap(find.byKey(Key(key)));
    for (var i = 0; i < 15; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await t.pump(const Duration(milliseconds: 80));
    }
  }

  testWidgets('home', (t) => shot(t, '/', 'home'), skip: !on);
  testWidgets('translator', (t) => shot(t, '/translator', 'translator'), skip: !on);
  testWidgets('translator result', (t) => shot(t, '/translator', 'translator_result', act: () => translate(t, 'お金がないので、今日は家で本を読みます。')), skip: !on);
  testWidgets('copy all sheet', (t) => shot(t, '/translator', 'copy_all_sheet', act: () => openSheet(t, 'copy-all')), skip: !on);
  testWidgets('copy section sheet', (t) => shot(t, '/translator', 'copy_section_sheet', act: () => openSheet(t, 'copy-section')), skip: !on);
  testWidgets('academy', (t) => shot(t, '/academy', 'academy'), skip: !on);
  testWidgets('kanji list', (t) => shot(t, '/academy/kanji', 'academy_kanji'), skip: !on);
  testWidgets('writing', (t) => shot(t, '/academy/practice?char=あ', 'writing'), skip: !on);
  testWidgets('dictionary', (t) => shot(t, '/dictionary', 'dictionary'), skip: !on);
  testWidgets('settings', (t) => shot(t, '/settings', 'settings'), skip: !on);
  testWidgets('reports', (t) => shot(t, '/reports', 'reports'), skip: !on);
}
