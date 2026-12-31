// Persian voice fixes of 2026-12-31 (user report on build 35: «صدای فارسی افغانی/نامفهوم است» and «صدای AI کند و
// تکه‌تکه است»):
//  • the real Iranian voice (Edge fa-IR Dilara/Farid) is the default everywhere Persian is spoken: «استفاده کن» after a
//    Piper download no longer forces the robotic offline voice for good, and a saved Piper-only engine from that
//    button is put back to «خودکار» once;
//  • the Persian voices are spoken as designed: no pitch shift is sent to Edge for Persian;
//  • Persian text on a generic play button (no lang 'fa') is read by the Persian voice instead of an error;
//  • clock times / thousands separators are read as Persian words;
//  • choppiness: the next sentence is made ahead (prefetchRequest, shared in-flight request, cache), pieces of a long
//    text are made ahead several at a time and joined into one sound when ready (no player restart per sentence).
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
import 'package:crimson_noir/audio/widgets/voice_sheet.dart' show setPersianVoiceGender;
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/features/assistant/assistant_logic.dart';
import 'package:crimson_noir/features/assistant/assistant_voice.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'voice_section_test.dart' show FakeTts, tone;

class _Player extends Fake implements AudioPlayer {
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
      await Future<void>.delayed(const Duration(milliseconds: 15));
      _pos.add(const Duration(milliseconds: 100));
      await Future<void>.delayed(const Duration(milliseconds: 15));
      _done.add(null);
    }());
  }

  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
}

