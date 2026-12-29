// The pronunciation lab screen with every outside part faked (recorder writes a fixture WAV, recognizer and
// reference are fakes, AI feedback is a mocked API — never real Gemini, never a real microphone or engine).
import 'dart:io';
import 'dart:typed_data';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/audio/speech_input.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/core/api/api_errors.dart';
import 'package:crimson_noir/core/widgets/bidi_text.dart';
import 'package:crimson_noir/core/widgets/ruby_label.dart';
import 'package:crimson_noir/features/assistant/assistant_voice_logic.dart';
import 'package:crimson_noir/features/pronounce/pron_check.dart';
import 'package:crimson_noir/features/pronounce/pron_lab.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pron_fixtures.dart';

class FakeRecorder implements TakeRecorder {
  FakeRecorder(this.wav);
  Uint8List wav;
  String? _path;
  bool permission = true;
  @override
  Future<bool> hasPermission() async => permission;
  @override
  Future<void> start(String path) async => _path = path;
  @override
  Future<String?> stop() async {
    File(_path!).writeAsBytesSync(wav);
    return _path;
  }
}

class FakeFileStt implements FileRecognizer {
  FakeFileStt(this.result);
  SttResult result;
  @override
  Future<SttResult> recognize(String path, String lang) async => result;
}

class FakeLive implements SpeechInput {
  FakeLive(this.text);
  String text;
  @override
  Future<bool> supports(String lang) async => true;
  @override
  Future<SttResult> listen(String lang, {void Function(String)? onPartial}) async => SttResult(SttOutcome.text, text: text);
  @override
  Future<void> stop() async {}
  @override
  bool get listening => false;
}

class FakePlayer implements TakePlayer {
  final List<String> played = [];
  @override
  Future<void> playBytes(Uint8List wav) async => played.add('ref:${wav.length}');
  @override
  Future<void> playFile(String path) async => played.add('take');
  @override
  Future<void> stop() async {}
}

class FakePronApi implements PronFeedbackApi {
  Object? error;
  Map<String, dynamic>? body;
  @override
  Future<Map<String, dynamic>> pronFeedback(Map<String, dynamic> b) async {
    body = b;
    if (error != null) throw error!;
    return {
      'heard': 'こひい',
      'overall': 64,
      'summary': 'کشش «ー» کوتاه بود.',
      'tips': [
        {'part': 'length', 'text': '«ー» بعد از «コ» را دو برابر نگه دار.'},
      ],
      'ai': true,
      'label': 'بازخورد هوش مصنوعی — ممکن است اشتباه باشد',
    };
  }
}

Widget app(Widget child, {required bool ja}) => MaterialApp(
      theme: CNTheme.dark(),
      debugShowCheckedModeBanner: false,
      builder: (c, w) => Directionality(textDirection: ja ? TextDirection.ltr : TextDirection.rtl, child: w!),
      home: child,
    );

String texts(WidgetTester t) => [
      for (final w in t.widgetList<RubyLabel>(find.byType(RubyLabel))) w.markup,
      for (final w in t.widgetList<BidiText>(find.byType(BidiText))) w.text,
      for (final w in t.widgetList<Text>(find.byType(Text))) w.data ?? '',
    ].join('\n');

