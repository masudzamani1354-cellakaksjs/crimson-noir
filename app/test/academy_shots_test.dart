// Screenshots of every new Academy screen, BOTH sides (Persian-speaker /learn/..., Japanese-speaker /ja/learn/...),
// rendered with the real fonts in two palettes, light and dark, at phone and desktop sizes; plus a few opened
// sub-pages (an encyclopedia entry with its beliefs, a culture topic, a letter with its writing animation, a test
// question). Skipped unless CN_SCREENSHOTS=1. Output: CN_SHOTS_DIR (default build/academy_shots).
//   CN_SCREENSHOTS=1 CN_SHOTS_DIR=/workspace/work/shots/academy flutter test test/academy_shots_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/themes/registry.dart';
import 'package:crimson_noir/app/themes/theme_controller.dart';
import 'package:crimson_noir/core/platform/desktop.dart';
import 'package:crimson_noir/features/learn/learn_pack.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/core/widgets/cn_widgets.dart' show CNLoader;
import 'package:crimson_noir/core/widgets/ja_text.dart';
import 'package:crimson_noir/features/voice/content.dart';
import 'package:crimson_noir/romaji/romaji_engine.dart';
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
  final dir = Platform.environment['CN_SHOTS_DIR'] ?? 'build/academy_shots';

  setUpAll(() async {
    if (!on) return;
    await _loadFont('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Medium.ttf', 'assets/fonts/Vazirmatn-Bold.ttf']);
    await _loadFont('NotoSansJP', ['assets/fonts/NotoSansJP-Regular.ttf', 'assets/fonts/NotoSansJP-Bold.ttf']);
    await _loadFont('MaterialIcons', ['${Platform.environment['FLUTTER_ROOT'] ?? '/workspace/tools/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    Directory(dir).createSync(recursive: true);
  });

  Future<void> shot(WidgetTester t, String route, String name, {required bool desktop, Future<void> Function()? act, AppSide? side}) async {
    final size = desktop ? const Size(1280, 800) : const Size(393, 851);
    final dpr = desktop ? 1.0 : 2.0;
    t.view.physicalSize = size * dpr;
    t.view.devicePixelRatio = dpr;
    addTearDown(t.view.reset);
    debugHostOs = desktop ? 'linux' : 'android';
    addTearDown(() => debugHostOs = 'android');
    // pack futures cached by an earlier test belong to that test's zone: load again inside this one
    ContentStore.clear();
    LearnPacks.clearForTests();
    await t.runAsync(() async => buildTestEnv());
    // the real on-device romaji engine (buildTestEnv puts a placeholder converter in)
    RomajiMemo.clear();
    RomajiMemo.converter = RomajiEngine.instance.convert;
    final s = side ?? (route.startsWith('/ja/') ? AppSide.ja : AppSide.fa);
    AppSideController.I.debugSet(s);
    addTearDown(() => AppSideController.I.debugSet(AppSide.fa));
    await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: route)));
    // packs are decoded off the UI thread: wait (real time) until no loader is left
    for (var k = 0; k < 30; k++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
      await _frames(t, 3);
      if (k >= 2 && find.byType(CNLoader).evaluate().isEmpty) break;
    }
    await _frames(t, 25);
    if (act != null) {
      await act();
      for (var k = 0; k < 20; k++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
        await _frames(t, 3);
        if (k >= 1 && find.byType(CNLoader).evaluate().isEmpty) break;
      }
      await _frames(t, 30);
    }
    final img = await captureImage(find.byType(MaterialApp).evaluate().first);
    await t.runAsync(() async {
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
    await t.pumpWidget(const SizedBox());
    await _frames(t, 5);
  }

  const routes = {
    'fa_particles': '/learn/particles',
    'fa_verbs': '/learn/verbs',
    'fa_keigo': '/learn/keigo',
    'fa_culture': '/learn/culture',
    'fa_ency': '/learn/ency',
    'fa_exams': '/learn/exams',
    'ja_culture': '/ja/learn/culture',
    'ja_ency': '/ja/learn/ency',
    'ja_exams': '/ja/learn/exams',
    'ja_alphabet': '/ja/learn/alphabet',
    'ja_writing': '/ja/learn/writing',
    'ja_taarof': '/ja/learn/taarof',
    'ja_verbs': '/ja/learn/verbs',
    'ja_preps': '/ja/learn/preps',
    'ja_grammar': '/ja/learn/grammar',
  };
  // crimson_noir (phone + desktop), ocean and miku (phone)
  final palettes = [cnThemes.first, cnThemes.firstWhere((p) => p.id.contains('ocean'), orElse: () => cnThemes.last), cnThemes.firstWhere((p) => p.id == 'miku', orElse: () => cnThemes[1])];

  for (final e in routes.entries) {
    for (final p in palettes) {
      for (final dark in [true, false]) {
        for (final desktop in [false, true]) {
          if (desktop && p != palettes.first) continue; // desktop: first palette, light + dark
          testWidgets('${e.key} ${p.id} ${dark ? 'dark' : 'light'} ${desktop ? 'desktop' : 'phone'}', (t) async {
            ThemeController.I.debugReset(palette: p, dark: dark);
            await shot(t, e.value, '${e.key}__${p.id}_${dark ? 'dark' : 'light'}_${desktop ? 'desktop' : 'phone'}', desktop: desktop);
            ThemeController.I.debugReset();
          }, skip: !on);
        }
      }
    }
  }

  Future<void> tapKey(WidgetTester t, String k) async {
    await t.tap(find.byKey(Key(k)).first);
    await _frames(t, 20);
  }

  for (final dark in [true, false]) {
    final m = dark ? 'dark' : 'light';
    // the Persian side reads about JAPAN (origin jp), the Japanese side about IRAN (ency v2)
    testWidgets('open: fugu entry $m', (t) async {
      ThemeController.I.debugReset(dark: dark);
      await shot(t, '/learn/ency', 'fa_ency_fugu_$m', desktop: false, act: () async {
        await t.enterText(find.byType(TextField).first, 'فوگو');
        await _frames(t, 5);
        await tapKey(t, 'ency-fugu');
      });
    }, skip: !on);
    testWidgets('open: beliefs tab $m', (t) async {
      ThemeController.I.debugReset(dark: dark);
      await shot(t, '/learn/ency', 'fa_ency_beliefs_$m', desktop: false, act: () => tapKey(t, 'ency-beliefs-tab'));
    }, skip: !on);
    testWidgets('open: ja ency anbarnesa $m', (t) async {
      ThemeController.I.debugReset(dark: dark);
      await shot(t, '/ja/learn/ency', 'ja_ency_anbarnesa_$m', desktop: false, act: () async {
        await t.enterText(find.byType(TextField).first, 'アンバル');
        await _frames(t, 5);
        await tapKey(t, 'ency-anbarnesa');
      });
    }, skip: !on);
    testWidgets('open: letter ش $m', (t) async {
      ThemeController.I.debugReset(dark: dark);
      await shot(t, '/ja/learn/alphabet', 'ja_letter_shin_$m', desktop: false, act: () => tapKey(t, 'faletter-15'));
    }, skip: !on);
    testWidgets('open: N5 stage 1 $m', (t) async {
      ThemeController.I.debugReset(dark: dark);
      await shot(t, '/learn/exams', 'fa_exam_N5_stage1_$m', desktop: false, act: () async {
        await tapKey(t, 'stage-N5-0');
        for (var k = 0; k < 8; k++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
          await _frames(t, 3);
        }
      });
    }, skip: !on);
    testWidgets('open: Persian test stage $m', (t) async {
      ThemeController.I.debugReset(dark: dark);
      await shot(t, '/ja/learn/exams', 'ja_fatest_stage1_$m', desktop: false, act: () async {
        await tapKey(t, 'fastage-0-0');
        for (var k = 0; k < 5; k++) {
          await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
          await _frames(t, 3);
        }
      });
    }, skip: !on);
    testWidgets('academy hub fa $m', (t) async {
      ThemeController.I.debugReset(dark: dark);
      await shot(t, '/academy', 'fa_academy_hub_$m', desktop: false, side: AppSide.fa, act: () async {
        await t.scrollUntilVisible(find.byKey(const Key('learn-keigo')), 400, scrollable: find.byType(Scrollable).first);
      });
    }, skip: !on);
    testWidgets('academy hub ja $m', (t) async {
      ThemeController.I.debugReset(dark: dark);
      await shot(t, '/academy', 'ja_academy_hub_$m', desktop: false, side: AppSide.ja, act: () async {
        await t.scrollUntilVisible(find.byKey(const Key('learnja-preps')), 300, scrollable: find.byType(Scrollable).first);
      });
    }, skip: !on);
    testWidgets('academy hub ja desktop $m', (t) async {
      ThemeController.I.debugReset(dark: dark);
      await shot(t, '/academy', 'ja_academy_hub_${m}_desktop', desktop: true, side: AppSide.ja);
    }, skip: !on);
    testWidgets('open: taarof drill answered $m', (t) async {
      ThemeController.I.debugReset(dark: dark);
      await shot(t, '/ja/learn/taarof', 'ja_taarof_drill_$m', desktop: false, act: () async {
        await tapKey(t, 'taarof-tab-drill');
        await t.tap(find.descendant(of: find.byKey(const Key('taarofdrill-d0')), matching: find.textContaining('چقدر')));
        await _frames(t, 10);
      });
    }, skip: !on);
    testWidgets('open: preps quiz answered $m', (t) async {
      ThemeController.I.debugReset(dark: dark);
      await shot(t, '/ja/learn/preps', 'ja_preps_ra_quiz_$m', desktop: false, act: () async {
        await t.scrollUntilVisible(find.byKey(const Key('faquiz-ra-0')), 400, scrollable: find.byType(Scrollable).first);
        await t.tap(find.descendant(of: find.byKey(const Key('faquiz-ra-0')), matching: find.byKey(const ValueKey('mcq-1'))));
        await _frames(t, 10);
      });
    }, skip: !on);
    testWidgets('open: culture taarof topic $m', (t) async {
      ThemeController.I.debugReset(dark: dark);
      await shot(t, '/learn/culture', 'fa_culture_taarof_$m', desktop: false, act: () async {
        await t.tap(find.textContaining('تعارف ایرانی').first);
        await _frames(t, 20);
      });
    }, skip: !on);
  }
}
