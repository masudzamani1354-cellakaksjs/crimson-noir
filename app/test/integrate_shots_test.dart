// Screenshots of the merge/integrate work, both sides, phone (393×851) and desktop (1440×900), light and dark:
//   sides/   Home, Academy, Settings «زبان من / わたしの言葉» picker, first-run side picker
//   dict-fa/ dictionary search + entry (offline Persian glosses), tap-a-word card in «مکالمه»
//   ideas/   the six study tools (split, furigana | Persian harakat, deep meaning, cards, tone lab, sentence DNA)
// Real fonts. Uses assets/db/dict.sqlite.gz when it was built (data/build_assets.sh), else the small fixture
// dictionary of dict_fa_test.dart. Skipped unless CN_SCREENSHOTS=1.
//   CN_SCREENSHOTS=1 CN_SHOTS_ROOT=/workspace/work/shots flutter test test/integrate_shots_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/audio/speech_input.dart';
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:crimson_noir/features/dictionary/dict_widgets.dart';
import 'package:crimson_noir/features/dictionary/user_store.dart';
import 'package:crimson_noir/features/study/learn_core.dart';
import 'package:crimson_noir/features/study/srs.dart';
import 'package:crimson_noir/features/translator/translator_controller.dart';
import 'package:crimson_noir/features/voice/conversation_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dict_fa_test.dart' show faDict;
import 'helpers.dart';
import 'learn_fixtures.dart';

Future<void> _loadFont(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

Future<void> _settle(WidgetTester t, [int n = 25]) async {
  for (var i = 0; i < n; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));
    await t.pump(const Duration(milliseconds: 80));
  }
}

class _NoSpeech implements SpeechInput {
  @override
  bool get listening => false;
  @override
  Future<bool> supports(String lang) async => false;
  @override
  Future<SttResult> listen(String lang, {void Function(String)? onPartial}) async => const SttResult(SttOutcome.unavailable);
  @override
  Future<void> stop() async {}
}

/// One conversation turn in each direction, exactly as /v1/converse answers.
class _ConvApi implements VoiceApi {
  @override
  Future<Map<String, dynamic>> converse(Map<String, dynamic> body) async {
    final fromJa = body['from'] == 'ja';
    return {
      'transcript': body['text'] ?? '',
      'japanese': fromJa ? body['text'] : '猫が好きです。毎日ご飯を食べます。',
      'persian': fromJa ? 'من گربه دوست دارم. هر روز غذا می‌خورم.' : body['text'],
      'segments': [
        {'ja': fromJa ? body['text'] : '猫が好きです。毎日ご飯を食べます。', 'fa': fromJa ? 'من گربه دوست دارم. هر روز غذا می‌خورم.' : body['text']},
      ],
      'variants': [],
    };
  }

  @override
  Future<Map<String, dynamic>> tts(Map<String, dynamic> body) async => {};
}

