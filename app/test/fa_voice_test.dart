// Persian voice: text preparation (no word ever dropped or softened), the free/offline sources, one engine per
// utterance, engine in the cache key, a Persian error on failure with no substitute voice, Gemini only for a real
// emotion (with the quota notice passed through), and the Piper voice packs (real sha256, CC0 voices only).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:crimson_noir/audio/fa/fa_text.dart';
import 'package:crimson_noir/audio/fa/fa_voices.dart';
import 'package:crimson_noir/audio/fa/piper_device.dart';
import 'package:crimson_noir/audio/packs.dart';
import 'package:crimson_noir/audio/voice_catalog.dart';
import 'package:crimson_noir/audio/voice_prefs.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/core/api/api_errors.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'voice_section_test.dart' show FakeTts, tone;

const crude = 'خفه شو عوضیِ بی‌شرف! کُس‌کش، گمشو بیرون؛ دیگه نمی‌خوام ریخت نحستو ببینم.';

class _Player extends Fake implements AudioPlayer {
  @override
  Future<void> setVolume(double volume) async {}
  final played = <String>[];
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
    _t?.cancel();
    _t = Timer(const Duration(milliseconds: 5), () => _done.add(null));
  }

  @override
  Future<void> stop() async => _t?.cancel();
  @override
  Future<void> dispose() async {}
}

class _Api implements VoiceApi, NeuralVoiceApi {
  final tts_ = <Map<String, dynamic>>[];
  final neural = <Map<String, dynamic>>[];
  Object? ttsError;
  Object? neuralError;
  @override
  Future<Map<String, dynamic>> tts(Map<String, dynamic> body) async {
    tts_.add(body);
    if (ttsError != null) throw ttsError!;
    return {'audio_b64': base64Encode(tone(sec: 0.8)), 'mime': 'audio/wav', 'model': body['model']};
  }

