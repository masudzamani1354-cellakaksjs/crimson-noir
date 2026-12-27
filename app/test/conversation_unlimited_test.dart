// «مکالمه» without limits (2026-12-27): sessions/turns persisted in SQLite and resumable, a bounded lazily-built
// window over any number of turns (soak: 5000 turns), the rolling memory summary, long text and long recordings
// split into pieces, the phone's cache of identical requests, the honest quota notice, and free-only voice.
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crimson_noir/audio/speech_input.dart';
import 'package:crimson_noir/audio/voice_prefs.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/core/api/api_errors.dart';
import 'package:crimson_noir/features/voice/conversation_logic.dart';
import 'package:crimson_noir/features/voice/conversation_screen.dart';
import 'package:crimson_noir/features/voice/conversation_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Map<String, dynamic> _answer(String text, {String? summary}) => {
  'transcript': text,
  'detected': 'fa',
  'japanese': 'J[$text]。',
  'japanese_kana': '',
  'persian': text,
  'english': '',
  'segments': [
    {'ja': 'J[$text]。', 'fa': text, 'en': ''},
  ],
  'variants': [],
  'notes_fa': [],
  'warnings_fa': [],
  if (summary != null) 'summary': summary,
};

class _Api implements VoiceApi {
  final List<Map<String, dynamic>> bodies = [];
  ApiException? fail;
  String? summary;
  @override
  Future<Map<String, dynamic>> converse(Map<String, dynamic> body) async {
    bodies.add(body);
    if (fail != null) throw fail!;
    return _answer(body['text'] as String? ?? '🎤', summary: body['summary_update'] != null ? summary : null);
  }

  @override
  Future<Map<String, dynamic>> tts(Map<String, dynamic> body) async => {};
}

class _NoSpeech implements SpeechInput {
  @override
  bool get listening => false;
  @override
  Future<bool> supports(String lang) async => false;
  @override
  Future<SttResult> listen(String lang, {void Function(String)? onPartial}) async => const SttResult(SttOutcome.unavailable);
  @override
  Future<void> stop() async {}
}

Widget _app(Widget child) => MaterialApp(home: Directionality(textDirection: TextDirection.rtl, child: child));

