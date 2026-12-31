// Japanese-speaker side: Persian phrasebook + dialogues (fa_phrases pack), listening questions in the Persian tests,
// the letter writing test and its shape score, dialogue voices by speaker gender.
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/audio/fa/fa_voices.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/core/widgets/cn_widgets.dart';
import 'package:crimson_noir/features/learn/exams/exam_builder.dart';
import 'package:crimson_noir/features/learn/fa/fa_conjugator.dart';
import 'package:crimson_noir/features/learn/fa/fa_course_screen.dart' show parseGlyphPath;
import 'package:crimson_noir/features/learn/fa/fa_phrases_screen.dart';
import 'package:crimson_noir/features/learn/fa/fa_write_quiz.dart';
import 'package:crimson_noir/features/learn/learn_pack.dart';
import 'package:crimson_noir/features/learn/learn_sides.dart';
import 'package:crimson_noir/features/learn/learn_routes.dart';
import 'package:crimson_noir/features/voice/content.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(File(key).readAsBytesSync());
}

Map<String, dynamic> _pack(String n) => jsonDecode(File('assets/content/$n.json').readAsStringSync()) as Map<String, dynamic>;
List<Map<String, dynamic>> _maps(Object? l) => [for (final e in (l as List? ?? const [])) (e as Map).cast<String, dynamic>()];

final _persian = RegExp(r'[\u0600-\u06ff]');
final _kana = RegExp(r'[\u3040-\u30ff\u3400-\u9fff]');

