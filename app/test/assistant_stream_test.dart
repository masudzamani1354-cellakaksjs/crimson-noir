// AI tab 2026-12-31: streaming answers, «حافظه» / 「メモリー」 (on-device memory), gapless live reading, motion.
// Mocked AI only (fake stream APIs, fake voice backend) — never the network or a real model.
import 'dart:async';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/core/api/sse.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/core/mode/side_features.dart';
import 'package:crimson_noir/core/widgets/bidi_text.dart';
import 'package:crimson_noir/core/widgets/ruby_label.dart';
import 'package:crimson_noir/features/assistant/assistant_logic.dart';
import 'package:crimson_noir/features/assistant/assistant_memory.dart';
import 'package:crimson_noir/features/assistant/assistant_memory_screen.dart';
import 'package:crimson_noir/features/assistant/assistant_motion.dart';
import 'package:crimson_noir/features/assistant/assistant_screen.dart';
import 'package:crimson_noir/features/assistant/assistant_service.dart';
import 'package:crimson_noir/features/assistant/assistant_voice.dart';
import 'package:crimson_noir/features/assistant/assistant_voice_logic.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A fake streaming AI: sends [pieces] one by one ([gap] apart, the first after [first]), then the done body.
class FakeStreamApi implements AssistantApi, AssistantStreamApi {
  FakeStreamApi(this.pieces, this.done, {this.first = const Duration(milliseconds: 40), this.gap = const Duration(milliseconds: 150)});
  List<String> pieces;
  Map<String, dynamic> done;
  Duration first, gap;
  final List<Map<String, dynamic>> bodies = [];
  @override
  Future<Map<String, dynamic>> assistant(Map<String, dynamic> body) async {
    bodies.add(body);
    return done;
  }

  @override
  Stream<AssistantStreamEvent> assistantStream(Map<String, dynamic> body, {CancelToken? cancelToken}) async* {
    bodies.add(body);
    for (final (i, p) in pieces.indexed) {
      await Future<void>.delayed(i == 0 ? first : gap);
      yield AssistantStreamEvent.delta(p);
    }
    await Future<void>.delayed(gap);
    yield AssistantStreamEvent.done(done);
  }
}

/// Only the old JSON API (an older client/fake): askStream falls back to it.
class OldApi implements AssistantApi {
  final List<Map<String, dynamic>> bodies = [];
  @override
  Future<Map<String, dynamic>> assistant(Map<String, dynamic> body) async {
    bodies.add(body);
    return {'reply': 'سلام!', 'off_topic': false};
  }
}

/// Voice stand-in: each request "plays" for [ms]; records requests and prefetches.
class FakeVoice implements ReaderBackend, ReaderPrefetch {
  FakeVoice({this.ms = 120});
  final int ms;
  final ValueNotifier<Playback> st = ValueNotifier(const Playback());
  final List<SpeakRequest> spoken = [];
  final List<String> prefetched = [];
  final List<int> spokeAt = [];
  final Stopwatch clock = Stopwatch()..start();
  @override
  ValueListenable<Playback> get state => st;
  @override
  Future<void> speak(SpeakRequest r) async {
    spoken.add(r);
    spokeAt.add(clock.elapsedMilliseconds);
    st.value = Playback(key: r.key, playing: true, engine: r.lang == 'fa' ? 'edge' : 'voicevox');
    Timer(Duration(milliseconds: ms), () {
      if (st.value.key == r.key && st.value.playing) st.value = Playback(key: r.key, engine: st.value.engine);
    });
  }

  @override
  Future<void> stop() async => st.value = Playback(key: st.value.key);
  @override
  Future<SpeakRequest> requestFor(SpeechUnit u, String key, {double? rate}) async => SpeakRequest(u.speak, lang: u.lang, key: key, rate: rate);
  @override
  void prefetch(SpeechUnit u) => prefetched.add(u.speak);
}

