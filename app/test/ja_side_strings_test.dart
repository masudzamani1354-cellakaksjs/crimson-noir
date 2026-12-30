// Japanese-speaker side: every screen it can reach is in plain Japanese (translator, dictionary, voice, reports,
// packs, settings, study tools…). Persian may appear only as the thing being learned (a Persian voice's name with
// its katakana, a Persian sample sentence, the harakat glyph), never as UI. The Persian side is unchanged.
// Furigana: only ruby markup 漢字《かな》 with a kana reading (tools/ui_ja/check_ruby.py checks each pair against
// JmdictFurigana).
import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/audio/dsp/effects.dart';
import 'package:crimson_noir/audio/fa/fa_voices.dart';
import 'package:crimson_noir/audio/packs.dart';
import 'package:crimson_noir/audio/voice_models.dart';
import 'package:crimson_noir/core/api/api_errors.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/core/mode/ja_catalog.dart';
import 'package:crimson_noir/core/models/models.dart';
import 'package:crimson_noir/core/widgets/cn_widgets.dart';
import 'package:crimson_noir/features/dictionary/dict_widgets.dart';
import 'package:crimson_noir/features/learn/learn_sides.dart';
import 'package:crimson_noir/features/study/learn_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

final _fa = RegExp(r'[\u0600-\u06ff]');
final _faDigit = RegExp(r'[\u06f0-\u06f9\u0660-\u0669]');
final _kana = RegExp(r'[\u3040-\u30ff]');
final _ruby = RegExp(r'([\u3400-\u9fff\uf900-\ufaff々]+)《([^》]+)》');

Future<void> _frames(WidgetTester t, [int n = 15]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _boot(WidgetTester t, String location, AppSide side) async {
  t.view.physicalSize = const Size(1080, 2400);
  t.view.devicePixelRatio = 2.5;
  addTearDown(t.view.reset);
  AppSideController.I.debugSet(side);
  LearnPrefs.side.value = side == AppSide.ja ? LearnerSide.ja : LearnerSide.fa;
  addTearDown(() {
    AppSideController.I.debugSet(AppSide.fa);
    LearnPrefs.side.value = LearnerSide.fa;
  });
  await t.runAsync(() async => buildTestEnv());
  await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: location)));
  await _frames(t);
}

/// Every string drawn on screen.
List<String> _texts(WidgetTester t) {
  final out = <String>[];
  for (final w in t.allWidgets) {
    if (w is Text) {
      out.add(w.data ?? w.textSpan?.toPlainText() ?? '');
    } else if (w is RichText) {
      out.add(w.text.toPlainText());
    } else if (w is EditableText) {
      // typed text is the user's, not UI
    }
  }
  return out;
}

final _jaChar = RegExp(r'[\u3040-\u30ff\u3400-\u9fff\uf900-\ufaff々]');

/// Japanese drawn right-to-left: every paragraph with kana/kanji and no Persian letter must be laid out LTR, or its
/// 「？」「。」 land on the wrong end (bidi isolation per language).
List<String> _rtlJapanese(WidgetTester t) => [
      for (final r in t.renderObjectList<RenderParagraph>(find.byType(RichText)))
        if (r.textDirection == TextDirection.rtl && _jaChar.hasMatch(r.text.toPlainText()) && !_fa.hasMatch(r.text.toPlainText()))
          r.text.toPlainText(),
    ];

/// Persian that is allowed on the Japanese side: learning content, always next to Japanese (a voice name with its
/// katakana, a Persian example inside a Japanese sentence), or the one-letter harakat glyph.
// a Japanese-side Academy tile's glyph is a Persian sample word (learn_sides.dart), not UI text
// a Persian voice's own name (Piper Haaniye/Ganji/Amir, Edge Dilara/Farid) stays as a name on the Japanese side
const _faVoiceNames = {'هانیه', 'گنجی', 'امیر', 'دلارا', 'فرید'};
// a Persian example inside a Japanese sentence: RubyLabel draws it as its own right-to-left piece, wrapped in RLI…PDI
// (U+2067…U+2069), with at most its brackets around it — e.g. the Home tip 「メルシー」(مرسی) (the tip rotates by date)
final _faExamplePiece = RegExp(r'^[\s(（「『«]*[\u2067\u2068][^\u2069]+\u2069[\s)）」』»]*$');
bool _allowed(String s) => _faVoiceNames.contains(s.trim()) || _faExamplePiece.hasMatch(s) || _kana.hasMatch(s) || kLearnSideFeatures.any((f) => f.side == 'ja' && f.glyph == s) || RegExp(r'^[\u0600-\u06ff\u064b-\u0652\s]{1,3}$').hasMatch(s);

