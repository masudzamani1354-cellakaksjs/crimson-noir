// Natural Persian voice (2026-12-30): every Persian utterance goes to the voice as WHOLE sentences (one Edge request
// per sentence group, never one request per word glued together), the text is normalised for the voice (Arabic ي/ك,
// half-spaces, digits, percent, punctuation pauses) without dropping or softening any word, the default speed is the
// voice's own (+0%), and the word being heard is reported in the ORIGINAL text (Edge word boundaries, else a
// syllable estimate) so the karaoke highlight follows the voice on every screen.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:crimson_noir/audio/fa/fa_speech.dart';
import 'package:crimson_noir/audio/fa/fa_text.dart';
import 'package:crimson_noir/audio/fa/fa_voices.dart';
import 'package:crimson_noir/audio/voice_catalog.dart';
import 'package:crimson_noir/audio/voice_prefs.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/audio/widgets/fa_karaoke.dart';
import 'package:crimson_noir/audio/widgets/mini_player.dart' show miniPlayerDnaPath;
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'voice_section_test.dart' show FakeTts, tone;

/// Emits a few player positions for each piece, then completes it.
class _Player extends Fake implements AudioPlayer {
  _Player(this.positions);
  final List<int> positions;
  final played = <String>[];
  final _pos = StreamController<Duration>.broadcast(sync: true);
  final _done = StreamController<void>.broadcast();
  @override
  Future<void> setVolume(double volume) async {}
  @override
  Stream<Duration> get onPositionChanged => _pos.stream;
  @override
  Stream<void> get onPlayerComplete => _done.stream;
  @override
  Future<void> setPlaybackRate(double playbackRate) async {}
  @override
  Future<void> play(Source source, {double? volume, double? balance, AudioContext? ctx, Duration? position, PlayerMode? mode}) async {
    played.add(source is DeviceFileSource ? source.path : '$source');
    unawaited(() async {
      for (final p in positions) {
        await Future<void>.delayed(const Duration(milliseconds: 3));
        _pos.add(Duration(milliseconds: p));
        seen.add(_last?.call());
      }
      await Future<void>.delayed(const Duration(milliseconds: 3));
      _done.add(null);
    }());
  }

  /// What the test reads at each emitted position (set by the test).
  Object? Function()? _last;
  final seen = <Object?>[];

  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
}

class _Api implements VoiceApi, NeuralVoiceApi {
  _Api({this.words});
  final List<List<Object>>? words;
  final neural = <Map<String, dynamic>>[];
  @override
  Future<Map<String, dynamic>> tts(Map<String, dynamic> body) async => {'audio_b64': base64Encode(tone(sec: 0.8)), 'mime': 'audio/wav'};
  @override
  Future<Map<String, dynamic>> ttsNeural(Map<String, dynamic> body) async {
    neural.add(body);
    return {'audio_b64': base64Encode(Uint8List(12000)), 'mime': 'audio/mpeg', 'voice': body['voice'], 'words': ?words};
  }

