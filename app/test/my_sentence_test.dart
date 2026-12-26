// «جمله‌ی خودم» (feedback 2026-12-25, item 5): the sentence becomes learnable from real data — grammar map from
// /v1/analyze classed by the engine's part of speech, particles and conjugations, pitch accent + devoicing from the
// VOICEVOX AudioQuery (an honest notice when the engine is missing), reading rules from the romaji engine, and
// practice (say it with the phone's recognizer; word order).
import 'package:crimson_noir/audio/speech_input.dart';
import 'package:crimson_noir/core/models/models.dart';
import 'package:crimson_noir/core/widgets/ja_text.dart';
import 'package:crimson_noir/features/voice/custom_practice_screen.dart';
import 'package:crimson_noir/features/voice/pronunciation.dart';
import 'package:crimson_noir/romaji/romaji_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const _ja = '私は東京へ行きます。';

class _Speech implements SpeechInput {
  _Speech(this.text, {this.supported = true});
  final String text;
  final bool supported;
  @override
  bool get listening => false;
  @override
  Future<bool> supports(String lang) async => supported;
  @override
  Future<SttResult> listen(String lang, {void Function(String)? onPartial}) async => SttResult(SttOutcome.text, text: text, onDevice: true);
  @override
  Future<void> stop() async {}
}

Map<String, dynamic> _mora(String t, String c, String v, double p) => {'text': t, 'consonant': c, 'vowel': v, 'pitch': p, 'consonant_length': 0.05, 'vowel_length': 0.1};

/// Shape of a real VOICEVOX AudioQuery for the sentence (2 accent phrases; す of ます devoiced).
final _query = {
  'accent_phrases': [
    {
      'moras': [_mora('ワ', 'w', 'a', 5.6), _mora('タ', 't', 'a', 5.9), _mora('シ', 'sh', 'i', 5.9), _mora('ワ', 'w', 'a', 5.8)],
      'accent': 4,
      'pause_mora': null,
      'is_interrogative': false,
    },
    {
      'moras': [_mora('ト', 't', 'o', 5.7), _mora('オ', '', 'o', 5.9), _mora('キョ', 'ky', 'o', 5.9), _mora('オ', '', 'o', 5.8), _mora('エ', '', 'e', 5.7), _mora('イ', '', 'i', 5.8), _mora('キ', 'k', 'i', 5.9), _mora('マ', 'm', 'a', 5.6), _mora('ス', 's', 'U', 0)],
      'accent': 7,
      'pause_mora': {'text': '、', 'vowel': 'pau', 'vowel_length': 0.3},
      'is_interrogative': false,
    },
  ],
  'speedScale': 1.0,
};

Map<String, dynamic> _w(String s, String lemma, String kana, String role, {String formation = '', String usage = '', String formality = 'neutral'}) =>
    {'surface': s, 'lemma': lemma, 'reading_kana': kana, 'romaji': '', 'meaning_fa': 'معنی $s', 'grammar_role_fa': role, 'formation_fa': formation, 'usage_fa': usage, 'formality': formality};

final _analysis = AnalysisResult.fromJson({
  'japanese_sentence': _ja,
  'words': [
    _w('私', '私', 'わたし', 'ضمیر اول شخص'),
    _w('は', 'は', 'は', 'حرف اضافه‌ی نشانه‌ی موضوع', usage: 'موضوع جمله را مشخص می‌کند'),
    _w('東京', '東京', 'とうきょう', 'اسم خاص'),
    _w('へ', 'へ', 'へ', 'حرف اضافه‌ی جهت'),
    _w('行き', '行く', 'いき', 'فعل', formation: 'بن ます‌دار فعل 行く'),
    _w('ます', 'ます', 'ます', 'فعل کمکی مؤدبانه', formality: 'polite'),
  ],
  'alternatives': [],
  'honorifics_fa': ['ます لحن مؤدبانه می‌دهد.'],
  'uncertainty_fa': [],
});

Map<String, RomajiResult> _romaji = {};