void main() {
  group('tables (loc / catalog)', () {
    test('loc follows the side; unknown labels pass through', () {
      AppSideController.I.debugSet(AppSide.ja);
      addTearDown(() => AppSideController.I.debugSet(AppSide.fa));
      expect(loc('اسم'), '名詞');
      expect(loc('no such label'), 'no such label');
      AppSideController.I.debugSet(AppSide.fa);
      expect(loc('اسم'), 'اسم');
    });

    test('every catalog entry is Japanese; Persian only as a name next to its katakana; readings are kana', () {
      for (final e in kJaCatalog.entries) {
        expect(_fa.hasMatch(e.value) && !_kana.hasMatch(e.value), isFalse, reason: '${e.key} → ${e.value}');
        for (final m in _ruby.allMatches(e.value)) {
          expect(RegExp(r'^[\u3040-\u309f\u30fc]+$').hasMatch(m[2]!), isTrue, reason: 'reading must be hiragana: ${m[0]}');
        }
      }
    });

    test('error kinds, effects, dictionary tags, voices and packs speak Japanese on the Japanese side', () {
      AppSideController.I.debugSet(AppSide.ja);
      addTearDown(() => AppSideController.I.debugSet(AppSide.fa));
      for (final k in ApiErrorKind.values) {
        for (final s in [k.titleFa, k.reasonFa, k.fixFa]) {
          expect(_fa.hasMatch(s), isFalse, reason: '${k.code}: $s');
        }
      }
      // a Persian message from the server is replaced by the kind's own Japanese text
      final e = ApiException(ApiErrorKind.timeout, messageFa: 'پاسخ دیر رسید');
      expect(_fa.hasMatch(e.displayFa), isFalse);
      for (final fx in kVoiceEffects) {
        expect(_fa.hasMatch(fx.fa), isFalse, reason: fx.id);
      }
      for (final g in kEffectGroupsFa.values) {
        expect(_fa.hasMatch(loc(g)), isFalse, reason: g);
      }
      expect(posLabel('n', const {}), '名詞');
      for (final code in posFa.keys) {
        expect(_fa.hasMatch(posLabel(code, const {})), isFalse, reason: code);
      }
      for (final code in miscFa.keys) {
        expect(_fa.hasMatch(loc(miscFa[code]!.$1)), isFalse, reason: code);
      }
      // VOICEVOX's own style names
      expect(styleNameFa('ささやき'), 'ささやき');
      for (final v in kPiperFaVoices) {
        expect(_kana.hasMatch(v.nameFa), isTrue, reason: 'Persian name + katakana: ${v.nameFa}');
        expect(_fa.hasMatch(v.noteFa), isFalse);
      }
      for (final p in [...kDownloadPacks, for (final v in kPiperFaVoices) piperPack(v)]) {
        // a Persian voice's name stays, next to its katakana
        expect(_fa.hasMatch(p.titleFa) && !_kana.hasMatch(p.titleFa), isFalse, reason: p.id);
        expect(_fa.hasMatch(p.descFa) && !_kana.hasMatch(p.descFa), isFalse, reason: p.id);
      }
    });

    test('digits follow the side (ASCII on the Japanese side)', () {
      AppSideController.I.debugSet(AppSide.ja);
      addTearDown(() => AppSideController.I.debugSet(AppSide.fa));
      expect(faDigits(12), '12');
      expect(faDigitsAlways(12), '۱۲');
      expect(QuotaInfo(usedToday: 3, estLimit: 20, translationsToday: 0).usageFa, '3/20');
      AppSideController.I.debugSet(AppSide.fa);
      expect(faDigits(12), '۱۲');
    });

    test('the Persian side is unchanged', () {
      AppSideController.I.debugSet(AppSide.fa);
      expect(ApiErrorKind.offline.titleFa, 'اینترنت قطع است');
      expect(posLabel('n', const {}), 'اسم');
      expect(styleNameFa('ささやき'), 'نجوا');
      expect(kVoiceEffects.first.fa, 'بدون افکت');
    });
  });

  group('screens on the Japanese side', () {
    for (final route in ['/translator', '/dictionary', '/settings', '/packs', '/reports', '/voice', '/study', '/vocabulary', '/history', '/favorites', '/study/furigana', '/study/cards',
        // cn-rest: the rest of the tools and lists the Japanese side reaches
        '/', '/academy', '/conversation', '/study/split', '/study/deep', '/study/tone', '/study/dna', '/study/review', '/credits', '/appearance', '/ja/fa-dict', '/ja/learn/dialogues']) {
      testWidgets('$route has no Persian UI text', (t) async {
        await _boot(t, route, AppSide.ja);
        final bad = _texts(t).where((s) => _fa.hasMatch(s) && !_allowed(s)).toSet();
        expect(bad, isEmpty, reason: 'Persian on the Japanese side at $route:\n${bad.join('\n')}');
        final digits = _texts(t).where((s) => _faDigit.hasMatch(s)).toSet();
        expect(digits, isEmpty, reason: 'Persian digits on the Japanese side at $route:\n${digits.join('\n')}');
        final rtl = _rtlJapanese(t).toSet();
        expect(rtl, isEmpty, reason: 'Japanese laid out right-to-left at $route:\n${rtl.join('\n')}');
        expect(t.takeException(), isNull);
      });
    }

    for (final route in ['/', '/academy', '/conversation', '/phrasebook', '/grammar', '/slang', '/manga', '/appearance']) {
      testWidgets('$route: no Japanese laid out right-to-left', (t) async {
        await _boot(t, route, AppSide.ja);
        final rtl = _rtlJapanese(t).toSet();
        expect(rtl, isEmpty, reason: 'Japanese laid out right-to-left at $route:\n${rtl.join('\n')}');
        expect(t.takeException(), isNull);
      });
    }

    for (final side in AppSide.values) {
      testWidgets('first-run picker (${side.name} side): each language in its own direction', (t) async {
        await _boot(t, '/side-setup', side);
        expect(_rtlJapanese(t), isEmpty);
        final faQ = t.renderObject<RenderParagraph>(find.descendant(of: find.byKey(const Key('side-setup-q-fa')), matching: find.byType(RichText)));
        expect(faQ.textDirection, TextDirection.rtl);
        expect(find.descendant(of: find.byKey(const Key('side-setup-q-ja')), matching: find.byKey(const Key('ruby'))), findsWidgets);
        // the Japanese card and the Japanese "later in Settings" line read left-to-right
        await t.tap(find.byKey(const Key('side-pick-ja')));
        await _frames(t, 3);
        expect(find.byKey(const Key('side-setup-later-fa')), findsNothing);
        expect(find.byKey(const Key('side-setup-later-ja')), findsOneWidget);
        expect(_rtlJapanese(t), isEmpty);
        expect(find.text('はじめる'), findsOneWidget);
        await t.tap(find.byKey(const Key('side-pick-fa')));
        await _frames(t, 3);
        expect(find.byKey(const Key('side-setup-later-ja')), findsNothing);
        expect(find.text('شروع'), findsOneWidget);
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('furigana is drawn as ruby above the kanji on Home (not as （かな） after it)', (t) async {
      await _boot(t, '/', AppSide.ja);
      expect(find.byKey(const Key('ruby')), findsWidgets);
      final inline = _texts(t).where((s) => RegExp(r'[\u4e00-\u9fff]（[\u3040-\u309f]+）').hasMatch(s)).toSet();
      expect(inline, isEmpty, reason: 'readings written inline on Home:\n${inline.join('\n')}');
      expect(t.takeException(), isNull);
    });

    testWidgets('download packs (PARITY D4): titles and descriptions in Japanese with furigana above the kanji', (t) async {
      await _boot(t, '/packs', AppSide.ja);
      // the Persian voices come first on this side, so a tall surface builds the Japanese packs below them
      t.view.physicalSize = const Size(1080, 12000);
      await _frames(t);
      expect(findLabel('日本語（にほんご）のオフライン音声（おんせい）'), findsOneWidget);
      expect(findLabel('オフラインの読（よ）みとアクセント（Mecari）'), findsOneWidget);
      expect(find.text('صدای آفلاین ژاپنی'), findsNothing);
      final inline = _texts(t).where((s) => RegExp(r'[\u4e00-\u9fff]（[\u3040-\u309f]+）').hasMatch(s)).toSet();
      expect(inline, isEmpty, reason: 'readings written inline on /packs:\n${inline.join('\n')}');
      expect(t.takeException(), isNull);
    });

    testWidgets('study hub: the furigana card is the Persian harakat generator on the Japanese side', (t) async {
      await _boot(t, '/study', AppSide.ja);
      expect(find.text('ペルシア語の母音記号（ハラカート）'), findsWidgets);
      expect(find.text('فوریگانا ساز'), findsNothing);
    });

    testWidgets('harakat tool (Japanese side): Persian-text tool, intro in Japanese', (t) async {
      await _boot(t, '/study/furigana', AppSide.ja);
      expect(find.text('ペルシア語の母音記号（ハラカート）'), findsOneWidget);
      expect(find.byKey(const Key('furi-intro')), findsOneWidget);
    });

    testWidgets('furigana tool (Persian side) keeps its Persian title', (t) async {
      await _boot(t, '/study/furigana', AppSide.fa);
      expect(find.text('فوریگانا ساز'), findsOneWidget);
    });
  });
}
