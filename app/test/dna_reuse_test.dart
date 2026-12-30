// Sentence DNA reused across the app (2026-12-31): the shared sheet (dna_sheet.dart) and its entry points —
// translator results (both directions), «جمله‌ی خودم», lesson examples / conversation lines / exercise feedback
// (TDna, LearnExample, FaLine), the sentence actions, and the one-line hook the AI tab uses. Both sides, the side's
// UI language. With CN_SCREENSHOTS=1 it also writes screenshots (phone 393×851, dark + light, both sides):
//   CN_SCREENSHOTS=1 CN_SHOTS_DIR=build/dna_shots flutter test test/dna_reuse_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/core/models/models.dart';
import 'package:crimson_noir/features/course/course_widgets.dart' show TDna;
import 'package:crimson_noir/features/learn/fa/fa_course_screen.dart' show FaLine;
import 'package:crimson_noir/features/learn/learn_widgets.dart' show LearnExample;
import 'package:crimson_noir/features/study/dna_sheet.dart';
import 'package:crimson_noir/features/study/learn_core.dart';
import 'package:crimson_noir/features/study/srs.dart';
import 'package:crimson_noir/features/study/study_entry.dart';
import 'package:crimson_noir/features/translation_details/result_view.dart';
import 'package:crimson_noir/features/translator/translator_controller.dart';
import 'package:crimson_noir/features/voice/custom_practice_screen.dart';
import 'package:crimson_noir/features/voice/my_sentence_ja_screen.dart';
import 'package:crimson_noir/core/mode/side_features.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'helpers.dart';
import 'learn_fixtures.dart';

Future<void> _settle(WidgetTester t, [int n = 24]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));
    await t.pump(const Duration(milliseconds: 60));
  }
}

