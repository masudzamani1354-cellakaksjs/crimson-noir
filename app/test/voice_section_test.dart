// Voice section debug pass (EMOTION v2): every voice × emotion is selectable and plays through the app's own
// code path (VoiceService.speak → bundled clip / on-device VOICEVOX / /v1/tts / phone TTS), the picker preview,
// the repeat button, karaoke timing with effects that stretch speech, and the fallback chain.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:crimson_noir/audio/dsp/dsp.dart';
import 'package:crimson_noir/audio/dsp/effects.dart';
import 'package:crimson_noir/audio/dsp/wav.dart';
import 'package:crimson_noir/audio/engines/voicevox_ffi.dart';
import 'package:crimson_noir/audio/karaoke.dart';
import 'package:crimson_noir/audio/voice_catalog.dart';
import 'package:crimson_noir/audio/voice_prefs.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/audio/widgets/fa_speak.dart' show FaVoiceSection;
import 'package:crimson_noir/audio/widgets/voice_picker.dart';
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:crimson_noir/audio/voice_policy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakePlayer extends Fake implements AudioPlayer {
  @override
  Future<void> setVolume(double volume) async {}
  final played = <String>[];
  final rates = <double>[];
  final _pos = StreamController<Duration>.broadcast();
  final _done = StreamController<void>.broadcast();
  @override
  Stream<Duration> get onPositionChanged => _pos.stream;
  @override
  Stream<void> get onPlayerComplete => _done.stream;
  @override
  Future<void> setPlaybackRate(double playbackRate) async => rates.add(playbackRate);
  @override
  Future<void> play(Source source, {double? volume, double? balance, AudioContext? ctx, Duration? position, PlayerMode? mode}) async {
    played.add(source is AssetSource ? 'asset:${source.path}' : source is DeviceFileSource ? 'file:${source.path}' : '$source');
  }

  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
  void position(int ms) => _pos.add(Duration(milliseconds: ms));
}

class FakeTts extends Fake implements FlutterTts {
  final spoken = <String>[];
  String? lang;
  @override
  Future<dynamic> setLanguage(String language) async => lang = language;
  @override
  Future<dynamic> setSpeechRate(double rate) async => 1;
  @override
  Future<dynamic> awaitSpeakCompletion(bool awaitCompletion) async => 1;
  @override
  void setProgressHandler(ProgressHandler callback) {}
  @override
  void setCompletionHandler(VoidCallback callback) {}
  @override
  Future<dynamic> speak(String text, {bool focus = false}) async {
    spoken.add(text);
    return 1;
  }

  @override
  Future<dynamic> stop() async => 1;
}

class FakeVoiceApi implements VoiceApi {
  FakeVoiceApi(this.wav, {this.fail = false});
  final Uint8List wav;
  bool fail;
  final calls = <Map<String, dynamic>>[];
  @override
  Future<Map<String, dynamic>> tts(Map<String, dynamic> body) async {
    calls.add(body);
    if (fail) throw StateError('quota');
    return {'audio_b64': base64Encode(wav)};
  }

  @override
  Future<Map<String, dynamic>> converse(Map<String, dynamic> body) async => {};
}

Uint8List tone({double sec = 0.6, int sr = 24000}) {
  final x = Float32List((sec * sr).round());
  for (var i = 0; i < x.length; i++) {
    x[i] = 0.3 * math.sin(2 * math.pi * 220 * i / sr) * (0.6 + 0.4 * math.sin(2 * math.pi * 3 * i / sr));
  }
  return encodeWav(Pcm(x, sr));
}

const _root = '.';
late VoiceCatalog cat;
late ClipLibrary lib;
late Directory tmp;

