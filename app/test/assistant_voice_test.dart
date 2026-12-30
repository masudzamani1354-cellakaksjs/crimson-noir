// The AI helper's voice: answers split per language and sentence, furigana used only where the dictionary agreed,
// the reader (fake voice engine — never a real TTS), mic → box (fake recognizer), hands-free round, auto-read.
import 'dart:async';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/audio/speech_input.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/assistant/assistant_logic.dart';
import 'package:crimson_noir/features/assistant/assistant_screen.dart';
import 'package:crimson_noir/features/assistant/assistant_service.dart';
import 'package:crimson_noir/features/assistant/assistant_voice.dart';
import 'package:crimson_noir/features/assistant/assistant_voice_logic.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeBackend implements ReaderBackend {
  final ValueNotifier<Playback> st = ValueNotifier(const Playback());
  final List<SpeakRequest> spoken = [];
  final Set<String> fail = {};
  @override
  ValueListenable<Playback> get state => st;
  @override
  Future<void> speak(SpeakRequest r) async {
    spoken.add(r);
    if (fail.any(r.text.contains)) {
      st.value = Playback(key: r.key, error: 'engine failed');
      return;
    }
    st.value = Playback(key: r.key, playing: true, engine: r.lang == 'fa' ? 'edge' : 'voicevox');
    Timer(const Duration(milliseconds: 40), () {
      if (st.value.key == r.key && st.value.playing) st.value = Playback(key: r.key, engine: st.value.engine);
    });
  }

  @override
  Future<void> stop() async => st.value = Playback(key: st.value.key);
  @override
  Future<SpeakRequest> requestFor(SpeechUnit u, String key, {double? rate}) async => SpeakRequest(u.speak, lang: u.lang, key: key, rate: rate);
}

class FakeSpeech implements SpeechInput {
  FakeSpeech({this.ok = true});
  bool ok;
  final List<SttResult> queue = [];
  final List<String> asked = [];
  bool _l = false;
  @override
  Future<bool> supports(String lang) async => ok;
  @override
  Future<SttResult> listen(String lang, {void Function(String)? onPartial}) async {
    asked.add(lang);
    _l = true;
    final r = queue.isEmpty ? const SttResult(SttOutcome.cancelled) : queue.removeAt(0);
    if (r.text.isNotEmpty) onPartial?.call(r.text.substring(0, r.text.length ~/ 2));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    _l = false;
    return r;
  }

  @override
  Future<void> stop() async => _l = false;
  @override
  bool get listening => _l;
}

class FakeApi implements AssistantApi {
  FakeApi(this.reply);
  Map<String, dynamic> reply;
  final List<String> asked = [];
  @override
  Future<Map<String, dynamic>> assistant(Map<String, dynamic> body) async {
    asked.add(body['message'] as String);
    return reply;
  }
}

List<String> dict(String s) => const {
      '私': ['わたし'],
      '学生': ['がくせい'],
      '今日': ['きょう', 'こんにち'],
      '昨日': ['きのう'],
    }[s] ??
    const [];

const faReply = {
  'reply': '«は» موضوع جمله را می‌گوید. مثال ساده:\n私《わたし》は学生《がくせい》です。今日《こんじつ》は休《やす》みです。\nمن دانشجو هستم. امروز تعطیل است.\nسطح N5 است.',
  'off_topic': false,
  'words': [
    {'text': '私', 'reading': 'わたし'},
    {'text': '学生', 'reading': 'がくせい'},
    {'text': '今日', 'reading': 'こんじつ'},
  ],
};

Widget app(Widget child, {required bool ja}) => MaterialApp(
      theme: CNTheme.dark(),
      debugShowCheckedModeBanner: false,
      builder: (c, w) => Directionality(textDirection: ja ? TextDirection.ltr : TextDirection.rtl, child: w!),
      home: child,
    );