Future<void> _frames(WidgetTester t, [int n = 10]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _send(WidgetTester t, String text) async {
  await t.enterText(find.byType(TextField).first, text);
  await t.tap(find.byTooltip('ترجمه').first);
  await _frames(t, 8);
}

Map<String, dynamic> _data(int i) => _answer('پیام شماره‌ی $i ${'و' * 40}');

/// 16 kHz mono PCM16 WAV: tone with a 0.4 s silence every 7 s.
Uint8List _wav(double seconds) {
  const rate = 16000;
  final n = (seconds * rate).round();
  final b = BytesBuilder();
  final h = ByteData(44);
  void s4(int o, String x) => x.codeUnits.asMap().forEach((i, c) => h.setUint8(o + i, c));
  s4(0, 'RIFF');
  h.setUint32(4, 36 + n * 2, Endian.little);
  s4(8, 'WAVEfmt ');
  h.setUint32(16, 16, Endian.little);
  h.setUint16(20, 1, Endian.little);
  h.setUint16(22, 1, Endian.little);
  h.setUint32(24, rate, Endian.little);
  h.setUint32(28, rate * 2, Endian.little);
  h.setUint16(32, 2, Endian.little);
  h.setUint16(34, 16, Endian.little);
  s4(36, 'data');
  h.setUint32(40, n * 2, Endian.little);
  b.add(h.buffer.asUint8List());
  final pcm = ByteData(n * 2);
  for (var i = 0; i < n; i++) {
    final tsec = i / rate;
    final silent = tsec % 7 > 6.6;
    pcm.setInt16(i * 2, silent ? 0 : (8000 * math.sin(2 * math.pi * 220 * tsec)).round(), Endian.little);
  }
  b.add(pcm.buffer.asUint8List());
  return b.toBytes();
}

void main() {
  setUpAll(sqfliteFfiInit);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<SqliteConversationStore> openSqlite(String path) async {
    final db = await databaseFactoryFfiNoIsolate.openDatabase(path);
    await db.execute('PRAGMA journal_mode=WAL');
    await db.execute('PRAGMA synchronous=NORMAL');
    return SqliteConversationStore.open(db);
  }

  group('SQLite store', () {
    test('sessions and turns survive a restart (reopen) and resume at the latest page', () async {
      final dir = await Directory.systemTemp.createTemp('cn_conv');
      final path = '${dir.path}/c.db';
      var store = await openSqlite(path);
      final s = await store.createSession(title: 'هتل');
      final a = await store.addTurn(s.id, mine: true, data: _answer('سلام'));
      await store.addTurn(s.id, mine: false, data: _answer('こんにちは'));
      a.data['variants'] = [
        {'style': 'polite', 'ja': 'x'},
      ];
      await store.updateTurn(a);
      await store.setSummary(s.id, 'Reza, room 402', a.id);
      await store.db.close();

      store = await openSqlite(path);
      final back = (await store.session(s.id))!;
      expect(back.title, 'هتل');
      expect(back.turnCount, 2);
      expect(back.summary, 'Reza, room 402');
      expect(back.summaryUpto, a.id);
      final w = TurnWindow(store, s.id);
      await w.openLatest();
      expect(w.items.map((t) => t.transcript), ['سلام', 'こんにちは']);
      expect(w.items.first.variants, hasLength(1));
      // clear keeps the session, delete removes it
      await store.clearSession(s.id);
      expect((await store.session(s.id))!.turnCount, 0);
      expect((await store.session(s.id))!.summary, '');
      await store.deleteSession(s.id);
      expect(await store.session(s.id), isNull);
      await store.cachePut('k', {'japanese': 'x'});
      expect((await store.cacheGet('k'))!['japanese'], 'x');
      await store.db.close();
    });

    test('SOAK: 5000 turns — window bounded, memory flat, every turn reachable by paging, resumable', () async {
      final dir = await Directory.systemTemp.createTemp('cn_soak');
      final path = '${dir.path}/soak.db';
      final store = await openSqlite(path);
      final s = await store.createSession(title: 'soak');
      final w = TurnWindow(store, s.id);
      await w.openLatest();
      var maxWin = 0, maxCtx = 0, maxSummary = 0, folds = 0, maxFold = 0;
      final rss = <int>[];
      ConvTurn? last;
      final sw = Stopwatch()..start();
      for (var i = 0; i < 5000; i++) {
        last = await store.addTurn(s.id, mine: i.isEven, data: _data(i));
        await w.append(last);
        maxWin = math.max(maxWin, w.items.length);
        // what the next request would carry: bounded whatever the length of the conversation
        final ses = (await store.session(s.id))!;
        final ctx = await buildConvContext(store, ses);
        maxCtx = math.max(maxCtx, ctx.context.length);
        maxSummary = math.max(maxSummary, ctx.summary.length);
        if (ctx.summaryUpdate != null) {
          final turns = (ctx.summaryUpdate!['turns'] as List).length;
          maxFold = math.max(maxFold, turns);
          folds++;
          await store.setSummary(s.id, 'summary after fold $folds (${'s' * 1200})', ctx.foldUpto!);
        }
        if (i % 500 == 0) rss.add(ProcessInfo.currentRss);
      }
      rss.add(ProcessInfo.currentRss);
      final appendMs = sw.elapsedMilliseconds;
      expect(await store.count(s.id), 5000);
      expect(maxWin, lessThanOrEqualTo(w.cap));
      expect(w.items.last.id, last!.id);
      expect(maxCtx, lessThanOrEqualTo(convRecentTurns));
      expect(maxSummary, lessThanOrEqualTo(convSummaryMax));
      expect(maxFold, lessThanOrEqualTo(convFoldMax));
      // every turn older than the recent window ends up folded into the summary (nothing silently dropped)
      final ses = (await store.session(s.id))!;
      final firstRecent = (await store.turnsBefore(s.id, limit: convRecentTurns)).first.id;
      expect(await store.countBetween(s.id, afterId: ses.summaryUpto, beforeId: firstRecent), lessThan(convFoldAt));
      expect(folds, greaterThan((5000 - convRecentTurns) ~/ convFoldMax));

      // page all the way back and forward again: every id seen once, window never above its cap
      final seen = <int>{...w.items.map((t) => t.id)};
      var pages = 0;
      while (w.hasOlder) {
        await w.loadOlder();
        seen.addAll(w.items.map((t) => t.id));
        maxWin = math.max(maxWin, w.items.length);
        pages++;
      }
      expect(seen.length, 5000);
      while (w.hasNewer) {
        await w.loadNewer();
        maxWin = math.max(maxWin, w.items.length);
      }
      expect(w.items.last.id, last.id);
      expect(maxWin, lessThanOrEqualTo(w.cap));
      await store.db.close();

      // restart: reopen the file, resume at the latest page
      final again = await openSqlite(path);
      final w2 = TurnWindow(again, s.id);
      await w2.openLatest();
      expect(w2.items.last.id, last.id);
      expect(w2.items.length, w2.page);
      expect((await again.session(s.id))!.turnCount, 5000);
      await again.db.close();

      final growthMb = (rss.last - rss[1]) / (1 << 20); // after warm-up (first 500 turns)
      // ignore: avoid_print
      print('SOAK conversation 5000 turns: append+context ${appendMs} ms, window max $maxWin (cap ${w.cap}), '
          'context ≤ $maxCtx turns, summary ≤ $maxSummary chars, folds $folds (≤ $maxFold turns each), pages back $pages, '
          'RSS ${rss.map((r) => (r / (1 << 20)).toStringAsFixed(0)).join('→')} MB (growth after warm-up ${growthMb.toStringAsFixed(1)} MB)');
      expect(growthMb, lessThan(120), reason: 'memory must not grow with the number of turns');
    }, timeout: const Timeout(Duration(minutes: 8)));
  });

  group('memory context', () {
    test('summary + last 8 turns; ≥ 6 turns out of the window → fold (≤ 24), the rest as short lines', () async {
      final store = MemoryConversationStore();
      final s = await store.createSession();
      for (var i = 0; i < 40; i++) {
        await store.addTurn(s.id, mine: i.isEven, data: _answer('t$i'));
      }
      var ctx = await buildConvContext(store, (await store.session(s.id))!);
      expect(ctx.context.map((c) => c['text']), [for (var i = 32; i < 40; i++) 't$i']);
      expect((ctx.summaryUpdate!['turns'] as List).map((c) => c['text']), [for (var i = 0; i < 24; i++) 't$i']);
      expect(ctx.summary, contains('t24'));
      expect(ctx.summary, contains('t31'));
      expect(ctx.summary, isNot(contains('t32')));
      await store.setSummary(s.id, 'S1', ctx.foldUpto!);
      ctx = await buildConvContext(store, (await store.session(s.id))!);
      expect(ctx.summaryUpdate!['previous'], 'S1');
      expect((ctx.summaryUpdate!['turns'] as List).first['text'], 't24');
      await store.setSummary(s.id, 'S2', ctx.foldUpto!);
      ctx = await buildConvContext(store, (await store.session(s.id))!);
      expect(ctx.summaryUpdate, isNull);
      expect(ctx.summary, 'S2');
      expect(ctx.toBody()['summary'], 'S2');
    });
  });

  group('long input', () {
    test('long text → ≤ 1000-char pieces at sentence ends, nothing lost', () {
      final text = List.generate(300, (i) => 'این جمله‌ی شماره‌ی $i است که کمی بلند نوشته شده.').join(' ');
      final pieces = splitForConverse(text, max: 1000);
      expect(pieces.length, greaterThan(10));
      expect(pieces.join(), text);
      for (final p in pieces) {
        expect(p.length, lessThanOrEqualTo(1000));
        expect(p.trim().endsWith('.'), isTrue);
      }
      final ja = '長い文' * 900; // no punctuation at all: hard cut, still lossless
      expect(splitForConverse(ja, max: 1000).join(), ja);
      expect(splitForConverse('  سلام  '), ['سلام']);
    });

    test('a 150 s recording → ≤ 50 s WAV pieces cut in the silence, every sample kept', () {
      final wav = _wav(150);
      final info = parseWav(wav)!;
      expect(info.sampleRate, 16000);
      final segs = wavSegments(wav, info, maxSeconds: 50);
      expect(segs.length, 4);
      var total = 0;
      for (final r in segs) {
        final piece = wavSlice(wav, info, r);
        final pi = parseWav(piece)!;
        expect(pi.seconds, lessThanOrEqualTo(50.0001));
        total += pi.dataLength;
        if (r != segs.last) {
          final cutSec = (r.$2 - info.dataOffset) / 2 / 16000;
          expect(cutSec % 7, greaterThan(6.55), reason: 'cut at $cutSec s is inside a silence');
        }
      }
      expect(total, info.dataLength);
      expect(wavSegments(_wav(10), parseWav(_wav(10))!), hasLength(1));
    });

    test('pieces merge into one message; segments still cover the Japanese', () {
      final m = mergeConverseParts([_answer('یک'), _answer('دو'), _answer('سه')]);
      expect(m['japanese'], 'J[یک]。J[دو]。J[سه]。');
      expect((m['segments'] as List).map((s) => s['ja']).join(), m['japanese']);
      expect(m['transcript'], 'یک دو سه');
      expect(m['parts'], 3);
    });
  });

  group('quota and voice', () {
    test('reset time = next midnight US Pacific (winter −8 h, summer −7 h); honest Persian notice', () {
      expect(nextPacificMidnight(DateTime.utc(2026, 12, 27, 11, 30)), DateTime.utc(2026, 12, 28, 8));
      expect(nextPacificMidnight(DateTime.utc(2026, 7, 10, 3)), DateTime.utc(2026, 7, 10, 7));
      expect(nextPacificMidnight(DateTime.utc(2026, 7, 10, 8)), DateTime.utc(2026, 7, 11, 7));
      final n = quotaNoticeFa(DateTime.utc(2026, 12, 28, 8));
      expect(n, contains('سهمیه‌ی رایگان امروزِ همه‌ی مدل‌های آنلاین'));
      expect(n, contains('دوباره باز می‌شود'));
      expect(n, contains('واژه‌نامه‌ی آفلاین'));
      expect(n, contains('VOICEVOX'));
      expect(n, isNot(contains('نامحدود')));
      expect(classifyResponse(429, {
        'error': {'kind': 'quota_exhausted', 'reset_at': 1798444800000},
      }).resetAt, DateTime.fromMillisecondsSinceEpoch(1798444800000, isUtc: true));
    });

    test('conversation voice is free-only: no automatic Gemini TTS fallback', () {
      expect(geminiTtsModelFor(VoiceEngine.auto, freeOnly: true), isNull);
      expect(geminiTtsModelFor(VoiceEngine.voicevox, freeOnly: true), isNull);
      expect(geminiTtsModelFor(VoiceEngine.auto), isNotNull, reason: 'other screens keep their behaviour');
      expect(geminiTtsModelFor(VoiceEngine.gemini, freeOnly: true), isNotNull, reason: 'only an explicit user choice');
      expect(SpeakRequest('x', freeOnly: true).freeOnly, isTrue);
    });
  });

  group('screen', () {
    testWidgets('5000 stored turns: the list builds only what is visible, resumes the saved session, pages older on scroll', (t) async {
      final store = MemoryConversationStore();
      final s = await store.createSession(title: 'long');
      for (var i = 0; i < 5000; i++) {
        await store.addTurn(s.id, mine: i.isEven, data: _data(i));
      }
      SharedPreferences.setMockInitialValues({'conv.session': s.id});
      await t.pumpWidget(_app(ConversationScreen(api: _Api(), speech: _NoSpeech(), geminiFallback: false, store: store)));
      await _frames(t, 5);
      final built = find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('turn-'));
      expect(built.evaluate().length, inInclusiveRange(1, 30), reason: 'lazy list');
      expect(find.textContaining('پیام شماره‌ی 4999', findRichText: true), findsWidgets, reason: 'resumed at the newest');
      for (var k = 0; k < 40; k++) {
        await t.drag(find.byKey(const Key('conv-list')), const Offset(0, 3000));
        await t.pump(const Duration(milliseconds: 50));
      }
      await _frames(t, 3);
      expect(built.evaluate().length, lessThanOrEqualTo(30));
      expect(find.textContaining('پیام شماره‌ی 4999', findRichText: true), findsNothing, reason: 'scrolled far back');
      await _frames(t, 10); // let the entrance animations of the last built messages finish
    });

    testWidgets('long text → several requests into ONE message; memory fold sent and its summary reused', (t) async {
      final store = MemoryConversationStore();
      final s = await store.createSession(title: 'x');
      for (var i = 0; i < 20; i++) {
        await store.addTurn(s.id, mine: i.isEven, data: _answer('t$i'));
      }
      SharedPreferences.setMockInitialValues({'conv.session': s.id});
      final api = _Api()..summary = 'MEM-1';
      await t.pumpWidget(_app(ConversationScreen(api: api, speech: _NoSpeech(), geminiFallback: false, store: store)));
      await _frames(t, 5);
      final long = List.generate(90, (i) => 'جمله‌ی بلند شماره‌ی $i در این متن.').join(' ');
      await _send(t, long);
      expect(api.bodies.length, greaterThanOrEqualTo(3));
      for (final b in api.bodies) {
        expect((b['text'] as String).length, lessThanOrEqualTo(1000));
      }
      expect(api.bodies.first['summary_update'], isNotNull, reason: '12 turns out of the recent window → fold');
      expect(api.bodies[1]['summary'], contains('MEM-1'));
      expect(await store.count(s.id), 21, reason: 'one message for the whole long text');
      final last = (await store.turnsBefore(s.id, limit: 1)).single;
      expect(last.transcript.length, greaterThan(2000));
      expect(last.segments.map((x) => x['ja']).join(), last.ja);
    });

    testWidgets('identical request → answered from the phone cache; new session from the menu', (t) async {
      final store = MemoryConversationStore();
      final api = _Api();
      await t.pumpWidget(_app(ConversationScreen(api: api, speech: _NoSpeech(), geminiFallback: false, store: store)));
      await _frames(t, 3);
      await _send(t, 'سلام');
      await t.tap(find.byKey(const Key('conv-menu')));
      await _frames(t, 3);
      await t.tap(find.byKey(const Key('conv-new')));
      await _frames(t, 3);
      await _send(t, 'سلام');
      expect(api.bodies, hasLength(1));
      expect((await store.sessions()).length, 2);
      expect(find.textContaining('J[سلام]', findRichText: true), findsWidgets);
    });

    testWidgets('quota: honest notice with the reset time, retry + offline dictionary; same words served from the phone', (t) async {
      final store = MemoryConversationStore();
      final api = _Api();
      await t.pumpWidget(_app(ConversationScreen(api: api, speech: _NoSpeech(), geminiFallback: false, store: store)));
      await _frames(t, 3);
      await _send(t, 'ایستگاه کجاست');
      await _send(t, 'ممنون');
      api.fail = ApiException(ApiErrorKind.quotaExhausted, httpStatus: 429, resetAt: DateTime.utc(2030, 1, 1, 8));
      await _send(t, 'بلیت چنده');
      expect(find.byKey(const Key('conv-notice')), findsOneWidget);
      expect(find.textContaining('سهمیه‌ی رایگان امروزِ همه‌ی مدل‌های آنلاین'), findsOneWidget);
      expect(find.byKey(const Key('conv-retry')), findsOneWidget);
      expect(find.byKey(const Key('conv-offline-dict')), findsOneWidget);
      // the earlier translation of the very same words still works (other context → only the phone's copy)
      await _send(t, 'ایستگاه کجاست');
      expect(find.textContaining('از حافظه‌ی گوشی'), findsWidgets);
      final s = (await store.sessions()).single;
      expect(await store.count(s.id), 3);
    });
  });
}
