// Soak test (audit 2026-12-27): what a long day of use (the user's target: ~7 hours) leaves behind. Each part runs
// N rounds of one workload and checks that what the app keeps in memory stays bounded and that it recovers from
// transient failures:
//   voice      N long sentences (7 pieces each): play logs, audio cache, temp files, RSS, open files
//   romaji     2N lines with the engine failing every 5th call: memo size, lines still failing after recovery
//   readings   N sentences of 14 ambiguous words, every other server call failing: answered, stuck in flight, rows
//   outlines   2N kanji opened in the writing screens: outlines kept, RSS
// N = CN_SOAK_N (default 300; the audit ran 1500). CN_SOAK_MEASURE_ONLY=1 prints the numbers without asserting
// (used to measure the tree before the fixes, with the lines marked NEW-API removed).
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:crimson_noir/audio/engines/voicevox_ffi.dart';
import 'package:crimson_noir/audio/voice_catalog.dart';
import 'package:crimson_noir/audio/voice_prefs.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/core/widgets/ja_text.dart';
import 'package:crimson_noir/features/academy/stroke_widgets.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:crimson_noir/features/readings/reading_resolver.dart';
import 'package:crimson_noir/romaji/romaji_core.dart';
import 'package:crimson_noir/romaji/romaji_engine.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart';

import 'voice_section_test.dart' show FakeTts, tone;

final n = int.tryParse(Platform.environment['CN_SOAK_N'] ?? '') ?? 300;
final measureOnly = Platform.environment['CN_SOAK_MEASURE_ONLY'] == '1';

void check(bool ok, String what) {
  if (!measureOnly) expect(ok, isTrue, reason: what);
}

int rssMb() => ProcessInfo.currentRss >> 20;
int fds() {
  try {
    return Directory('/proc/self/fd').listSync().length;
  } catch (_) {
    return -1;
  }
}

void report(String s) {
  // ignore: avoid_print
  print('[soak n=$n] $s');
}

/// Plays each piece at once (a 7-hour session compressed).
class _InstantPlayer extends Fake implements AudioPlayer {
  @override
  Future<void> setVolume(double volume) async {}
  final _pos = StreamController<Duration>.broadcast();
  final _done = StreamController<void>.broadcast();
  int played = 0;
  @override
  Stream<Duration> get onPositionChanged => _pos.stream;
  @override
  Stream<void> get onPlayerComplete => _done.stream;
  @override
  Future<void> setPlaybackRate(double playbackRate) async {}
  @override
  Future<void> play(Source source, {double? volume, double? balance, AudioContext? ctx, Duration? position, PlayerMode? mode}) async {
    played++;
    scheduleMicrotask(() => _done.add(null));
  }

  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
}

class _FlakyReadings implements ReadingsApi {
  int calls = 0;
  @override
  Future<Map<String, dynamic>> readings(Map<String, dynamic> body) async {
    calls++;
    if (calls.isOdd) throw StateError('server waking up'); // every other call fails
    return {
      'results': [
        for (final it in body['items'] as List)
          for (final q in (it as Map)['queries'] as List)
            {'id': (q as Map)['id'], 'reading': ((q['candidates'] as List).first as Map)['reading'], 'confidence': 'high'},
      ],
    };
  }
}