void main() {
  final m = messageFromJson(faReply, lookup: dict);

  group('splitting', () {
    test('sentences in one language each; Latin-only bits are not read', () {
      final u = speechUnits(m);
      // «は» quoted inside the Persian line is its own (Japanese) run
      expect(u.map((x) => x.lang).toList(), ['ja', 'fa', 'fa', 'ja', 'ja', 'fa', 'fa', 'fa']);
      expect(u.first.speak, 'は');
      expect(u.where((x) => x.speak.contains('N5') && x.lang == 'fa').length, 1); // inside a Persian sentence it stays
      expect(u[3].line, 1);
    });
    test('furigana becomes the spoken reading only where the dictionary agreed', () {
      final ja = speechUnits(m).where((x) => x.lang == 'ja').toList();
      expect(ja[1].speak, 'わたしはがくせいです。');
      // 今日《こんじつ》 differs from the dictionary (きょう/こんにち) and 休 is not in it: the engine reads the kanji itself
      expect(ja[2].speak, '今日は休みです。');
      expect(ja[2].display, '今日《こんじつ》は休《やす》みです。');
    });
    test('a Persian sentence quoting a Japanese word is cut into runs, one engine each', () {
      expect(languageRuns('کلمه‌ی 学校《がっこう》 یعنی مدرسه'), [('fa', 'کلمه‌ی '), ('ja', '学校《がっこう》 '), ('fa', 'یعنی مدرسه')]);
      expect(languageRuns('N5 レベル'), [('ja', 'N5 レベル')]);
    });
    test('practice phrases: the language being learned', () {
      expect(practicePhrases(m, jaSide: false).map((x) => x.lang).toSet(), {'ja'});
      expect(practicePhrases(m, jaSide: true).map((x) => x.lang).toSet(), {'fa'});
    });
    test('mic defaults: chat = own language, practice = learned language', () {
      expect(sttLangFor(jaSide: false), 'fa');
      expect(sttLangFor(jaSide: false, practice: true), 'ja');
      expect(sttLangFor(jaSide: true), 'ja');
      expect(sttLangFor(jaSide: true, practice: true), 'fa');
    });
  });

  group('reader', () {
    test('reads every sentence in order with its own language, gaplessly batched; current moves; ends idle', () async {
      final b = FakeBackend();
      final r = AssistantReader(backend: b);
      final seen = <int>[];
      r.addListener(() => seen.add(r.current));
      await r.play(m, m);
      // the first sentence alone (first sound as early as possible), then consecutive same-language sentences as one
      // request each (the voice service makes piece n+1 while n plays: no gap between them)
      expect(b.spoken.map((x) => x.lang).toList(), ['ja', 'fa', 'ja', 'fa']);
      expect(b.spoken[2].text, startsWith('わたしはがくせいです。'));
      final units = speechUnits(m);
      // every sentence exactly once, in order (whole sentences joined, never single words)
      expect(b.spoken.map((x) => x.text).join().replaceAll(' ', ''), units.map((u) => u.speak).join().replaceAll(' ', ''));
      expect(seen, containsAllInOrder([0, 1, 3, 5]));
      expect(r.playing, isFalse);
      expect(r.current, -1);
    });
    test('pause keeps the place, play goes on from it; stop resets', () async {
      final b = FakeBackend();
      final r = AssistantReader(backend: b);
      unawaited(r.play(m, m));
      await Future<void>.delayed(const Duration(milliseconds: 60));
      await r.pause();
      final at = r.current;
      expect(r.paused, isTrue);
      expect(at, greaterThanOrEqualTo(1));
      final before = b.spoken.length;
      await r.play(m, m);
      expect(b.spoken[before].text, speechUnits(m)[at].speak);
      await r.stop();
      expect(r.current, -1);
    });
    test('an engine error stops reading and is shown (no other voice stands in)', () async {
      final b = FakeBackend()..fail.add('わたしはがくせいです。');
      final r = AssistantReader(backend: b);
      await r.play(m, m);
      expect(r.error, 'engine failed');
      expect(b.spoken.length, 3); // stopped at the failing request; nothing after it
    });
    test('slow replay asks for rate 0.75', () async {
      final b = FakeBackend();
      final r = AssistantReader(backend: b);
      await r.say(practicePhrases(m, jaSide: false).first, rate: 0.75);
      expect(b.spoken.single.rate, 0.75);
    });
  });

  group('screen', () {
    late FakeApi api;
    setUp(() {
      AssistantService.I.debugReset();
      api = FakeApi(Map<String, dynamic>.from(faReply));
      AssistantService.I
        ..apiOverride = api
        ..lookupOverride = dict
        ..onlineOverride = () => true;
      AssistantVoicePrefs.debugValues = {};
    });
    tearDown(() {
      AssistantVoicePrefs.debugValues = null;
      AssistantService.I.debugReset();
      AppSideController.I.debugSet(AppSide.fa);
    });

    Future<void> setSize(WidgetTester t) async {
      t.view.physicalSize = const Size(393, 851) * 2;
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
    }

    testWidgets('mic: the transcript lands in the box to edit; nothing is sent until the user sends', (t) async {
      AppSideController.I.debugSet(AppSide.fa);
      await setSize(t);
      final stt = FakeSpeech()..queue.add(const SttResult(SttOutcome.text, text: 'فرق は و が چیه'));
      await t.pumpWidget(app(AssistantView(side: AppSide.fa, reader: AssistantReader(backend: FakeBackend()), speech: stt), ja: false));
      await t.pump();
      expect(find.byKey(const Key('assistant-voice-new')), findsOneWidget);
      await t.tap(find.byKey(const Key('assistant-mic')));
      await t.pump(const Duration(milliseconds: 50));
      expect(stt.asked, ['fa']);
      expect(t.widget<TextField>(find.byKey(const Key('assistant-input'))).controller!.text, 'فرق は و が چیه');
      expect(api.asked, isEmpty);
      // switch the mic language (saved)
      await t.tap(find.byKey(const Key('assistant-mic-lang')));
      await t.pump();
      expect(await AssistantVoicePrefs.sttLang(false), 'ja');
      await t.tap(find.byKey(const Key('assistant-send')));
      await t.pump(const Duration(milliseconds: 100));
      expect(api.asked, ['فرق は و が چیه']);
    });

    testWidgets('no recognizer: an honest hint, no fake text', (t) async {
      AppSideController.I.debugSet(AppSide.fa);
      await setSize(t);
      await t.pumpWidget(app(AssistantView(side: AppSide.fa, reader: AssistantReader(backend: FakeBackend()), speech: FakeSpeech(ok: false)), ja: false));
      await t.tap(find.byKey(const Key('assistant-mic')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('assistant-stt-hint')), findsOneWidget);
      expect(t.widget<TextField>(find.byKey(const Key('assistant-input'))).controller!.text, isEmpty);
    });

    testWidgets('speaker button reads the answer and highlights the sentence; auto-read toggle is saved', (t) async {
      AppSideController.I.debugSet(AppSide.fa);
      await setSize(t);
      final b = FakeBackend();
      await t.pumpWidget(app(AssistantView(side: AppSide.fa, reader: AssistantReader(backend: b), speech: FakeSpeech()), ja: false));
      await t.enterText(find.byKey(const Key('assistant-input')), 'فرق は و が');
      await t.tap(find.byKey(const Key('assistant-send')));
      await t.pump(const Duration(milliseconds: 100));
      expect(b.spoken, isEmpty); // auto-read is off by default
      await t.ensureVisible(find.byKey(const Key('assistant-speak')));
      await t.pump();
      await t.tap(find.byKey(const Key('assistant-speak')));
      await t.pump(const Duration(milliseconds: 10));
      expect(find.byKey(const Key('assistant-now-reading')), findsOneWidget);
      expect(find.byKey(const Key('assistant-reading-line')), findsOneWidget);
      await t.pump(const Duration(milliseconds: 500));
      expect(b.spoken.length, 4);
      expect(find.byKey(const Key('assistant-now-reading')), findsNothing);
      await t.tap(find.byKey(const Key('assistant-autoread')));
      await t.pump(const Duration(seconds: 1));
      expect(await AssistantVoicePrefs.autoRead(false), isTrue);
      await t.enterText(find.byKey(const Key('assistant-input')), 'یکی دیگر');
      await t.tap(find.byKey(const Key('assistant-send')));
      await t.pump(const Duration(milliseconds: 100));
      expect(b.spoken.length, greaterThan(4)); // read without a tap
      await t.pump(const Duration(seconds: 3));
    });

    testWidgets('hands-free: listen (learned language) → send → read → listen again; stops when nothing is heard', (t) async {
      AppSideController.I.debugSet(AppSide.fa);
      await setSize(t);
      final b = FakeBackend();
      final stt = FakeSpeech()..queue.add(const SttResult(SttOutcome.text, text: '私は学生です'));
      await t.pumpWidget(app(AssistantView(side: AppSide.fa, reader: AssistantReader(backend: b), speech: stt), ja: false));
      await t.pump();
      await t.tap(find.byKey(const Key('assistant-handsfree')));
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(stt.asked.first, 'ja');
      expect(api.asked, ['私は学生です']);
      expect(b.spoken.length, 4);
      expect(stt.asked.length, 2); // listened again after the answer was read
      expect(find.byKey(const Key('assistant-handsfree-bar')), findsNothing); // nothing heard the 2nd time → off
    });

    testWidgets('Japanese side: Japanese labels with furigana, the practice button opens the phrase list', (t) async {
      AppSideController.I.debugSet(AppSide.ja);
      await setSize(t);
      api.reply = {
        'reply': 'エザーフェは名詞《めいし》をつなぐ音《おと》です。\nکتابِ من\n「わたしの本《ほん》」\nگلِ سرخ',
        'off_topic': false,
        'words': <Map<String, String>>[],
      };
      await t.pumpWidget(app(AssistantView(side: AppSide.ja, reader: AssistantReader(backend: FakeBackend()), speech: FakeSpeech()), ja: true));
      await t.enterText(find.byKey(const Key('assistant-input')), 'エザーフェって何？');
      await t.tap(find.byKey(const Key('assistant-send')));
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('assistant-practice')), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('assistant-practice')));
      await t.pump();
      await t.tap(find.byKey(const Key('assistant-practice')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('assistant-practice-0')), findsOneWidget);
      expect(find.byKey(const Key('assistant-practice-1')), findsOneWidget);
    });
  });
}