Future<VoiceService> service({Map<String, Object> prefs = const {}, VoiceApi? api}) async {
  SharedPreferences.setMockInitialValues(prefs);
  final vs = VoiceService(prefs: await VoicePrefs.load(), catalog: cat, api: api, player: FakePlayer(), tts: FakeTts(), clips: lib);
  return vs;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    cat = VoiceCatalog.parse(File('$_root/assets/voice/voices.json').readAsStringSync());
    lib = ClipLibrary();
    await lib.load(_DiskBundle());
    tmp = Directory.systemTemp.createTempSync('cn_voice_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (call) async => tmp.path);
  });

  tearDownAll(() {
    try {
      tmp.deleteSync(recursive: true);
    } catch (_) {}
  });

  group('catalog', () {
    test('14 voices; «اغواگر» only on official adults (18), others 17; every emotion inside the listening limits', () {
      expect(cat.slots.length, 14);
      for (final s in cat.slots) {
        final adult = isOfficialAdult(s.speaker);
        expect(s.emotions.length, adult ? 18 : 17, reason: s.id);
        expect(s.emotions.containsKey('sultry'), adult, reason: s.id);
        for (final e in s.emotions.entries) {
          final p = e.value;
          expect(p.pitch.abs() <= 0.12 + 1e-9, isTrue, reason: '${s.id}.${e.key} pitch ${p.pitch}');
          expect(p.speed >= 0.85 - 1e-9 && p.speed <= 1.2 + 1e-9, isTrue, reason: '${s.id}.${e.key} speed ${p.speed}');
          expect(p.intonation >= 0.7 - 1e-9, isTrue, reason: '${s.id}.${e.key} intonation ${p.intonation}');
          expect(p.vvm.endsWith('.vvm'), isTrue);
        }
      }
      for (final e in cat.emotionsFa.keys) {
        expect(cat.previewJa[e], isNotNull, reason: 'preview sentence for $e');
      }
    });

    test('a child voice asked for «sultry» previews its neutral voice', () {
      final (ja, clip, emo) = cat.preview('f_child', 'sultry');
      expect(emo, 'neutral');
      expect(clip, 'pv.f_child.neutral');
      expect(ja, cat.previewJa['neutral']);
    });
  });

  group('every voice × emotion plays through VoiceService', () {
    test('bundled preview clip exists, decodes as Ogg/Opus, has mora timings and is chosen first', () async {
      var n = 0;
      for (final s in cat.slots) {
        for (final e in s.emotions.keys) {
          final vs = await service();
          final r = previewRequest(cat, VoiceSelection(slot: s.id, emotion: e), 'k');
          final c = lib[r.clipId!];
          if (s.id == 'idol') {
            // the idol voice is 冥鳴ひまり (1.vvm) since 2026-12-25: no bundled clips, always synthesised
            expect(c, isNull, reason: 'idol has no bundled preview clips');
            continue;
          }
          expect(c, isNotNull, reason: 'clip ${r.clipId}');
          expect(c!.slot, s.id);
          expect(c.emotion, e);
          expect(c.moras, isNotEmpty);
          final f = File('$_root/assets/${c.asset}');
          expect(f.existsSync(), isTrue, reason: f.path);
          expect(String.fromCharCodes(f.readAsBytesSync().sublist(0, 4)), 'OggS');
          await vs.speak(r);
          final p = vs.player as FakePlayer;
          expect(p.played, ['asset:${c.asset}'], reason: '${s.id}.$e');
          expect(vs.state.value.engine, 'clip');
          expect(vs.state.value.fallback, isFalse);
          expect(vs.state.value.error, isNull);
          n++;
        }
      }
      expect(n, 224); // 13 voices with bundled clips (idol excluded); sultry only on official adults
    });

    test('an effect on a preview skips the dry clip and synthesises with the effect (on-device engine)', () async {
      final vs = await service(prefs: {'voice.ondevice': true});
      String? asked;
      vs.deviceSynthOverride = (text, slot, emo, rate) async {
        asked = '${slot.id}.$emo';
        return VvResult(tone(), [('こ', 50, 200), ('れ', 200, 350)]);
      };
      await vs.speak(previewRequest(cat, const VoiceSelection(slot: 'm_elder', emotion: 'happy', effect: 'giant'), 'k'));
      expect(asked, 'm_elder.happy');
      expect(vs.state.value.engine, 'voicevox');
      // giant stretches speech by 1.12: the karaoke timings follow it
      expect(vs.state.value.moras.first.$2, (50 * 1.12).round());
      expect(vs.state.value.moras.last.$3, (350 * 1.12).round());
    });
  });

  group('fallback chain: bundled clip → on-device VOICEVOX → /v1/tts → phone TTS', () {
    const req = 'これは日本語の練習です。';
    test('on-device VOICEVOX when the switch is on', () async {
      final vs = await service(prefs: {'voice.ondevice': true});
      vs.deviceSynthOverride = (t, s, e, r) async => VvResult(tone(), const [('こ', 0, 100)]);
      await vs.speak(SpeakRequest(req, voice: const VoiceSelection(slot: 'f_young')));
      expect(vs.state.value.engine, 'voicevox');
      expect((vs.player as FakePlayer).played.single, startsWith('file:'));
    });

    test('device failure → Gemini /v1/tts (lite in auto mode)', () async {
      final api = FakeVoiceApi(tone());
      final vs = await service(prefs: {'voice.ondevice': true}, api: api);
      vs.deviceSynthOverride = (t, s, e, r) async => throw StateError('no model');
      await vs.speak(SpeakRequest(req, voice: const VoiceSelection(slot: 'f_young')));
      expect(vs.state.value.engine, 'gemini');
      expect(api.calls.single['model'], 'gemini-3.8-flash-lite-tts');
      expect(api.calls.single['voice'], cat.slot('f_young').geminiVoice);
    });

    test('Gemini failure → the bundled clip of the same content in another voice, marked as fallback', () async {
      final api = FakeVoiceApi(tone(), fail: true);
      final vs = await service(prefs: {'voice.ondevice': true}, api: api);
      vs.deviceSynthOverride = (t, s, e, r) async => throw StateError('no model');
      // the preview clip exists only for f_child neutral; the user asked for m_teen with an effect
      await vs.speak(SpeakRequest(req, clipId: 'pv.f_child.neutral', voice: const VoiceSelection(slot: 'm_teen', effect: 'robot')));
      expect(vs.state.value.engine, 'clip');
      expect(vs.state.value.fallback, isTrue);
    });

    test('nothing else available → phone TTS (fallback badge); switched off → a clear error', () async {
      // an earlier test cached a Gemini clip of the same text on disk: start without it
      final cache = Directory('${tmp.path}/tts');
      if (cache.existsSync()) cache.deleteSync(recursive: true);
      final vs = await service(api: FakeVoiceApi(tone(), fail: true));
      await vs.speak(SpeakRequest(req, voice: const VoiceSelection(slot: 'f_young')));
      expect(vs.state.value.engine, 'phone');
      expect(vs.state.value.fallback, isTrue);
      final off = await service(prefs: {'voice.fallback': false}, api: FakeVoiceApi(tone(), fail: true));
      await off.speak(SpeakRequest(req, voice: const VoiceSelection(slot: 'f_young')));
      expect(off.state.value.error, isNotNull);
    });

    test('Persian is never spoken', () async {
      final vs = await service();
      await vs.speak(SpeakRequest('سلام دنیا'));
      expect(vs.state.value.error, isNotNull);
      expect((vs.player as FakePlayer).played, isEmpty);
    });
  });

  group('repeat, slow, karaoke', () {
    test('repeat replays the last item; slow mode plays clips at 0.72×', () async {
      final vs = await service(prefs: {'voice.slow': true});
      final r = previewRequest(cat, const VoiceSelection(slot: 'm_elder', emotion: 'tired'), 'k');
      await vs.speak(r);
      await vs.repeat();
      final p = vs.player as FakePlayer;
      expect(p.played.length, 2);
      expect(p.played[0], p.played[1]);
      expect(p.rates, everyElement(0.72));
    });

    test('karaoke: the highlighted word follows the clip position through the whole sentence', () async {
      final vs = await service();
      await vs.speak(previewRequest(cat, const VoiceSelection(slot: 'f_teen', emotion: 'happy'), 'k'));
      final pb = vs.state.value;
      final toks = [const KToken('やった', 'yatta', 'やった'), const KToken('、', ',', ''), const KToken('テスト', 'tesuto', 'てすと'), const KToken('に', 'ni', 'に'), const KToken('合格', 'goukaku', 'ごうかく'), const KToken('した', 'shita', 'した'), const KToken('よ', 'yo', 'よ'), const KToken('！', '!', '')];
      final spans = tokenSpans(toks, pb.moras);
      final seen = <int>[];
      for (var t = 0; t <= pb.durMs; t += 20) {
        final i = activeToken(spans, t);
        if (i >= 0 && (seen.isEmpty || seen.last != i)) seen.add(i);
      }
      expect(seen, [0, 2, 3, 4, 5, 6]);
    });

    test('effect time scales: giant / tiny / glitch match the DSP length change', () {
      const sr = 24000;
      final x = decodeWav(tone(sec: 2.0)).samples;
      expect(timeStretch(x, sr, 1.12).length / x.length, closeTo(1.12, 0.01));
      final g = stutter(x, sr, sliceMs: 50, every: 9, repeats: 2);
      expect(g.length / x.length, closeTo(effectById('glitch')!.timeScale, 0.06));
      expect(effectTimeScale(['emotion:aged', 'giant']), closeTo(1.12, 1e-9));
      expect(effectTimeScale(['tiny']), closeTo(0.92, 1e-9));
      expect(effectTimeScale(['robot']), 1.0);
    });
  });

  testWidgets('voice picker: only the speaker\'s real styles are listed; each selectable; tapping the selected one goes back to normal', (tester) async {
    // a tall surface builds every row of the lazy list (a .first finder cannot be scrolled to before it is built)
    tester.view.physicalSize = const Size(1080, 24000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final vs = await tester.runAsync(() => service(prefs: {'voice.sel': jsonEncode(const VoiceSelection(slot: 'm_teen').toJson())}));
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: VoicePicker(service: vs!, embedded: true))));
    await tester.pumpAndSettle();
    final slot = cat.slot('m_teen');
    final real = realStyleEmotions(slot);
    expect(real.length, greaterThan(3));
    for (final e in slot.emotions.keys.where((e) => !real.contains(e))) {
      // the Persian voices' own section (FaVoiceSection, below on this side) has its own labels; count only the Japanese picker
      final all = find.text(cat.emotionsFa[e]!).evaluate().length;
      final inFa = find.descendant(of: find.byType(FaVoiceSection), matching: find.text(cat.emotionsFa[e]!)).evaluate().length;
      expect(all - inFa, 0, reason: 'no imitated style «$e»');
    }
    for (final e in real) {
      final label = find.text(cat.emotionsFa[e]!).first;
      await tester.ensureVisible(label);
      await tester.pumpAndSettle();
      await tester.tap(label);
      await tester.pumpAndSettle();
      expect(vs.prefs.selection.emotion, e);
      expect(vs.prefs.selection.slot, 'm_teen');
      if (e == 'neutral') continue;
      await tester.tap(label); // tap the selected style again → normal
      await tester.pumpAndSettle();
      expect(vs.prefs.selection.emotion, 'neutral');
    }
  });
}

/// Reads the app's assets straight from disk (the test runs in app/).
class _DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    final b = File('$_root/$key').readAsBytesSync();
    return ByteData.sublistView(b);
  }
}
