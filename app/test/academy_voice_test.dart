// The chosen voice reaches EVERY kana and kanji in the Academy (user feedback 2026-12-26):
// every kana (hiragana, katakana, dakuten, yōon, extended, っ/ッ/ー) and every KANJIDIC2 kanji has a working play
// path (bundled clip, TTS of a known reading, or the Persian hint), every grid tile carries a play mark, kanji
// readings come from KANJIDIC2 only, romajiToPersian, auto-play, and the voice chip (name, hint, 360dp).
import 'dart:io';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/audio/voice_catalog.dart';
import 'package:crimson_noir/audio/voice_prefs.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/audio/widgets/voice_picker.dart';
import 'package:crimson_noir/features/academy/academy_screen.dart';
import 'package:crimson_noir/features/academy/character_detail_screen.dart';
import 'package:crimson_noir/features/academy/kana_data.dart';
import 'package:crimson_noir/features/academy/pronounce.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:crimson_noir/features/dictionary/user_store.dart';
import 'package:crimson_noir/romaji/kana_hepburn.dart';
import 'package:crimson_noir/romaji/romaji_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'voice_section_test.dart' show FakePlayer, FakeTts;

class _DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(File(key).readAsBytesSync());
}

/// Every kana the Academy shows, for both scripts.
List<String> allAcademyKana() {
  final out = <String>{};
  for (final script in const ['hiragana', 'katakana']) {
    for (final s in kanaSections) {
      for (final row in s.rows) {
        for (final k in row) {
          if (k != null) out.add(kanaForScript(k, script));
        }
      }
    }
  }
  for (final row in katakanaExtended) {
    out.addAll(row.whereType<String>());
  }
  out
    ..addAll(kanaSpecialsHiragana)
    ..addAll(kanaSpecialsKatakana);
  return out.toList();
}

Widget wrap(Widget child, {double width = 1080}) => MaterialApp(
  theme: CNTheme.dark(),
  home: Directionality(textDirection: TextDirection.rtl, child: child),
);

late VoiceCatalog cat;
late ClipLibrary clips;

