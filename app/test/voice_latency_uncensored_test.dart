// Audio start latency (caches, warm engine, cold-start clip, online timeout, no double play), the uncensored
// rule (every engine receives the exact text, crude words included) and the downloaded-voice storage rule
// (<app support>/voicevox/… is never touched by cache code). Fake engines answer instantly, so the printed
// time-to-first-sound is the app's own overhead.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crimson_noir/audio/audio_cache.dart';
import 'package:crimson_noir/audio/engines/voicevox_device.dart';
import 'package:crimson_noir/audio/engines/voicevox_ffi.dart';
import 'package:crimson_noir/audio/voice_catalog.dart';
import 'package:crimson_noir/audio/voice_models.dart';
import 'package:crimson_noir/audio/voice_prefs.dart';
import 'package:crimson_noir/audio/voice_descriptions.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/audio/widgets/voice_picker.dart';
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'voice_section_test.dart' show FakePlayer, FakeTts, FakeVoiceApi, tone;

class _DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(File(key).readAsBytesSync());
}

class _NeuralApi extends FakeVoiceApi implements NeuralVoiceApi {
  _NeuralApi(super.wav, {this.neuralFail = false, this.bytes = 30000});
  bool neuralFail;
  final int bytes;
  final neural = <Map<String, dynamic>>[];
  @override
  Future<Map<String, dynamic>> ttsNeural(Map<String, dynamic> body) async {
    neural.add(body);
    if (neuralFail) throw StateError('edge down');
    return {'audio_b64': base64Encode(Uint8List(bytes)), 'mime': 'audio/mpeg'};
  }
}

class _SlowApi extends FakeVoiceApi {
  _SlowApi(super.wav, this.delay);
  final Duration delay;
  @override
  Future<Map<String, dynamic>> tts(Map<String, dynamic> body) async {
    await Future<void>.delayed(delay);
    return super.tts(body);
  }
}