const faPieces = ['سلام مسعود! ', '«は» موضوع جمله است. ', 'مثال:\n私《わたし》は', '学生《がくせい》です。\nمن دانشجو هستم.'];
const faDone = {
  'reply': 'سلام مسعود! «は» موضوع جمله است. مثال:\n私《わたし》は学生《がくせい》です。\nمن دانشجو هستم.',
  'off_topic': false,
  'words': [
    {'text': '私', 'reading': 'わたし'},
  ],
  'remember': ['اسمم مسعود است', 'برای JLPT N4 می‌خوانم'],
  'streamed': true,
};
const jaPieces = ['こんにちは、さくらさん！', 'エザーフェは名詞《めい', 'し》をつなぐ音《おと》です。\nکتابِ من'];
const jaDone = {
  'reply': 'こんにちは、さくらさん！エザーフェは名詞《めいし》をつなぐ音《おと》です。\nکتابِ من',
  'off_topic': false,
  'words': <Map<String, String>>[],
  'remember': ['名前《なまえ》はさくら'],
};

List<String> dict(String s) => const {
      '私': ['わたし'],
      '学生': ['がくせい'],
      '名詞': ['めいし'],
      '音': ['おと', 'おん'],
    }[s] ??
    const [];

Widget app(Widget child, {required bool ja, bool reduceMotion = false}) => MaterialApp(
      theme: CNTheme.dark(),
      debugShowCheckedModeBanner: false,
      builder: (c, w) => MediaQuery(
        data: MediaQuery.of(c).copyWith(disableAnimations: reduceMotion),
        child: Directionality(textDirection: ja ? TextDirection.ltr : TextDirection.rtl, child: w!),
      ),
      home: child,
    );

String rubyTexts(WidgetTester t) => [for (final w in t.widgetList<RubyLabel>(find.byType(RubyLabel))) w.markup].join('\n');
String bidiTexts(WidgetTester t) => [for (final w in t.widgetList<BidiText>(find.byType(BidiText))) w.text].join('\n');

