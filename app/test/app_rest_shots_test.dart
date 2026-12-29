// app-rest screenshots (2026-12-30), phone 393×851, both sides, dark + light: home, course, academy, downloads
// (with the Linux offline speech packs + their consent dialog, and the Windows speech note), voice settings, update,
// conversation, AI, encyclopedia, Sentence DNA, settings. Real fonts. Skipped unless CN_SCREENSHOTS=1.
//   CN_SCREENSHOTS=1 CN_SHOTS_DIR=build/app_rest_shots flutter test test/app_rest_shots_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/audio/packs.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/core/platform/desktop.dart';
import 'package:crimson_noir/features/learn/learn_pack.dart';
import 'package:crimson_noir/features/study/learn_core.dart';
import 'package:crimson_noir/features/study/srs.dart';
import 'package:crimson_noir/features/translator/translator_controller.dart';
import 'package:crimson_noir/features/voice/content.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';
import 'learn_fixtures.dart';

Future<void> _loadFont(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    if (File(f).existsSync()) l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

Future<void> _settle(WidgetTester t, [int n = 20]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));
    await t.pump(const Duration(milliseconds: 80));
  }
}

class _NoBackend implements PackBackend {
  @override
  Future<bool> installed(PackFile f) async => f.name == '0.vvm';
  @override
  Future<void> fetch(PackFile f, void Function(double) progress) async {}
  @override
  Future<void> remove(PackFile f) async {}
}

void main() {
  final on = Platform.environment['CN_SCREENSHOTS'] == '1';
  final dir = Platform.environment['CN_SHOTS_DIR'] ?? 'build/app_rest_shots';

  setUpAll(() async {
    if (!on) return;
    await _loadFont('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Medium.ttf', 'assets/fonts/Vazirmatn-Bold.ttf']);
    await _loadFont('NotoSansJP', ['assets/fonts/NotoSansJP-Regular.ttf', 'assets/fonts/NotoSansJP-Bold.ttf']);
    await _loadFont('MaterialIcons', ['${Platform.environment['FLUTTER_ROOT'] ?? '/tmp/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    Directory(dir).createSync(recursive: true);
  });
  setUp(() {
    // A pack future cached by an earlier test belongs to that test's (finished) fake-async zone: a screen that gets
    // it never sees it complete and stays on the spinner. Load again inside each test (the 08_ency shots after the
    // first one showed only the loader).
    ContentStore.clear();
    LearnPacks.clearForTests();
    LearnService.I.apiOverride = FakeLearnApi();
    LearnCache.inMemory();
    SrsStore.inMemory();
  });
  tearDown(() {
    ThemeController.I.debugReset();
    AppSideController.I.debugSet(AppSide.fa);
    LearnPrefs.side.value = LearnerSide.fa;
    LearnService.I.apiOverride = null;
    debugHostOs = null;
  });

  Future<void> save(WidgetTester t, String name) async {
    final img = await captureImage(find.byType(MaterialApp).evaluate().first);
    await t.runAsync(() async {
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  Future<void> view(WidgetTester t, {required bool dark, required AppSide side}) async {
    const dpr = 2.0;
    t.view.physicalSize = const Size(393, 851) * dpr;
    t.view.devicePixelRatio = dpr;
    t.view.viewPadding = const FakeViewPadding(top: 24 * dpr, bottom: 24 * dpr);
    t.view.padding = const FakeViewPadding(top: 24 * dpr, bottom: 24 * dpr);
    addTearDown(t.view.reset);
    await t.runAsync(() async => buildTestEnv(prefs: {'theme_dark': dark}));
    ThemeController.I.debugReset(dark: dark);
    AppSideController.I.debugSet(side, chosen: true);
    LearnPrefs.side.value = side == AppSide.ja ? LearnerSide.ja : LearnerSide.fa;
    useFixtureEngine();
    TranslatorController.resetShared();
  }

  Future<void> open(WidgetTester t, String location, {Finder? until}) async {
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: location)));
    await _settle(t);
    // big packs (the encyclopedia, 1.5 MB) can take longer on a busy runner
    for (var i = 0; until != null && i < 60 && until.evaluate().isEmpty; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  for (final side in AppSide.values) {
    for (final dark in [true, false]) {
      final tg = '${side.name}_${dark ? 'dark' : 'light'}';
      final ja = side == AppSide.ja;

      testWidgets('screens $tg', (t) async {
        await view(t, dark: dark, side: side);
        final routes = <(String, String)>[
          ('home', '/'),
          ('course', '/course'),
          ('academy', '/academy'),
          ('voice', '/voice'),
          ('update', '/update'),
          ('conversation', '/conversation'),
          ('ai', ja ? '/ja/ai' : '/ai'),
          ('ency', ja ? '/ja/learn/ency' : '/learn/ency'),
          ('dna', '/study/dna?text=${Uri.encodeComponent(ja ? kDnaFa : kDnaJa)}'),
          ('settings', '/settings'),
        ];
        for (final (i, (name, route)) in routes.indexed) {
          await open(t, route, until: name == 'ency' ? find.byKey(const Key('ency-cat-history')) : null);
          if (name == 'ency') expect(find.byKey(const Key('ency-cat-history')), findsOneWidget, reason: '$tg encyclopedia loaded');
          await save(t, '${tg}_${(i + 1).toString().padLeft(2, '0')}_$name');
        }
        expect(t.takeException(), isNull);
      }, skip: !on);

      testWidgets('downloads $tg', (t) async {
        await view(t, dark: dark, side: side);
        // Linux build: the offline speech packs (TinyASR) are listed; tapping one asks first
        debugHostOs = 'linux';
        PackManager.instance = PackManager(backend: _NoBackend(), packs: [...kDownloadPacks.where((p) => !p.id.startsWith('asr-')), asrPack('fa'), asrPack('ja')]);
        await open(t, '/packs');
        await save(t, '${tg}_20_packs_linux');
        final card = find.byKey(Key('pack-${ja ? 'asr-offline-fa' : 'asr-offline-ja'}'));
        await t.scrollUntilVisible(card, 300, scrollable: find.byType(Scrollable).first);
        await _settle(t, 6);
        await save(t, '${tg}_21_packs_linux_asr');
        final btn = find.byKey(Key('pack-download-${ja ? 'asr-offline-fa' : 'asr-offline-ja'}'));
        if (btn.evaluate().isNotEmpty) {
          await t.tap(btn.first, warnIfMissed: false);
          await _settle(t, 8);
          await save(t, '${tg}_22_asr_consent');
          final no = find.byKey(const Key('asr-consent-no'));
          if (no.evaluate().isNotEmpty) await t.tap(no);
          await _settle(t, 4);
        }
        // Windows build: the note about Windows' own speech packs
        debugHostOs = 'windows';
        PackManager.instance = PackManager(backend: _NoBackend(), packs: [...kDownloadPacks.where((p) => !p.id.startsWith('asr-'))]);
        await open(t, '/packs');
        await save(t, '${tg}_23_packs_windows');
        expect(t.takeException(), isNull);
      }, skip: !on);
    }
  }
}