void main() {
  setUpAll(() async {
    final e = RomajiEngine.instance;
    await e.warmUp();
    for (final s in [_ja, '私は東京へ行きます', '私', 'は', '東京', 'へ', '行き', 'ます', '東京行く。', '私は東京へ', '私は東京', '行きます。']) {
      _romaji[s] = await e.convert(s);
    }
    RomajiMemo.converter = (ja) async => _romaji[ja] ?? await RomajiEngine.instance.convert(ja);
  });

  group('pure', () {
    test('AudioQuery → accent phrases: Tokyo H/L pattern, devoiced す, accent type in Persian', () {
      final ps = parseAudioQuery(_query);
      expect(ps, hasLength(2));
      expect(ps[0].moras.map((m) => m.high ? 'H' : 'L').join(), 'LHHH');
      expect(ps[0].typeFa, contains('هیبان یا اوداکا'));
      expect(ps[1].moras.map((m) => m.high ? 'H' : 'L').join(), 'LHHHHHHLL');
      expect(ps[1].typeFa, contains('۷'));
      expect([for (final m in ps[1].moras) if (m.devoiced) m.text], ['ス']);
      expect(ps[1].pauseAfter, isTrue);
      final atama = parseAudioQuery({
        'accentPhrases': [
          {'moras': [_mora('ア', '', 'a', 6), _mora('メ', 'm', 'e', 5.5)], 'accent': 1},
        ],
      });
      expect(atama.single.moras.map((m) => m.high ? 'H' : 'L').join(), 'HL');
      expect(atama.single.typeFa, contains('سرافت'));
    });

    test('reading rules come from the engine tokens: は→wa, へ→e, long ō in 東京', () {
      final rules = speechRules(_romaji[_ja]!);
      final keys = rules.map((r) => '${r.kind}:${r.surface}:${r.romaji}').toList();
      expect(keys, containsAll(['particle:は:wa', 'particle:へ:e']));
      expect(rules.any((r) => r.kind == 'long' && r.surface == '東京' && r.romaji.contains('ō')), isTrue, reason: keys.join(' | '));
    });

    test('grammar classes from the engine part of speech', () {
      final c = classifyWords(_ja, _analysis.words, _romaji[_ja]!);
      expect(c[1], WordClass.particle);
      expect(c[3], WordClass.particle);
      expect(c[4], WordClass.verbAdj);
      expect(c[5], WordClass.ending);
      expect(c[2], WordClass.noun);
    });

    test('similarity', () {
      expect(similarity('watashiwa', 'watashiwa'), 1);
      expect(similarity('watashiwa', 'watashiga'), closeTo(1 - 1 / 9, 1e-9));
      expect(similarity('', 'abc'), 0);
    });
  });

  Future<void> learn(WidgetTester tester, {AudioQueryLoader? loader, SpeechInput? speech}) async {
    RomajiMemo.clear(); // futures cached by an earlier test belong to its fake clock
    tester.view.physicalSize = const Size(1080, 16000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: CustomPracticeScreen(
          converse: (b) async => {
            'transcript': b['text'],
            'japanese': _ja,
            'persian': 'من به توکیو می‌روم.',
            'segments': [
              {'ja': _ja, 'fa': 'من به توکیو می‌روم.'},
            ],
            'variants': [
              {'style': 'casual', 'label_fa': 'خودمانی', 'ja': '東京行く。', 'fa': 'می‌رم توکیو.'},
            ],
          },
          analyze: (ja) async => _analysis,
          audioQuery: loader ?? (ja) async => (_query, null),
          speech: speech ?? _Speech('私は東京へ行きます'),
        ),
      ),
    ));
    await tester.enterText(find.byKey(const Key('my-sentence-input')), 'من به توکیو می‌روم');
    await tester.tap(find.text('یاد بگیر'));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('full grammar breakdown, pitch + devoicing, reading rules', (tester) async {
    await learn(tester);
    // grammar
    expect(find.text('نقشه‌ی جمله'), findsOneWidget);
    expect(find.byKey(const Key('map-1')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('map-1')), matching: find.text('حرف اضافه')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('map-5')), matching: find.text('پایانه / فعل کمکی')), findsOneWidget);
    expect(find.text('حرف‌های اضافه (particles)'), findsOneWidget);
    expect(find.text('صرف و ساخت'), findsOneWidget);
    expect(find.textContaining('شکل فرهنگ لغت: 行く'), findsWidgets);
    expect(find.text('ます لحن مؤدبانه می‌دهد.'), findsOneWidget);
    expect(find.text('مؤدبانه'), findsWidgets); // formality chip of ます
    // pronunciation
    expect(find.byKey(const Key('pitch-0')), findsOneWidget);
    expect(find.byKey(const Key('pitch-1')), findsOneWidget);
    expect(find.byType(PitchPhraseView), findsNWidgets(2));
    expect(find.textContaining('واکه‌ی بی‌واک: در «ス»'), findsOneWidget);
    expect(find.byKey(const Key('rule-particle-は')), findsOneWidget);
    expect(find.byKey(const Key('rule-particle-へ')), findsOneWidget);
    expect(find.byKey(const Key('rule-long-東京')), findsOneWidget);
  });

  testWidgets('no on-device engine: an honest notice, no invented pitch', (tester) async {
    await learn(tester, loader: (ja) async => (null, 'بسته‌ی «صدای آفلاین ژاپنی» را دانلود کنید.'));
    expect(find.byKey(const Key('pitch-unavailable')), findsOneWidget);
    expect(find.byType(PitchPhraseView), findsNothing);
    expect(find.byKey(const Key('rule-particle-は')), findsOneWidget, reason: 'engine rules still shown');
  });

  testWidgets('practice: say it (recognizer) and put the words in order', (tester) async {
    await learn(tester);
    await tester.tap(find.byKey(const Key('say-mic')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('۱۰۰٪'), findsOneWidget);
    expect(find.textContaining('قبول'), findsOneWidget);

    for (var i = 0; i < 6; i++) {
      await tester.tap(find.byKey(Key('wo-p-$i')));
      await tester.pump();
    }
    await tester.tap(find.byKey(const Key('wo-check')));
    await tester.pump();
    expect(find.text('درست است!'), findsOneWidget);
  });

  testWidgets('practice: a wrong word order and a sentence said differently', (tester) async {
    await learn(tester, speech: _Speech('私は東京'));
    await tester.tap(find.byKey(const Key('say-mic')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final score = tester.widget<Text>(find.byKey(const Key('say-score'))).data!;
    expect(score, isNot('۱۰۰٪'));
    for (final i in [1, 0, 2, 3, 4, 5]) {
      await tester.tap(find.byKey(Key('wo-p-$i')));
      await tester.pump();
    }
    await tester.tap(find.byKey(const Key('wo-check')));
    await tester.pump();
    expect(find.textContaining('نه هنوز'), findsOneWidget);
  });

  testWidgets('phone without a Japanese recognizer: install hint, nothing scored', (tester) async {
    await learn(tester, speech: _Speech('', supported: false));
    await tester.tap(find.byKey(const Key('say-mic')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byKey(const Key('say-note')), findsOneWidget);
    expect(find.byKey(const Key('say-score')), findsNothing);
  });
}
