// «مکالمه» speech input: the phone's recognizer makes TEXT and only text goes to /v1/converse (stt=device);
// no recognizer and the Gemini fallback OFF (default) → a Persian hint, nothing sent. Reports shows the voice card.
import 'package:crimson_noir/audio/speech_input.dart';
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/features/reports/reports_screen.dart';
import 'package:crimson_noir/features/voice/conversation_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeSpeech implements SpeechInput {
  FakeSpeech({this.supported = const {'fa', 'ja', 'en'}, this.result = const SttResult(SttOutcome.text, text: 'ایستگاه کجاست', onDevice: true)});
  final Set<String> supported;
  final SttResult result;
  final List<String> listened = [];
  @override
  bool get listening => false;
  @override
  Future<bool> supports(String lang) async => supported.contains(lang);
  @override
  Future<SttResult> listen(String lang, {void Function(String)? onPartial}) async {
    listened.add(lang);
    onPartial?.call(result.text);
    return result;
  }

  @override
  Future<void> stop() async {}
}

class FakeVoiceApi implements VoiceApi {
  final List<Map<String, dynamic>> bodies = [];
  @override
  Future<Map<String, dynamic>> converse(Map<String, dynamic> body) async {
    bodies.add(body);
    return {
      'transcript': body['text'] ?? '',
      'detected': body['from'],
      'japanese': '駅はどこですか。',
      'japanese_kana': 'えきはどこですか。',
      'persian': 'ایستگاه کجاست؟',
      'english': 'Where is the station?',
      'segments': [
        {'ja': '駅はどこですか。', 'fa': 'ایستگاه کجاست؟', 'en': 'Where is the station?'},
      ],
      'variants': [],
      'stt': body['stt'],
    };
  }

  @override
  Future<Map<String, dynamic>> tts(Map<String, dynamic> body) async => {};
}

Widget app(Widget child) => MaterialApp(home: Directionality(textDirection: TextDirection.rtl, child: child));

void main() {
  testWidgets('mic → phone recognizer → TEXT to /v1/converse with stt=device (no audio)', (tester) async {
    final api = FakeVoiceApi();
    final sp = FakeSpeech();
    await tester.pumpWidget(app(ConversationScreen(api: api, speech: sp, geminiFallback: false)));
    await tester.tap(find.byKey(const Key('mic-fa')));
    await tester.pumpAndSettle();
    expect(sp.listened, ['fa']);
    expect(api.bodies, hasLength(1));
    final b = api.bodies.single;
    expect(b['text'], 'ایستگاه کجاست');
    expect(b['stt'], 'device');
    expect(b.containsKey('audio'), isFalse);
    expect(b['from'], 'fa');
    expect(b['to'], 'ja');
    expect(find.text('駅はどこですか。'), findsWidgets);
  });

  testWidgets('Japanese side uses the ja-JP recognizer', (tester) async {
    final api = FakeVoiceApi();
    final sp = FakeSpeech(result: const SttResult(SttOutcome.text, text: '駅はどこですか'));
    await tester.pumpWidget(app(ConversationScreen(api: api, speech: sp, geminiFallback: false)));
    await tester.tap(find.byKey(const Key('mic-ja')));
    await tester.pumpAndSettle();
    expect(sp.listened, ['ja']);
    expect(api.bodies.single['from'], 'ja');
    expect(api.bodies.single['stt'], 'device');
    expect(sttLocales['ja'], 'ja_JP');
    expect(sttLocales['fa'], 'fa_IR');
  });

  testWidgets('no recognizer + Gemini fallback OFF (default): Persian install hint, nothing sent', (tester) async {
    final api = FakeVoiceApi();
    final sp = FakeSpeech(supported: const {'fa'});
    await tester.pumpWidget(app(ConversationScreen(api: api, speech: sp, geminiFallback: false)));
    await tester.tap(find.byKey(const Key('mic-ja')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stt-hint')), findsOneWidget);
    expect(find.textContaining('تشخیص گفتار آفلاین'), findsOneWidget);
    expect(api.bodies, isEmpty);
    expect(sp.listened, isEmpty);
  });

  testWidgets('recognizer reports the language unavailable mid-listen: hint too', (tester) async {
    final api = FakeVoiceApi();
    final sp = FakeSpeech(result: const SttResult(SttOutcome.unavailable));
    await tester.pumpWidget(app(ConversationScreen(api: api, speech: sp, geminiFallback: false)));
    await tester.tap(find.byKey(const Key('mic-fa')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('stt-hint')), findsOneWidget);
    expect(api.bodies, isEmpty);
  });

  testWidgets('typed text is sent with stt=typed', (tester) async {
    final api = FakeVoiceApi();
    await tester.pumpWidget(app(ConversationScreen(api: api, speech: FakeSpeech(), geminiFallback: false)));
    await tester.enterText(find.byType(TextField).last, 'سلام');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(api.bodies.single['stt'], 'typed');
  });

  testWidgets('Reports voice card shows speech-input sources and online engines', (tester) async {
    await tester.pumpWidget(app(const Scaffold(
      body: SingleChildScrollView(
        child: VoiceReportCard(
          server: {
            'stt_today': {'device': 3, 'gemini': 0, 'typed': 2},
            'engines': [
              {'model': 'gemini-3.8-flash-tts', 'ok_today': 1, 'errors_today': 0, 'quota_exhausted': false},
            ],
            'tts_requests_today': 1,
            'converse_requests_today': 5,
          },
          local: {'clip': 7, 'voicevox': 2},
        ),
      ),
    )));
    expect(find.byKey(const Key('voice-report')), findsOneWidget);
    expect(find.textContaining('تشخیص گفتار گوشی'), findsOneWidget);
    expect(find.textContaining('۳'), findsWidgets);
    expect(find.text('gemini-3.8-flash-tts'), findsOneWidget);
  });
}