Future<void> _frames(WidgetTester t, [int n = 15]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  final p = _pack('fa_phrases');
  final items = [for (final s in _maps(p['scenes'])) ..._maps(s['items'])];
  final lines = [for (final d in _maps(p['dialogues'])) ..._maps(d['lines'])];

  group('pack', () {
    test('size: twin of the Persian side (256 phrases, 140 dialogue lines)', () {
      expect(items.length, greaterThanOrEqualTo(250));
      expect(_maps(p['scenes']).length, greaterThanOrEqualTo(10));
      expect(lines.length, greaterThanOrEqualTo(135));
      expect(_maps(p['dialogues']).length, greaterThanOrEqualTo(20));
      expect(_maps(p['sources']), isNotEmpty);
    });
    test('every line: Persian, Latin reading, Japanese meaning; ids unique', () {
      final ids = <String>{};
      for (final it in [...items, ...lines]) {
        expect(ids.add(it['id'] as String), isTrue, reason: '${it['id']}');
        expect(_persian.hasMatch(it['fa'] as String), isTrue, reason: '${it['id']}');
        expect(_persian.hasMatch(it['latin'] as String), isFalse, reason: '${it['id']} Latin');
        expect(_kana.hasMatch(it['ja'] as String), isTrue, reason: '${it['id']} Japanese');
        expect(_persian.hasMatch(it['ja'] as String), isFalse, reason: '${it['id']} Japanese has no Persian');
        expect((it['ja'] as String).contains('{'), isFalse, reason: 'readings rendered as 《》');
      }
    });
    test('dialogues: every speaker is a woman or a man of the cast', () {
      for (final d in _maps(p['dialogues'])) {
        final cast = (d['cast'] as Map).cast<String, dynamic>();
        for (final c in cast.values) {
          expect(['f', 'm'], contains((c as Map)['gender']));
        }
        for (final l in _maps(d['lines'])) {
          expect(cast.containsKey(l['who']), isTrue, reason: '${l['id']}');
        }
      }
    });
    test('no personal surname from the old phrasebook', () {
      expect(jsonEncode(p).contains('زمانی'), isFalse);
      expect(jsonEncode(p).contains('ザマニ'), isFalse);
    });
  });

  group('routes', () {
    test('phrasebook, dialogues, writing test: Japanese side only', () {
      for (final id in ['ja.phrases', 'ja.dialogues', 'ja.writequiz']) {
        final f = kLearnSideFeatures.firstWhere((f) => f.id == id);
        expect(f.side, 'ja');
        expect(kLearnScreens.containsKey(f.route), isTrue, reason: id);
      }
    });
  });

  group('listening', () {
    test('Persian tests have listening questions with Japanese options; still 10 per stage', () {
      final verbs = [for (final v in _maps(_pack('fa_verbs')['verbs'])) FaVerb.fromJson(v)];
      var listen = 0;
      for (var l = 0; l < kFaLevels.length; l++) {
        for (var s = 0; s < kStagesPerLevel; s++) {
          final qs = buildFaStage(verbs: verbs, culture: _pack('culture'), ency: _pack('ency'), course: _pack('fa_course'), phrases: p, level: l, stage: s);
          expect(qs.length, 10, reason: 'level $l stage $s');
          for (final q in qs.where((q) => q.kind == ExamKind.faListen)) {
            listen++;
            expect(q.options.toSet().length, 4);
            expect(q.speak, q.stem);
            expect(_persian.hasMatch(q.options[q.answer]), isFalse);
            expect([...items, ...lines].any((x) => x['fa'] == q.stem && x['ja'] == q.options[q.answer]), isTrue);
          }
        }
      }
      expect(listen, kFaLevels.length * kStagesPerLevel);
    });
    test('levels: short lines first', () {
      final a = faListenQs(p, 0, Random(1), 5), c = faListenQs(p, 2, Random(1), 5);
      final la = a.map((q) => q.stem.length).reduce(max), lc = c.map((q) => q.stem.length).reduce(min);
      expect(la, lessThanOrEqualTo(lc));
    });
  });

  group('writing score', () {
    final letters = _maps(_pack('fa_course')['letters']);
    List<Path> glyph(String ch) => [for (final s in _maps(letters.firstWhere((l) => l['ch'] == ch)['strokes'])) parseGlyphPath(s['d'] as String)];
    // ink that fills the letter (scan lines through its inside), as a careful learner's strokes would cover it
    List<List<Offset>> fill(List<Path> g, {double scale = 1, Offset shift = Offset.zero}) {
      var b = g.first.getBounds();
      for (final x in g.skip(1)) {
        b = b.expandToInclude(x.getBounds());
      }
      final out = <List<Offset>>[];
      for (var y = b.top; y <= b.bottom; y += b.height / 30) {
        List<Offset>? run;
        for (var x = b.left; x <= b.right; x += b.width / 60) {
          final inside = g.any((p) => p.contains(Offset(x, y)));
          if (inside) {
            (run ??= []).add(Offset(x, y) * scale + shift);
          } else if (run != null) {
            out.add(run);
            run = null;
          }
        }
        if (run != null) out.add(run);
      }
      return out;
    }

    test('the letter itself scores high, wherever and however big it is drawn', () {
      for (final ch in ['ب', 'ا', 'ش', 'ع']) {
        final g = glyph(ch);
        final s1 = traceScore(g, fill(g));
        final s2 = traceScore(g, fill(g, scale: 0.2, shift: const Offset(30, 40)));
        expect(s1, greaterThanOrEqualTo(80), reason: ch);
        expect((s1 - s2).abs(), lessThanOrEqualTo(8), reason: '$ch size/position do not matter');
      }
    });
    test('another letter or a scribble scores low; nothing drawn = 0', () {
      final alef = glyph('ا'), sin = glyph('س');
      expect(traceScore(alef, fill(sin)), lessThan(kWritePass));
      expect(traceScore(sin, const [[Offset(0, 0), Offset(100, 100)]]), lessThan(kWritePass));
      expect(traceScore(sin, const []), 0);
    });
  });

  group('voices', () {
    test('a dialogue speaker keeps the engine choice and asks for a voice of their gender', () {
      const s = FaSpec.speaker('m');
      expect(s.engine, FaEngine.auto);
      expect(s.gender, 'm');
      expect(faVoicesOfGender('f').every((v) => v.gender == 'f'), isTrue);
      expect(faVoicesOfGender('m').map((v) => v.id), containsAllInOrder(['ganji', 'amir']));
      // Edge Persian is Farid only (user: Dilara sounds bad); Gemini keeps both genders
      expect(kEdgeFaVoices.map((v) => v.id), ['fa-IR-FaridNeural']);
      expect(kGeminiFaVoices.any((v) => v.gender == 'f') && kGeminiFaVoices.any((v) => v.gender == 'm'), isTrue);
    });
  });

  group('screens', () {
    setUpAll(() => ContentStore.bundle = _DiskBundle());
    Future<void> pump(WidgetTester t, Widget w) async {
      AppSideController.I.debugSet(AppSide.ja); // set() awaits SharedPreferences, which never answers inside testWidgets
      addTearDown(() => AppSideController.I.debugSet(AppSide.fa));
      ContentStore.clear();
      LearnPacks.clearForTests();
      t.view.physicalSize = const Size(420, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(theme: CNTheme.dark(), home: w));
      for (var k = 0; k < 20; k++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
        await _frames(t, 3);
        if (find.byType(CNLoader).evaluate().isEmpty) break;
      }
      await _frames(t, 10);
    }

    testWidgets('phrasebook: scenes as tabs, Persian line + Latin + meaning', (t) async {
      await pump(t, const FaPhrasebookScreen());
      expect(find.byKey(const Key('faphr-tab-basics')), findsOneWidget);
      expect(find.byKey(const Key('faphr-fp.basics.00')), findsOneWidget);
      expect(find.text('سلام.'), findsOneWidget);
      expect(find.byKey(const Key('fa-latin')), findsWidgets);
    });
    testWidgets('dialogues: list → a dialogue with bubbles and play-all', (t) async {
      await pump(t, const FaDialoguesScreen());
      await t.tap(find.byKey(const Key('fadlg-taxi')));
      await _frames(t, 10);
      expect(find.byKey(const Key('fadlg-line-0')), findsOneWidget);
      expect(find.byKey(const Key('fadlg-playall')), findsOneWidget);
      await t.tap(find.byKey(const Key('fadlg-latin')));
      await _frames(t, 3);
    });
    testWidgets('writing test: draw, grade, score shown', (t) async {
      await pump(t, const FaWriteQuizScreen(seed: 1));
      expect(find.byKey(const Key('writeq-prompt')), findsOneWidget);
      final pad = find.byKey(const Key('writeq-pad'));
      final c = t.getCenter(pad);
      final g = await t.startGesture(c - const Offset(0, 60));
      await g.moveBy(const Offset(0, 60));
      await g.moveBy(const Offset(0, 60));
      await g.up();
      await _frames(t, 3);
      await t.tap(find.byKey(const Key('writeq-grade')));
      await _frames(t, 3);
      expect(find.byKey(const Key('writeq-score')), findsOneWidget);
      expect(find.byKey(const Key('writeq-next')), findsOneWidget);
    });
  });
}
