// Screenshots of «آشپزی ژاپنی» (Persian side) and 「イラン料理」 (Japanese side) for review: phone (393×851), dark and
// light, with the real fonts: list, a sweet-only list, recipe detail (photo + credit), ingredients with the scaler,
// steps, and step mode with its timer. Skipped unless CN_SCREENSHOTS=1; output CN_SHOTS_DIR (default build/cooking_shots).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/cooking/cooking_logic.dart';
import 'package:crimson_noir/features/cooking/cooking_screen.dart';
import 'package:crimson_noir/features/learn/learn_pack.dart';
import 'package:crimson_noir/features/voice/content.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(File(key).readAsBytesSync());
}

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    if (File(f).existsSync()) l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

void main() {
  final on = Platform.environment['CN_SCREENSHOTS'] == '1';
  final dir = Platform.environment['CN_SHOTS_DIR'] ?? 'build/cooking_shots';

  setUpAll(() async {
    if (!on) return;
    await _font('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Medium.ttf', 'assets/fonts/Vazirmatn-Bold.ttf']);
    await _font('NotoSansJP', ['assets/fonts/NotoSansJP-Regular.ttf', 'assets/fonts/NotoSansJP-Bold.ttf']);
    await _font('MaterialIcons', ['${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    ContentStore.bundle = _DiskBundle();
    final tmp = Directory.systemTemp.createTempSync('cn-cooking-shots-');
    LearnPacks.supportDir = () async => tmp;
    LearnPacks.serverUrl = null;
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

  Future<void> real(WidgetTester t, [int n = 8]) async {
    for (var i = 0; i < n; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await t.pump(const Duration(milliseconds: 80));
    }
  }

  Future<void> save(WidgetTester t, String name) async {
    // let the bundled thumbnails decode before the capture
    await t.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        final img = e.widget as Image;
        await precacheImage(img.image, e);
      }
    });
    await t.pump();
    final img = await captureImage(find.byType(MaterialApp).evaluate().first);
    await t.runAsync(() async {
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  for (final dark in [true, false]) {
    final tag = dark ? 'dark' : 'light';
    for (final ja in [false, true]) {
      final side = ja ? 'ja' : 'fa';
      testWidgets('phone $tag $side', (t) async {
        if (!on) return;
        SharedPreferences.setMockInitialValues({});
        CookingFavs.resetForTests();
        ThemeController.I.debugReset(palette: cnThemes.first, dark: dark);
        AppSideController.I.debugSet(ja ? AppSide.ja : AppSide.fa);
        t.view.physicalSize = const Size(393, 851) * 2;
        t.view.devicePixelRatio = 2;
        addTearDown(t.view.reset);
        await t.runAsync(() => LearnPacks.load(ja ? 'cooking_ja' : 'cooking_fa'));
        await t.pumpWidget(MaterialApp(
          theme: CNTheme.dark(),
          debugShowCheckedModeBanner: false,
          locale: Locale(side),
          builder: (c, child) => Directionality(textDirection: ja ? TextDirection.ltr : TextDirection.rtl, child: child!),
          home: ja ? const CookingScreenJa() : const CookingScreen(),
        ));
        for (var i = 0; i < 30 && find.byKey(const Key('cooking-list')).evaluate().isEmpty; i++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
          await t.pump();
        }
        expect(find.byKey(const Key('cooking-list')), findsOneWidget);
        await frames(t, 15);
        await save(t, '${side}_phone_${tag}_1_list');
        // sweets only
        await t.tap(find.byKey(const Key('cooking-cat-sweet')));
        await real(t);
        await frames(t, 6);
        await save(t, '${side}_phone_${tag}_2_sweets');
        await t.tap(find.byKey(const Key('cooking-cat-sweet')));
        await real(t);
        // a recipe: fa tempura, ja chelow (rice with tahdig)
        final (id, q) = ja ? ('ir.chelow', 'chelow') : ('jp.tempura', 'tempura');
        await t.enterText(find.byType(TextField), q);
        await t.pump(const Duration(milliseconds: 300));
        await real(t);
        await t.tap(find.byKey(Key('recipe-$id')));
        await frames(t, 12);
        await save(t, '${side}_phone_${tag}_3_detail');
        final pos = t.state<ScrollableState>(find.descendant(of: find.byKey(const Key('recipe-detail')), matching: find.byType(Scrollable)).first).position;
        await t.scrollUntilVisible(find.byKey(const Key('serves-plus')), 200, scrollable: find.descendant(of: find.byKey(const Key('recipe-detail')), matching: find.byType(Scrollable)).first);
        pos.jumpTo(pos.pixels + 180);
        await t.tap(find.byKey(const Key('serves-plus')));
        await frames(t, 6);
        await save(t, '${side}_phone_${tag}_4_ingredients');
        await t.scrollUntilVisible(find.byKey(const Key('step-mode')), 200, scrollable: find.descendant(of: find.byKey(const Key('recipe-detail')), matching: find.byType(Scrollable)).first);
        pos.jumpTo(pos.pixels + 260);
        await frames(t, 6);
        await save(t, '${side}_phone_${tag}_5_steps');
        pos.jumpTo(pos.maxScrollExtent);
        await frames(t, 6);
        await save(t, '${side}_phone_${tag}_6_tips_sources');
        // step mode on the first step that has a timer, started
        pos.jumpTo(0);
        await frames(t, 3);
        await t.scrollUntilVisible(find.byKey(const Key('step-mode')), 200, scrollable: find.descendant(of: find.byKey(const Key('recipe-detail')), matching: find.byType(Scrollable)).first);
        await t.tap(find.byKey(const Key('step-mode')));
        await frames(t, 8);
        for (var i = 0; i < 8 && find.byKey(const Key('step-timer')).evaluate().isEmpty; i++) {
          await t.tap(find.byKey(const Key('step-next')));
          await frames(t, 3);
        }
        await t.tap(find.byKey(const Key('timer-toggle')));
        await t.pump(const Duration(seconds: 5));
        await frames(t, 3);
        await save(t, '${side}_phone_${tag}_7_stepmode');
        await t.tap(find.byKey(const Key('timer-toggle')));
        await frames(t, 2);
      });
    }
  }
}