class _Api implements VoiceApi, NeuralVoiceApi {
  _Api({this.delayMs = 0});
  final int delayMs;
  final neural = <Map<String, dynamic>>[];
  @override
  Future<Map<String, dynamic>> tts(Map<String, dynamic> body) async => {'audio_b64': base64Encode(tone(sec: 0.8)), 'mime': 'audio/wav'};
  @override
  Future<Map<String, dynamic>> ttsNeural(Map<String, dynamic> body) async {
    neural.add(body);
    if (delayMs > 0) await Future<void>.delayed(Duration(milliseconds: delayMs));
    // 6000 bytes of 48 kbit/s MP3 = 1 s
    return {'audio_b64': base64Encode(Uint8List(6000)), 'mime': 'audio/mpeg', 'voice': body['voice'], 'words': <Object>[]};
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
    tmp = Directory.systemTemp.createTempSync('cn_fa_1231');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
  });
  tearDownAll(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('the Iranian voice is the default', () {
    tearDown(() => FaVoicePrefs.instance = null);

    test('a Piper-only engine saved by the old «use now» button goes back to «خودکار» once', () async {
      SharedPreferences.setMockInitialValues({'fa_voice.engine': 'piper', 'fa_voice.piper': 'ganji'});
      FaVoicePrefs.instance = null;
      final p = await FaVoicePrefs.load();
      expect(p.engine, FaEngine.auto);
      expect(p.piperVoice, 'ganji', reason: 'the downloaded voice stays the offline voice');
      // the user may pick Piper-only again afterwards: the fix runs once
      p.engine = FaEngine.piper;
      FaVoicePrefs.instance = null;
      final again = await FaVoicePrefs.load();
      expect(again.engine, FaEngine.piper);
    });

    test('«خودکار» online = Edge Farid (fa-IR); offline with Piper installed = Piper', () {
      final p = FaVoicePrefs.memory();
      expect(resolveFaEngine(p, piperInstalled: true, online: true), FaEngine.edge);
      expect(p.edgeVoice, 'fa-IR-FaridNeural');
      expect(kEdgeFaVoices.every((v) => v.id.startsWith('fa-IR-')), isTrue, reason: 'no fa-AF / prs (Dari) voice');
      expect(kGeminiFaVoices.every((v) => v.id.startsWith('fa-ir-')), isTrue);
    });

    test('Edge Persian is Farid only: a female request falls back to Farid, never throws; a saved Dilara reads as Farid', () async {
      expect(kEdgeFaVoices.map((v) => v.id), ['fa-IR-FaridNeural']);
      final p = FaVoicePrefs.memory();
      await setPersianVoiceGender(p, 'f');
      expect(p.edgeVoice, 'fa-IR-FaridNeural');
      expect(p.geminiVoice, kGeminiFaVoices.firstWhere((v) => v.gender == 'f').id, reason: 'Gemini keeps its female voice');
      await setPersianVoiceGender(p, 'm');
      expect(p.edgeVoice, 'fa-IR-FaridNeural');
      p.edgeVoice = 'fa-IR-DilaraNeural'; // an old saved choice
      expect(p.edgeVoice, 'fa-IR-FaridNeural');
    });

    test('voice labels say which voice is Iranian and which is the robotic offline one', () {
      expect(FaEngine.edge.fa, contains('ایرانی'));
      expect(FaEngine.auto.fa, contains('پیشنهادی'));
      expect(FaEngine.piper.fa, contains('رباتیک'));
      expect(kEdgeFaVoices.map((v) => v.nameFa), everyElement(contains('ایرانی')));
    });
  });

  group('text for the voice', () {
    test('clock times and thousands separators become Persian words', () {
      expect(normalizeFaForTts('ساعت ۸:۳۰ صبح'), 'ساعت هشت و سی دقیقه صبح');
      expect(normalizeFaForTts('ساعت 12:00'), 'ساعت دوازده');
      expect(normalizeFaForTts('قیمت ۱۲۵٬۰۰۰ تومان'), 'قیمت صد و بیست و پنج هزار تومان');
      expect(normalizeFaForTts('نسبت ۳:۹۹۹'), contains('سه'), reason: 'not a time: stays numbers');
    });
  });

  group('playback', () {
    late VoiceService vs;
    late _Api api;
    late _Player player;
    Future<void> settle() async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      for (var i = 0; i < 400 && (vs.state.value.loading || vs.state.value.playing); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    Future<void> make({int delayMs = 0}) async {
      SharedPreferences.setMockInitialValues({});
      FaVoicePrefs.instance = FaVoicePrefs.memory();
      faPiperInstalledOverride = (_) async => false;
      faDeviceOnline = () => true;
      api = _Api(delayMs: delayMs);
      player = _Player();
      vs = VoiceService(prefs: await VoicePrefs.load(), catalog: cat, api: api, player: player, tts: FakeTts());
      for (final d in ['edge', 'fa_piper', 'tts']) {
        final dir = Directory('${tmp.path}/$d');
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      }
      faRequestLog.clear();
      faPlayLog.clear();
    }

    tearDown(() {
      faDeviceOnline = null;
      faPiperInstalledOverride = null;
      FaVoicePrefs.instance = null;
    });

    test('no pitch shift is sent for Persian, even when the global pitch slider is moved', () async {
      await make();
      await vs.prefs.setPitch(0.8);
      await vs.speak(SpeakRequest('سلام، امروز هوا خیلی خوب است.', lang: 'fa', key: 'p1'));
      await settle();
      expect(api.neural.single.containsKey('pitch'), isFalse);
      expect(api.neural.single['voice'], 'fa-IR-FaridNeural');
    });

    test('Persian text on a generic play button (no lang) is read by the Persian voice', () async {
      await make();
      await vs.speak(SpeakRequest('سلام داداش، چطوری؟', key: 'g1'));
      await settle();
      expect(vs.state.value.error, isNull);
      expect(api.neural.single['voice'], 'fa-IR-FaridNeural');
    });

    test('prefetchRequest makes the audio once; the play that follows reuses it (no second request)', () async {
      await make(delayMs: 30);
      final r = SpeakRequest('جمله‌ی بعدی که باید بدون مکث پخش شود.', lang: 'fa', key: 'n1');
      final pre = vs.prefetchRequest(r);
      // the play starts while the prefetch is still waiting for the server: both share ONE request
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await vs.speak(r);
      await pre;
      await settle();
      expect(api.neural, hasLength(1));
      expect(vs.state.value.error, isNull);
      // and again from the cache
      await vs.speak(r);
      await settle();
      expect(api.neural, hasLength(1));
    });

    test('a long paragraph: pieces are made ahead and joined into fewer sounds than pieces (gapless)', () async {
      await make(delayMs: 5);
      const text = 'امروز صبح زود از خواب بیدار شدم و به پارک رفتم. هوا خیلی خوب بود و آفتاب می تابید. '
          'بعد از پیاده‌روی، با دوستم در کافه نشستیم و چای خوردیم. او از سفرش به ژاپن تعریف کرد و عکس‌هایش را نشانم داد. '
          'شب هم با هم فیلم دیدیم و تا دیروقت حرف زدیم.';
      await vs.speak(SpeakRequest(text, lang: 'fa', key: 'long'));
      await settle();
      final pieces = faRequestLog.single.length;
      expect(pieces, greaterThan(2));
      expect(faPlayLog.fold<int>(0, (a, b) => a + b), pieces, reason: 'every piece is played exactly once');
      expect(player.played.length, lessThan(pieces), reason: 'ready pieces are joined: fewer player starts than sentences');
      expect(api.neural.map((b) => b['text'] as String).join(), prepareFaSpeech(text).spoken, reason: 'nothing dropped');
    });

    test('AI answer reader: the next sentence is requested while the current one plays', () async {
      await make(delayMs: 20);
      final reader = AssistantReader(backend: VoiceReaderBackend(vs));
      final m = AiMessage.ai('سلام! امروز درباره‌ی غذاهای ژاپنی حرف می‌زنیم. سوشی خیلی معروف است.');
      await reader.play('m1', m);
      for (var i = 0; i < 200 && reader.playing; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(reader.error, isNull);
      final texts = api.neural.map((b) => b['text']).toList();
      expect(texts.toSet().length, texts.length, reason: 'each sentence is made once (prefetch + play share it)');
      expect(texts.length, greaterThanOrEqualTo(2));
    });
  });
}