void main() {
  group('SSE decoder', () {
    test('events split anywhere (even inside a line or a UTF-8 text), CRLF, comments, broken events skipped', () {
      final d = SseDecoder();
      final all = <AssistantStreamEvent>[];
      const raw = ': keep-alive\r\nevent: delta\r\ndata: {"t":"سلام "}\r\n\r\nevent: delta\ndata: {"t":"私《わたし》"}\n\nevent: delta\ndata: {broken\n\nevent: done\ndata: {"reply":"سلام 私《わたし》","words":[]}\n\n';
      for (var i = 0; i < raw.length; i += 7) {
        all.addAll(d.add(raw.substring(i, i + 7 > raw.length ? raw.length : i + 7)));
      }
      all.addAll(d.close());
      expect(all.map((e) => e.type).toList(), ['delta', 'delta', 'done']);
      expect(all[0].text + all[1].text, 'سلام 私《わたし》');
      expect(all[2].data['reply'], 'سلام 私《わたし》');
    });
    test('an event without the final blank line is delivered on close; error events are typed', () {
      final d = SseDecoder();
      expect(d.add('event: error\ndata: {"error":{"kind":"quota_exhausted"}}'), isEmpty);
      final ev = d.close();
      expect(ev.single.isError, isTrue);
    });
    test('streaming display hides a half reading; speech waits for finished sentences', () {
      expect(streamingDisplayText('私《わた'), '私');
      expect(streamingDisplayText('私《わたし》は'), '私《わたし》は');
      expect(stableSpeechPrefix('سلام مسعود! «は» موضوع'), 'سلام مسعود!');
      expect(stableSpeechPrefix('سلام مسعود!'), ''); // "!" at the very end may still grow ("!!")
      expect(stableSpeechPrefix('こんにちは。エザ'), 'こんにちは。');
      expect(stableSpeechPrefix('سطح N5.'), '');
      expect(stableSpeechPrefix('1.5 ثانیه'), '');
      expect(stableSpeechPrefix('مثال:\n私《わた'), 'مثال:\n');
    });
  });

  group('memory store', () {
    late AiMemory mem;
    setUp(() => mem = AiMemory()..persist = false);
    test('add (cleaned, deduped, ≤30, oldest goes), edit, delete, clear; off sends nothing', () async {
      expect(await mem.add(AppSide.fa, '  اسمم   مسعود است '), isTrue);
      expect(await mem.add(AppSide.fa, 'اسمم مسعود است'), isFalse);
      expect(await mem.add(AppSide.fa, '   '), isFalse);
      expect(mem.notes(AppSide.fa).single.text, 'اسمم مسعود است');
      expect(mem.notes(AppSide.ja), isEmpty); // the two sides are separate
      for (var i = 0; i < 35; i++) {
        await mem.add(AppSide.fa, 'note $i');
      }
      expect(mem.notes(AppSide.fa).length, AiMemory.maxNotes);
      expect(mem.notes(AppSide.fa).first.text, 'note 5');
      await mem.update(AppSide.fa, mem.notes(AppSide.fa).first.id, 'سطحم N5 است');
      expect(mem.notes(AppSide.fa).first.text, 'سطحم N5 است');
      await mem.remove(AppSide.fa, mem.notes(AppSide.fa).first.id);
      expect(mem.notes(AppSide.fa).length, AiMemory.maxNotes - 1);
      expect(mem.forRequest(AppSide.fa).length, AiMemory.maxNotes - 1);
      await mem.setEnabled(AppSide.fa, false);
      expect(mem.forRequest(AppSide.fa), isEmpty);
      await mem.clear(AppSide.fa);
      expect(mem.notes(AppSide.fa), isEmpty);
      expect(await mem.add(AppSide.fa, 'x' * 300), isTrue);
      expect(mem.notes(AppSide.fa).single.text.length, AiMemory.maxChars);
    });
    test('kept on the device between launches (per side)', () async {
      SharedPreferences.setMockInitialValues({});
      final a = AiMemory()..persist = true;
      await a.add(AppSide.ja, '名前はさくら');
      await a.setEnabled(AppSide.ja, false);
      final b = AiMemory()..persist = true;
      await b.ensureLoaded(AppSide.ja);
      expect(b.notes(AppSide.ja).single.text, '名前はさくら');
      expect(b.enabled(AppSide.ja), isFalse);
      expect(b.enabled(AppSide.fa), isTrue);
    });
  });

  group('service', () {
    setUp(() {
      AssistantService.I.debugReset();
      AssistantService.I
        ..lookupOverride = dict
        ..onlineOverride = () => true;
    });
    tearDown(() => AssistantService.I.debugReset());

    test('streams: deltas as they arrive, memory sent while on, remember suggestions offered; time to first token', () async {
      final api = FakeStreamApi(faPieces, Map<String, dynamic>.from(faDone), first: const Duration(milliseconds: 20), gap: const Duration(milliseconds: 200));
      final svc = AssistantService.I..apiOverride = api;
      await svc.memory.add(AppSide.fa, 'برای JLPT N4 می‌خوانم');
      final seen = <String>[];
      final sw = Stopwatch()..start();
      int? firstAt;
      final m = await svc.askStream(AppSide.fa, 'اسمم مسعود است. فرق は و が؟', onDelta: (s) {
        firstAt ??= sw.elapsedMilliseconds;
        seen.add(s);
      });
      final total = sw.elapsedMilliseconds;
      expect(seen.first, 'سلام مسعود! ');
      expect(seen.last, faPieces.join());
      // the first words come ~20 ms after sending, the whole answer only after ~1 s
      expect(firstAt!, lessThan(400));
      expect(svc.lastFirstTokenMs!, lessThan(400));
      expect(total, greaterThan(700));
      expect(api.bodies.single['memory'], ['برای JLPT N4 می‌خوانم']);
      expect(api.bodies.single.containsKey('memory_off'), isFalse);
      // a suggestion already in memory is not offered again
      expect(m.remember, ['اسمم مسعود است']);
      expect(svc.session(AppSide.fa).messages.length, 2);
      expect(await svc.resolveRemember(AppSide.fa, m, 'اسمم مسعود است', keep: true), isTrue);
      expect(m.remember, isEmpty);
      expect(svc.memory.notes(AppSide.fa).map((n) => n.text), ['برای JLPT N4 می‌خوانم', 'اسمم مسعود است']);
      expect(svc.memory.notes(AppSide.fa).last.fromAi, isTrue);
    });

    test('memory off: nothing of it is sent, the server is told (no suggestions)', () async {
      final api = FakeStreamApi(const ['こんにちは！'], {'reply': 'こんにちは！', 'off_topic': false}, first: Duration.zero, gap: Duration.zero);
      final svc = AssistantService.I..apiOverride = api;
      await svc.memory.add(AppSide.ja, '名前はさくら');
      await svc.memory.setEnabled(AppSide.ja, false);
      await svc.askStream(AppSide.ja, 'やあ');
      expect(api.bodies.single.containsKey('memory'), isFalse);
      expect(api.bodies.single['memory_off'], isTrue);
    });

    test('a client without streaming falls back to the JSON answer (memory still sent)', () async {
      final api = OldApi();
      final svc = AssistantService.I..apiOverride = api;
      await svc.memory.add(AppSide.fa, 'اسمم مسعود است');
      final m = await svc.askStream(AppSide.fa, 'سلام');
      expect(m.text, 'سلام!');
      expect(api.bodies.single['memory'], ['اسمم مسعود است']);
    });

    test('remember suggestions are saved with the chat', () {
      final m = messageFromJson(Map<String, dynamic>.from(faDone));
      final back = AiMessage.fromJson(m.toJson())!;
      expect(back.remember, ['اسمم مسعود است', 'برای JLPT N4 می‌خوانم']);
    });
  });

  group('live reader (voice while the answer streams)', () {
    test('starts on the first finished sentence before the stream ends, then reads the rest gaplessly in batches', () async {
      final v = FakeVoice(ms: 60);
      final r = AssistantReader(backend: v);
      final key = Object();
      r.startLive(key);
      r.feedLive(key, 'سلام مسعود!');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(v.spoken, isEmpty); // "!" at the very end may still grow
      r.feedLive(key, 'سلام مسعود! «は» موضوع');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(v.spoken.single.text, 'سلام مسعود!'); // first sound while the answer is still arriving
      r.feedLive(key, 'سلام مسعود! «は» موضوع جمله است. مثال:\n私《わたし》は学生《がくせい》です。\nمن دانشجو');
      await Future<void>.delayed(const Duration(milliseconds: 80));
      final m = messageFromJson(Map<String, dynamic>.from(faDone), lookup: dict);
      r.endLive(key, m, newKey: m);
      expect(r.messageKey, m);
      for (var i = 0; i < 40 && r.playing; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 30));
      }
      expect(r.playing, isFalse);
      // every sentence once, in order, whole sentences only (never word by word)
      final all = v.spoken.map((s) => s.text).join(' ');
      expect(all.replaceAll(' ', ''), speechUnits(m).map((u) => u.speak).join().replaceAll(' ', ''));
      expect(v.spoken.length, lessThan(speechUnits(m).length)); // batched: fewer requests than sentences
      expect(v.prefetched, isNotEmpty); // the next request was made ready while one played
    });

    test('stop during a stream stops at once; later pieces are ignored', () async {
      final v = FakeVoice(ms: 200);
      final r = AssistantReader(backend: v);
      final key = Object();
      r.startLive(key);
      r.feedLive(key, 'یک. دو. سه');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await r.stop();
      r.feedLive(key, 'یک. دو. سه. چهار. پنج.');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(v.spoken.length, 1);
      expect(r.playing, isFalse);
    });
  });

  group('screen', () {
    late FakeStreamApi api;
    setUp(() {
      AssistantService.I.debugReset();
      AssistantVoicePrefs.debugValues = {};
      api = FakeStreamApi(faPieces, Map<String, dynamic>.from(faDone));
      AssistantService.I
        ..apiOverride = api
        ..lookupOverride = dict
        ..onlineOverride = () => true;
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

    testWidgets('Persian side: question shows at once, typing dots, words stream in with a cursor, then the final answer + remember chips', (t) async {
      AppSideController.I.debugSet(AppSide.fa);
      await setSize(t);
      await t.pumpWidget(app(AssistantView(side: AppSide.fa, reader: AssistantReader(backend: FakeVoice())), ja: false));
      await t.enterText(find.byKey(const Key('assistant-input')), 'اسمم مسعود است. فرق は و が؟');
      await t.tap(find.byKey(const Key('assistant-send')));
      await t.pump(const Duration(milliseconds: 10));
      // the question is on screen right away, the answer bubble shows typing dots
      expect(bidiTexts(t), contains('اسمم مسعود است. فرق は و が؟'));
      expect(find.byType(AiTypingDots), findsOneWidget);
      // time to first visible token: the first piece is drawn ~40 ms after sending
      await t.pump(const Duration(milliseconds: 40));
      await t.pump();
      expect(find.byKey(const Key('assistant-streaming')), findsOneWidget);
      expect(bidiTexts(t), contains('سلام مسعود!'));
      expect(find.byType(AiStreamCursor), findsOneWidget);
      expect(find.byType(AiTypingDots), findsNothing);
      // a half reading (私《わた…) never shows
      await t.pump(const Duration(milliseconds: 300));
      expect(rubyTexts(t), isNot(contains('《わたし》は学')));
      // done: the final answer with its buttons and the remember card; no cursor any more
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('assistant-answer')), findsOneWidget);
      expect(find.byType(AiStreamCursor), findsNothing);
      expect(find.byKey(const Key('assistant-remember')), findsOneWidget);
      await t.ensureVisible(find.byKey(const Key('assistant-remember-yes-0')));
      await t.tap(find.byKey(const Key('assistant-remember-yes-0')));
      await t.pump(const Duration(milliseconds: 400));
      expect(AssistantService.I.memory.notes(AppSide.fa).map((n) => n.text), contains('اسمم مسعود است'));
      expect(find.byKey(const Key('assistant-remember-1')), findsNothing); // the remaining one moved up to index 0
      await t.tap(find.byKey(const Key('assistant-remember-no-0')));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('assistant-remember')), findsNothing);
      expect(AssistantService.I.memory.notes(AppSide.fa).length, 1);
      // the memory badge counts the note; the screen lists it
      await t.tap(find.byKey(const Key('assistant-memory')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('assistant-memory-fa')), findsOneWidget);
      expect(bidiTexts(t), contains('اسمم مسعود است'));
      await t.pump(const Duration(seconds: 3));
    });

    testWidgets('auto-read: the voice starts while the answer is still streaming', (t) async {
      AppSideController.I.debugSet(AppSide.fa);
      AssistantVoicePrefs.debugValues = {'autoRead.false': true};
      await setSize(t);
      final v = FakeVoice(ms: 50);
      await t.pumpWidget(app(AssistantView(side: AppSide.fa, reader: AssistantReader(backend: v)), ja: false));
      await t.pump();
      await t.enterText(find.byKey(const Key('assistant-input')), 'فرق は و が؟');
      await t.tap(find.byKey(const Key('assistant-send')));
      // pieces at 40, 190, 340, 490 ms; done at 640 ms
      await t.pump(const Duration(milliseconds: 40));
      await t.pump(const Duration(milliseconds: 160));
      await t.pump(const Duration(milliseconds: 10));
      expect(find.byKey(const Key('assistant-streaming')), findsOneWidget); // still streaming…
      expect(v.spoken, isNotEmpty); // …and already speaking the first sentence
      expect(v.spoken.first.text, 'سلام مسعود!');
      for (var i = 0; i < 30; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const Key('assistant-answer')), findsOneWidget);
      // the whole answer was read once, in order (the Japanese sentence that was read while streaming keeps its
      // kanji for the engine's own reader — readings are only swapped in once the dictionary has checked them)
      final said = v.spoken.map((s) => s.text).join(' ');
      expect(said.indexOf('سلام مسعود!'), 0);
      expect(said, contains('私は学生です。'));
      expect(said.trim().endsWith('من دانشجو هستم.'), isTrue);
      expect('سلام مسعود!'.allMatches(said).length, 1);
    });

    testWidgets('memory off: no remember chips, nothing of it sent; switch and notes on the memory screen (add/edit/delete)', (t) async {
      AppSideController.I.debugSet(AppSide.fa);
      await setSize(t);
      await t.pumpWidget(app(const AssistantMemoryScreen(side: AppSide.fa), ja: false));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('memory-empty')), findsOneWidget);
      expect(find.byKey(const Key('memory-privacy')), findsOneWidget);
      await t.enterText(find.byKey(const Key('memory-add-field')), 'سطحم N5 است');
      await t.tap(find.byKey(const Key('memory-add')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('memory-note-0')), findsOneWidget);
      await t.tap(find.byKey(const Key('memory-edit-0')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const Key('memory-edit-field')), 'سطحم N4 است');
      await t.tap(find.byKey(const Key('memory-edit-save')));
      await t.pumpAndSettle();
      expect(AssistantService.I.memory.notes(AppSide.fa).single.text, 'سطحم N4 است');
      await t.tap(find.byKey(const Key('memory-switch')));
      await t.pumpAndSettle();
      expect(AssistantService.I.memory.enabled(AppSide.fa), isFalse);
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pump();
      // a question now goes without memory and its suggestions are not shown
      await t.pumpWidget(app(AssistantView(side: AppSide.fa, reader: AssistantReader(backend: FakeVoice())), ja: false));
      await t.enterText(find.byKey(const Key('assistant-input')), 'سلام');
      await t.tap(find.byKey(const Key('assistant-send')));
      for (var i = 0; i < 12; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(api.bodies.last['memory_off'], isTrue);
      expect(api.bodies.last.containsKey('memory'), isFalse);
      expect(find.byKey(const Key('assistant-remember')), findsNothing);
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pump();
      // delete (with undo) on the memory screen
      await t.pumpWidget(app(const AssistantMemoryScreen(side: AppSide.fa), ja: false));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const Key('memory-delete-0')));
      await t.pump(const Duration(milliseconds: 300));
      expect(AssistantService.I.memory.notes(AppSide.fa), isEmpty);
      await t.pump(const Duration(seconds: 5));
    });

    testWidgets('Japanese side: Japanese streaming with furigana, Japanese memory screen (no Persian UI)', (t) async {
      AppSideController.I.debugSet(AppSide.ja);
      api
        ..pieces = jaPieces
        ..done = Map<String, dynamic>.from(jaDone);
      await setSize(t);
      await t.pumpWidget(app(AssistantView(side: AppSide.ja, reader: AssistantReader(backend: FakeVoice())), ja: true));
      await t.enterText(find.byKey(const Key('assistant-input')), 'わたしはさくら。エザーフェって？');
      await t.tap(find.byKey(const Key('assistant-send')));
      await t.pump(const Duration(milliseconds: 40));
      await t.pump(const Duration(milliseconds: 160));
      await t.pump();
      expect(find.byKey(const Key('assistant-streaming')), findsOneWidget);
      expect(rubyTexts(t), contains('エザーフェは名詞'));
      expect(rubyTexts(t), isNot(contains('《めい')));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const Key('assistant-remember')), findsOneWidget);
      expect(rubyTexts(t), contains('おぼえておく？'));
      expect(rubyTexts(t), contains('「名前《なまえ》はさくら」'));
      await t.tap(find.byKey(const Key('assistant-memory')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('assistant-memory-ja')), findsOneWidget);
      expect(find.text('メモリー'), findsOneWidget);
      expect(find.textContaining(RegExp(r'[\u0600-\u06ff]')), findsNothing);
      await t.pump(const Duration(seconds: 3));
    });

    testWidgets('reduce motion: no running animation while waiting (typing dots static)', (t) async {
      AppSideController.I.debugSet(AppSide.fa);
      api.first = const Duration(seconds: 2);
      await setSize(t);
      await t.pumpWidget(app(AssistantView(side: AppSide.fa, reader: AssistantReader(backend: FakeVoice())), ja: false, reduceMotion: true));
      await t.enterText(find.byKey(const Key('assistant-input')), 'سلام');
      await t.tap(find.byKey(const Key('assistant-send')));
      await t.pump(const Duration(milliseconds: 10));
      expect(find.byType(AiTypingDots), findsOneWidget);
      FocusManager.instance.primaryFocus?.unfocus(); // (the text cursor blinks on its own)
      await t.pump(const Duration(milliseconds: 900)); // the tap's ink ripple ends; the answer comes at 2 s
      expect(find.byType(AiTypingDots), findsOneWidget);
      // the dots stand still (the app-wide connection dot in the app bar has its own animation, so check the dots)
      List<String> dots() => [for (final w in t.widgetList<Transform>(find.descendant(of: find.byType(AiTypingDots), matching: find.byType(Transform)))) w.transform.toString()];
      final before = dots();
      await t.pump(const Duration(milliseconds: 350));
      expect(dots(), before);
      expect(t.widgetList<Opacity>(find.descendant(of: find.byType(AiTypingDots), matching: find.byType(Opacity))).map((o) => o.opacity).toSet().length, 1);
      await t.pump(const Duration(seconds: 5));
    });
  });
}
