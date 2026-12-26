// «ترکیب دو حالت» (same-speaker style blend, WORLD morph): which styles may be blended, the clear tags on
// cheerful / whisper styles, the real native morph (when the host library is built: native/world/build.sh host
// <dir>, then CN_WORLD_LIB=<dir>/libcn_world.so), the synthesis path and the picker slider (only with the library).
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crimson_noir/audio/engines/voicevox_ffi.dart';
import 'package:crimson_noir/audio/engines/world_morph.dart';
import 'package:crimson_noir/audio/voice_catalog.dart';
import 'package:crimson_noir/audio/voice_models.dart';
import 'package:crimson_noir/audio/voice_prefs.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/audio/widgets/voice_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'voice_section_test.dart' show FakePlayer, FakeTts, tone;

class _DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(File(key).readAsBytesSync());
}

String? _hostLib() {
  for (final p in [Platform.environment['CN_WORLD_LIB'], '../native/world/out-host/libcn_world.so', '/tmp/world-host/libcn_world.so']) {
    if (p != null && File(p).existsSync()) {
      try {
        WorldMorph.open(p);
        return p;
      } catch (_) {}
    }
  }
  return null;
}

/// A voiced test signal: a harmonic tone at [f0] whose spectral tilt is set by [bright].
Float32List _voice(double f0, double bright, {int sr = 24000, double sec = 0.5}) {
  final x = Float32List((sr * sec).round());
  for (var i = 0; i < x.length; i++) {
    var v = 0.0;
    for (var h = 1; h <= 20; h++) {
      v += math.pow(bright, h - 1) * math.sin(2 * math.pi * f0 * h * i / sr) / 4;
    }
    x[i] = v;
  }
  return x;
}

