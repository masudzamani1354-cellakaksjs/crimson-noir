// Screenshots of the «اصطلاحات» screens for review: phone (393×851) and desktop (1440×900), dark and light
// (Crimson Noir theme), with the real fonts. Skipped unless CN_SCREENSHOTS=1; output CN_SHOTS_DIR
// (default build/slang_shots). CI: branch-check.yml uploads them as the artifact "slang-shots".
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/slang/slang_screen.dart';
import 'package:crimson_noir/features/slang/slang_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'slang_pack_test.dart' show DiskBundle;

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    if (File(f).existsSync()) l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

void main() {
  final on = Platform.environment['CN_SCREENSHOTS'] == '1';
  final dir = Platform.environment['CN_SHOTS_DIR'] ?? 'build/slang_shots';
  late SlangStore store;

  setUpAll(() async {
    if (!on) return;
    await _font('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Medium.ttf', 'assets/fonts/Vazirmatn-Bold.ttf']);
    await _font('NotoSansJP', ['assets/fonts/NotoSansJP-Regular.ttf', 'assets/fonts/NotoSansJP-Bold.ttf']);
    await _font('MaterialIcons', ['${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    SharedPreferences.setMockInitialValues({});
    final tmp = Directory.systemTemp.createTempSync('cn-slang-shots-');
    store = SlangStore(bundle: DiskBundle(), supportDir: () async => tmp, baseUrl: () => '', fetch: (u) async => throw StateError('offline'));
    await store.load('slang-ja');
    await store.load('slang-fa');
    await store.favorites();
    Directory(dir).createSync(recursive: true);
  });

  tearDownAll(() => ThemeController.I.debugReset());

  Future<void> frames(WidgetTester t, [int n = 10]) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> save(WidgetTester t, String name) async {
    final img = await captureImage(find.byType(MaterialApp).evaluate().first);
    await t.runAsync(() async {
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  for (final (form, size) in [('phone', const Size(393, 851)), ('desktop', const Size(1440, 900))]) {
    for (final dark in [true, false]) {
      final mode = dark ? 'dark' : 'light';
      testWidgets('$form $mode', (t) async {
        ThemeController.I.debugReset(dark: dark);
        t.view.physicalSize = size * 2;
        t.view.devicePixelRatio = 2;
        addTearDown(t.view.reset);
        await t.pumpWidget(MaterialApp(theme: CNTheme.dark(), debugShowCheckedModeBanner: false, home: SlangScreen(store: store)));
        await frames(t, 15);
        await save(t, '${form}_${mode}_1_ja_list');
        // detail of a youth word with a Tatoeba-free example (furigana on the example)
        await t.tap(find.text('ヤバい').first);
        await frames(t, 10);
        await save(t, '${form}_${mode}_2_ja_detail');
        Navigator.of(t.element(find.byKey(const Key('slang-detail')))).pop();
        await frames(t, 6);
        // Persian → Japanese direction, then the detail with furigana on the Japanese explanation
        AppSideController.I.debugSet(AppSide.ja);
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(MaterialApp(theme: CNTheme.dark(), debugShowCheckedModeBanner: false, home: SlangScreen(store: store)));
        await frames(t, 10);
        await save(t, '${form}_${mode}_3_fa_list');
        await t.enterText(find.byKey(const Key('slang-search')), 'ナンパ');
        await frames(t, 4);
        await t.tap(find.text('مخ زدن').first);
        await frames(t, 10);
        await save(t, '${form}_${mode}_4_fa_detail');
        Navigator.of(t.element(find.byKey(const Key('slang-detail')))).pop();
        await frames(t, 6);
        AppSideController.I.debugSet(AppSide.fa);
        // quiz
        await t.pumpWidget(MaterialApp(theme: CNTheme.dark(), debugShowCheckedModeBanner: false, home: SlangQuizScreen(pack: store.pack('slang-ja')!, category: 'youth', seed: 5)));
        await frames(t, 6);
        await t.tap(find.byKey(const Key('slang-choice-1')));
        await frames(t, 6);
        await save(t, '${form}_${mode}_5_quiz');
      }, skip: !on);
    }
  }
}
