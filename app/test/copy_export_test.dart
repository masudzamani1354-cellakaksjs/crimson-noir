// «کپی کل» / «کپی بخش»: every part combination, whole and partial ranges, both directions, and the
// two buttons end to end (sheet → clipboard → Persian snackbar).
import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/models/models.dart';
import 'package:crimson_noir/features/translation_details/copy_export.dart';
import 'package:crimson_noir/features/translation_details/result_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

const r_ = rlm;
const l_ = lrm;

TranslationResult jaFa() => TranslationResult.fromJson({
  'request_id': 'x1',
  'detected': 'ja',
  'direction': 'ja-fa',
  'source_text': '猫が好きです。犬も好きです。\n明日は雨です。',
  'chunks': [
    {
      'index': 0,
      'source': '猫が好きです。犬も好きです。',
      'translation_natural': 'گربه دوست دارم. سگ هم دوست دارم.',
      'translation_literal': 'گربه محبوب است.',
      'notes_fa': ['«も» یعنی «هم».'],
    },
    {'index': 1, 'source': '明日は雨です。', 'translation_natural': 'فردا باران است.', 'notes_fa': []},
  ],
  'translation_natural': 'گربه دوست دارم. سگ هم دوست دارم.\nفردا باران است.',
  'translation_literal': 'گربه محبوب است.',
  'japanese_text': '猫が好きです。犬も好きです。\n明日は雨です。',
  'uncertainty': [],
  'qa': {'all_chunks_returned': true, 'length_ratio': 1.0, 'warnings_fa': []},
  'provider': {'id': 'gemini', 'model': 'm'},
  'cached': false,
});

TranslationResult faJa() => TranslationResult.fromJson({
  'request_id': 'x2',
  'detected': 'fa',
  'direction': 'fa-ja',
  'source_text': 'سلام. خوبی؟',
  'chunks': [
    {'index': 0, 'source': 'سلام. خوبی؟', 'translation_natural': 'こんにちは。元気？', 'notes_fa': []},
  ],
  'translation_natural': 'こんにちは。元気？',
  'japanese_text': 'こんにちは。元気？',
  'uncertainty': [],
  'qa': {'all_chunks_returned': true, 'length_ratio': 1.0, 'warnings_fa': []},
  'provider': {'id': 'gemini', 'model': 'm'},
  'cached': false,
});

// a one-chunk result whose Persian does not split one-to-one with the Japanese
TranslationResult mismatched() => TranslationResult.fromJson({
  'request_id': 'x3',
  'detected': 'ja',
  'direction': 'ja-fa',
  'source_text': 'はい。そうです。',
  'chunks': [
    {'index': 0, 'source': 'はい。そうです。', 'translation_natural': 'بله، همین‌طور است.', 'notes_fa': []},
  ],
  'translation_natural': 'بله، همین‌طور است.',
  'japanese_text': 'はい。そうです。',
  'uncertainty': [],
  'qa': {'all_chunks_returned': true, 'length_ratio': 1.0, 'warnings_fa': []},
  'provider': {'id': 'gemini', 'model': 'm'},
  'cached': false,
});

Future<String> fakeRomaji(String ja) async => 'R[$ja]';

Future<AnalysisResult?> fakeAnalysis(String s, String? ctx) async => s == '猫が好きです。'
    ? AnalysisResult.fromJson({
        'words': [
          {'surface': '猫', 'reading_kana': 'ねこ', 'romaji': 'neko', 'meaning_fa': 'گربه', 'grammar_role_fa': 'اسم'},
        ],
        'alternatives': [
          {'style': 'casual', 'japanese': '猫好き', 'persian': 'عاشق گربه'},
        ],
      })
    : null;

Future<String> all(TranslationResult r, CopyParts p) => buildCopyAll(r, p, romaji: fakeRomaji, analysis: fakeAnalysis);
Future<String> part(TranslationResult r, Set<int> sel, CopyParts p) => buildCopySection(r, sel, p, romaji: fakeRomaji, analysis: fakeAnalysis);

