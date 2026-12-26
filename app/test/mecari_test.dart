// Google Mecari readings + pitch accent: rendering rules (橋 vs 箸, 東京), the precomputed asset, the C ABI JSON
// parser, ruby splitting, the on-device engine wrapper with a fake, and the model folder (never voicevox/).
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/audio/packs.dart';
import 'package:crimson_noir/features/readings/mecari/mecari_device.dart';
import 'package:crimson_noir/features/readings/mecari/mecari_models.dart';
import 'package:crimson_noir/features/readings/mecari/mecari_static.dart';
import 'package:crimson_noir/features/readings/mecari/mecari_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

MecariStatic _bundled() => MecariStatic.parse(utf8.decode(gzip.decode(File('assets/db/mecari_content.json.gz').readAsBytesSync())));

class _FakeRunner implements MecariEngineRunner {
  _FakeRunner(this.json);
  final String json;
  final List<String> asked = [];
  bool closed = false;
  @override
  Future<String> analyzeJson(String text) async {
    asked.add(text);
    return json;
  }

  @override
  Future<void> close() async => closed = true;
}

Widget _wrap(Widget w) => MaterialApp(home: Scaffold(body: Directionality(textDirection: TextDirection.rtl, child: SizedBox(width: 360, child: w))));

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('pitch notation', () {
    test('morae', () {
      expect(splitMoras('とうきょう'), ['と', 'う', 'きょ', 'う']);
      expect(splitMoras('ちぇっくいん'), ['ちぇ', 'っ', 'く', 'い', 'ん']);
      expect(splitMoras('かうんたー'), ['か', 'う', 'ん', 'た', 'ー']);
    });

    test('橋 (はし, odaka 2) vs 箸 (はし, atamadaka 1) vs 東京 (heiban)', () {
      expect(pitchPattern(2, 2), [false, true]); // は low, し high, falls after し (onto the particle)
      expect(pitchPattern(2, 1), [true, false]); // は high, falls after は
      expect(pitchPattern(4, 0), [false, true, true, true]); // と low, うきょう high, no fall
      expect(pitchPattern(3, 2), [false, true, false]); // nakadaka
      expect(pitchPattern(2, -1), isEmpty); // unknown: draw nothing
      expect(pitchNameFa(2, 1), contains('اول'));
      expect(pitchNameFa(4, 0), contains('هموار'));
    });

    testWidgets('ꜜ sits right after the nucleus mora; flat phrases have none', (tester) async {
      Future<List<String>> cells(AccentPhrase p) async {
        await tester.pumpWidget(_wrap(PitchPhrase(p)));
        return [for (final t in tester.widgetList<Text>(find.descendant(of: find.byType(Row), matching: find.byType(Text)))) t.data ?? ''];
      }

      expect(await cells(const AccentPhrase(0, 1, 'はし', 1)), ['は', 'ꜜ', 'し']); // 箸
      expect(await cells(const AccentPhrase(0, 1, 'はし', 2)), ['は', 'し', 'ꜜ']); // 橋
      expect(await cells(const AccentPhrase(0, 2, 'とうきょう', 0)), ['と', 'う', 'きょ', 'う']); // 東京
      expect(find.byType(CustomPaint), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an unknown accent draws no line (nothing guessed)', (tester) async {
      await tester.pumpWidget(_wrap(const PitchPhrase(AccentPhrase(0, 1, 'はし', -1))));
      expect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is PitchLinePainter), findsNothing);
      expect(find.text('ꜜ'), findsNothing);
    });
  });

  group('furigana', () {
    test('ruby over kanji runs only; okurigana stays bare', () {
      expect(rubySegments('取り消し', 'とりけし'), [(base: '取', ruby: 'と'), (base: 'り', ruby: null), (base: '消', ruby: 'け'), (base: 'し', ruby: null)]);
      expect(rubySegments('食べる', 'たべる'), [(base: '食', ruby: 'た'), (base: 'べる', ruby: null)]);
      expect(rubySegments('東京', 'とうきょう'), [(base: '東京', ruby: 'とうきょう')]);
      expect(rubySegments('は', 'は'), [(base: 'は', ruby: null)]); // particle: no ruby, は stays は
      expect(rubySegments('100万円', 'ひゃくまんえん'), [(base: '100万円', ruby: 'ひゃくまんえん')]);
      expect(rubySegments('。', null), [(base: '。', ruby: null)]);
      // katakana okurigana compared as hiragana
      expect(rubySegments('お決まり', 'おきまり'), [(base: 'お', ruby: null), (base: '決', ruby: 'き'), (base: 'まり', ruby: null)]);
      // no reading → no ruby (never guessed)
      expect(rubySegments('東京', null), [(base: '東京', ruby: null)]);
    });

    testWidgets('FuriganaText draws the reading above the kanji, legible at 360 dp', (tester) async {
      final a = MecariAnalysis('箸で食べる。', const [
        MecariToken('箸', 'はし', 0, 1),
        MecariToken('で', 'で', 1, 2),
        MecariToken('食べる', 'たべる', 2, 5),
        MecariToken('。', null, 5, 6),
      ], const []);
      await tester.pumpWidget(_wrap(FuriganaText(a)));
      expect(find.text('はし'), findsOneWidget);
      expect(find.text('た'), findsOneWidget);
      expect(find.text('で'), findsOneWidget);
      final ruby = tester.widget<Text>(find.text('はし'));
      expect(ruby.style!.fontSize, greaterThanOrEqualTo(10));
      expect(tester.takeException(), isNull);
    });
  });

  group('precomputed content (assets/db/mecari_content.json.gz)', () {
    late MecariStatic s;
    setUpAll(() => s = _bundled());

    test('covers every bundled Japanese line and parses consistently', () {
      final grammar = jsonDecode(File('assets/content/grammar.json').readAsStringSync()) as Map;
      final dialogues = jsonDecode(File('assets/content/dialogues.json').readAsStringSync()) as Map;
      final phrasebook = jsonDecode(File('assets/content/phrasebook.json').readAsStringSync()) as Map;
      final want = <String>{
        for (final p in grammar['points'] as List) for (final e in (p['examples'] as List)) e['ja'] as String,
        for (final d in dialogues['dialogues'] as List) for (final l in d['lines'] as List) l['ja'] as String,
        for (final sc in phrasebook['scenarios'] as List) for (final it in sc['items'] as List) it['ja'] as String,
      };
      expect(want.length, greaterThan(3700));
      final missing = want.where((t) => s.lookup(t) == null).toList();
      expect(missing, isEmpty);
      expect(s.engine['release'], 'models-20261223');
      for (final t in s.texts) {
        final a = s.lookup(t)!;
        for (final tok in a.tokens) {
          expect(t.substring(tok.start, tok.end), tok.surface);
        }
        for (final p in a.phrases) {
          expect(p.nucleus, inInclusiveRange(-1, p.moras.length), reason: '$t ${p.kana}');
        }
      }
    });

    test('traditional readings: particle は stays は, 東京 is とうきょう', () {
      final a = s.lookup('東京は今日もいい天気です。') ?? s.texts.map(s.lookup).firstWhere((x) => x!.tokens.any((t) => t.surface == 'は'))!;
      final ha = a.tokens.firstWhere((t) => t.surface == 'は');
      expect(ha.reading, 'は');
      final tokyo = s.texts.map(s.lookup).expand((x) => x!.tokens).firstWhere((t) => t.surface == '東京');
      expect(tokyo.reading, 'とうきょう');
    });

    test('compact round trip', () {
      final a = s.lookup(s.texts.first)!;
      final b = MecariAnalysis.fromCompact(a.text, jsonDecode(jsonEncode(a.toCompact())) as List);
      expect(b.toCompact(), a.toCompact());
    });
  });

  group('C ABI JSON', () {
    test('tokens, UTF-16 offsets (𠮟 is a surrogate pair), phrases and nucleus', () {
      const text = '𠮟られた東京の箸、行きました。';
      final a = MecariAnalysis.fromCapiJson(text, File('test/mecari/capi_sample.json').readAsStringSync());
      for (final t in a.tokens) {
        expect(text.substring(t.start, t.end), t.surface);
      }
      expect(a.tokens.first.surface, '𠮟');
      expect(a.tokens.firstWhere((t) => t.surface == '東京').reading, 'とうきょう');
      expect(a.tokens.firstWhere((t) => t.surface == '、').reading, isNull);
      expect(a.phrases.map((p) => p.kana).join(), a.tokens.map((t) => t.reading ?? '').join());
      // いき^0 まし>1 た>0 → いきまꜜした (nucleus 3), as the ABI documents
      final iki = a.phrases.firstWhere((p) => p.kana.startsWith('いき'));
      expect(iki.nucleus, 3);
    });
  });

  group('on-device engine (fake runner) and model folder', () {
    late Directory tmp;
    setUp(() => tmp = Directory.systemTemp.createTempSync('cn_mecari'));
    tearDown(() => tmp.deleteSync(recursive: true));

    MecariDevice device({required bool shipped, _FakeRunner? runner}) => MecariDevice(
          store: MecariModelStore(supportDir: () async => tmp),
          shippedCheck: () async => shipped,
          runnerFactory: (path) async => runner ?? _FakeRunner('{}'),
        );

    test('model lives in <support>/mecari/models, never under voicevox/', () async {
      final d = device(shipped: true);
      final path = await d.store.modelPath();
      expect(path, '${tmp.path}/mecari/models/mecari_readings_pitch.bin');
      expect(path.contains('voicevox'), isFalse);
    });

    test('download (fake fetch) and remove touch only the mecari folder', () async {
      final vv = Directory('${tmp.path}/voicevox/models')..createSync(recursive: true);
      File('${vv.path}/0.vvm').writeAsStringSync('voice');
      final d = device(shipped: true);
      String? url, sha;
      await d.store.download((_) {}, fetch: (u, out, s, progress) async {
        url = u;
        sha = s;
        out.writeAsBytesSync(List.filled(MecariModelFile.bytes, 0));
        progress(1);
      });
      expect(url, 'https://github.com/google/mecari/releases/download/models-20261223/mecari_readings_pitch.bin');
      expect(sha, MecariModelFile.sha256);
      expect(await d.store.installed(), isTrue);
      await d.store.remove();
      expect(await d.store.installed(), isFalse);
      expect(File('${vv.path}/0.vvm').readAsStringSync(), 'voice');
      expect(tmp.listSync(recursive: true).whereType<File>().map((f) => f.path), ['${vv.path}/0.vvm']);
    });

    test('says why it is unavailable; analyses through the runner once available', () async {
      final runner = _FakeRunner(File('test/mecari/capi_sample.json').readAsStringSync());
      expect(await device(shipped: false).unavailable(), MecariUnavailable.notShipped);
      final d = device(shipped: true, runner: runner);
      expect(await d.unavailable(), MecariUnavailable.noModel);
      expect(await d.analyze('東京'), isNull); // no model: nothing, not a guess
      File(await d.store.modelPath()).writeAsBytesSync(List.filled(MecariModelFile.bytes, 0));
      expect(await d.unavailable(), isNull);
      const text = '𠮟られた東京の箸、行きました。';
      final a = await d.analyze(text);
      expect(a!.tokens.first.surface, '𠮟');
      await d.analyze(text); // cached
      expect(runner.asked, [text]);
    });

    test('a failing engine yields nothing', () async {
      final d = MecariDevice(
        store: MecariModelStore(supportDir: () async => tmp),
        shippedCheck: () async => true,
        runnerFactory: (_) async => throw StateError('dlopen failed'),
      );
      File(await d.store.modelPath()).writeAsBytesSync(List.filled(MecariModelFile.bytes, 0));
      expect(await d.analyze('東京'), isNull);
      expect(d.lastError, contains('dlopen'));
    });

    test('the pack lists the official model with its size and SHA-256', () {
      final p = packById(mecariPackId)!;
      expect(p.files.single.url, MecariModelFile.url);
      expect(p.files.single.bytes, 29896240);
      expect(p.files.single.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
    });

    testWidgets('free-text view without the model says so and offers the download', (tester) async {
      final d = device(shipped: true);
      await tester.pumpWidget(_wrap(MecariTextView('東京に行きました。', device: d)));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
      expect(find.byKey(const Key('mecari-unavailable-noModel')), findsOneWidget);
      expect(find.byKey(const Key('mecari-open-packs')), findsOneWidget);
      expect(find.byType(FuriganaText), findsNothing);
    });
  });
}
