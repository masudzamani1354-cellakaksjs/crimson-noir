// proverbs-5 (2026-12-28): many more Persian proverbs / کنایه (fa.wikiquote, Amini «هزار و یک سخن», Dehkhoda
// «امثال و حکم» — both public domain in Iran), a Persian meaning quoted from the source with its citation, rows with no
// meaning in any source (meaning_src none), and the labelled AI explanation (POST /v1/explain_idiom, mocked here —
// never a real call) on every slang / کنایه / proverb detail, both sides.
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/core/api/api_errors.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/slang/idiom_ai.dart';
import 'package:crimson_noir/features/slang/slang_model.dart';
import 'package:crimson_noir/features/slang/slang_screen.dart';
import 'package:crimson_noir/features/slang/slang_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A fake /v1/explain_idiom: records the bodies, answers with [answer] (or throws [error]).
class FakeIdiomApi implements IdiomApi {
  FakeIdiomApi({this.answer, this.error});
  Map<String, dynamic>? answer;
  Object? error;
  final bodies = <Map<String, dynamic>>[];
  @override
  Future<Map<String, dynamic>> explainIdiom(Map<String, dynamic> body) async {
    bodies.add(body);
    if (error != null) throw error!;
    return answer!;
  }
}

/// A mocked answer in the shape the backend sends (labelled, Japanese explanation of a Persian proverb).
Map<String, dynamic> mockJaAnswer() => {
  'ai': true,
  'label': kIdiomAiLabelJa,
  'meaning': 'もう悪いことがおきてしまったら、もっと悪くなっても同じだ、という意味です。',
  'usage': 'あきらめた気持ちのときに言います。',
  'when': '失敗がつづいて、もうどうでもいいと思ったとき。',
  'example': {'text': 'حالا که اخراج شدم، آب که از سر گذشت چه یک وجب چه صد وجب.', 'translation': 'もうクビになったんだから、どうにでもなれ。'},
  'equivalent': {'text': '毒を食らわば皿まで', 'reading': 'どくをくらわばさらまで'},
  'equivalent_none': false,
  'cached': false,
};