double _rms(Float32List x) => math.sqrt(x.fold<double>(0, (a, b) => a + b * b) / x.length);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final cat = VoiceCatalog.parse(File('assets/voice/voices.json').readAsStringSync());

  group('which styles blend', () {
    test('same speaker, two different styles; never Voidoll, never a seductive or childlike style', () {
      expect(canMixStyles('四国めたん', 'ノーマル', 'あまあま'), isTrue);
      expect(canMixStyles('青山龍星', 'ノーマル', '囁き'), isTrue);
      expect(canMixStyles('四国めたん', 'ノーマル', 'ノーマル'), isFalse);
      expect(canMixStyles('Voidoll', 'ノーマル', 'ノーマル2'), isFalse);
      expect(canMixStyles('九州そら', 'ノーマル', 'セクシー'), isFalse);
      expect(canMixStyles('櫻歌ミコ', 'ノーマル', 'ロリ'), isFalse);
    });

    test('cheerful / playful and whisper styles are tagged', () {
      expect(styleTagFa('あまあま'), '😊 شاد/بازیگوش');
      expect(styleTagFa('喜び'), '😊 شاد/بازیگوش');
      expect(styleTagFa('ささやき'), '🤫 نجوایی');
      expect(styleTagFa('ヒソヒソ'), '🤫 نجوایی');
      expect(styleTagFa('ノーマル'), isNull);
    });
  });

  group('native WORLD morph (host build)', () {
    final lib = _hostLib();
    test('rate 0 keeps the base, rate 1 takes the second timbre on the base pitch, same length, finite', () {
      final w = WorldMorph.open(lib!);
      expect(w.version, 1);
      final a = _voice(200, 0.5), b = _voice(260, 0.9);
      for (final r in [0.0, 0.5, 1.0]) {
        final o = w.morph(a, b, 24000, r);
        expect(o.length, a.length);
        expect(o.every((x) => x.isFinite), isTrue);
        expect(_rms(o), greaterThan(0.01), reason: 'rate $r');
      }
      // the brighter target adds high harmonics: the morph's high-frequency energy grows with the rate
      double hf(Float32List x) {
        var s = 0.0;
        for (var i = 1; i < x.length; i++) {
          final d = x[i] - x[i - 1];
          s += d * d;
        }
        return s / x.length;
      }

      final h0 = hf(w.morph(a, b, 24000, 0)), h5 = hf(w.morph(a, b, 24000, 0.5)), h1 = hf(w.morph(a, b, 24000, 1));
      expect(h0 < h5 && h5 < h1, isTrue, reason: 'hf energy $h0 < $h5 < $h1');
    }, skip: lib == null ? 'libcn_world.so not built on this host (native/world/build.sh host)' : false);
  });

  group('synthesis and picker', () {
    late ClipLibrary clips;
    setUpAll(() async {
      clips = ClipLibrary();
      await clips.load(_DiskBundle());
    });
    tearDown(() => VoiceService.instance = null);

    const metan = PackVoice(vvm: '0.vvm', style: 2, speaker: '四国めたん', styleName: 'ノーマル');
    const metanSweet = PackVoice(vvm: '0.vvm', style: 0, speaker: '四国めたん', styleName: 'あまあま');

    Future<VoiceService> service(Map<String, Object> prefs, {required bool world}) async {
      SharedPreferences.setMockInitialValues({'voice.ondevice': true, ...prefs});
      final vs = VoiceService(prefs: await VoicePrefs.load(), catalog: cat, player: FakePlayer(), tts: FakeTts(), clips: clips);
      vs.worldShippedOverride = () async => world;
      return vs;
    }

    test('the app-wide voice with a blend speaks through the blend (only when the library is in the build)', () async {
      for (final world in [true, false]) {
        final vs = await service({}, world: world);
        await vs.prefs.setPackVoice(metan);
        await vs.prefs.setPackMix(const PackMix(metanSweet, 0.4));
        final mixed = <String>[], plain = <String>[];
        vs.mixSynthOverride = (text, v, m, emo, rate) async {
          mixed.add('${v.id}+${m.voice.id}@${m.rate}');
          return VvResult(tone(), [('こ', 0, 100)]);
        };
        vs.packSynthOverride = (text, v, emo, rate) async {
          plain.add(v.id);
          return VvResult(tone(), [('こ', 0, 100)]);
        };
        await vs.speak(SpeakRequest('こんにちは', key: 'k$world'));
        expect(mixed, world ? ['0.vvm#2+0.vvm#0@0.4'] : isEmpty);
        expect(plain, world ? isEmpty : ['0.vvm#2']);
        await vs.stop();
      }
    });

    test('a blend with another speaker, the same style or a seductive style is ignored', () async {
      final vs = await service({}, world: true);
      await vs.prefs.setPackVoice(metan);
      await vs.prefs.setPackMix(const PackMix(PackVoice(vvm: '15.vvm', style: 86, speaker: '青山龍星', styleName: '囁き'), 0.5));
      expect(vs.prefs.packMix, isNull);
      await vs.prefs.setPackMix(const PackMix(PackVoice(vvm: '0.vvm', style: 4, speaker: '四国めたん', styleName: 'セクシー'), 0.5));
      expect(await vs.activeMix(metan), isNull);
    });

    Future<VoiceService> pump(WidgetTester tester, {required bool world}) async {
      tester.view.physicalSize = const Size(1080, 24000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final installed = (await tester.runAsync(() => VoiceModels.voices({'0.vvm', '15.vvm'}, bundle: _DiskBundle())))!;
      final vs = (await tester.runAsync(() => service({}, world: world)))!;
      await tester.runAsync(() => vs.prefs.setPackVoice(metan));
      VoiceService.instance = vs;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: VoicePicker(service: vs, embedded: true, installedLoader: () async => installed))));
      await tester.pumpAndSettle();
      return vs;
    }

    testWidgets('picker: the blend slider appears only with the library; it blends two styles of the chosen speaker', (tester) async {
      final vs = await pump(tester, world: true);
      expect(find.byKey(const Key('style-mix')), findsOneWidget);
      // 四国めたん's other styles; never セクシー (not an official adult)
      expect(find.byKey(const Key('mix-0.vvm#0')), findsOneWidget);
      expect(find.byKey(const Key('mix-0.vvm#4')), findsNothing);
      expect(find.byKey(const Key('mix-0.vvm#2')), findsNothing, reason: 'the base style itself');
      expect(find.text('😊 شاد/بازیگوش'), findsWidgets);
      expect(find.text('🤫 نجوایی'), findsWidgets);
      expect(find.byKey(const Key('mix-slider')), findsNothing);
      await tester.tap(find.byKey(const Key('mix-0.vvm#0')));
      await tester.pumpAndSettle();
      expect(vs.prefs.packMix?.voice.id, '0.vvm#0');
      expect(vs.prefs.packMix?.rate, 0.5);
      expect(find.byKey(const Key('mix-slider')), findsOneWidget);
      await tester.drag(find.byKey(const Key('mix-slider')), const Offset(200, 0));
      await tester.pumpAndSettle();
      expect(vs.prefs.packMix!.rate, isNot(0.5));
      await tester.tap(find.byKey(const Key('mix-off')));
      await tester.pumpAndSettle();
      expect(vs.prefs.packMix, isNull);
    });

    testWidgets('picker: no library in the build → no blend UI at all', (tester) async {
      await pump(tester, world: false);
      expect(find.byKey(const Key('style-mix')), findsNothing);
      expect(find.byKey(const Key('mix-slider')), findsNothing);
    });
  });
}