/// Crude sample (vulgar + sexual words): must reach every engine character for character.
const crude = 'このクソ野郎、ちんこもまんこも言うぞ。セックスしようぜ、ぶっ殺すぞ！';
const metan = PackVoice(vvm: '0.vvm', style: 2, speaker: '四国めたん', styleName: 'ノーマル');
const packPref = '{"vvm":"0.vvm","style":2,"speaker":"四国めたん","style_name":"ノーマル"}';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tmp;
  late VoiceCatalog cat;
  late ClipLibrary clips;
  setUpAll(() async {
    cat = VoiceCatalog.parse(File('assets/voice/voices.json').readAsStringSync());
    clips = ClipLibrary();
    await clips.load(_DiskBundle());
    tmp = Directory.systemTemp.createTempSync('cn_lat');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
  });
  tearDownAll(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  Future<VoiceService> svc({Map<String, Object> prefs = const {}, FakeVoiceApi? api, FakeTts? tts}) async {
    SharedPreferences.setMockInitialValues(prefs);
    return VoiceService(prefs: await VoicePrefs.load(), catalog: cat, api: api, player: FakePlayer(), tts: tts ?? FakeTts(), clips: clips);
  }

  group('latency', () {
    test('repeated phrase: the second play comes from the memory cache (no synthesis, no effects pass)', () async {
      final vs = await svc(prefs: {'voice.ondevice': true, 'voice.pack': packPref});
      vs.engineWarmOverride = (_) => true;
      var synths = 0;
      vs.packSynthOverride = (text, v, emo, rate) async {
        synths++;
        return VvResult(tone(sec: 1.2), [('こ', 0, 300)]);
      };
      final ms = <String, List<int>>{};
      for (final emo in ['neutral', 'whisper']) {
        for (var i = 0; i < 3; i++) {
          await vs.speak(SpeakRequest('こんにちは', key: 'k$emo$i', voice: VoiceSelection(slot: 'narrator', emotion: emo)));
          (ms[emo] ??= []).add(vs.lastTtfsMs!);
        }
      }
      // ignore: avoid_print
      print('TTFS after (ms, fake instant engine): $ms, synths=$synths');
      expect(synths, 2); // once per voice/emotion, then cached
      expect(vs.memCache.length, 2);
    });

    test('cold engine: a kana with a bundled clip plays the clip at once (marked fallback); the chosen voice is prepared', () async {
      final vs = await svc(prefs: {'voice.ondevice': true, 'voice.pack': packPref});
      vs.engineWarmOverride = (_) => false;
      final made = <String>[];
      vs.packSynthOverride = (text, v, emo, rate) async {
        made.add(text);
        return VvResult(tone(sec: 0.4), const []);
      };
      await vs.speak(SpeakRequest('あ', clipId: 'kana.あ'));
      expect((vs.player as FakePlayer).played.single, startsWith('asset:audio/'));
      expect(vs.state.value.engine, 'clip');
      expect(vs.state.value.fallback, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(made, ['あ']); // prefetched in the chosen voice for the next tap
      // warm now: the next tap plays the chosen voice from the cache
      vs.engineWarmOverride = (_) => true;
      await vs.speak(SpeakRequest('あ', clipId: 'kana.あ', key: 'again'));
      expect(vs.state.value.engine, 'voicevox');
      expect(made.length, 1);
    });

    test('never plays twice: a second tap while the same item loads is ignored', () async {
      final vs = await svc(prefs: {'voice.ondevice': true, 'voice.pack': packPref});
      vs.engineWarmOverride = (_) => true;
      final gate = Completer<void>();
      var synths = 0;
      vs.packSynthOverride = (text, v, emo, rate) async {
        synths++;
        await gate.future;
        return VvResult(tone(sec: 0.3), const []);
      };
      final a = vs.speak(SpeakRequest('ねこ', key: 'cat'));
      await Future<void>.delayed(Duration.zero);
      expect(vs.state.value.loading, isTrue);
      await vs.speak(SpeakRequest('ねこ', key: 'cat'));
      gate.complete();
      await a;
      expect(synths, 1);
      expect((vs.player as FakePlayer).played.length, 1);
    });

    test('prefetch fills the cache in the chosen voice and skips what is cached', () async {
      final vs = await svc(prefs: {'voice.ondevice': true, 'voice.pack': packPref});
      var synths = 0;
      vs.packSynthOverride = (text, v, emo, rate) async {
        synths++;
        return VvResult(tone(sec: 0.2), const []);
      };
      expect(await vs.prefetch(['か', 'き', 'く']), 3);
      expect(await vs.prefetch(['か', 'き', 'く', 'け']), 1);
      expect(synths, 4);
    });

    test('online voice: timeout → falls back fast to the phone voice', () async {
      final tts = FakeTts();
      final vs = await svc(prefs: {'voice.ondevice': false}, api: _SlowApi(tone(), const Duration(seconds: 5)), tts: tts);
      vs.onlineTimeout = const Duration(milliseconds: 80);
      final sw = Stopwatch()..start();
      await vs.speak(SpeakRequest('おはようございます'));
      expect(sw.elapsedMilliseconds, lessThan(1500));
      expect(tts.spoken, ['おはようございます']);
      expect(vs.state.value.engine, 'phone');
    });
  });

  group('uncensored: every engine gets the exact text', () {
    test('downloaded on-device voice', () async {
      final vs = await svc(prefs: {'voice.ondevice': true, 'voice.pack': packPref});
      vs.engineWarmOverride = (_) => true;
      String? got;
      vs.packSynthOverride = (text, v, emo, rate) async {
        got = text;
        return VvResult(tone(sec: 3), const []);
      };
      await vs.speak(SpeakRequest(crude));
      expect(got, crude);
    });

    test('catalog voice on the on-device engine', () async {
      final vs = await svc(prefs: {'voice.ondevice': true});
      String? got;
      vs.deviceSynthOverride = (text, slot, emo, rate) async {
        got = text;
        return VvResult(tone(sec: 3), const []);
      };
      await vs.speak(SpeakRequest(crude));
      expect(got, crude);
    });

    test('online voice (backend /v1/tts) and the phone voice', () async {
      final api = FakeVoiceApi(tone(sec: 3));
      final vs = await svc(prefs: {'voice.ondevice': false}, api: api);
      await vs.speak(SpeakRequest(crude, key: 'online'));
      expect(api.calls.single['text'], crude);
      final tts = FakeTts();
      final vs2 = await svc(prefs: {'voice.ondevice': false, 'voice.engine.narrator': 4}, tts: tts);
      await vs2.speak(SpeakRequest(crude, voice: const VoiceSelection(slot: 'narrator', emotion: 'neutral')));
      expect(tts.spoken, [crude]);
    });

    test('an online voice that silently drops words → the phone voice speaks the full text', () async {
      final tts = FakeTts();
      final api = FakeVoiceApi(tone(sec: 0.3)); // far too short for 30+ characters
      final cached = Directory(p.join(tmp.path, 'tts'));
      if (cached.existsSync()) cached.deleteSync(recursive: true);
      final vs = await svc(prefs: {'voice.ondevice': false}, api: api, tts: tts);
      await vs.speak(SpeakRequest(crude, key: 'dropped'));
      expect(api.calls, isNotEmpty);
      expect(tts.spoken, [crude]);
      expect(vs.state.value.fallback, isTrue);
      expect(looksTruncated(crude, 3000), isFalse);
      expect(looksTruncated(crude, 300), isTrue);
    });
  });

  group('«صداهای طبیعی‌تر» (Edge, online, unofficial)', () {
    test('the chosen neural voice plays the exact text (mp3), cached for the next tap', () async {
      final api = _NeuralApi(tone());
      final vs = await svc(prefs: {'voice.neural': 'ja-JP-NanamiNeural'}, api: api);
      await vs.speak(SpeakRequest(crude));
      expect(api.neural.single['text'], crude);
      expect(api.neural.single['voice'], 'ja-JP-NanamiNeural');
      expect(vs.state.value.engine, 'edge');
      expect((vs.player as FakePlayer).played.last, endsWith('.mp3'));
      await vs.speak(SpeakRequest(crude, key: 'again'));
      expect(api.neural.length, 1);
    });

    test('Edge failing → the normal chain speaks the same full text (phone voice here)', () async {
      final tts = FakeTts();
      final api = _NeuralApi(tone(sec: 3), neuralFail: true);
      final vs = await svc(prefs: {'voice.neural': 'ja-JP-KeitaNeural', 'voice.ondevice': false}, api: api, tts: tts);
      await vs.speak(SpeakRequest('もう一回言ってください', key: 'fb'));
      expect(api.neural, isNotEmpty);
      expect(vs.state.value.engine, isNot('edge'));
      expect(api.calls.single['text'], 'もう一回言ってください'); // the next engine got the same full text
    });

    test('Edge answering with far too little audio is treated as dropped words', () async {
      final tts = FakeTts();
      final api = _NeuralApi(tone(sec: 3), bytes: 600); // 0.1 s of mp3 for 30+ characters
      final cached = Directory(p.join(tmp.path, 'edge'));
      if (cached.existsSync()) cached.deleteSync(recursive: true);
      final vs = await svc(prefs: {'voice.neural': 'ja-JP-NanamiNeural', 'voice.ondevice': false}, api: api, tts: tts);
      await vs.speak(SpeakRequest(crude, key: 'short'));
      expect(vs.state.value.engine, isNot('edge'));
    });

    testWidgets('picker: «صداهای طبیعی‌تر» lists Nanami and Keita with Persian descriptions, an honest label and a preview button', (t) async {
      t.view.physicalSize = const Size(1080, 24000);
      t.view.devicePixelRatio = 1.0;
      addTearDown(t.view.reset);
      VoiceDescriptions.debugUse(VoiceDescriptions.parse(File(VoiceDescriptions.asset).readAsStringSync()));
      addTearDown(() => VoiceDescriptions.debugUse(null));
      final api = _NeuralApi(tone());
      final vs = (await t.runAsync(() => svc(api: api)))!;
      VoiceService.instance = vs;
      addTearDown(() => VoiceService.instance = null);
      await t.pumpWidget(MaterialApp(home: Scaffold(body: VoicePicker(service: vs, embedded: true, installedLoader: () async => const []))));
      await t.pumpAndSettle();
      expect(find.text('صداهای طبیعی‌تر'), findsOneWidget);
      expect(find.textContaining('غیررسمی'), findsOneWidget);
      expect(find.text('نانامی · زن · صمیمی و مثبت'), findsOneWidget);
      expect(find.text('کِیتا · مرد · صمیمی و مثبت'), findsOneWidget);
      expect(find.byKey(const Key('neural-preview-ja-JP-NanamiNeural')), findsOneWidget);
      await t.tap(find.text('Keita'));
      await t.pumpAndSettle();
      expect(vs.prefs.neuralVoice, 'ja-JP-KeitaNeural');
      expect(VoiceMenuButton.currentName(vs), 'کِیتا');
    });

    test('choosing a neural voice clears the downloaded voice and vice versa', () async {
      final vs = await svc(prefs: {'voice.pack': packPref});
      await vs.prefs.setNeuralVoice('ja-JP-NanamiNeural');
      expect(vs.prefs.packVoice, isNull);
      await vs.prefs.setPackVoice(metan);
      expect(vs.prefs.neuralVoice, isNull);
    });
  });

  group('downloaded voices survive updates', () {
    test('models and the Open JTalk dictionary stay at <app support>/voicevox/{models,dict}', () async {
      final dir = await VoicevoxDevice.instance.modelsDir();
      expect(dir, p.join(tmp.path, 'voicevox', 'models'));
      expect(isProtectedVoicePath(p.join(dir, '0.vvm')), isTrue);
      expect(isProtectedVoicePath(p.join(tmp.path, 'voicevox', 'dict', 'sys.dic')), isTrue);
    });

    test('cache pruning deletes only its own <sha1> files, never a voice model', () async {
      final models = Directory(p.join(tmp.path, 'voicevox', 'models'))..createSync(recursive: true);
      final vvm = File(p.join(models.path, '0.vvm'))..writeAsBytesSync(Uint8List(1000));
      final cacheDir = Directory(p.join(tmp.path, 'vv'))..createSync(recursive: true);
      final keep = File(p.join(cacheDir.path, 'notes.txt'))..writeAsStringSync('x');
      final c = DiskAudioCache(cacheDir, maxFiles: 2, maxBytes: 1 << 30);
      for (var i = 0; i < 6; i++) {
        await c.write(audioKey(['t$i']), CachedAudio(tone(sec: 0.05), const []));
      }
      c.prune();
      final left = cacheDir.listSync().whereType<File>().map((f) => p.basename(f.path)).toList();
      expect(left.where((n) => n.endsWith('.wav') || n.endsWith('.json')).length, lessThanOrEqualTo(2));
      expect(keep.existsSync(), isTrue);
      expect(vvm.existsSync(), isTrue);
      // a cache pointed at the voice folder by mistake never deletes there
      File(p.join(models.path, '${audioKey(['x'])}.wav')).writeAsBytesSync(Uint8List(10));
      DiskAudioCache(models, maxFiles: 0, maxBytes: 0).prune();
      expect(models.listSync().length, 2);
    });
  });
}
