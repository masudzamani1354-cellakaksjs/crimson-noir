// Screenshots of «قوانین ژاپن» (Persian side) and 「イランの法律」 (Japanese side) for review: phone (393×851), dark and
// light, two palettes, list + filtered list + entry detail (top and comparison/sources), with the real fonts.
// Skipped unless CN_SCREENSHOTS=1; output CN_SHOTS_DIR (default build/laws_shots).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/laws/laws_screen.dart';
import 'package:crimson_noir/features/learn/learn_pack.dart';
import 'package:crimson_noir/features/voice/content.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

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
  final dir = Platform.environment['CN_SHOTS_DIR'] ?? 'build/laws_shots';

  setUpAll(() async {
    if (!on) return;
    await _font('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Medium.ttf', 'assets/fonts/Vazirmatn-Bold.ttf']);
    await _font('NotoSansJP', ['assets/fonts/NotoSansJP-Regular.ttf', 'assets/fonts/NotoSansJP-Bold.ttf']);
    await _font('MaterialIcons', ['${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    ContentStore.bundle = _DiskBundle();
    final tmp = Directory.systemTemp.createTempSync('cn-laws-shots-');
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

  Future<void> save(WidgetTester t, String name) async {
    final img = await captureImage(find.byType(MaterialApp).evaluate().first);
    await t.runAsync(() async {
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  Future<void> load(WidgetTester t) async {
    await t.runAsync(() async {
      await LearnPacks.load('laws_fa');
      await LearnPacks.load('laws_ja');
    });
  }

  final palettes = [cnThemes.first, cnThemes.firstWhere((p) => p.id.contains('ocean'), orElse: () => cnThemes.last)];
  for (final p in palettes) {
    for (final dark in [true, false]) {
      final tag = '${p.id}_${dark ? 'dark' : 'light'}';
      for (final ja in [false, true]) {
        final side = ja ? 'ja' : 'fa';
        testWidgets('phone $tag $side', (t) async {
          if (!on) return;
          ThemeController.I.debugReset(palette: p, dark: dark);
          AppSideController.I.debugSet(ja ? AppSide.ja : AppSide.fa);
          t.view.physicalSize = const Size(393, 851) * 2;
          t.view.devicePixelRatio = 2;
          addTearDown(t.view.reset);
          await load(t);
          await t.pumpWidget(MaterialApp(
            theme: CNTheme.dark(),
            debugShowCheckedModeBanner: false,
            locale: Locale(side),
            builder: (c, child) => Directionality(textDirection: ja ? TextDirection.ltr : TextDirection.rtl, child: child!),
            home: ja ? const LawsScreenJa() : const LawsScreen(),
          ));
          // PackBuilder's load does real file I/O: let it finish outside the fake clock
          for (var i = 0; i < 20 && find.byKey(const Key('laws-list')).evaluate().isEmpty; i++) {
            await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
            await t.pump();
          }
          expect(find.byKey(const Key('laws-list')), findsOneWidget);
          await frames(t, 15);
          await save(t, '${side}_phone_${tag}_1_list');
          // a category
          await t.ensureVisible(find.byKey(const Key('laws-cat-substances')));
          await t.pump();
          await t.tap(find.byKey(const Key('laws-cat-substances')));
          await frames(t, 8);
          await save(t, '${side}_phone_${tag}_2_substances');
          // detail of the drugs entry
          final id = ja ? 'ir.drugs' : 'jp.drugs';
          await t.tap(find.byKey(Key('law-$id')));
          await frames(t, 10);
          await save(t, '${side}_phone_${tag}_3_detail');
          // scroll to the comparison and the sources
          final pos = t.state<ScrollableState>(find.descendant(of: find.byKey(Key('law-detail-$id')), matching: find.byType(Scrollable)).first).position;
          pos.jumpTo(pos.maxScrollExtent * 0.62);
          await frames(t, 6);
          await save(t, '${side}_phone_${tag}_4_compare');
          pos.jumpTo(pos.maxScrollExtent);
          await frames(t, 6);
          await save(t, '${side}_phone_${tag}_5_sources');
          // an entry with history (fa: cannabis before 2024) or a pending change (ja: hijab)
          Navigator.of(t.element(find.byKey(Key('law-detail-$id')))).pop();
          await frames(t, 6);
          await t.ensureVisible(find.byKey(const Key('laws-cat-all')));
          await t.pump();
          await t.tap(find.byKey(const Key('laws-cat-all')));
          await frames(t, 4);
          await t.enterText(find.byType(TextField), ja ? 'ヒジャブ' : 'حشیش');
          await frames(t, 6);
          final id2 = ja ? 'ir.dress' : 'jp.cannabis';
          await t.tap(find.byKey(Key('law-$id2')));
          await frames(t, 10);
          await save(t, '${side}_phone_${tag}_6_$id2');
        });
      }
    }
  }
}