  @override
  Future<Map<String, dynamic>> converse(Map<String, dynamic> body) async => {};
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late VoiceCatalog cat;
  setUpAll(() {
    cat = VoiceCatalog.parse(File('assets/voice/voices.json').readAsStringSync());
    tmp = Directory.systemTemp.createTempSync('cn_fa_nat');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
  });
  tearDownAll(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('text for the voice', () {
    test('half-spaces, Arabic letters, digits, percent, dashes; no word dropped (crude words kept)', () {
      final t = prepareFaSpeech('من می خواهم ۲ تا كتاب ها رو بخرم - ۵۰٪ تخفیف داره، کس‌کش!');
      expect(t.spoken, 'من می\u200Cخواهم دو تا کتاب\u200Cها رو بخرم، پنجاه درصد تخفیف داره، کس\u200Cکش!');
      // «می خواهم» typed as two words is ONE spoken word covering both in the original
      final w = t.words[1];
      expect(t.original.substring(w.origStart, w.origEnd), 'می خواهم');
      expect(t.spoken.substring(w.spokenStart, w.spokenEnd), 'می\u200Cخواهم');
      expect(normalizeFaForTts('...'), '…');
    });

    test('newlines stay sentence breaks; «می» alone at a line end is not glued across the line', () {
      final t = prepareFaSpeech('سلام\nمی\nخوبی؟');
      expect(t.spoken, 'سلام\nمی\nخوبی؟');
    });

    test('Persian syllable estimate', () {
      expect(faSyllables('سلام'), 2);
      expect(faSyllables('من'), 1);
      expect(faSyllables('می\u200Cخواهم'), 3);
      expect(faSyllables('،'), 0);
    });

    test('Edge word timings map to original words; estimate without them is ordered and inside the audio', () {
      final t = prepareFaSpeech('سلام، من می خواهم ۲ کتاب بخرم.');
      final edge = [('سلام', 160, 400), ('من', 460, 590), ('می\u200Cخواهم', 620, 990), ('دو', 1000, 1200), ('کتاب', 1210, 1500), ('بخرم', 1510, 1900)];
      final times = faWordTimes(t, 0, t.spoken.length, 2100, edgeWords: edge);
      expect(times.length, t.words.length);
      expect([for (final x in times) x.$2], [160, 460, 620, 1000, 1210, 1510]);
      expect(t.original.substring(t.words[times[3].$1].origStart, t.words[times[3].$1].origEnd), '۲');
      final est = faWordTimes(t, 0, t.spoken.length, 2100);
      for (var i = 1; i < est.length; i++) {
        expect(est[i].$2, greaterThanOrEqualTo(est[i - 1].$3));
      }
      expect(est.first.$2, greaterThanOrEqualTo(100));
      expect(est.last.$3, lessThanOrEqualTo(2100));
      expect(faWordAt(times, 50), -1);
      expect(faWordAt(times, 700), 2);
      expect(faWordAt(times, 995), 2); // in the pause after a word: still that word
    });

    test('mini-player Sentence DNA route carries the playing text', () {
      expect(miniPlayerDnaPath('سلام\nخوبی؟'), '/study/dna?text=${Uri.encodeQueryComponent('سلام خوبی؟')}');
    });
  });

  group('speaking (sentence level)', () {
    late VoiceService vs;
    late _Api api;
    late _Player player;
    Future<void> settle() async {
      for (var i = 0; i < 300 && (vs.state.value.loading || vs.state.value.playing); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    Future<void> make({List<List<Object>>? words, List<int> positions = const [50, 300, 700, 1100]}) async {
      SharedPreferences.setMockInitialValues({});
      FaVoicePrefs.instance = FaVoicePrefs.memory();
      faPiperInstalledOverride = (_) async => false;
      faDeviceOnline = () => true;
      api = _Api(words: words);
      player = _Player(positions);
      vs = VoiceService(prefs: await VoicePrefs.load(), catalog: cat, api: api, player: player, tts: FakeTts());
      player._last = () => (vs.state.value.charPos, vs.state.value.charEnd);
      for (final d in ['edge', 'fa_piper', 'tts']) {
        final dir = Directory('${tmp.path}/$d');
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      }
      faRequestLog.clear();
    }

    tearDown(() {
      faDeviceOnline = null;
      faPiperInstalledOverride = null;
      FaVoicePrefs.instance = null;
    });

    test('a short sentence = ONE Edge request with the whole sentence, natural rate +0%, word timings asked', () async {
      await make();
      const text = 'سلام، من امروز می خواهم به بازار بروم.';
      await vs.speak(SpeakRequest(text, lang: 'fa', key: 'nat1'));
      await settle();
      expect(api.neural, hasLength(1));
      expect(api.neural.single['text'], 'سلام، من امروز می\u200Cخواهم به بازار بروم.');
      expect(api.neural.single['rate'], 0);
      expect(api.neural.single['boundaries'], true);
      expect(faRequestLog.single, hasLength(1));
    });

    test('a long paragraph = whole sentences per request (≥ 24 chars each), never single words', () async {
      await make();
      const text = 'امروز صبح زود از خواب بیدار شدم و به پارک رفتم. هوا خیلی خوب بود و آفتاب می تابید. '
          'بعد از پیاده‌روی، با دوستم در کافه نشستیم و چای خوردیم. او از سفرش به ژاپن تعریف کرد و عکس‌هایش را نشانم داد.';
      await vs.speak(SpeakRequest(text, lang: 'fa', key: 'nat2'));
      await settle();
      expect(api.neural.length, greaterThan(1));
      for (final b in api.neural) {
        final t = (b['text'] as String).trim();
        expect(t.split(' ').length, greaterThan(3), reason: 'a request must be a sentence, not a word: «$t»');
        expect(RegExp(r'[.!?؟…]$').hasMatch(t) || b == api.neural.last, isTrue, reason: 'pieces end at a sentence end: «$t»');
      }
      // the pieces together are the whole (normalised) text: nothing dropped
      expect(api.neural.map((b) => b['text'] as String).join(), prepareFaSpeech(text).spoken);
    });

    test('«آهسته» is a gentle −15% (not a stretched −30%)', () async {
      await make();
      await vs.prefs.setSlow(true);
      await vs.speak(SpeakRequest('یک جمله‌ی کوتاه برای آزمایش سرعت.', lang: 'fa', key: 'nat3'));
      await settle();
      expect(api.neural.single['rate'], -15);
      expect(edgeRatePercent(1.0), 0);
    });

    test('karaoke: Edge word timings → the heard word as a range of the ORIGINAL text', () async {
      const text = 'سلام من می خواهم ۲ کتاب';
      await make(words: [
        ['سلام', 100, 400],
        ['من', 450, 600],
        ['می\u200Cخواهم', 650, 1000],
        ['دو', 1050, 1200],
        ['کتاب', 1250, 1600],
      ], positions: [50, 300, 700, 1100]);
      await vs.speak(SpeakRequest(text, lang: 'fa', key: 'nat4'));
      await settle();
      final seen = player.seen.whereType<(int, int)>().toList();
      String w((int, int) r) => r.$1 < 0 ? '' : text.substring(r.$1, r.$2);
      expect(seen.map(w).toList(), ['', 'سلام', 'می خواهم', '۲']);
    });

    test('karaoke without Edge timings: syllable estimate still moves forward through the words', () async {
      const text = 'امروز هوا خیلی خوب است';
      await make(positions: [130, 600, 1000, 1500]);
      await vs.speak(SpeakRequest(text, lang: 'fa', key: 'nat5'));
      await settle();
      final starts = player.seen.whereType<(int, int)>().map((r) => r.$1).where((c) => c >= 0).toList();
      expect(starts, isNotEmpty);
      for (var i = 1; i < starts.length; i++) {
        expect(starts[i], greaterThanOrEqualTo(starts[i - 1]));
      }
    });

    test('FaKaraokeText range: only the text being read, with the word range from the player', () {
      final r = SpeakRequest('سلام من', lang: 'fa', key: 'k');
      expect(faKaraokeRange('سلام من', const Playback(key: 'k', playing: true, charPos: 5, charEnd: 7), r), (5, 7));
      expect(faKaraokeRange('سلام من', const Playback(key: 'k', playing: true, charPos: 0), r), (0, 4));
      expect(faKaraokeRange('چیز دیگر', const Playback(key: 'k', playing: true, charPos: 0), r), isNull);
      expect(faKaraokeRange('سلام من', const Playback(key: 'k', playing: false, charPos: 0), r), isNull);
    });
  });
}