  @override
  Future<Map<String, dynamic>> ttsNeural(Map<String, dynamic> body) async {
    neural.add(body);
    if (neuralError != null) throw neuralError!;
    return {'audio_b64': base64Encode(Uint8List(6000)), 'mime': 'audio/mpeg', 'voice': body['voice']};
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
    tmp = Directory.systemTemp.createTempSync('cn_fa');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
  });
  tearDownAll(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('text preparation', () {
    test('Arabic letters → Persian, tatweel out, harakat (ezafe kasra) kept', () {
      expect(normalizeFaForTts('كتاب علي'), 'کتاب علی');
      expect(normalizeFaForTts('سلامـــ'), 'سلام');
      expect(normalizeFaForTts('درِ خانه'), 'درِ خانه');
      expect(normalizeFaForTts('کتابِ من'), 'کتابِ من');
    });
    test('ZWNJ kept inside words, stray ones removed, zero-width space → ZWNJ', () {
      expect(normalizeFaForTts('می‌خواهم'), 'می‌خواهم');
      expect(normalizeFaForTts('می\u200Bخواهم'), 'می‌خواهم');
      expect(normalizeFaForTts('کتاب\u200C\u200Cها'), 'کتاب‌ها');
      expect(normalizeFaForTts('سلام\u200C دنیا'), 'سلام دنیا');
    });
    test('numbers → Persian words (Persian, Arabic-Indic and Latin digits)', () {
      expect(faNumberWords(0), 'صفر');
      expect(faNumberWords(8), 'هشت');
      expect(faNumberWords(15), 'پانزده');
      expect(faNumberWords(21), 'بیست و یک');
      expect(faNumberWords(100), 'صد');
      expect(faNumberWords(123), 'صد و بیست و سه');
      expect(faNumberWords(1000), 'هزار');
      expect(faNumberWords(1403), 'هزار و چهارصد و سه');
      expect(faNumberWords(2500000), 'دو میلیون و پانصد هزار');
      expect(faNumberWords(1000000000), 'یک میلیارد');
      expect(normalizeFaForTts('ساعت ۸ صبح'), 'ساعت هشت صبح');
      expect(normalizeFaForTts('ساعت ٨ صبح'), 'ساعت هشت صبح');
      expect(normalizeFaForTts('سال 1403'), 'سال هزار و چهارصد و سه');
      expect(normalizeFaForTts('۱٬۲۰۰ تومان'), 'هزار و دویست تومان');
      expect(normalizeFaForTts('۲٫۵ کیلو'), 'دو ممیز پنج کیلو');
      expect(normalizeFaForTts('دمای -3 درجه'), 'دمای منفی سه درجه');
    });
    test('Latin , ; ? after Persian → ، ؛ ؟ (Persian pause and question intonation), space after it', () {
      expect(normalizeFaForTts('سلام,خوبی?'), 'سلام، خوبی؟');
      expect(normalizeFaForTts('اول ; بعد'), 'اول؛ بعد');
      expect(normalizeFaForTts('آمد.رفت'), 'آمد. رفت');
    });
    test('phone numbers and codes are read digit by digit', () {
      expect(normalizeFaForTts('۰۹۱۲'), 'صفر نه یک دو');
      expect(normalizeFaForTts('کد 007'), 'کد صفر صفر هفت');
    });
    test('uncensored: crude words and Latin/Finglish pass through untouched', () {
      expect(normalizeFaForTts(crude), crude);
      expect(normalizeFaForTts('salam, chetori? Tokyo خیلی قشنگه'), 'salam, chetori? Tokyo خیلی قشنگه');
    });
    test('sentence pieces join back to exactly the text', () {
      const t = 'امروز هوا خیلی خوب است و می‌خواهیم برویم بیرون. فردا شاید باران بیاید؟ نمی‌دانم!\nخداحافظ دوست عزیزم، بعداً می‌بینمت.';
      final c = splitFaSentences(t);
      expect(c.join(), t);
      expect(c.length, greaterThan(1));
      for (final s in ['', 'سلام.', 'آره. نه. شاید.', crude]) {
        expect(splitFaSentences(s).join(), s);
      }
      expect(splitFaSentences('آره. نه. شاید.'), ['آره. نه. شاید.']); // short bits stay together
    });
  });

  group('sources', () {
    test('Piper voices: CC0 only, real sha256 (64 hex), sherpa-onnx release urls, one pack each', () {
      expect(kPiperFaVoices.map((v) => v.id), ['haaniye', 'ganji', 'amir']); // default order: Haaniye first, Amir last
      for (final v in kPiperFaVoices) {
        expect(v.sha256, matches(RegExp(r'^[0-9a-f]{64}$')));
        expect(v.url, startsWith('https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/'));
        expect(v.licenseFa, contains('CC0'));
        final pack = packById(v.packId)!;
        expect(pack.files.single.kind, PackFileKind.piperFa);
        expect(pack.files.single.sha256, v.sha256);
        expect(pack.descFa, contains('عادی')); // says: neutral only
      }
      expect(kPiperFaVoices.any((v) => v.id.contains('gyro') || v.id.contains('magnoliasis')), isFalse);
    });
    test('only the Persian part of espeak-ng-data is kept', () {
      final v = piperVoiceById('amir')!;
      expect(piperDestFor('vits-piper-fa_IR-amir-medium/fa_IR-amir-medium.onnx', v), 'amir/model.onnx');
      expect(piperDestFor('vits-piper-fa_IR-amir-medium/tokens.txt', v), 'amir/tokens.txt');
      expect(piperDestFor('vits-piper-fa_IR-amir-medium/espeak-ng-data/fa_dict', v), 'espeak-ng-data/fa_dict');
      expect(piperDestFor('vits-piper-fa_IR-amir-medium/espeak-ng-data/phondata', v), 'espeak-ng-data/phondata');
      expect(piperDestFor('vits-piper-fa_IR-amir-medium/espeak-ng-data/lang/ira/fa', v), 'espeak-ng-data/lang/ira/fa');
      expect(piperDestFor('vits-piper-fa_IR-amir-medium/espeak-ng-data/ru_dict', v), isNull);
      expect(piperDestFor('vits-piper-fa_IR-amir-medium/MODEL_CARD', v), isNull);
    });
    test('WAV from float samples has the right header and length', () {
      final w = floatToWav(Float32List.fromList([0, 0.5, -0.5, 1]), 22050);
      expect(String.fromCharCodes(w.sublist(0, 4)), 'RIFF');
      expect(w.length, 44 + 8);
      expect(ByteData.sublistView(w).getUint32(24, Endian.little), 22050);
    });
    test('emotions: only Gemini, only the ones that audibly worked; Edge/Piper neutral', () {
      expect(kFaEmotionStyle.keys.toSet(), {'happy', 'excited', 'sad', 'angry', 'whisper', 'scared', 'surprised', 'tired', 'shy'});
      for (final k in kFaEmotionStyle.keys) {
        expect(kFaEmotionFa[k], isNotNull);
      }
      final p = FaVoicePrefs.memory();
      expect(resolveFaEngine(p, piperInstalled: false), FaEngine.edge);
      expect(resolveFaEngine(p, piperInstalled: true, online: true), FaEngine.edge, reason: 'online → Edge (most accurate)');
      expect(resolveFaEngine(p, piperInstalled: true, online: false), FaEngine.piper, reason: 'offline → Piper');
      p.emotion = 'whisper';
      expect(resolveFaEngine(p, piperInstalled: true), FaEngine.gemini);
      p.emotion = 'sarcastic'; // not verified → not accepted
      expect(p.emotion, 'neutral');
      p.engine = FaEngine.edge;
      expect(resolveFaEngine(p, piperInstalled: true), FaEngine.edge);
    });
  });

  group('speaking', () {
    late _Player player;
    late _Api api;
    late VoiceService vs;
    late FaVoicePrefs fp;
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      fp = FaVoicePrefs.memory();
      FaVoicePrefs.instance = fp;
      player = _Player();
      api = _Api();
      vs = VoiceService(prefs: await VoicePrefs.load(), catalog: cat, api: api, player: player, tts: FakeTts());
      faPiperInstalledOverride = (_) async => false;
      faPiperSynthOverride = null;
      faDeviceOnline = null;
      // each test starts with an empty audio disk cache: a fallback test that made «سلام دوست من» with Piper
      // (or «سلام» with Edge) must not answer a later test's request from disk
      for (final d in ['edge', 'fa_piper', 'tts']) {
        final dir = Directory('${tmp.path}/$d');
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      }
    });
    tearDown(() {
      faDeviceOnline = null;
      faPiperInstalledOverride = null;
      faPiperSynthOverride = null;
      FaVoicePrefs.instance = null;
    });

    // [ticks] × 10 ms at most (long texts play several pieces back to back).
    Future<void> settle({int ticks = 60}) async {
      for (var i = 0; i < ticks && (vs.state.value.loading || vs.state.value.playing); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    test('no Piper → Edge (free) with the chosen voice; exact text; engine label edge', () async {
      fp.edgeVoice = 'fa-IR-FaridNeural';
      await vs.speak(SpeakRequest(crude, lang: 'fa', key: 'k1'));
      await settle();
      expect(api.neural.single['voice'], 'fa-IR-FaridNeural');
      expect(api.neural.single['text'], crude);
      expect(api.tts_, isEmpty);
      expect(faEngineLog, ['edge']);
      expect(vs.state.value.error, isNull);
      expect(player.played, isNotEmpty);
    });

    test('Piper installed → offline Piper, normalized text, never the network', () async {
      faDeviceOnline = () => false;
      faPiperInstalledOverride = (_) async => true;
      final got = <String>[];
      faPiperSynthOverride = (t, v, {double speed = 1.0}) async {
        got.add(t);
        return tone(sec: 0.6);
      };
      await vs.speak(SpeakRequest('ساعت ۸ صبح می‌رسم', lang: 'fa', key: 'k2'));
      await settle();
      expect(got, ['ساعت هشت صبح می‌رسم']);
      expect(api.neural, isEmpty);
      expect(faEngineLog, ['piper']);
    });

    test('emotion → Gemini Persian voice with its style prompt and lang fa; repeat is cached', () async {
      fp.emotion = 'whisper';
      fp.geminiVoice = 'fa-ir-csagent-1';
      await vs.speak(SpeakRequest('فردا می‌رسم.', lang: 'fa', key: 'k3'));
      await settle();
      expect(api.tts_.single, {'text': 'فردا می‌رسم.', 'voice': 'fa-ir-csagent-1', 'style': 'whispering', 'model': kFaGeminiModel, 'lang': 'fa'});
      expect(faEngineLog, ['gemini']);
      await vs.speak(SpeakRequest('فردا می‌رسم.', lang: 'fa', key: 'k3b'));
      await settle();
      expect(api.tts_.length, 1, reason: 'same text+voice+emotion is cached');
      fp.emotion = 'angry';
      await vs.speak(SpeakRequest('فردا می‌رسم.', lang: 'fa', key: 'k3c'));
      await settle();
      expect(api.tts_.length, 2, reason: 'another emotion is another cache entry');
    });

    test('failure → Persian error naming the engine, and NO other voice plays', () async {
      api.neuralError = ApiException(ApiErrorKind.upstreamUnreachable, messageFa: 'صدای آنلاین فارسی (Edge) الان جواب نمی‌دهد');
      await vs.speak(SpeakRequest('سلام دوست من', lang: 'fa', key: 'k4'));
      await settle();
      expect(vs.state.value.error, contains('Edge'));
      expect(vs.state.value.error, contains('صدای دیگری جایش پخش نشد'));
      expect(player.played, isEmpty);
      expect(api.tts_, isEmpty);
    });

    test('Gemini daily quota → Edge reads the whole text, labelled with the server\'s honest quota notice', () async {
      fp.emotion = 'happy';
      api.ttsError = ApiException(ApiErrorKind.quotaExhausted, messageFa: 'سهمیهٔ رایگان روزانهٔ صدای احساسی (Gemini) تمام شد');
      await vs.speak(SpeakRequest('سلام', lang: 'fa', key: 'k5'));
      await settle();
      expect(vs.state.value.error, isNull);
      expect(vs.state.value.notice, contains('سهمیه'));
      expect(vs.state.value.fallback, isTrue);
      expect(api.neural, hasLength(1));
      expect(faEngineLog, ['edge']);
    });

    test('Edge fails online, offline Piper installed → Piper reads it, marked «صدای آفلاین (کمتر طبیعی)»', () async {
      faPiperInstalledOverride = (_) async => true;
      faPiperSynthOverride = (t, v, {double speed = 1.0}) async => tone(sec: 0.4);
      api.neuralError = ApiException(ApiErrorKind.upstreamUnreachable, messageFa: 'Edge جواب نمی‌دهد');
      await vs.speak(SpeakRequest('سلام دوست من', lang: 'fa', key: 'k4b'));
      await settle();
      expect(faEngineLog, ['piper']);
      expect(vs.state.value.notice, contains('صدای آفلاین (کمتر طبیعی)'));
    });

    test('slow mode asks Edge for a gentle −15%, not a robotic −28%', () {
      expect(edgeRatePercent(0.72), -15);
      expect(edgeRatePercent(1.0), 0);
      expect(edgeRatePercent(1.25), 25);
      expect(edgeRatePercent(0.3), -30);
    });

    test('long text: every piece with the same engine, pieces cover the whole text', () async {
      faDeviceOnline = () => false;
      faPiperInstalledOverride = (_) async => true;
      final got = <String>[];
      faPiperSynthOverride = (t, v, {double speed = 1.0}) async {
        got.add(t);
        return tone(sec: 0.3);
      };
      // six DIFFERENT sentences: identical pieces share one audio-cache key, so a repeated sentence is made once
      // (CI runs 52057094708/52057845417 failed on List.filled: only 2 distinct pieces ever reached the engine).
      final long = [
        'امروز صبح زود از خواب بیدار شدم.',
        'بعد از صبحانه به کتابخانهٔ شهر رفتم.',
        'آنجا چند کتاب تازه دربارهٔ ژاپن دیدم.',
        'یکی از آن‌ها را برای خواندن امانت گرفتم.',
        'عصر با دوستم در پارک قدم زدیم.',
        'شب هم کمی ژاپنی تمرین کردم و خوابیدم.',
      ].join(' ');
      await vs.speak(SpeakRequest(long, lang: 'fa', key: 'k6'));
      await settle(ticks: 500);
      expect(got.length, greaterThan(1));
      expect(got.join(), normalizeFaForTts(long));
      expect(faEngineLog, ['piper']);
      expect(api.neural, isEmpty);
    });

    test('online + Piper installed → automatic choice is Edge Dilara (default), not Piper', () async {
      faDeviceOnline = () => true;
      faPiperInstalledOverride = (_) async => true;
      faPiperSynthOverride = (t, v, {double speed = 1.0}) async => fail('Piper must not speak while online in auto');
      await vs.speak(SpeakRequest('سلام دوست من', lang: 'fa', key: 'v1'));
      await settle();
      expect(faEngineLog, ['edge']);
      expect(api.neural.single['voice'], 'fa-IR-DilaraNeural');
    });

    test('offline, all Piper voices installed, nothing chosen → Haaniye (never Amir)', () async {
      faDeviceOnline = () => false;
      faPiperInstalledOverride = (_) async => true;
      final used = <String>[];
      faPiperSynthOverride = (t, v, {double speed = 1.0}) async {
        used.add(v.id);
        return tone(sec: 0.3);
      };
      await vs.speak(SpeakRequest('سلام دوست من', lang: 'fa', key: 'v2'));
      await settle();
      expect(used, ['haaniye']);
      expect(fp.piperVoice, 'haaniye');
    });

    test('offline, only Amir installed and not chosen → not used automatically (Edge reports instead)', () async {
      faDeviceOnline = () => false;
      faPiperInstalledOverride = (v) async => v.id == 'amir';
      faPiperSynthOverride = (t, v, {double speed = 1.0}) async => fail('Amir is never the automatic voice');
      await vs.speak(SpeakRequest('سلام دوست من', lang: 'fa', key: 'v3'));
      await settle();
      expect(faEngineLog, ['edge']);
    });

    test('offline, user picked Amir themselves → Amir', () async {
      faDeviceOnline = () => false;
      fp.piperVoice = 'amir';
      faPiperInstalledOverride = (_) async => true;
      final used = <String>[];
      faPiperSynthOverride = (t, v, {double speed = 1.0}) async {
        used.add(v.id);
        return tone(sec: 0.3);
      };
      await vs.speak(SpeakRequest('سلام دوست من', lang: 'fa', key: 'v4'));
      await settle();
      expect(used, ['amir']);
    });

    test('preview spec overrides the saved choice (picker)', () async {
      await vs.speak(SpeakRequest('سلام', lang: 'fa', key: 'k7', fa: const FaSpec(FaEngine.edge, voice: 'fa-IR-DilaraNeural')));
      await settle();
      expect(api.neural.single['voice'], 'fa-IR-DilaraNeural');
    });

    test('Persian text without lang fa goes to the Persian voice (never a Japanese engine); mixed text is refused', () async {
      await vs.speak(SpeakRequest('سلام', key: 'k8'));
      for (var i = 0; i < 100 && (vs.state.value.loading || vs.state.value.playing); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(api.neural.map((b) => b['voice']), everyElement(startsWith('fa-IR-')));
      api.neural.clear();
      await vs.speak(SpeakRequest('سلام こんにちは', key: 'k9'));
      expect(vs.state.value.error, isNotNull);
      expect(api.neural, isEmpty);
    });
  });
}
