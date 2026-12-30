// Long text plays piece by piece: split at 。！？、 and newlines, first piece synthesised and played at once,
// piece n+1 made while piece n plays. Measured with a fake SLOW engine (time grows with the text length) and a
// fake player whose pieces "play" for a fixed time. Also: exact text (uncensored, nothing dropped), the online
// timeout (4 s), and a failing later piece: retried once with the same engine, never another voice.
import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:crimson_noir/audio/engines/voicevox_ffi.dart';
import 'package:crimson_noir/audio/voice_catalog.dart';
import 'package:crimson_noir/audio/voice_models.dart';
import 'package:crimson_noir/audio/voice_prefs.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'voice_section_test.dart' show FakeTts, tone;

/// Plays each source for [playMs], then reports completion.
class _TimedPlayer extends Fake implements AudioPlayer {
  @override
  Future<void> setVolume(double volume) async {}
  _TimedPlayer(this.playMs);
  final int playMs;
  final played = <String>[];
  final playedAt = <int>[];
  final sw = Stopwatch()..start();
  final _pos = StreamController<Duration>.broadcast();
  final _done = StreamController<void>.broadcast();
  Timer? _t;
  @override
  Stream<Duration> get onPositionChanged => _pos.stream;
  @override
  Stream<void> get onPlayerComplete => _done.stream;
  @override
  Future<void> setPlaybackRate(double playbackRate) async {}
  @override
  Future<void> play(Source source, {double? volume, double? balance, AudioContext? ctx, Duration? position, PlayerMode? mode}) async {
    played.add(source is DeviceFileSource ? source.path : '$source');
    playedAt.add(sw.elapsedMilliseconds);
    _t?.cancel();
    _t = Timer(Duration(milliseconds: playMs), () => _done.add(null));
  }

  @override
  Future<void> stop() async => _t?.cancel();
  @override
  Future<void> dispose() async {}
}

const metan = PackVoice(vvm: '0.vvm', style: 2, speaker: '四国めたん', styleName: 'ノーマル');
const packPref = '{"vvm":"0.vvm","style":2,"speaker":"四国めたん","style_name":"ノーマル"}';