void main() {
  final tmp = Directory('build/pron_test_tmp')..createSync(recursive: true);
  const ja = SpeechUnit(lang: 'ja', display: 'コーヒー', speak: 'コーヒー', line: 0);
  const fa = SpeechUnit(lang: 'fa', display: 'کتابِ من', speak: 'کتابِ من', line: 0);
  final ref = jaRef();

  PronDeps deps({required SttResult stt, required Uint8List take, bool refOk = true, FakePronApi? api, FakePlayer? player, String lang = 'ja'}) => PronDeps(
        recorder: FakeRecorder(take),
        fileStt: FakeFileStt(stt),
        liveStt: FakeLive('コーヒー'),
        player: player ?? FakePlayer(),
        reference: (text, l, rate) async {
          if (!refOk) throw ReferenceUnavailable('VOICEVOX لازم است');
          return lang == 'ja' ? ReferenceAudio(wavOf(ref.$1), ref.$2, 'voicevox') : ReferenceAudio(wavOf(faFixture(stressAt: 2)), const [], 'piper');
        },
        readingOf: (s) async => RegExp(r'^[\u3040-\u30ffー]+$').hasMatch(s) ? kanaMoras(s) : null,
        accentOf: (s) async => (const [true, false, false, false], const <int>{}),
        api: api ?? FakePronApi(),
        online: () => true,
        tempDir: () async => tmp.path,
      );

  Future<void> size(WidgetTester t) async {
    t.view.physicalSize = const Size(393, 851) * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
  }

  Future<void> recordOnce(WidgetTester t) async {
    await t.tap(find.byKey(const Key('pron-record')));
    await t.pump();
    await t.runAsync(() async {
      await t.tap(find.byKey(const Key('pron-record')));
      for (var i = 0; i < 40; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await t.pump();
        if (find.byKey(const Key('pron-scores')).evaluate().isNotEmpty) break;
      }
    });
    await t.pump();
  }

  testWidgets('Persian side practising Japanese: scores per part, the wrong mora, the flagged length', (t) async {
    await size(t);
    final bad = fixture([const Seg(100, 0, 0, ''), const Seg(30, 0, 0, 'noise'), const Seg(100, 225, 220, 'o'), const Seg(25, 190, 180, 'o'), const Seg(30, 0, 0, 'noise'), const Seg(100, 172, 170, 'i'), const Seg(130, 168, 160, 'i'), const Seg(100, 0, 0, '')]);
    final player = FakePlayer();
    await t.pumpWidget(app(PronLabScreen(unit: ja, jaSide: false, deps: deps(stt: const SttResult(SttOutcome.text, text: 'コヒー'), take: wavOf(bad), player: player)), ja: false));
    await t.pump();
    expect(find.text('جدید'), findsOneWidget);
    await recordOnce(t);
    expect(find.byKey(const Key('pron-scores')), findsOneWidget);
    expect(find.byKey(const Key('pron-score-sounds')), findsOneWidget);
    expect(find.byKey(const Key('pron-pitch')), findsOneWidget);
    final s = texts(t);
    expect(s, contains('«ー» شنیده نشد (واکه‌ی کشیده)'));
    expect(s, contains('«ー» (واکه‌ی کشیده): خیلی کوتاه بود'));
    // replay: reference normal and slow come from the on-device reference; my take plays the file
    await t.runAsync(() async {
      await t.tap(find.byKey(const Key('pron-slow')));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.ensureVisible(find.byKey(const Key('pron-mine')));
    await t.tap(find.byKey(const Key('pron-mine')));
    await t.pump();
    expect(player.played, containsAllInOrder([startsWith('ref:'), 'take']));
  });

  testWidgets('AI feedback is optional, labelled AI, sends the recording; quota is honest', (t) async {
    await size(t);
    final api = FakePronApi();
    await t.pumpWidget(app(PronLabScreen(unit: ja, jaSide: false, deps: deps(stt: const SttResult(SttOutcome.text, text: 'コーヒー'), take: wavOf(ref.$1), api: api)), ja: false));
    await recordOnce(t);
    expect(api.body, isNull); // nothing is sent until the button
    await t.ensureVisible(find.byKey(const Key('pron-ai-ask')));
    await t.runAsync(() async {
      await t.tap(find.byKey(const Key('pron-ai-ask')));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pump();
    expect(api.body!['lang'], 'ja');
    expect(api.body!['side'], 'fa');
    expect((api.body!['audio'] as Map)['mime'], 'audio/wav');
    expect(texts(t), contains('بازخورد هوش مصنوعی — ممکن است اشتباه باشد'));
    expect(texts(t), contains('«ー» بعد از «コ» را دو برابر نگه دار.'));
  });

  testWidgets('quota out for AI feedback: honest message, on-device check stays', (t) async {
    await size(t);
    final api = FakePronApi()..error = ApiException(ApiErrorKind.quotaExhausted, httpStatus: 429);
    await t.pumpWidget(app(PronLabScreen(unit: ja, jaSide: true, deps: deps(stt: const SttResult(SttOutcome.text, text: 'コーヒー'), take: wavOf(ref.$1), api: api)), ja: true));
    await recordOnce(t);
    await t.ensureVisible(find.byKey(const Key('pron-ai-ask')));
    await t.runAsync(() async {
      await t.tap(find.byKey(const Key('pron-ai-ask')));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pump();
    expect(find.byKey(const Key('pron-ai-error')), findsOneWidget);
    expect(texts(t), contains('今日のAI利用上限《りようじょうげん》に達《たっ》しました'));
    expect(find.byKey(const Key('pron-scores')), findsOneWidget);
  });

  testWidgets('older Android (no file recognition): says so and offers a second, live take for the sounds', (t) async {
    await size(t);
    await t.pumpWidget(app(PronLabScreen(unit: ja, jaSide: false, deps: deps(stt: const SttResult(SttOutcome.unavailable, error: 'unsupported'), take: wavOf(ref.$1))), ja: false));
    await recordOnce(t);
    expect(find.byKey(const Key('pron-stt-note')), findsOneWidget);
    expect(find.byKey(const Key('pron-score-length')), findsOneWidget);
    await t.ensureVisible(find.byKey(const Key('pron-second-take')));
    await t.runAsync(() async {
      await t.tap(find.byKey(const Key('pron-second-take')));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await t.pump();
    expect(find.byKey(const Key('pron-heard')), findsOneWidget);
  });

  testWidgets('no offline voice: length/pitch not measured, the reason is shown (no fake numbers)', (t) async {
    await size(t);
    await t.pumpWidget(app(PronLabScreen(unit: ja, jaSide: false, deps: deps(stt: const SttResult(SttOutcome.text, text: 'コーヒー'), take: wavOf(ref.$1), refOk: false)), ja: false));
    await recordOnce(t);
    expect(find.byKey(const Key('pron-pitch')), findsNothing);
    expect(find.byKey(const Key('pron-ref-note')), findsOneWidget);
    expect(texts(t), contains('اندازه‌گیری نشد'));
  });

  testWidgets('Japanese side practising Persian: letters, long vowel named, stress part flagged', (t) async {
    await size(t);
    await t.pumpWidget(app(PronLabScreen(unit: fa, jaSide: true, deps: deps(stt: const SttResult(SttOutcome.text, text: 'کتب من'), take: wavOf(faFixture(stressAt: 0)), lang: 'fa')), ja: true));
    await recordOnce(t);
    final s = texts(t);
    expect(s, contains('「ا」が聞こえませんでした（長い母音《ぼいん》）'));
    expect(s, contains('お手本ではここをいちばん強く言います'));
    expect(s, isNot(contains('خیلی')));
  });

  testWidgets('a silent take is refused politely', (t) async {
    await size(t);
    await t.pumpWidget(app(PronLabScreen(unit: ja, jaSide: false, deps: deps(stt: const SttResult(SttOutcome.cancelled), take: wavOf(Float32List(16000)))), ja: false));
    await t.tap(find.byKey(const Key('pron-record')));
    await t.pump();
    await t.runAsync(() async {
      await t.tap(find.byKey(const Key('pron-record')));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await t.pump();
    expect(find.byKey(const Key('pron-msg')), findsOneWidget);
    expect(find.byKey(const Key('pron-scores')), findsNothing);
  });
}
