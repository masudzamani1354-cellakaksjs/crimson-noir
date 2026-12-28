// proverbs-5 screenshots: phone (393×851), dark and light, both sides — the bigger Persian proverb / کنایه lists with the
// honest counts, an AI-only proverb before and after the AI explanation (a MOCKED /v1/explain_idiom answer, never a real
// call), a کنایه with Dehkhoda's Persian meaning and its citation, and on the Persian side a Japanese idiom with the
// Persian AI explanation and a proverb with its new en.wiktionary equivalent. Skipped unless CN_SCREENSHOTS=1; output
// CN_SHOTS_DIR (default build/proverbs5_shots).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/slang/idiom_ai.dart';
import 'package:crimson_noir/features/slang/slang_screen.dart';
import 'package:crimson_noir/features/slang/slang_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'proverbs5_test.dart' show FakeIdiomApi, mockFaAnswer, mockJaAnswer;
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
  final dir = Platform.environment['CN_SHOTS_DIR'] ?? 'build/proverbs5_shots';
  late SlangStore store;

  setUpAll(() async {
    if (!on) return;
    await _font('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Medium.ttf', 'assets/fonts/Vazirmatn-Bold.ttf']);
    await _font('NotoSansJP', ['assets/fonts/NotoSansJP-Regular.ttf', 'assets/fonts/NotoSansJP-Bold.ttf']);
    await _font('MaterialIcons', ['${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    SharedPreferences.setMockInitialValues({});
    final tmp = Directory.systemTemp.createTempSync('cn-proverbs5-shots-');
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
    IdiomAiService.I.apiOverride = null;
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

  Future<void> open(WidgetTester t, AppSide side, String section, String query) async {
    AppSideController.I.debugSet(side);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(MaterialApp(
      theme: CNTheme.dark(),
      debugShowCheckedModeBanner: false,
      home: Directionality(textDirection: side.textDirection, child: SlangScreen(key: UniqueKey(), store: store, section: section)),
    ));
    await frames(t, 12);
    if (query.isNotEmpty) {
      await t.enterText(find.byKey(const Key('slang-search')), query);
      await frames(t, 6);
    }
  }

  Future<void> openDetail(WidgetTester t) async {
    await t.tap(find.byKey(const Key('slang-word')).first);
    await frames(t, 10);
  }

  Future<void> scrollToAi(WidgetTester t) async {
    await t.ensureVisible(find.byKey(const Key('idiom-ai-button')));
    await frames(t, 3);
  }

  Future<void> tapAi(WidgetTester t) async {
    await t.tap(find.byKey(const Key('idiom-ai-button')));
    await frames(t, 8);
    await t.ensureVisible(find.byKey(const Key('idiom-ai-answer')));
    await frames(t, 4);
  }

  Future<void> close(WidgetTester t) async {
    Navigator.of(t.element(find.byKey(const Key('slang-detail')))).pop();
    await frames(t, 6);
  }

  for (final dark in [true, false]) {
    final mode = dark ? 'dark' : 'light';
    testWidgets('phone $mode', (t) async {
      ThemeController.I.debugReset(dark: dark);
      t.view.physicalSize = const Size(393, 851) * 2;
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      var n = 0;
      String id(String rest) => 'phone_${mode}_${(++n).toString().padLeft(2, '0')}_$rest';
      IdiomAiService.I.debugClear();
      IdiomAiService.I.apiOverride = FakeIdiomApi(answer: mockJaAnswer());

      // Japanese side: Persian proverbs (2000) and کنایه
      await open(t, AppSide.ja, 'proverb', '');
      await save(t, id('ja-side_proverb_list'));
      final p = store.pack('proverb-fa')!;
      final aiOnly = p.entries.firstWhere((e) => !e.hasSourcedMeaning && e.word.startsWith('آب که از سر'), orElse: () => p.entries.firstWhere((e) => !e.hasSourcedMeaning));
      await open(t, AppSide.ja, 'proverb', aiOnly.word);
      await openDetail(t);
      await save(t, id('ja-side_proverb_ai-only_detail'));
      await scrollToAi(t);
      await tapAi(t);
      await save(t, id('ja-side_proverb_ai-explanation_mocked'));
      await close(t);
      await open(t, AppSide.ja, 'kinaye', '');
      await save(t, id('ja-side_kinaye_list'));
      final k = store.pack('kinaye-fa')!;
      final dk = k.entries.firstWhere((e) => e.meaning.isEmpty && (e.faMeaningSrc?.name.contains('دهخدا') ?? false) && e.word.contains('انگشت'),
          orElse: () => k.entries.firstWhere((e) => e.meaning.isEmpty && (e.faMeaningSrc?.name.contains('دهخدا') ?? false)));
      await open(t, AppSide.ja, 'kinaye', dk.word);
      await openDetail(t);
      await save(t, id('ja-side_kinaye_dehkhoda_detail'));
      await close(t);

      // Persian side: Japanese idioms/proverbs with the Persian AI explanation
      IdiomAiService.I.apiOverride = FakeIdiomApi(answer: mockFaAnswer());
      await open(t, AppSide.fa, 'kinaye', 'ねこにこばん');
      await openDetail(t);
      await scrollToAi(t);
      await save(t, id('fa-side_kinaye_ai-button'));
      await tapAi(t);
      await save(t, id('fa-side_kinaye_ai-explanation_mocked'));
      await close(t);
      await open(t, AppSide.fa, 'proverb', 'ときはかねなり');
      await openDetail(t);
      await save(t, id('fa-side_proverb_enwikt-equiv_detail'));
      await close(t);
      await open(t, AppSide.fa, 'proverb', '');
      await save(t, id('fa-side_proverb_list'));
      AppSideController.I.debugSet(AppSide.fa);
    }, skip: !on);
  }
}