/// A long text with crude words (must reach the engine character for character).
const longText = 'このクソ野郎、ちんこもまんこも言うぞ。昨日は東京で友達と映画を見に行きました！\n'
    'セックスしようぜ、ぶっ殺すぞ？ 明日もまた会いましょう。これで最後の文です。';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late VoiceCatalog cat;
  setUpAll(() {
    cat = VoiceCatalog.parse(File('assets/voice/voices.json').readAsStringSync());
    tmp = Directory.systemTemp.createTempSync('cn_chunks');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
  });
  tearDownAll(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('splitting', () {
    test('at 。！？、 and newlines; pieces join back to exactly the text', () {
      final c = splitSpeechChunks(longText);
      expect(c.join(), longText);
      expect(c.length, greaterThanOrEqualTo(6));
      expect(c.first, 'このクソ野郎、');
      expect(c, contains('昨日は東京で友達と映画を見に行きました！\n'));
      for (final s in ['はい、そうです。', '短い', 'あ。い。う。', '「行くぞ！」と彼は言った。', '。。。', '']) {
        expect(splitSpeechChunks(s).join(), s);
      }
      expect(splitSpeechChunks('はい、そうです。'), ['はい、そうです。']); // a 2-letter piece joins the next
    });
  });

  test('online voices get 4 s before the next engine', () async {
    SharedPreferences.setMockInitialValues({});
    final vs = VoiceService(prefs: await VoicePrefs.load(), catalog: cat, player: _TimedPlayer(10), tts: FakeTts());
    expect(vs.onlineTimeout, const Duration(seconds: 4));
  });

  group('slow engine', () {
    const msPerChar = 25; // fake synthesis cost
    const playMs = 400; // each piece "plays" this long

    Future<(VoiceService, _TimedPlayer, List<String>)> setup({bool failThird = false}) async {
      SharedPreferences.setMockInitialValues({'voice.ondevice': true, 'voice.pack': packPref});
      final player = _TimedPlayer(playMs);
      final vs = VoiceService(prefs: await VoicePrefs.load(), catalog: cat, player: player, tts: FakeTts());
      vs.engineWarmOverride = (_) => true;
      final asked = <String>[];
      vs.packSynthOverride = (text, v, emo, rate) async {
        asked.add(text);
        if (failThird && asked.length == 3) throw StateError('engine crashed');
        await Future<void>.delayed(Duration(milliseconds: msPerChar * text.length));
        return VvResult(tone(sec: 0.3), const []);
      };
      return (vs, player, asked);
    }

    test('first sound after the FIRST piece only; pieces play in order; exact text', () async {
      final (vs, player, asked) = await setup();
      final chunks = splitSpeechChunks(longText);
      final sw = Stopwatch()..start();
      await vs.speak(SpeakRequest(longText));
      final total = sw.elapsedMilliseconds;
      final whole = msPerChar * longText.length;
      final firstPiece = msPerChar * chunks.first.length;
      // ignore: avoid_print
      print('chunked TTFS ${vs.lastTtfsMs} ms (first piece synth $firstPiece ms; whole text in one go would be $whole ms); '
          '${chunks.length} pieces, all played after $total ms; play starts at ${player.playedAt} ms');
      expect(vs.lastTtfsMs, lessThan(firstPiece + 250));
      expect(vs.lastTtfsMs, lessThan(whole ~/ 3));
      expect(vs.chunkLog, chunks);
      // pieces already made when one ends are joined into one sound (no player restart = no gap): at most one
      // player start per piece, usually fewer
      expect(player.played.length, inInclusiveRange(1, chunks.length));
      expect(player.played.length, lessThan(chunks.length), reason: 'ready pieces are joined');
      expect(asked.join(), longText); // every character reached the engine, crude words included
      expect(asked, chunks);
      // pipelining: each next piece (≤ ~1 s to make) was ready when the previous one (400 ms) ended,
      // so gaps stay small compared with making it after the previous piece ended
      for (var i = 1; i < player.playedAt.length; i++) {
        final gap = player.playedAt[i] - player.playedAt[i - 1] - playMs;
        expect(gap, lessThan(msPerChar * chunks[i].length + 150), reason: 'piece $i gap $gap ms');
      }
    });

    test('a short sentence is not split and plays as one piece', () async {
      final (vs, player, asked) = await setup();
      await vs.speak(SpeakRequest('こんにちは。'));
      expect(asked, ['こんにちは。']);
      expect(player.played.length, 1);
      // ignore: avoid_print
      print('single word TTFS ${vs.lastTtfsMs} ms (fake synth ${msPerChar * 6} ms)');
      expect(vs.lastTtfsMs, lessThan(msPerChar * 6 + 250));
    });

    test('a later piece that fails once: retried with the SAME engine, never another voice', () async {
      final (vs, player, asked) = await setup(failThird: true);
      final tts = FakeTts();
      final vs2 = VoiceService(prefs: vs.prefs, catalog: cat, player: player, tts: tts)
        ..engineWarmOverride = ((_) => true)
        ..packSynthOverride = vs.packSynthOverride;
      final chunks = splitSpeechChunks(longText);
      await vs2.speak(SpeakRequest(longText));
      expect(vs2.chunkLog, chunks);
      expect(vs2.chunkLog.join(), longText);
      expect(vs2.engineLog.toSet(), {'pack'}); // one utterance, one engine
      expect(tts.spoken, isEmpty); // no hand-off to the phone's voice
    });

    test('a later piece that keeps failing: stops with a Persian error, no hand-off to the phone', () async {
      SharedPreferences.setMockInitialValues({'voice.ondevice': true, 'voice.pack': packPref});
      final tts = FakeTts();
      final vs = VoiceService(prefs: await VoicePrefs.load(), catalog: cat, player: _TimedPlayer(50), tts: tts)..engineWarmOverride = ((_) => true);
      final chunks = splitSpeechChunks(longText);
      vs.packSynthOverride = (text, v, emo, rate) async {
        if (text == chunks[2]) throw StateError('engine crashed');
        return VvResult(tone(sec: 0.1), const []);
      };
      await vs.speak(SpeakRequest(longText));
      expect(vs.chunkLog, chunks.sublist(0, 2));
      expect(tts.spoken, isEmpty);
      expect(vs.state.value.error, contains('VOICEVOX'));
    });

    test('stop() during a long text ends it (no further pieces)', () async {
      final (vs, player, _) = await setup();
      final f = vs.speak(SpeakRequest(longText));
      await Future<void>.delayed(const Duration(milliseconds: 700));
      await vs.stop();
      await f;
      final n = player.played.length;
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(player.played.length, n);
      expect(n, lessThan(splitSpeechChunks(longText).length));
    });
  });
}