void main() {
  group('segments', () {
    test('sentence segments with one-to-one Persian', () {
      final s = copySegments(jaFa());
      expect(s.map((e) => e.japanese), ['猫が好きです。', '犬も好きです。', '明日は雨です。']);
      expect(s.map((e) => e.persian), ['گربه دوست دارم.', 'سگ هم دوست دارم.', 'فردا باران است.']);
      expect(s.map((e) => e.pair), [0, 0, 1]);
    });
    test('mismatched Persian stays at pair level on the first sentence', () {
      final s = copySegments(mismatched());
      expect(s.length, 2);
      expect(s[0].persian, 'بله، همین‌طور است.');
      expect(s[0].persianIsPairLevel, isTrue);
      expect(s[1].persian, '');
    });
  });

  group('copy all (ja → fa)', () {
    test('Japanese only', () async {
      expect(await all(jaFa(), const CopyParts(japanese: true, persian: false, romaji: false)),
          '$r_■ متن ژاپنی\n$l_猫が好きです。犬も好きです。\n$l_明日は雨です。');
    });
    test('Persian only', () async {
      expect(await all(jaFa(), const CopyParts(japanese: false, persian: true, romaji: false)),
          '$r_■ ترجمهٔ فارسی\n$r_گربه دوست دارم. سگ هم دوست دارم.\n$r_فردا باران است.');
    });
    test('romaji only (per paragraph)', () async {
      expect(await all(jaFa(), const CopyParts(japanese: false, persian: false, romaji: true)),
          '$r_■ روماجی\n${l_}R[猫が好きです。犬も好きです。]\n${l_}R[明日は雨です。]');
    });
    test('text + romaji + Persian in reading order', () async {
      final t = await all(jaFa(), const CopyParts());
      expect(t.indexOf('متن ژاپنی') < t.indexOf('روماجی'), isTrue);
      expect(t.indexOf('روماجی') < t.indexOf('ترجمهٔ فارسی'), isTrue);
      expect(t.split('\n\n').length, 3);
    });
    test('grammar: notes + cached word analysis', () async {
      expect(await all(jaFa(), const CopyParts(japanese: false, persian: false, romaji: false, grammar: true)),
          '$r_■ دستور و تحلیل\n$r_• «も» یعنی «هم».\n$l_猫が好きです。\n$r_• \u2066猫 (ねこ · neko)\u2069: گربه — اسم');
    });
    test('variants: literal + alternatives', () async {
      final t = await all(jaFa(), const CopyParts(japanese: false, persian: false, romaji: false, variants: true));
      expect(t, contains('ترجمهٔ تحت‌اللفظی'));
      expect(t, contains('$r_گربه محبوب است.'));
      expect(t, contains('$l_猫好き'));
      expect(t, contains('$r_عاشق گربه'));
    });
    test('nothing ticked → empty', () async {
      expect(await all(jaFa(), const CopyParts(japanese: false, persian: false, romaji: false)), '');
    });
  });

  group('copy all (fa → ja)', () {
    test('Persian source first, then Japanese and romaji', () async {
      final t = await all(faJa(), const CopyParts());
      expect(t, '$r_■ متن فارسی\n$r_سلام. خوبی؟\n\n$r_■ متن ژاپنی\n$l_こんにちは。元気？\n\n$r_■ روماجی\n${l_}R[こんにちは。元気？]');
    });
  });

  group('copy section', () {
    test('one sentence, text + romaji + Persian', () async {
      expect(await part(jaFa(), {1}, const CopyParts()),
          '$r_— جملهٔ ۲ —\n$l_犬も好きです。\n${l_}R[犬も好きです。]\n$r_سگ هم دوست دارم.');
    });
    test('range 2–3 crosses chunks', () async {
      final t = await part(jaFa(), {1, 2}, const CopyParts(romaji: false));
      expect(t, '$r_— جملهٔ ۲ —\n$l_犬も好きです。\n$r_سگ هم دوست دارم.\n\n$r_— جملهٔ ۳ —\n$l_明日は雨です。\n$r_فردا باران است.');
    });
    test('romaji only, picked sentences 1 and 3', () async {
      expect(await part(jaFa(), {0, 2}, const CopyParts(japanese: false, persian: false)),
          '$r_— جملهٔ ۱ —\n${l_}R[猫が好きです。]\n\n$r_— جملهٔ ۳ —\n${l_}R[明日は雨です。]');
    });
    test('grammar for the analysed sentence', () async {
      expect(await part(jaFa(), {0}, const CopyParts(japanese: true, persian: false, romaji: false, grammar: true)),
          '$r_— جملهٔ ۱ —\n$l_猫が好きです。\n$r_• «も» یعنی «هم».\n$r_• \u2066猫 (ねこ · neko)\u2069: گربه — اسم');
    });
    test('fa → ja: Persian first', () async {
      expect(await part(faJa(), {0}, const CopyParts(romaji: false)), '$r_— جملهٔ ۱ —\n$r_سلام.\n$l_こんにちは。');
    });
    test('pair-level Persian is labelled and copied once', () async {
      final t = await part(mismatched(), {0, 1}, const CopyParts(romaji: false));
      expect('(ترجمهٔ کل بند)'.allMatches(t).length, 1);
      expect('بله، همین‌طور است.'.allMatches(t).length, 1);
    });
  });

  test('parts round-trip and Persian label', () {
    const p = CopyParts(japanese: false, romaji: true, grammar: true);
    expect(CopyParts.decode(p.encode(), CopyParts.defaultAll).encode(), p.encode());
    expect(p.labelFa(), 'فارسی + روماجی + دستور');
    expect(CopyParts.decode('bad', CopyParts.defaultAll).encode(), CopyParts.defaultAll.encode());
  });

  group('buttons', () {
    String? clip;
    setUp(() {
      clip = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (c) async {
        if (c.method == 'Clipboard.setData') clip = (c.arguments as Map)['text'] as String?;
        return null;
      });
    });

    Future<void> pump(WidgetTester t, TranslationResult r) async {
      t.view.physicalSize = const Size(1080, 2600);
      t.view.devicePixelRatio = 2.5;
      addTearDown(t.view.reset);
      await t.runAsync(() async => buildTestEnv());
      SharedPreferences.setMockInitialValues({});
      await t.pumpWidget(MaterialApp(
        theme: CNTheme.dark(),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: ListView(padding: const EdgeInsets.all(16), children: [TranslationResultView(result: r)])),
        ),
      ));
      for (var i = 0; i < 15; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> settle(WidgetTester t, [int n = 10]) async {
      for (var i = 0; i < n; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
        await t.pump(const Duration(milliseconds: 80));
      }
    }

    testWidgets('copy all: untick romaji → Japanese + Persian, remembered next time', (t) async {
      await pump(t, jaFa());
      final btn = find.byKey(const Key('copy-all'));
      expect(t.getSize(btn).height, greaterThanOrEqualTo(48));
      await t.tap(btn);
      await settle(t);
      await t.tap(find.byKey(const Key('copy-part-romaji')));
      await settle(t, 3);
      await t.tap(find.byKey(const Key('copy-confirm')));
      await settle(t);
      expect(clip, '$r_■ متن ژاپنی\n$l_猫が好きです。犬も好きです。\n$l_明日は雨です。\n\n$r_■ ترجمهٔ فارسی\n$r_گربه دوست دارم. سگ هم دوست دارم.\n$r_فردا باران است.');
      expect(find.text('کل ترجمه (ژاپنی + فارسی) کپی شد'), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(CopyParts.prefsAll), '11000');
    });

    testWidgets('copy section: pick sentence 3 only → that sentence', (t) async {
      await pump(t, jaFa());
      await t.tap(find.byKey(const Key('copy-section')));
      await settle(t);
      await t.tap(find.byKey(const Key('copy-select-none')));
      await settle(t, 3);
      await t.ensureVisible(find.byKey(const Key('copy-seg-2')));
      await t.tap(find.byKey(const Key('copy-seg-2')));
      await settle(t, 3);
      await t.ensureVisible(find.byKey(const Key('copy-confirm')));
      await t.tap(find.byKey(const Key('copy-confirm')));
      await settle(t);
      expect(clip, '$r_— جملهٔ ۳ —\n$l_明日は雨です。\n${l_}romaji\n$r_فردا باران است.');
      expect(find.text('۱ جمله، ژاپنی + فارسی + روماجی کپی شد'), findsOneWidget);
    });
  });
}