const packPref = '{"vvm":"0.vvm","style":2,"speaker":"四国めたん","style_name":"ノーマル"}';
const sevenPieces = 'このクソ野郎、ちんこもまんこも言うぞ。昨日は東京で友達と映画を見に行きました！\n'
    'セックスしようぜ、ぶっ殺すぞ？ 明日もまた会いましょう。これで最後の文です。';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  setUpAll(() {
    tmp = Directory.systemTemp.createTempSync('cn_soak');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
  });
  tearDownAll(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('voice: N long sentences leave bounded logs, caches, temp files and open files', () async {
    final cat = VoiceCatalog.parse(File('assets/voice/voices.json').readAsStringSync());
    SharedPreferences.setMockInitialValues({'voice.ondevice': true, 'voice.pack': packPref});
    final player = _InstantPlayer();
    final vs = VoiceService(prefs: await VoicePrefs.load(), catalog: cat, player: player, tts: FakeTts())
      ..engineWarmOverride = ((_) => true);
    final wav = tone(sec: 0.02);
    vs.packSynthOverride = (text, v, emo, rate) async => VvResult(wav, const []);
    final rss0 = rssMb(), fd0 = fds();
    for (var i = 0; i < n; i++) {
      await vs.speak(SpeakRequest('$sevenPieces$i'));
    }
    final pieces = player.played;
    final rss1 = rssMb(), fd1 = fds();
    final logs = vs.chunkLog.length + vs.engineLog.length;
    final temps = tmp.listSync(recursive: true).whereType<File>().length;
    report('voice: $n sentences / $pieces pieces → play logs ${vs.chunkLog.length}+${vs.engineLog.length} entries; '
        'audio mem cache ${vs.memCache.length} entries / ${vs.memCache.bytes ~/ 1024} KB; $temps temp files; '
        'RSS $rss0→$rss1 MB; fds $fd0→$fd1');
    check(logs <= 2 * 8, 'play logs keep only the last play ($logs entries)');
    check(vs.memCache.length <= 96, 'audio cache capped');
    check(temps <= 64, 'temp files reused ($temps)');
    check(fd1 - fd0 <= 8, 'no file-descriptor leak ($fd0→$fd1)');
  });

  test('romaji: memo stays bounded and a failed line converts again later', () async {
    final saved = RomajiMemo.converter;
    addTearDown(() {
      RomajiMemo.converter = saved;
      RomajiMemo.clear();
    });
    RomajiMemo.clear();
    var calls = 0;
    var failing = true;
    RomajiMemo.converter = (ja) async {
      calls++;
      if (failing && calls % 5 == 0) throw StateError('engine restarting');
      return RomajiResult(romaji: ja, tokens: const [], hasUncertain: false);
    };
    final lines = [for (var i = 0; i < 2 * n; i++) '文$i'];
    var failed = 0;
    for (final l in lines) {
      try {
        await RomajiMemo.of(l);
      } catch (_) {
        failed++;
      }
    }
    failing = false; // the engine is back
    var stillFailing = 0;
    for (final l in lines.reversed.take(300)) {
      try {
        await RomajiMemo.of(l);
      } catch (_) {
        stillFailing++;
      }
    }
    final size = RomajiMemo.length; // NEW-API
    report('romaji: memo keeps $size lines'); // NEW-API
    report('romaji: ${lines.length} lines, $failed failed while the engine was flaky → $stillFailing of the last 300 still failing after it recovered');
    check(stillFailing == 0, 'a failure is not cached');
    check(size <= RomajiMemo.maxEntries, 'memo bounded'); // NEW-API
  });

  test('readings: every word of a 14-word sentence is answered despite a flaky server; nothing stuck in flight', () async {
    final r = ReadingResolver.inMemory()..wantGlossFa = false;
    final api = _FlakyReadings();
    r.api = api;
    var t = DateTime(2026, 12, 27, 9); // NEW-API
    r.now = () => t; // NEW-API
    List<ReadingQuery> sentence(int s) => [
      for (var w = 0; w < 14; w++)
        ReadingQuery(
          sentence: '文$sの${[for (var k = 0; k < 14; k++) '言葉$k'].join('と')}を読む。', // one sentence, 14 words
          surface: '言葉$w',
          occurrence: 0,
          candidates: [ReadingCand('コトバ', 'kotoba', '言葉', 'ことば'), ReadingCand('ゲンゴ', 'gengo', '言葉', 'げんご')],
        ),
    ];
    var firstAnswered = 0, stuck = 0, unanswered = 0;
    for (var s = 0; s < n; s++) {
      final qs = sentence(s);
      for (var attempt = 0; attempt < 3; attempt++) {
        r.request(qs);
        await r.flush();
        t = t.add(const Duration(seconds: 91)); // NEW-API
      }
      final answered = qs.where((q) => r.cached(q) != null).length;
      if (s == 0) firstAnswered = answered;
      unanswered += qs.length - answered;
      stuck += qs.where(r.isPending).length;
    }
    report('readings: first sentence answered $firstAnswered/14; over $n sentences ${n * 14 - unanswered}/${n * 14} answered, '
        '$stuck stuck in flight, ${api.calls} calls');
    report('readings: cache rows ${r.rowCount('reading_choice')}, in flight ${r.inFlightCount}, id map ${r.byIdCount}'); // NEW-API
    check(firstAnswered == 14, 'all 14 words answered');
    check(stuck == 0, 'nothing stuck in flight');
    check(r.byIdCount <= ReadingResolver.maxById, 'id map bounded'); // NEW-API
  });

  test('kanji outlines: opening 2N characters keeps a bounded set of parsed outlines', () {
    final path = '${tmp.path}/strokes.sqlite';
    final db = sqlite3.open(path);
    db.execute('CREATE TABLE stroke(ch TEXT PRIMARY KEY, data BLOB); CREATE TABLE meta(key TEXT, value TEXT);');
    final chars = [for (var i = 0; i < 2 * n; i++) String.fromCharCode(0x4E00 + i)];
    final stmt = db.prepare('INSERT INTO stroke VALUES(?, ?)');
    for (final c in chars) {
      final d = [
        for (var s = 0; s < 14; s++)
          'M${10 + s}.5,${20 + s}.25c0.5,1.5,1,4,1,7.5c0,3.5-0.5,22-0.5,27c2.1-0.4,5.2-1.1,8.4-1.6c3.4-0.5,6.9-0.8,9.4-0.9'
              'c1.2,0,2.6,0.3,3.4,1.1s1.2,2.4,0.9,4.1c-0.4,2.2-2.1,9.4-3.1,14.2',
      ];
      stmt.execute([c, zlib.encode(utf8.encode(jsonEncode({'d': d, 'n': [for (var s = 0; s < 14; s++) [10 + s, 20 + s]]})))]);
    }
    stmt.dispose();
    db.dispose();
    DictDb.debugUse(DictDb.openFile(path));
    StrokeTemplate.clearCache(); // NEW-API
    final rss0 = rssMb();
    for (final c in chars) {
      final t = StrokeTemplate.of(c);
      check(t != null && t.strokes.length == 14, 'outline of $c parsed');
    }
    final rss1 = rssMb();
    report('outlines: ${chars.length} opened → RSS $rss0→$rss1 MB (+${rss1 - rss0})');
    report('outlines: ${StrokeTemplate.cachedCount} kept'); // NEW-API
    check(StrokeTemplate.cachedCount <= 160, 'outline cache capped'); // NEW-API
  });
}
