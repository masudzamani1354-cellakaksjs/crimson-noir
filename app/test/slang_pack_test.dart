// «اصطلاحات» packs (assets/content/slang_{ja,fa}.json, built by tools/slang/build_slang.py):
//  • validation: no entry without reading / romaji / Finglish / meaning / example / source; ids unique; categories known;
//    the age rule (youth/school never adult voice or sexual register; adult entries only the neutral adult voice);
//  • the published manifest (data/slang/packs_manifest.json) matches the bundled bytes (SHA-256 and size), so the
//    server copy uploaded from the same file is accepted by the app;
//  • search: Persian normalisation, kana/katakana folding, romaji with or without macrons, Finglish, meaning text;
//    ranking puts exact headword matches first; the whole pack searches fast;
//  • quiz questions have 4 distinct choices with the right answer among them;
//  • a server pack is installed only when newer, SHA-256-verified and valid (fake HTTP).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crimson_noir/features/slang/slang_model.dart';
import 'package:crimson_noir/features/slang/slang_screen.dart' show buildSlangQuiz, slangVoice;
import 'package:crimson_noir/features/slang/slang_store.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(File(key).readAsBytesSync());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final jaRaw = File('assets/content/slang_ja.json').readAsStringSync();
  final faRaw = File('assets/content/slang_fa.json').readAsStringSync();
  final jaJson = jsonDecode(jaRaw) as Map<String, dynamic>;
  final faJson = jsonDecode(faRaw) as Map<String, dynamic>;
  late SlangPack ja, fa;

  setUpAll(() {
    ja = SlangPack.parse(jaRaw);
    fa = SlangPack.parse(faRaw);
  });

  group('pack validation', () {
    test('both bundled packs are valid (no missing reading / romaji / Finglish / source)', () {
      expect(validatePack(jaJson), isEmpty);
      expect(validatePack(faJson), isEmpty);
      expect(ja.entries.length, greaterThanOrEqualTo(700));
      expect(fa.entries.length, greaterThanOrEqualTo(300));
    });

    test('every Japanese entry: kana reading, Hepburn romaji, Persian meaning, JMdict source, example', () {
      final kana = RegExp(r'^[\u3040-\u30ff\u30fc・ー]+$');
      for (final e in ja.entries) {
        expect(kana.hasMatch(e.reading), isTrue, reason: '${e.word}: reading ${e.reading}');
        expect(e.romaji, matches(RegExp(r"^[a-zāīūēō']+$")), reason: e.word);
        expect(e.meaning.trim(), isNotEmpty, reason: e.word);
        expect(e.sources.first.name, contains('JMdict'), reason: e.word);
        if (e.meaningSrc == 'editor') {
          expect(e.exWord.trim(), isNotEmpty);
          expect(e.exGloss.trim(), isNotEmpty);
          expect(e.exSrc == 'editor' || e.exSrc.startsWith('tatoeba:'), isTrue);
        } else {
          // slang-3 rows: meaning written from the JMdict gloss; example only the JMdict-linked Tatoeba sentence
          expect(e.meaningSrc, 'jmdict-gloss', reason: e.word);
          if (e.hasExample) expect(e.exSrc, startsWith('tatoeba:'), reason: e.word);
        }
        expect(e.readingCheck, isNotEmpty, reason: e.word);
      }
    });

    test('every Persian entry: exact Finglish, Japanese explanation, Wiktionary source, example both ways', () {
      for (final e in fa.entries) {
        if (e.meaningSrc == 'editor' || e.finglish.isNotEmpty) expect(e.finglish, matches(RegExp(r"^[a-z' \-]+$")), reason: e.word);
        if (e.meaningSrc == 'none') {
          // slang-5 rows: no Japanese meaning in any source → the Persian definition line quoted from fa.wiktionary
          expect(e.meaning, isEmpty, reason: e.word);
          expect(e.faMeaning, isNotEmpty, reason: e.word);
          expect(e.faMeaningSrc!.url, startsWith('https://fa.wiktionary.org/wiki/'), reason: e.word);
        } else {
          expect(RegExp(r'[\u3040-\u30ff\u4e00-\u9fff]').hasMatch(e.meaning), isTrue, reason: '${e.word}: Japanese explanation');
        }
        expect(e.sources.first.url, anyOf(startsWith('https://en.wiktionary.org/wiki/'), startsWith('https://fa.wiktionary.org/wiki/'), startsWith('https://fa.wikipedia.org/wiki/')));
        if (e.meaningSrc == 'none') {
          expect(e.hasExample, isFalse, reason: e.word);
        } else if (e.meaningSrc == 'editor') {
          expect(RegExp(r'[\u0600-\u06ff]').hasMatch(e.exWord), isTrue);
          expect(RegExp(r'[\u3040-\u30ff\u4e00-\u9fff]').hasMatch(e.exGloss), isTrue);
        } else {
          expect(e.meaningSrc, 'source-def', reason: e.word);
        }
      }
      expect(fa.entries.firstWhere((e) => e.word == 'خفن').finglish, 'khafan');
    });

    test('age rule: youth/school entries never get an adult/seductive voice; adult entries only the neutral adult voice', () {
      for (final e in [...ja.entries, ...fa.entries]) {
        final v = slangVoice(e);
        expect(v.emotion, isNot('sultry'), reason: e.word);
        if (e.cat == 'youth' || e.cat == 'school') {
          expect(e.register, isNot(contains('sexual')), reason: e.word);
          expect(v.slot, isNot('m_adult'), reason: e.word);
        }
        if (e.isAdult) {
          expect(e.voice, 'adult_neutral', reason: e.word);
          expect((v.slot, v.emotion), ('m_adult', 'neutral'), reason: e.word);
        }
      }
    });

    test('categories cover what was asked (youth, school, internet, colloquial, regional, insults, adult)', () {
      for (final c in ['youth', 'school', 'net', 'colloq', 'regional', 'insult', 'sexual']) {
        expect(ja.count(c), greaterThan(20), reason: c);
      }
      for (final c in ['youth', 'colloquial', 'insult', 'sexual']) {
        expect(fa.count(c), greaterThan(10), reason: c);
      }
    });

    test('furigana (style rule): verified markup on the harder kanji, text unchanged; short plain explanations', () {
      var rubies = 0;
      for (final e in [...ja.entries, ...fa.entries]) {
        if (e.exJaRuby.isNotEmpty) {
          expect(stripRuby(e.exJaRuby), e.lang == 'ja' ? e.exWord : e.exGloss, reason: e.word);
          rubies += rubyPieces(e.exJaRuby).where((p) => p.$2 != null).length;
        }
        if (e.meaningRuby.isNotEmpty) {
          expect(stripRuby(e.meaningRuby), e.meaning, reason: e.word);
          rubies += rubyPieces(e.meaningRuby).where((p) => p.$2 != null).length;
        }
        for (final (b, r) in [...rubyPieces(e.exJaRuby), ...rubyPieces(e.meaningRuby)]) {
          if (r == null) continue;
          expect(RegExp(r'^[\u3040-\u309f]+$').hasMatch(r), isTrue, reason: '${e.word}: $b《$r》 reading is hiragana');
        }
        // plain words: short explanations
        expect(e.meaning.length, lessThanOrEqualTo(e.lang == 'ja' ? 80 : 45), reason: e.word);
      }
      expect(rubies, greaterThan(800));
      final nanpa = fa.entries.firstWhere((e) => e.word == 'مخ زدن');
      expect(nanpa.exJaRuby, contains('口説《くど》'));
      expect(rubyPieces('口説《くど》く'), [('口説', 'くど'), ('く', null)]);
      final bad = jsonDecode(faRaw) as Map<String, dynamic>;
      ((bad['entries'] as List)[0] as Map)['ja_ruby'] = '別《べつ》の文';
      expect(validatePack(bad).join(), contains('furigana'));
    });

    test('validator catches a missing reading, romaji, source and the age rule', () {
      Map<String, dynamic> copy() => jsonDecode(jaRaw) as Map<String, dynamic>;
      final a = copy();
      ((a['entries'] as List)[0] as Map)['reading'] = '';
      expect(validatePack(a).join(), contains('reading missing'));
      final b = copy();
      ((b['entries'] as List)[0] as Map)['romaji'] = 'ヤバい';
      expect(validatePack(b).join(), contains('romaji'));
      final c = copy();
      ((c['entries'] as List)[0] as Map)['sources'] = [];
      expect(validatePack(c).join(), contains('source missing'));
      final d = copy();
      final y = (d['entries'] as List).cast<Map>().firstWhere((e) => e['cat'] == 'youth');
      y['voice'] = 'adult_neutral';
      expect(validatePack(d).join(), contains('age rule'));
      expect(() => SlangPack.parse(jsonEncode(d)), throwsFormatException);
    });

    test('manifest SHA-256 and size match the bundled files', () {
      final man = jsonDecode(File('../data/slang/packs_manifest.json').readAsStringSync()) as Map<String, dynamic>;
      for (final (name, path) in [('slang-ja', 'assets/content/slang_ja.json'), ('slang-fa', 'assets/content/slang_fa.json')]) {
        final bytes = File(path).readAsBytesSync();
        expect(man[name]['sha256'], sha256.convert(bytes).toString(), reason: name);
        expect(man[name]['bytes'], bytes.length, reason: name);
      }
    });
  });

  group('search', () {
    List<String> words(SlangPack p, String q, {String? cat}) => [for (final e in SlangSearch.filter(p.entries, query: q, cat: cat)) e.word];

    test('kana, katakana and kanji', () {
      expect(words(ja, 'やばい').first, 'ヤバい');
      expect(words(ja, 'ヤバイ').first, 'ヤバい');
      expect(words(ja, '草'), contains('草'));
      expect(words(ja, 'ちゅうにびょう').first, '中二病');
    });

    test('romaji with or without macrons / doubled vowels', () {
      expect(words(ja, 'chuuju'), contains('中受'));
      expect(words(ja, 'chuju'), contains('中受'));
      expect(words(ja, 'chūju'), contains('中受'));
      expect(words(ja, 'YABAI').first, 'ヤバい');
      expect(words(ja, 'jojaku'), contains('情弱'));
    });

    test('Persian meaning with Arabic letters, ZWNJ or spaces', () {
      // «چندش» appears in キモい's meaning
      expect(words(ja, 'چندش'), contains('キモい'));
      // Arabic yeh/kaf and a ZWNJ-less spelling still match «خسته‌کننده»
      expect(words(ja, 'خستهكننده'), contains('つまんない'));
      expect(words(ja, 'خسته كننده'), contains('つまんない'));
    });

    test('Persian pack: Persian, Finglish and Japanese', () {
      expect(words(fa, 'خفن').first, 'خفن');
      expect(words(fa, 'khafan').first, 'خفن');
      expect(words(fa, 'KHAFAN').first, 'خفن');
      expect(words(fa, 'ナンパ'), contains('مخ زدن'));
      expect(words(fa, 'رل'), containsAll(['رل', 'رل زدن']));
    });

    test('category filter and exact matches rank first', () {
      final r = SlangSearch.filter(ja.entries, query: 'kusa');
      expect(r.first.word, '草');
      expect(words(ja, '', cat: 'regional').length, ja.count('regional'));
    });

    test('full pack, 500 queries well under a frame budget each', () {
      final sw = Stopwatch()..start();
      const qs = ['ya', 'まじ', 'kimo', 'خفن', 'سکس', 'ネット', 'chu', 'ばか', 'fuck', 'ه'];
      var n = 0;
      for (var i = 0; i < 50; i++) {
        for (final q in qs) {
          n += SlangSearch.filter(ja.entries, query: q).length;
          n += SlangSearch.filter(fa.entries, query: q).length;
        }
      }
      sw.stop();
      expect(n, greaterThan(0));
      // 1000 full-pack searches; on CI this is ~100–300 ms (≈0.3 ms each, far below a 16 ms frame)
      expect(sw.elapsedMilliseconds, lessThan(4000));
    });
  });

  test('quiz: 10 questions, 4 distinct choices, answer included', () {
    final qs = buildSlangQuiz(ja.entries, ja.entries, seed: 7);
    expect(qs, hasLength(10));
    for (final q in qs) {
      expect(q.choices, hasLength(4));
      expect(q.choices[q.answer].id, q.entry.id);
      expect(q.choices.map((c) => c.meaning).toSet(), hasLength(4));
      expect(q.choices.map((c) => c.word).toSet(), hasLength(4));
    }
    final school = buildSlangQuiz(ja.entries.where((e) => e.cat == 'school').toList(), ja.entries, seed: 3);
    expect(school.every((q) => q.entry.cat == 'school'), isTrue);
  });

  group('server update', () {
    late Directory tmp;
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      tmp = Directory.systemTemp.createTempSync('cn-slang-');
    });
    tearDown(() => tmp.deleteSync(recursive: true));

    Uint8List newer(int version) {
      final j = jsonDecode(jaRaw) as Map<String, dynamic>;
      j['version'] = version;
      ((j['entries'] as List)[0] as Map)['fa'] = 'نسخه‌ی سرور';
      return Uint8List.fromList(utf8.encode(jsonEncode(j)));
    }

    SlangStore store(Map<String, (int, Uint8List)> routes) => SlangStore(
      bundle: DiskBundle(),
      supportDir: () async => tmp,
      baseUrl: () => 'https://cn.example/',
      fetch: (u) async => routes[u.path] ?? (404, Uint8List(0)),
    );

    Uint8List meta(Uint8List body, int v, {String? sha}) =>
        Uint8List.fromList(utf8.encode(jsonEncode({'name': 'slang-ja', 'version': v, 'sha256': sha ?? sha256.convert(body).toString(), 'bytes': body.length})));

    test('newer + verified + valid → installed and used after restart', () async {
      final v = ja.version + 1;
      final body = newer(v);
      final s = store({'/v1/packs/slang-ja/meta': (200, meta(body, v)), '/v1/packs/slang-ja': (200, body)});
      final r = await s.checkForUpdates(force: true);
      expect(r.first.updated, isTrue);
      expect(r.first.version, v);
      expect((await s.load('slang-ja')).entries.first.meaning, 'نسخه‌ی سرور');
      // a fresh store (next app start) picks the downloaded copy
      final s2 = store(const {});
      expect((await s2.load('slang-ja')).version, v);
    });

    test('wrong SHA-256 → not installed', () async {
      final body = newer(ja.version + 2);
      final s = store({'/v1/packs/slang-ja/meta': (200, meta(body, ja.version + 2, sha: '0' * 64)), '/v1/packs/slang-ja': (200, body)});
      final r = await s.checkForUpdates(force: true);
      expect(r.first.updated, isFalse);
      expect(r.first.message, contains('SHA-256'));
      expect((await s.load('slang-ja')).version, ja.version);
    });

    test('same or older version → nothing downloaded', () async {
      var bodyFetched = false;
      final body = newer(ja.version);
      final s = SlangStore(
        bundle: DiskBundle(),
        supportDir: () async => tmp,
        baseUrl: () => 'https://cn.example',
        fetch: (u) async {
          if (u.path == '/v1/packs/slang-ja') bodyFetched = true;
          return u.path.endsWith('/meta') ? (200, meta(body, ja.version)) : (200, body);
        },
      );
      final r = await s.checkForUpdates(force: true);
      expect(r.every((x) => !x.updated), isTrue);
      expect(bodyFetched, isFalse);
    });

    test('invalid server pack (missing reading) → rejected', () async {
      final j = jsonDecode(jaRaw) as Map<String, dynamic>;
      j['version'] = 9;
      ((j['entries'] as List)[3] as Map)['reading'] = '';
      final body = Uint8List.fromList(utf8.encode(jsonEncode(j)));
      final s = store({'/v1/packs/slang-ja/meta': (200, meta(body, 9)), '/v1/packs/slang-ja': (200, body)});
      final r = await s.checkForUpdates(force: true);
      expect(r.first.updated, isFalse);
      expect(r.first.message, contains('معتبر نیست'));
    });

    test('no server address → says so, no request', () async {
      final s = SlangStore(bundle: DiskBundle(), supportDir: () async => tmp, baseUrl: () => '', fetch: (u) async => throw StateError('no request expected'));
      final r = await s.checkForUpdates(force: true);
      expect(r.single.message, contains('سرور'));
    });

    test('favourites persist', () async {
      final s = store(const {});
      await s.favorites();
      await s.toggleFavorite('ja-1012840-1');
      expect(s.isFavorite('ja-1012840-1'), isTrue);
      final sp = await SharedPreferences.getInstance();
      expect(sp.getStringList(SlangStore.favKey), ['ja-1012840-1']);
      await s.toggleFavorite('ja-1012840-1');
      expect(s.isFavorite('ja-1012840-1'), isFalse);
    });
  });
}