Future<void> _loadFont(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    if (File(f).existsSync()) l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

void main() {
  final shots = Platform.environment['CN_SCREENSHOTS'] == '1';
  final dir = Platform.environment['CN_SHOTS_DIR'] ?? 'build/dna_shots';
  late FakeLearnApi api;

  setUpAll(() async {
    if (!shots) return;
    await _loadFont('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Medium.ttf', 'assets/fonts/Vazirmatn-Bold.ttf']);
    await _loadFont('NotoSansJP', ['assets/fonts/NotoSansJP-Regular.ttf', 'assets/fonts/NotoSansJP-Bold.ttf']);
    await _loadFont('MaterialIcons', [
      '${Platform.environment['FLUTTER_ROOT'] ?? '/tmp/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    Directory(dir).createSync(recursive: true);
  });

  setUp(() {
    api = FakeLearnApi();
    LearnService.I.apiOverride = api;
    LearnCache.inMemory();
    SrsStore.inMemory();
    LearnPrefs.side.value = LearnerSide.fa;
    SrsPrefs.autoAdd.value = true;
  });
  tearDown(() {
    LearnService.I.apiOverride = null;
    ThemeController.I.debugReset();
    AppSideController.I.debugSet(AppSide.fa);
    LearnPrefs.side.value = LearnerSide.fa;
  });

  group('sentences and lines', () {
    test('dnaSentences: split on both scripts, junk dropped, capped at 300, no duplicates', () {
      expect(dnaSentences('猫が好きです。でも犬は嫌い！'), ['猫が好きです。', 'でも犬は嫌い！']);
      expect(dnaSentences('سلام. خوبی؟ من خوبم!'), ['سلام.', 'خوبی؟', 'من خوبم!']);
      expect(dnaSentences('「行こう」\n123 abc\n'), ['行こう']);
      expect(dnaSentences('猫。猫。'), ['猫。']);
      expect(dnaSentences('あ' * 400).single.length, kDnaMaxChars);
      expect(dnaSentences('only latin 123'), isEmpty);
      expect(dnaCanExplain('abc'), isFalse);
    });

    test('dnaIsTargetLine follows the side: Japanese lines on the Persian side, Persian lines on the Japanese side', () {
      LearnPrefs.side.value = LearnerSide.fa;
      expect(dnaIsTargetLine('猫が好きです。'), isTrue);
      expect(dnaIsTargetLine('این یعنی «猫» گربه است'), isFalse);
      LearnPrefs.side.value = LearnerSide.ja;
      expect(dnaIsTargetLine('کتاب‌های قشنگمو نمی‌خوندی؟'), isTrue);
      expect(dnaIsTargetLine('これは「کتاب」の意味です'), isFalse);
      expect(dnaIsTargetLine('a'), isFalse);
    });

    test('a decoded answer stays in memory for the session (instant reopen); a cache reset clears it', () async {
      expect(LearnService.I.peek('dna', kDnaJa, lang: 'ja', learner: 'fa'), isNull);
      await LearnService.I.fetch('dna', kDnaJa, lang: 'ja', learner: 'fa');
      expect(LearnService.I.peek('dna', kDnaJa, lang: 'ja', learner: 'fa'), isNotNull);
      await LearnService.I.fetch('dna', kDnaJa, lang: 'ja', learner: 'fa');
      expect(api.calls, 1);
      LearnCache.inMemory();
      expect(LearnService.I.peek('dna', kDnaJa, lang: 'ja', learner: 'fa'), isNull);
    });
  });

  // ------------------------------------------------------------------------------------------------ widgets
  Future<void> host(WidgetTester t, Widget body, {AppSide side = AppSide.fa, bool dark = true, Size size = const Size(393, 851)}) async {
    const dpr = 2.0;
    t.view.physicalSize = size * dpr;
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
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (c, s) => Scaffold(
            appBar: AppBar(title: const Text('DNA')),
            body: body,
          ),
        ),
        GoRoute(
          path: '/study/:tool',
          builder: (c, s) => Scaffold(body: Text('tool ${s.pathParameters['tool']}')),
        ),
      ],
    );
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(CrimsonNoirApp(router: router));
    await _settle(t, 10);
  }

  Future<void> save(WidgetTester t, String name) async {
    if (!shots) return;
    final img = await captureImage(find.byType(MaterialApp).evaluate().first);
    await t.runAsync(() async {
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  testWidgets('DnaButton opens the sheet (one request: tap-down prefetch and the sheet share it); close button closes', (t) async {
    await host(t, Center(child: DnaButton(kDnaJa, key: const Key('b'))));
    await t.tap(find.byKey(const Key('b')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 200)); // mid-animation: the sheet is rising
    expect(find.byKey(const Key('dna-sheet')), findsOneWidget);
    await _settle(t);
    expect(find.text('دی‌ان‌ای جمله'), findsOneWidget);
    expect(find.text('させ'), findsWidgets); // token chips of the DNA
    expect(api.calls, 1);
    expect(find.byKey(const Key('dna-to-tone')), findsOneWidget);
    expect(find.byKey(const Key('dna-to-pron')), findsOneWidget); // Japanese is what this side learns
    await t.tap(find.byKey(const Key('dna-sheet-close')));
    await _settle(t, 10);
    expect(find.byKey(const Key('dna-sheet')), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('several sentences → a picker; the second sentence gets its own DNA; drag down closes', (t) async {
    await host(t, Center(child: DnaChip('$kDnaJa\n$kDnaFa', key: const Key('c'))));
    await t.tap(find.byKey(const Key('c')));
    await _settle(t);
    expect(find.byKey(const Key('dna-sentence-picker')), findsOneWidget);
    expect(find.byKey(const Key('dna-pick-1')), findsOneWidget);
    await save(t, 'fa_dark_03_sheet_picker');
    await t.tap(find.byKey(const Key('dna-pick-1')));
    await _settle(t);
    expect(find.text('ketab-haye'), findsWidgets); // the Persian sentence's pieces with Finglish
    expect(find.byKey(const Key('dna-to-pron')), findsNothing); // Persian is not what the Persian side learns
    await t.drag(find.descendant(of: find.byKey(const Key('dna-sheet')), matching: find.text('دی‌ان‌ای جمله')), const Offset(0, 300));
    await _settle(t, 10);
    expect(find.byKey(const Key('dna-sheet')), findsNothing);
  });

  testWidgets('Japanese side: the sheet speaks Japanese and explains a Persian line', (t) async {
    await host(
      t,
      Center(child: DnaButton(kDnaFa, key: const Key('b'))),
      side: AppSide.ja,
    );
    await t.tap(find.byKey(const Key('b')));
    await _settle(t);
    expect(find.text('文のDNA'), findsOneWidget);
    expect(find.text('ketab-haye'), findsWidgets);
    expect(find.byKey(const Key('dna-to-pron')), findsOneWidget); // Persian is what this side learns
    expect(api.bodies.last, containsPair('learner', 'ja'));
    expect(t.takeException(), isNull);
  });

  testWidgets('entry points: lesson example, Persian line, course line, sentence actions, AI hook', (t) async {
    await host(
      t,
      ListView(
        padding: const EdgeInsets.all(16),
        children: [
          LearnExample(const {'ja': kDnaJa, 'fa': 'معلم نگذاشت بخورم.'}),
          const FaLine(fa: kDnaFa, latin: 'ketab-haye ghashangamo nemikhundi?', ja: 'きれいな本を読まなかったの？'),
          Row(
            children: [
              const Expanded(child: Text(kDnaJa)),
              TDna(kDnaJa, key: const Key('tdna')),
            ],
          ),
          const SentenceLearnActions(sentence: kDnaJa),
          withDnaAction(const Text(kDnaJa), kDnaJa),
          withDnaAction(const Text('only latin'), 'only latin'),
        ],
      ),
    );
    expect(find.byKey(const Key('example-dna')), findsOneWidget);
    expect(find.byKey(const Key('faline-dna')), findsOneWidget);
    expect(find.byKey(const Key('tdna')), findsOneWidget);
    expect(find.byKey(const Key('act-dna')), findsOneWidget);
    expect(find.byIcon(Icons.account_tree_rounded), findsNWidgets(5)); // 4 buttons + the act-dna chip; none on the Latin line
    await save(t, 'fa_dark_01_entry_points');
    await t.tap(find.byKey(const Key('act-dna')));
    await _settle(t);
    expect(find.byKey(const Key('dna-sheet')), findsOneWidget);
    await save(t, 'fa_dark_02_sheet_from_lesson');
    expect(t.takeException(), isNull);
  });

  testWidgets('translator result: DNA on the Japanese, the Persian and each paragraph (both directions)', (t) async {
    for (final dir in ['ja-fa', 'fa-ja']) {
      final text = dir == 'ja-fa' ? kDnaJa : kDnaFa;
      await host(
        t,
        SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: TranslationResultView(result: TranslationResult.fromJson(sampleResultJson(text, direction: dir))),
        ),
        size: const Size(393, 2400),
      );
      expect(find.byKey(const Key('result-dna-ja')), findsOneWidget, reason: dir);
      expect(find.byKey(const Key('result-dna-fa')), findsOneWidget, reason: dir);
      // «بند به بند» starts open for a Japanese source (one paragraph from Persian keeps it folded)
      if (dir == 'ja-fa') {
        expect(find.byKey(const Key('pair-dna-ja-0')), findsOneWidget, reason: dir);
        expect(find.byKey(const Key('pair-dna-fa-0')), findsOneWidget, reason: dir);
      }
    }
    await save(t, 'fa_dark_04_translator_result');
    expect(t.takeException(), isNull);
  });

  testWidgets('«جمله‌ی خودم»: DNA of the Japanese and of the Persian sentence', (t) async {
    await host(
      t,
      CustomPracticeScreen(
        converse: (b) async => {
          'japanese': kDnaJa,
          'persian': 'معلم نگذاشت بخورم.',
          'segments': [
            {'ja': kDnaJa, 'fa': 'معلم نگذاشت بخورم.'},
          ],
          'variants': [
            {'style': 'casual', 'label_fa': 'خودمانی', 'ja': '先生に食べさせてもらえなかった。', 'fa': 'معلم نذاشت بخورم.'},
          ],
        },
        analyze: (ja) async => AnalysisResult.fromJson({'words': [], 'alternatives': []}),
        audioQuery: (ja) async => (null, 'no voice'),
      ),
    );
    await t.enterText(find.byKey(const Key('my-sentence-input')), 'معلم نگذاشت بخورم');
    await t.tap(find.text('یاد بگیر'));
    await _settle(t);
    expect(find.byKey(const Key('my-dna-ja')), findsOneWidget);
    expect(find.byKey(const Key('my-dna-fa')), findsOneWidget);
    await save(t, 'fa_dark_05_my_sentence');
    await t.tap(find.byKey(const Key('my-dna-ja')));
    await _settle(t);
    expect(find.byKey(const Key('dna-sheet')), findsOneWidget);
    await save(t, 'fa_dark_06_my_sentence_sheet');
  });

  testWidgets('「じぶんの文」 (Japanese side twin): Persian sentence with its DNA inline, tools, other registers', (t) async {
    await host(
      t,
      MySentenceJaScreen(
        converse: (b) async => {
          'japanese': 'きれいな本を読まなかったの？',
          'persian': kDnaFa,
          'variants': [
            {'style': 'formal', 'ja': 'きれいな本を読まなかったのですか。', 'fa': 'کتاب‌های قشنگم را نمی‌خواندی؟'},
          ],
        },
      ),
      side: AppSide.ja,
      size: const Size(393, 2600),
    );
    await t.enterText(find.byKey(const Key('my-ja-input')), 'きれいな本を読まなかったの？');
    await t.tap(find.byKey(const Key('my-ja-go')));
    await _settle(t);
    expect(find.byKey(const Key('my-ja-card')), findsOneWidget);
    expect(find.text('ketab-haye'), findsWidgets); // DNA of the Persian sentence, inline
    expect(find.byKey(const Key('my-ja-pron')), findsOneWidget);
    expect(find.byKey(const Key('my-ja-dna-ja')), findsOneWidget);
    expect(find.text('かたい・書き言葉'), findsOneWidget);
    expect(SideFeatures.forSide(AppSide.ja, SidePlace.academy).any((f) => f.route == '/ja/my-sentence'), isTrue);
    expect(SideFeatures.forSide(AppSide.fa, SidePlace.academy).any((f) => f.route == '/ja/my-sentence'), isFalse);
    await save(t, 'ja_dark_07_my_sentence_ja');
    expect(t.takeException(), isNull);
  });

  // screenshots of the sheet: both sides, dark + light
  for (final side in AppSide.values) {
    for (final dark in [true, false]) {
      final tg = '${side.name}_${dark ? 'dark' : 'light'}';
      testWidgets('sheet shots $tg', (t) async {
        final text = side == AppSide.ja ? kDnaFa : kDnaJa;
        await host(
          t,
          ListView(
            padding: const EdgeInsets.all(16),
            children: [
              LearnExample({'ja': kDnaJa, 'fa': 'معلم نگذاشت بخورم.'}),
              FaLine(fa: kDnaFa, latin: 'ketab-haye ghashangamo nemikhundi?', ja: 'きれいな本を読まなかったの？'),
              Center(child: DnaButton(text, key: const Key('b'), size: 48)),
            ],
          ),
          side: side,
          dark: dark,
        );
        await save(t, '${tg}_10_host');
        await t.tap(find.byKey(const Key('b')));
        await t.pump();
        await t.pump(const Duration(milliseconds: 160));
        await save(t, '${tg}_11_opening');
        await _settle(t);
        await save(t, '${tg}_12_sheet');
        await t.drag(find.byKey(const Key('dna-sheet-body')), const Offset(0, -700));
        await _settle(t, 8);
        await save(t, '${tg}_13_sheet_scrolled');
        expect(t.takeException(), isNull);
      }, skip: !shots);
    }
  }
}