Future<VoiceService> service({Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues(prefs);
  return VoiceService(prefs: await VoicePrefs.load(), catalog: cat, player: FakePlayer(), tts: FakeTts(), clips: clips);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    RomajiEngine.instance.useWorker = false;
    cat = VoiceCatalog.parse(File('assets/voice/voices.json').readAsStringSync());
    clips = ClipLibrary();
    await clips.load(_DiskBundle());
  });
  tearDown(() => VoiceService.instance = null);

  group('every kana has a play path', () {
    test('clip, TTS text or hint — never nothing; romaji and Persian come from the romaji engine', () {
      final kana = allAcademyKana();
      expect(kana.length, greaterThan(200));
      for (final k in kana) {
        final path = kanaPlayPath(k, clipExists: (id) => clips[id] != null);
        expect(path.kind, isNot(PlayPathKind.hint), reason: k);
        expect(path.text, isNotEmpty, reason: k);
        final s = kanaSound(k);
        expect(s.romaji, isNotEmpty, reason: k);
        if (s.clipId != null) {
          // the shown romaji is the engine's own Hepburn, never typed by hand
          expect(s.romaji, kanaToHepburn(k), reason: k);
          expect(s.persian, isNotEmpty, reason: '$k ${s.romaji}');
        }
      }
    });

    test('basic hiragana, dakuten and yōon play their bundled clip at once (katakana shares it)', () {
      for (final s in kanaSections) {
        for (final row in s.rows) {
          for (final k in row.whereType<String>()) {
            expect(kanaPlayPath(k, clipExists: (id) => clips[id] != null).kind, PlayPathKind.clip, reason: k);
            expect(kanaPlayPath(toKatakana(k), clipExists: (id) => clips[id] != null).kind, PlayPathKind.clip, reason: toKatakana(k));
          }
        }
      }
    });

    test('っ / ッ / ー speak an example word (no sound alone)', () {
      expect(kanaSound('っ').speak, 'きって');
      expect(kanaSound('ッ').speak, 'カップ');
      expect(kanaSound('ー').speak, 'コーヒー');
      expect(kanaSound('ー').noteFa, contains('صدای تنها ندارد'));
    });
  });

  group('kanji readings from KANJIDIC2 only', () {
    test('kanjiSpeakText: first kun reading, else on; okurigana dots removed; none → hint', () {
      expect(kanjiSpeakText(['た.べる', 'く.う'], ['ショク']), 'たべる');
      expect(kanjiSpeakText([], ['ガク']), 'ガク');
      expect(kanjiSpeakText(['-び'], []), 'び');
      expect(kanjiSpeakText([], []), isNull);
      expect(kanjiPlayPath([], []).kind, PlayPathKind.hint);
      expect(kanjiPlayPath(['やま'], ['サン']).text, 'やま');
    });
  });

  group('romajiToPersian', () {
    const cases = {
      'ka': 'کا',
      'shi': 'شی',
      'tsu': 'تسو',
      'fu': 'فو',
      'a': 'آ',
      'e': 'اِ',
      'o': 'اُ',
      'ne': 'نه',
      'san': 'سان',
      'n': 'ن',
      'tōkyō': 'تُوکیُو',
      'ryū': 'ریوو',
      'gakkō': 'گاککُو',
      'sensei': 'سِنسِی',
      'kawaii': 'کاوایی',
      "kon'ya": 'کُن\u200cیا',
    };
    for (final e in cases.entries) {
      test(e.key, () => expect(romajiToPersian(e.key), e.value));
    }
    test('text it cannot spell gives empty (never a guess)', () {
      expect(romajiToPersian('xq'), '');
      expect(romajiToPersian('(kk, tt)'), '');
    });
  });

  group('grid tiles', () {
    void big(WidgetTester t) {
      t.view.physicalSize = const Size(1080, 30000);
      t.view.devicePixelRatio = 2.5;
      addTearDown(t.view.reset);
    }

    for (final script in const ['hiragana', 'katakana']) {
      testWidgets('$script: every tile has a play mark and a tap plays it in the chosen voice', (t) async {
        big(t);
        final vs = (await t.runAsync(service))!;
        VoiceService.instance = vs;
        await t.pumpWidget(wrap(AcademyScreen(script: script)));
        await t.pump(const Duration(seconds: 3));
        final tiles = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('kana-tile-') && !(w.key! as ValueKey<String>).value.startsWith('kana-tile-play-'));
        final plays = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith('kana-tile-play-'));
        final n = tiles.evaluate().length;
        expect(n, greaterThan(70));
        expect(plays.evaluate().length, n);
        for (final e in tiles.evaluate()) {
          final k = (e.widget.key! as ValueKey<String>).value.substring('kana-tile-'.length);
          expect(find.byKey(Key('kana-tile-play-$k')), findsOneWidget, reason: k);
        }
        final first = script == 'katakana' ? 'カ' : 'か';
        await t.tap(find.byKey(Key('kana-tile-$first')));
        await t.pump(const Duration(milliseconds: 300));
        expect((vs.player as FakePlayer).played.last, contains('audio/'));
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
      });
    }
  });

  group('auto-play', () {
    testWidgets('off: opening plays nothing; on: plays once', (t) async {
      final vs = (await t.runAsync(service))!;
      VoiceService.instance = vs;
      final player = vs.player as FakePlayer;
      await AcademyAudioPrefs.I.setAutoplay(false);
      await t.pumpWidget(wrap(Scaffold(body: Builder(builder: (c) {
        autoplayJapanese(c, 'あ', clipId: 'kana.あ');
        return const SizedBox();
      }))));
      await t.pump(const Duration(milliseconds: 200));
      expect(player.played, isEmpty);
      await AcademyAudioPrefs.I.setAutoplay(true);
      await t.pumpWidget(wrap(Scaffold(body: Builder(builder: (c) {
        autoplayJapanese(c, 'い', clipId: 'kana.い');
        return const SizedBox();
      }))));
      await t.pump(const Duration(milliseconds: 200));
      expect(player.played.length, 1);
      expect(AcademyAudioPrefs.key, 'academy_autoplay');
    });

    testWidgets('no reading → Persian hint, never silent', (t) async {
      final vs = (await t.runAsync(service))!;
      VoiceService.instance = vs;
      await t.pumpWidget(wrap(const Scaffold(body: PronounceButton(text: ''))));
      await t.tap(find.byType(PronounceButton));
      await t.pump(const Duration(milliseconds: 100));
      expect(find.text(noReadingHintFa), findsOneWidget);
    });
  });

  group('voice chip', () {
    Future<VoiceService> pumpBar(WidgetTester t, double width, {Map<String, Object> prefs = const {}, bool reduced = false}) async {
      t.view.physicalSize = Size(width * 3, 2000);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      final vs = (await t.runAsync(() => service(prefs: prefs)))!;
      VoiceService.instance = vs;
      await t.pumpWidget(MaterialApp(
        theme: CNTheme.dark(),
        home: MediaQuery(
          data: MediaQueryData(size: Size(width, 666), disableAnimations: reduced),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(appBar: AppBar(title: const Text('آکادمی هیراگانا'), actions: const [VoiceMenuButton()])),
          ),
        ),
      ));
      await t.pump(const Duration(milliseconds: 100));
      return vs;
    }

    testWidgets('shows the voice name; first run shows the hint once (reduced motion: no pulse)', (t) async {
      final vs = await pumpBar(t, 412, reduced: true);
      expect(find.byKey(const Key('voice-menu')), findsOneWidget);
      expect(find.text(VoiceMenuButton.currentName(vs)), findsOneWidget);
      await t.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('صدا را اینجا انتخاب کنید'), findsOneWidget);
      final p = (await t.runAsync(SharedPreferences.getInstance))!;
      expect(p.getBool(VoiceMenuButton.hintedKey), isTrue);
      // reduced motion: the pill keeps its resting border (a pulse would brighten it mid-way)
      await t.pump(const Duration(milliseconds: 450));
      final box = t.widget<Container>(find.descendant(of: find.byKey(const Key('voice-menu')), matching: find.byWidgetPredicate((w) => w is Container && w.decoration is BoxDecoration && (w.decoration! as BoxDecoration).border != null)).first);
      expect(((box.decoration! as BoxDecoration).border! as Border).top.color.a, closeTo(0.55, 0.02));
      await t.pump(const Duration(seconds: 5));
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('hint is not shown again once seen', (t) async {
      await pumpBar(t, 412, prefs: {VoiceMenuButton.hintedKey: true});
      await t.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('صدا را اینجا انتخاب کنید'), findsNothing);
    });

    testWidgets('360dp: the chip shrinks (name ellipsised) and leaves room for the title; tiny screens: icon only', (t) async {
      await pumpBar(t, 360, prefs: {VoiceMenuButton.hintedKey: true});
      expect(t.takeException(), isNull);
      final chip = t.getSize(find.byKey(const Key('voice-menu')));
      expect(chip.width, lessThanOrEqualTo(108));
      expect(chip.height, greaterThanOrEqualTo(48));
      final title = t.getSize(find.text('آکادمی هیراگانا'));
      expect(title.width, greaterThan(100));
      await pumpBar(t, 320, prefs: {VoiceMenuButton.hintedKey: true});
      expect(find.byKey(const Key('voice-menu-name')), findsNothing);
      expect(find.byKey(const Key('voice-menu')), findsOneWidget);
    });
  });

  // ------------------------------------------------------------------ with the real dictionary (built in CI)
  final asset = File('assets/db/dict.sqlite.gz');
  final skip = asset.existsSync() ? false : 'dict.sqlite.gz not built';
  group('every kanji', () {
    late DictDb db;
    setUpAll(() {
      if (skip != false) return;
      final dir = Directory.systemTemp.createTempSync('cn_dict_voice');
      final f = File('${dir.path}/dict.sqlite')..writeAsBytesSync(gzip.decode(asset.readAsBytesSync()));
      db = DictDb.openFile(f.path);
      DictDb.debugUse(db);
      UserStore.debugUse(UserStore.inMemory());
    });

    test('every KANJIDIC2 kanji in every level list has a play path; the spoken text is one of its own readings', () {
      var tts = 0, hint = 0;
      for (final lv in const [5, 4, 3, 2, 1, 0]) {
        for (final k in db.kanjiByJlpt(lv, limit: 20000)) {
          final p = kanjiPlayPath(k.kunyomi, k.onyomi);
          final own = {for (final r in [...k.kunyomi, ...k.onyomi]) speakableReading(r)};
          if (p.kind == PlayPathKind.tts) {
            tts++;
            expect(own, contains(p.text), reason: k.literal);
          } else {
            hint++;
            expect(own.where((r) => r.isNotEmpty), isEmpty, reason: k.literal);
          }
        }
      }
      expect(tts, greaterThan(2000));
      expect(hint, lessThan(tts ~/ 10));
    }, skip: skip);

    testWidgets('kanji detail: reading chips are exactly KANJIDIC2 on/kun; header play button uses its reading', (t) async {
      t.view.physicalSize = const Size(1080, 6000);
      t.view.devicePixelRatio = 2.5;
      addTearDown(t.view.reset);
      final vs = (await t.runAsync(service))!;
      VoiceService.instance = vs;
      await t.pumpWidget(wrap(const CharacterDetailScreen(character: '学')));
      for (var i = 0; i < 30; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      final k = db.kanji('学')!;
      bool keyed(Widget w, String prefix) => w.key is ValueKey<String> && (w.key! as ValueKey<String>).value.startsWith(prefix);
      expect(find.byWidgetPredicate((w) => keyed(w, 'reading-on-')).evaluate().length, k.onyomi.length);
      expect(find.byWidgetPredicate((w) => keyed(w, 'reading-kun-')).evaluate().length, k.kunyomi.length);
      for (final r in k.onyomi) {
        expect(find.byKey(Key('reading-on-$r')), findsOneWidget);
      }
      expect(find.byKey(const Key('kanji-detail-play-学')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
    }, skip: skip != false);

    testWidgets('kanji grid: every tile has a play button', (t) async {
      t.view.physicalSize = const Size(1080, 2400);
      t.view.devicePixelRatio = 2.5;
      addTearDown(t.view.reset);
      await t.pumpWidget(wrap(const AcademyScreen(script: 'kanji')));
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const Key('kanji-play-一')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 3));
    }, skip: skip != false);
  });
}