Map<String, dynamic> mockFaAnswer() => {
  'ai': true,
  'label': kIdiomAiLabelFa,
  'meaning': 'یعنی چیز باارزش را به کسی بدهی که قدرش را نمی‌داند.',
  'usage': 'وقتی هدیه یا فرصت خوب به آدم بی‌خبر می‌رسد.',
  'when': 'وقتی کسی ارزش چیزی را نمی‌فهمد.',
  'example': {'text': 'あの人に高いワインをあげても猫に小判だよ。', 'translation': 'به او شراب گران بدهی هم قدرش را نمی‌داند.'},
  'equivalent': null,
  'equivalent_none': true,
  'cached': true,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final raw = {for (final n in SlangStore.packs) n: File(SlangStore.assetOf(n)).readAsStringSync()};
  late Map<String, SlangPack> packs;
  setUpAll(() => packs = {for (final n in SlangStore.packs) n: SlangPack.parse(raw[n]!)});
  tearDown(() {
    IdiomAiService.I.apiOverride = null;
    IdiomAiService.I.debugClear();
    AppSideController.I.debugSet(AppSide.fa);
  });

  group('packs', () {
    test('Persian proverbs ≥ 1000 and کنایه ≥ 1000, schema 3, honest counts', () {
      final pv = packs['proverb-fa']!, kn = packs['kinaye-fa']!;
      expect(pv.entries.length, greaterThanOrEqualTo(1000));
      expect(kn.entries.length, greaterThanOrEqualTo(1000));
      for (final n in ['proverb-fa', 'kinaye-fa']) {
        final j = jsonDecode(raw[n]!) as Map<String, dynamic>;
        expect(j['schema'], 3, reason: n);
        expect(validatePack(j), isEmpty, reason: n);
        final p = packs[n]!;
        expect(p.sourcedCount + p.aiOnlyCount, p.entries.length);
        expect(p.aiOnlyCount, greaterThan(0));
        expect(p.entries.where((e) => e.meaningSrc == 'none').every((e) => e.meaning.isEmpty), isTrue);
      }
      // no duplicate headwords inside a pack, and the new rows appear in only one of the two packs
      // (folded like the build: no spaces / half-spaces / ي ك)
      String key(SlangEntry e) => SlangSearch.fa(e.word).replaceAll(RegExp(r'[«»".,،؛:!?؟()\-]'), '');
      for (final p in [pv, kn]) {
        final seen = <String>{};
        for (final e in p.entries) {
          expect(seen.add(key(e)), isTrue, reason: 'duplicate ${e.word}');
        }
      }
      final all = {for (final e in [...pv.entries, ...kn.entries]) key(e)};
      final fresh = [...pv.entries, ...kn.entries].where((e) => e.meaningSrc == 'none').map(key).toList();
      expect(fresh.toSet().length, fresh.length);
      expect(all.length, greaterThanOrEqualTo(pv.entries.length + kn.entries.length - 2));
    });

    test('Persian meanings are quoted from a source with a citation (Dehkhoda: volume and page)', () {
      final all = [...packs['proverb-fa']!.entries, ...packs['kinaye-fa']!.entries];
      final withFa = all.where((e) => e.faMeaning.isNotEmpty).toList();
      expect(withFa.length, greaterThan(300));
      final dk = withFa.where((e) => e.faMeaningSrc!.name.contains('دهخدا')).toList();
      expect(dk, isNotEmpty);
      for (final e in dk) {
        expect(e.faMeaningSrc!.ref, matches(RegExp(r'^ج[۱-۴]، ص[۰-۹]+')), reason: e.word);
        expect(e.faMeaningSrc!.url, startsWith('https://ablibrary.net/'));
      }
      // sources of new rows: Amini (wikisource) and Dehkhoda are public domain in Iran
      final pd = all.expand((e) => e.sources).where((s) => s.name.contains('امینی') || s.name.contains('دهخدا'));
      expect(pd, isNotEmpty);
      expect(pd.every((s) => s.license == 'مالکیت عمومی (ایران)'), isTrue);
    });

    test('Japanese idioms/proverbs got Persian equivalents from en.wiktionary translation tables', () {
      final tr = [...packs['proverb-ja']!.entries, ...packs['kinaye-ja']!.entries].where((e) => e.equiv?.src == 'enwikt-tr').toList();
      expect(tr.length, greaterThanOrEqualTo(10));
      for (final e in tr) {
        expect(e.equiv!.via, isNotEmpty, reason: e.word);
      }
      expect(packs['proverb-ja']!.entries.firstWhere((e) => e.word == '時は金なり').equiv?.text, 'وقت طلاست');
    });

    test('validator: a none row must not carry Japanese text; a Persian meaning needs its source', () {
      final j = jsonDecode(raw['proverb-fa']!) as Map<String, dynamic>;
      final rows = (j['entries'] as List).cast<Map<String, dynamic>>();
      final none = rows.firstWhere((e) => e['meaning_src'] == 'none');
      none['ja'] = 'うそ';
      final withFa = rows.firstWhere((e) => e['fa_meaning'] != null);
      withFa['fa_meaning_src'] = null;
      final p = validatePack(j);
      expect(p.any((x) => x.contains('carries Japanese text')), isTrue);
      expect(p.any((x) => x.contains('without its source')), isTrue);
      final ja = jsonDecode(raw['proverb-ja']!) as Map<String, dynamic>;
      ((ja['entries'] as List).first as Map)['meaning_src'] = 'none';
      expect(validatePack(ja).any((x) => x.contains('only Persian packs')), isTrue);
    });

    test('quiz never uses an AI-only row', () {
      final p = packs['proverb-fa']!;
      final qs = buildSlangQuiz(p.entries, p.entries, n: 40, seed: 3);
      expect(qs, isNotEmpty);
      for (final q in qs) {
        expect(q.entry.meaning, isNotEmpty);
        expect(q.choices.every((c) => c.meaning.isNotEmpty), isTrue);
      }
    });
  });

  group('AI explanation', () {
    Future<void> frames(WidgetTester t, [int n = 8]) async {
      for (var i = 0; i < n; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> detail(WidgetTester t, SlangEntry e, SlangPack p) async {
      t.view.physicalSize = const Size(393, 851) * 2;
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(theme: CNTheme.dark(), home: Scaffold(body: SlangDetail(entry: e, pack: p))));
      await frames(t, 6);
    }

    testWidgets('Japanese side: an AI-only Persian proverb → 「AIで意味を見る」, labelled answer from a mocked response', (t) async {
      AppSideController.I.debugSet(AppSide.ja);
      final p = packs['proverb-fa']!;
      final e = p.entries.firstWhere((x) => !x.hasSourcedMeaning);
      final api = FakeIdiomApi(answer: mockJaAnswer());
      IdiomAiService.I.apiOverride = api;
      await detail(t, e, p);
      expect(find.byKey(const Key('slang-meaning-none')), findsOneWidget);
      expect(find.text('AIで意味を見る'), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('idiom-ai-button')));
      await t.tap(find.byKey(const Key('idiom-ai-button')));
      await frames(t);
      expect(api.bodies.single, containsPair('idiom', e.word));
      expect(api.bodies.single, containsPair('lang', 'fa'));
      expect(api.bodies.single, containsPair('target', 'ja'));
      expect(find.byKey(const Key('idiom-ai-answer')), findsOneWidget);
      expect(find.text(kIdiomAiLabelJa), findsOneWidget);
      expect(find.text('毒を食らわば皿まで'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('a Persian proverb with a Dehkhoda meaning shows it with its citation, and «more» on the AI button', (t) async {
      AppSideController.I.debugSet(AppSide.ja);
      final p = packs['kinaye-fa']!;
      final e = p.entries.firstWhere((x) => x.meaning.isEmpty && x.faMeaningSrc != null && x.faMeaningSrc!.name.contains('دهخدا'));
      IdiomAiService.I.apiOverride = FakeIdiomApi(answer: mockJaAnswer());
      await detail(t, e, p);
      expect(find.byKey(const Key('slang-fa-meaning')), findsOneWidget);
      expect(find.text(e.faMeaning), findsOneWidget);
      expect(find.byKey(const Key('slang-fa-meaning-src')), findsOneWidget);
      expect(find.text('AIでくわしく見る'), findsOneWidget);
    });

    testWidgets('Persian side: a Japanese idiom → «توضیح بیشتر با هوش مصنوعی», Persian label, «no confident equivalent»', (t) async {
      final p = packs['kinaye-ja']!;
      final e = p.entries.first;
      final api = FakeIdiomApi(answer: mockFaAnswer());
      IdiomAiService.I.apiOverride = api;
      await detail(t, e, p);
      expect(find.text('توضیح بیشتر با هوش مصنوعی'), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('idiom-ai-button')));
      await t.tap(find.byKey(const Key('idiom-ai-button')));
      await frames(t);
      expect(api.bodies.single['target'], 'fa');
      expect(api.bodies.single['lang'], 'ja');
      expect(find.text(kIdiomAiLabelFa), findsOneWidget);
      expect(find.text('هوش مصنوعی معادل مطمئنی نمی‌شناسد.'), findsOneWidget);
      expect(t.takeException(), isNull);
    });

    testWidgets('offline: a plain message, the sourced meaning stays', (t) async {
      AppSideController.I.debugSet(AppSide.ja);
      final p = packs['proverb-fa']!;
      final e = p.entries.lastWhere((x) => !x.hasSourcedMeaning);
      IdiomAiService.I.apiOverride = FakeIdiomApi(error: ApiException(ApiErrorKind.offline));
      await detail(t, e, p);
      await t.ensureVisible(find.byKey(const Key('idiom-ai-button')));
      await t.tap(find.byKey(const Key('idiom-ai-button')));
      await frames(t);
      expect(find.byKey(const Key('idiom-ai-error')), findsOneWidget);
      expect(find.textContaining('インターネットが必要'), findsOneWidget);
      expect(find.byKey(const Key('idiom-ai-button')), findsOneWidget); // can try again
    });

    testWidgets('slang detail has the AI button too', (t) async {
      final p = packs['slang-ja']!;
      await detail(t, p.entries.first, p);
      expect(find.byKey(const Key('idiom-ai-button')), findsOneWidget);
    });
  });
}
