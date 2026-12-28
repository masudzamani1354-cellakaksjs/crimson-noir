// cn-rest screenshots (2026-12-28), phone 393×851, dark and light:
//   Japanese side — Persian phrasebook, dialogues (list + one dialogue), listening question (answered), letter
//   writing test (graded), taarof drill + preposition quiz explanations (furigana above the kanji), Persian dictionary
//   (search + entry);
//   Persian side — the kinaye detail (source notes RTL with «JMdict» isolated).
// Skipped unless CN_SCREENSHOTS=1; output CN_SHOTS_DIR (default build/rest_shots).
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/fa_dict/fa_dict.dart';
import 'package:crimson_noir/features/fa_dict/fa_dict_screen.dart';
import 'package:crimson_noir/features/learn/exams/exam_builder.dart';
import 'package:crimson_noir/features/learn/exams/exam_screen.dart';
import 'package:crimson_noir/features/learn/fa/fa_course_screen.dart';
import 'package:crimson_noir/features/learn/fa/fa_grammar_screen.dart';
import 'package:crimson_noir/features/learn/fa/fa_phrases_screen.dart';
import 'package:crimson_noir/features/learn/fa/fa_write_quiz.dart';
import 'package:crimson_noir/features/learn/learn_pack.dart';
import 'package:crimson_noir/features/slang/slang_screen.dart';
import 'package:crimson_noir/features/slang/slang_store.dart';
import 'package:crimson_noir/features/voice/content.dart';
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
  final dir = Platform.environment['CN_SHOTS_DIR'] ?? 'build/rest_shots';
  late SlangStore store;

  setUpAll(() async {
    if (!on) return;
    await _font('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Medium.ttf', 'assets/fonts/Vazirmatn-Bold.ttf']);
    await _font('NotoSansJP', ['assets/fonts/NotoSansJP-Regular.ttf', 'assets/fonts/NotoSansJP-Bold.ttf']);
    await _font('MaterialIcons', ['${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    SharedPreferences.setMockInitialValues({});
    ContentStore.bundle = DiskBundle();
    final tmp = Directory.systemTemp.createTempSync('cn-rest-shots-');
    store = SlangStore(bundle: DiskBundle(), supportDir: () async => tmp, baseUrl: () => '', fetch: (u) async => throw StateError('offline'));
    for (final n in SlangStore.packs) {
      await store.load(n);
    }
    await store.favorites();
    FaDictWorker.loadAsset = () async => File('assets/content/fa_dict.json.gz').readAsBytesSync();
    FaDictWorker.useIsolate = false;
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

  Future<void> show(WidgetTester t, AppSide side, Widget w) async {
    AppSideController.I.debugSet(side);
    ContentStore.clear();
    LearnPacks.clearForTests();
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(MaterialApp(theme: CNTheme.dark(), debugShowCheckedModeBanner: false, home: Directionality(textDirection: side.textDirection, child: w)));
    for (var k = 0; k < 12; k++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await frames(t, 3);
    }
  }

  Map<String, dynamic> pack(String n) => jsonDecode(File('assets/content/$n.json').readAsStringSync()) as Map<String, dynamic>;

  for (final dark in [true, false]) {
    final mode = dark ? 'dark' : 'light';
    testWidgets('phone $mode', (t) async {
      ThemeController.I.debugReset(dark: dark);
      t.view.physicalSize = const Size(393, 851) * 2;
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      var n = 0;
      String id(String rest) => 'phone_${mode}_${(++n).toString().padLeft(2, '0')}_$rest';

      // ── Japanese side
      await show(t, AppSide.ja, const FaPhrasebookScreen());
      await save(t, id('ja-side_phrasebook_basics'));
      await t.tap(find.byKey(const Key('faphr-tab-bazaar')));
      await frames(t, 8);
      await t.drag(find.byType(ListView).last, const Offset(0, -260));
      await frames(t, 4);
      await save(t, id('ja-side_phrasebook_bazaar'));

      await show(t, AppSide.ja, const FaDialoguesScreen());
      await save(t, id('ja-side_dialogues_list'));
      await t.tap(find.byKey(const Key('fadlg-taxi')));
      await frames(t, 10);
      await save(t, id('ja-side_dialogue_taxi'));

      final listen = faListenQs(pack('fa_phrases'), 0, Random(4), 3);
      await show(t, AppSide.ja, ExamRunScreen(title: '聞き取り', scoreKey: 'shots', ja: true, load: () async => listen));
      await save(t, id('ja-side_test_listening'));
      await t.tap(find.byKey(const ValueKey('mcq-0')));
      await frames(t, 6);
      await save(t, id('ja-side_test_listening_answered'));

      await show(t, AppSide.ja, const FaWriteQuizScreen(seed: 2));
      final pad = t.getRect(find.byKey(const Key('writeq-pad')));
      final g = await t.startGesture(pad.center + const Offset(60, -40));
      for (var k = 0; k < 12; k++) {
        await g.moveBy(const Offset(-10, 6));
      }
      await g.up();
      await frames(t, 3);
      await t.tap(find.byKey(const Key('writeq-grade')));
      await frames(t, 6);
      await save(t, id('ja-side_write_test_graded'));

      await show(t, AppSide.ja, const FaTaarofScreen());
      await t.tap(find.byKey(const Key('taarof-tab-drill')));
      await frames(t, 10);
      await t.tap(find.descendant(of: find.byKey(const Key('taarofdrill-d0')), matching: find.textContaining('چقدر')));
      await frames(t, 6);
      await save(t, id('ja-side_taarof_drill_explanation'));

      await show(t, AppSide.ja, const FaPrepsScreen());
      final card = find.byKey(const Key('faquiz-be-0'));
      await t.ensureVisible(card);
      await frames(t, 3);
      await t.tap(find.descendant(of: card, matching: find.byKey(const ValueKey('mcq-0'))));
      await frames(t, 6);
      await t.ensureVisible(card);
      await frames(t, 3);
      await save(t, id('ja-side_preps_quiz_explanation'));

      FaDictWorker.instance.resetForTests();
      await show(t, AppSide.ja, const FaDictScreen());
      await t.runAsync(() => FaDictWorker.instance.start());
      await frames(t, 3);
      await save(t, id('ja-side_fadict_empty'));
      await t.enterText(find.byKey(const Key('fadict-search')), 'دوست');
      await frames(t, 3);
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await frames(t, 3);
      await save(t, id('ja-side_fadict_search'));
      await t.tap(find.byKey(const Key('fadict-hit-0')));
      await frames(t, 10);
      await save(t, id('ja-side_fadict_entry'));

      // ── Persian side: kinaye detail with the source notes
      await show(t, AppSide.fa, SlangScreen(key: UniqueKey(), store: store, section: 'kinaye'));
      await t.enterText(find.byKey(const Key('slang-search')), 'へそが茶');
      await frames(t, 4);
      await t.tap(find.byKey(const Key('slang-word')).first);
      await frames(t, 10);
      await save(t, id('fa-side_kinaye_detail_notes'));
      AppSideController.I.debugSet(AppSide.fa);
    }, skip: !on);
  }
}
