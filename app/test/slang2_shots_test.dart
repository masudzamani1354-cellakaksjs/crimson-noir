// Screenshots of «اصطلاحات» / «کنایه» / «ضرب‌المثل» for review: phone (393×851) and desktop (1440×900), dark and
// light, both sides (Persian speaker: Japanese packs, RTL Persian UI; Japanese speaker: Persian packs, Japanese UI),
// plus a few theme samples. Skipped unless CN_SCREENSHOTS=1; output CN_SHOTS_DIR (default build/slang2_shots).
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
  final dir = Platform.environment['CN_SHOTS_DIR'] ?? 'build/slang2_shots';
  late SlangStore store;

  setUpAll(() async {
    if (!on) return;
    await _font('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Medium.ttf', 'assets/fonts/Vazirmatn-Bold.ttf']);
    await _font('NotoSansJP', ['assets/fonts/NotoSansJP-Regular.ttf', 'assets/fonts/NotoSansJP-Bold.ttf']);
    await _font('MaterialIcons', ['${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    SharedPreferences.setMockInitialValues({});
    final tmp = Directory.systemTemp.createTempSync('cn-slang2-shots-');
    store = SlangStore(bundle: DiskBundle(), supportDir: () async => tmp, baseUrl: () => '', fetch: (u) async => throw StateError('offline'));
    for (final n in SlangStore.packs) {
      await store.load(n);
    }
    await store.favorites();
    Directory(dir).createSync(recursive: true);
  });

  tearDownAll(() {
    ThemeController.I.debugReset();
    AppSideController.I.debugSet(AppSide.fa);
  });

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

  Widget app(AppSide side, String section) => MaterialApp(
    theme: CNTheme.dark(),
    debugShowCheckedModeBanner: false,
    home: Directionality(textDirection: side.textDirection, child: SlangScreen(key: UniqueKey(), store: store, section: section)),
  );

  Future<void> open(WidgetTester t, AppSide side, String section, String query, String tap) async {
    AppSideController.I.debugSet(side);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(app(side, section));
    await frames(t, 12);
    if (query.isNotEmpty) {
      await t.enterText(find.byKey(const Key('slang-search')), query);
      await frames(t, 4);
    }
  }

  Future<void> detail(WidgetTester t, String tap, String name) async {
    await t.tap(find.text(tap).first);
    await frames(t, 10);
    await save(t, name);
    Navigator.of(t.element(find.byKey(const Key('slang-detail')))).pop();
    await frames(t, 6);
  }

  for (final (form, size) in [('phone', const Size(393, 851)), ('desktop', const Size(1440, 900))]) {
    for (final dark in [true, false]) {
      final mode = dark ? 'dark' : 'light';
      testWidgets('$form $mode', (t) async {
        ThemeController.I.debugReset(dark: dark);
        t.view.physicalSize = size * 2;
        t.view.devicePixelRatio = 2;
        addTearDown(t.view.reset);
        final p = '${form}_$mode';
        // Persian-speaker side: Japanese packs
        await open(t, AppSide.fa, 'kinaye', '', '');
        await save(t, '${p}_01_fa-side_kinaye_list');
        await detail(t, '猫の手も借りたい', '${p}_02_fa-side_kinaye_detail');
        await open(t, AppSide.fa, 'proverb', '', '');
        await save(t, '${p}_03_fa-side_proverb_list');
        await open(t, AppSide.fa, 'proverb', 'fukusui', '');
        await detail(t, '覆水盆に返らず', '${p}_04_fa-side_proverb_detail');
        await open(t, AppSide.fa, 'slang', '', '');
        await save(t, '${p}_05_fa-side_slang_list');
        // Japanese-speaker side: Persian packs, Japanese UI
        await open(t, AppSide.ja, 'kinaye', '', '');
        await save(t, '${p}_06_ja-side_kinaye_list');
        await open(t, AppSide.ja, 'kinaye', 'dastesh kaje', '');
        await detail(t, 'دستش کجه', '${p}_07_ja-side_kinaye_detail');
        await open(t, AppSide.ja, 'proverb', '', '');
        await save(t, '${p}_08_ja-side_proverb_list');
        await open(t, AppSide.ja, 'proverb', 'abe rikhte', '');
        await detail(t, 'آب ریخته رو نمیشه جمع کرد', '${p}_09_ja-side_proverb_detail');
        await open(t, AppSide.ja, 'slang', '', '');
        await save(t, '${p}_10_ja-side_slang_list');
        AppSideController.I.debugSet(AppSide.fa);
      }, skip: !on);
    }
  }

  // theme samples: a few palettes, phone, the proverb detail on the Persian side and the idiom list on the Japanese side
  testWidgets('theme samples', (t) async {
    t.view.physicalSize = const Size(393, 851) * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    for (final pal in cnThemes) {
      for (final dark in [true, false]) {
        ThemeController.I.debugReset(palette: pal, dark: dark);
        await open(t, AppSide.fa, 'proverb', 'fukusui', '');
        await detail(t, '覆水盆に返らず', 'themes_${pal.id}_${dark ? 'dark' : 'light'}_fa-side_proverb');
        await open(t, AppSide.ja, 'kinaye', '', '');
        await save(t, 'themes_${pal.id}_${dark ? 'dark' : 'light'}_ja-side_kinaye');
      }
    }
    ThemeController.I.debugReset();
    AppSideController.I.debugSet(AppSide.fa);
  }, skip: !on);
}