void main() {
  final on = Platform.environment['CN_SCREENSHOTS'] == '1';
  final root = Platform.environment['CN_SHOTS_ROOT'] ?? 'build/integrate_shots';
  var realDict = false;

  setUpAll(() async {
    if (!on) return;
    await _loadFont('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Medium.ttf', 'assets/fonts/Vazirmatn-Bold.ttf']);
    await _loadFont('NotoSansJP', ['assets/fonts/NotoSansJP-Regular.ttf', 'assets/fonts/NotoSansJP-Bold.ttf']);
    await _loadFont('MaterialIcons', [
      '${Platform.environment['FLUTTER_ROOT'] ?? '/tmp/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    ]);
    final asset = File('assets/db/dict.sqlite.gz');
    if (asset.existsSync()) {
      final d = Directory('build/integrate_shots_tmp')..createSync(recursive: true); // inside the project, not /tmp
      final f = File('${d.path}/dict.sqlite')..writeAsBytesSync(gzip.decode(asset.readAsBytesSync()));
      DictDb.debugUse(DictDb.openFile(f.path));
      realDict = true;
    } else {
      DictDb.debugUse(DictDb.openFile(faDict()));
    }
    for (final s in ['sides', 'dict-fa', 'ideas']) {
      Directory('$root/$s').createSync(recursive: true);
    }
  });
  setUp(() {
    UserStore.debugUse(UserStore.inMemory());
    LearnService.I.apiOverride = FakeLearnApi();
    LearnCache.inMemory();
    SrsStore.inMemory();
  });
  tearDown(() {
    ThemeController.I.debugReset();
    AppSideController.I.debugSet(AppSide.fa);
    LearnPrefs.side.value = LearnerSide.fa;
    LearnService.I.apiOverride = null;
  });

  Future<void> save(WidgetTester t, String folder, String name) async {
    final img = await captureImage(find.byType(MaterialApp).evaluate().first);
    await t.runAsync(() async {
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$root/$folder/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  Future<void> view(WidgetTester t, {required bool desktop, required bool dark, required AppSide side, bool chosen = true}) async {
    final size = desktop ? const Size(1440, 900) : const Size(393, 851);
    final dpr = desktop ? 1.0 : 2.0;
    t.view.physicalSize = size * dpr;
    t.view.devicePixelRatio = dpr;
    if (!desktop) {
      t.view.viewPadding = FakeViewPadding(top: 24 * dpr, bottom: 24 * dpr);
      t.view.padding = FakeViewPadding(top: 24 * dpr, bottom: 24 * dpr);
    }
    addTearDown(t.view.reset);
    await t.runAsync(() async => buildTestEnv(prefs: {'theme_dark': dark}));
    ThemeController.I.debugReset(dark: dark);
    AppSideController.I.debugSet(side, chosen: chosen);
    LearnPrefs.side.value = side == AppSide.ja ? LearnerSide.ja : LearnerSide.fa;
    useFixtureEngine();
    TranslatorController.resetShared();
  }

  Future<void> open(WidgetTester t, String location) async {
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: location)));
    await _settle(t);
  }

  String tag(bool desktop, bool dark, AppSide side) => '${side.name}_${desktop ? 'desktop' : 'phone'}_${dark ? 'dark' : 'light'}';

  for (final side in AppSide.values) {
    for (final desktop in [false, true]) {
      for (final dark in [false, true]) {
        final tg = tag(desktop, dark, side);

        testWidgets('sides $tg', (t) async {
          await view(t, desktop: desktop, dark: dark, side: side);
          await open(t, '/');
          await save(t, 'sides', '${tg}_1_home');
          await open(t, '/academy');
          await save(t, 'sides', '${tg}_2_academy');
          await open(t, '/settings');
          final tile = find.byKey(const Key('settings-side'));
          if (tile.evaluate().isNotEmpty) {
            await t.tap(tile, warnIfMissed: false);
            await _settle(t, 12);
          }
          await save(t, 'sides', '${tg}_3_settings_picker');
          await view(t, desktop: desktop, dark: dark, side: side, chosen: false);
          await open(t, '/side-setup');
          await save(t, 'sides', '${tg}_4_first_run');
          expect(t.takeException(), isNull);
        }, skip: !on);

        testWidgets('dict-fa $tg', (t) async {
          await view(t, desktop: desktop, dark: dark, side: side);
          await open(t, '/dictionary');
          final q = side == AppSide.ja ? 'گربه' : '猫';
          await t.enterText(find.byKey(const Key('dict-search')), q);
          await _settle(t, 15);
          await save(t, 'dict-fa', '${tg}_1_search');
          final first = find.byType(EntryTile);
          if (first.evaluate().isNotEmpty) {
            await t.tap(first.first, warnIfMissed: false);
            await _settle(t, 20);
          }
          await save(t, 'dict-fa', '${tg}_2_entry');
          expect(t.takeException(), isNull);
          // one-time background timers (first dictionary open) finish before the tree is torn down
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(minutes: 2));
        }, skip: !on);

        // a separate test (and process in integ3_shots_split.sh): the sandbox kills one process that does both
        testWidgets('dict-conv $tg', (t) async {
          await view(t, desktop: desktop, dark: dark, side: side);
          // «مکالمه»: one message, then tap its first learnable word → the word card
          await t.pumpWidget(const SizedBox());
          await t.pumpWidget(MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: CNTheme.dark(), // follows ThemeController (light or dark)
            home: Directionality(
              textDirection: side.textDirection,
              child: ConversationScreen(api: _ConvApi(), speech: _NoSpeech(), geminiFallback: false),
            ),
          ));
          await _settle(t, 8);
          await t.enterText(find.byType(TextField).first, side == AppSide.ja ? '猫が好きです。毎日ご飯を食べます。' : 'من گربه دوست دارم.');
          await t.tap(find.byTooltip(side == AppSide.ja ? '翻訳' : 'ترجمه').first);
          await _settle(t, 15);
          final word = find.byKey(const Key('conv-word-1'));
          if (word.evaluate().isNotEmpty) {
            await t.tap(word.first, warnIfMissed: false);
            await _settle(t, 15);
          }
          await save(t, 'dict-fa', '${tg}_3_conversation_word_card');
          expect(t.takeException(), isNull);
          // one-time background timers (first dictionary open) finish before the tree is torn down
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(minutes: 2));
        }, skip: !on);

        testWidgets('ideas $tg', (t) async {
          await view(t, desktop: desktop, dark: dark, side: side);
          final ja = side == AppSide.ja;
          final tools = <(String, String)>[
            ('split', ja ? kSplitFa : kSplitJa),
            ('furigana', ja ? kFinFa : kFuriJa),
            ('deep', ja ? kDeepFa : kDeepJa),
            ('cards', ''),
            ('tone', ja ? kToneFa : kToneJa),
            ('dna', ja ? kDnaFa : kDnaJa),
          ];
          final s = SrsStore.instanceOrNull!;
          s.add(lang: 'ja', front: '猫', reading: 'ねこ', meaning: 'گربه', context: '猫が好きです。', source: 'split');
          s.add(lang: 'fa', front: 'گربه', latin: 'gorbe', meaning: '猫', source: 'split');
          for (final (i, (tool, text)) in tools.indexed) {
            await open(t, text.isEmpty ? '/study/$tool' : '/study/$tool?text=${Uri.encodeComponent(text)}');
            await save(t, 'ideas', '${tg}_${i + 1}_$tool');
          }
          expect(t.takeException(), isNull);
        }, skip: !on);
      }
    }
  }

  test('dictionary source for the shots', () {
    if (on) debugPrint(realDict ? 'shots: real dict.sqlite.gz' : 'shots: fixture dictionary (dict.sqlite.gz not built)');
  }, skip: !on);
}
