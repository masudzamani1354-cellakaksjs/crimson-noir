// The ONE app-wide voice picker (feedback 2026-12-25, item 7): downloaded VOICEVOX models are listed speaker × style
// (recommended natural voices first), each previewable; choosing one is app-wide; going back to a catalog voice
// clears it; with nothing downloaded a download hint is shown; the app-bar speaker icon opens the frosted sheet; the
// conversation and «جمله‌ی خودم» screens use that icon and no longer carry their own voice controls.
import 'dart:io';

import 'package:crimson_noir/audio/engines/voicevox_ffi.dart';
import 'package:crimson_noir/audio/voice_catalog.dart';
import 'package:crimson_noir/audio/voice_models.dart';
import 'package:crimson_noir/audio/voice_prefs.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/audio/widgets/speak.dart';
import 'package:crimson_noir/audio/widgets/voice_picker.dart';
import 'package:crimson_noir/features/voice/conversation_screen.dart';
import 'package:crimson_noir/features/voice/custom_practice_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'voice_section_test.dart' show FakePlayer, FakeTts, tone;

class _DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(File(key).readAsBytesSync());
}

late VoiceCatalog cat;
late ClipLibrary clips;

Future<VoiceService> _service({Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues(prefs);
  return VoiceService(prefs: await VoicePrefs.load(), catalog: cat, player: FakePlayer(), tts: FakeTts(), clips: clips);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    cat = VoiceCatalog.parse(File('assets/voice/voices.json').readAsStringSync());
    clips = ClipLibrary();
    await clips.load(_DiskBundle());
  });

  tearDown(() => VoiceService.instance = null);

  group('VoiceModels', () {
    test('the offline pack (0.vvm + 15.vvm) gives 6 speakers × 18 styles (no セクシー: not official adults), unique, recommended first', () async {
      final v = await VoiceModels.voices({'15.vvm', '0.vvm'}, bundle: _DiskBundle());
      expect(v.length, 18);
      expect(v.map((x) => x.id).toSet().length, 18);
      expect(v.where((x) => x.styleName == 'セクシー'), isEmpty);
      expect(v.map((x) => x.speaker).toSet(), {'四国めたん', 'ずんだもん', '春日部つむぎ', '雨晴はう', '青山龍星', '小夜/SAYO'});
      expect(v.take(2).map((x) => x.id).toList(), ['0.vvm#2', '15.vvm#13']);
    });

    test('Persian style names; PackVoice survives a JSON round trip', () {
      const p = PackVoice(vvm: '15.vvm', style: 86, speaker: '青山龍星', styleName: '囁き');
      expect(p.styleFa, 'نجوا');
      expect(PackVoice.fromJson(p.toJson()), p);
      expect(PackVoice.fromJson({'vvm': 3}), isNull);
    });
  });

  group('VoicePicker', () {
    Future<VoiceService> pump(WidgetTester tester, List<PackVoice> installed) async {
      tester.view.physicalSize = const Size(1080, 24000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final vs = (await tester.runAsync(_service))!;
      VoiceService.instance = vs;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(body: VoicePicker(service: vs, embedded: true, installedLoader: () async => installed)),
      ));
      await tester.pumpAndSettle();
      return vs;
    }

    testWidgets('downloaded voices: chip selects app-wide, preview synthesises that voice, catalog voice clears it', (tester) async {
      final installed = (await tester.runAsync(() => VoiceModels.voices({'0.vvm', '15.vvm'}, bundle: _DiskBundle())))!;
      final vs = await pump(tester, installed);
      expect(find.textContaining('صداهای دانلودشده روی گوشی'), findsOneWidget);
      expect(find.text('پیشنهادی: طبیعی و تمیز'), findsOneWidget);
      for (final v in installed) {
        expect(find.byKey(Key('pack-${v.id}')), findsWidgets, reason: v.id);
      }

      // choose 青山龍星 · 囁き
      final chip = find.byKey(const Key('pack-15.vvm#86'));
      await tester.tap(find.descendant(of: chip, matching: find.text('نجوا')));
      await tester.pumpAndSettle();
      expect(vs.prefs.packVoice?.id, '15.vvm#86');
      expect(find.textContaining('青山龍星 · نجوا'), findsOneWidget); // the summary line

      // preview of a chip synthesises exactly that voice on the device
      PackVoice? asked;
      vs.packSynthOverride = (text, v, emo, rate) async {
        asked = v;
        return VvResult(tone(), [('こ', 0, 100)]);
      };
      final other = find.byKey(const Key('pack-0.vvm#8'));
      await tester.tap(find.descendant(of: other, matching: find.byType(SpeakButton)));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await tester.pump();
      expect(asked?.id, '0.vvm#8');
      expect(vs.prefs.packVoice?.id, '15.vvm#86', reason: 'a preview does not change the choice');
      await tester.runAsync(vs.stop);
      await tester.pump(const Duration(seconds: 1));

      // back to the ready-made voices
      await tester.tap(find.text('برگشت به صدای آماده'));
      await tester.pumpAndSettle();
      expect(vs.prefs.packVoice, isNull);

      // choosing a catalog voice also clears a downloaded choice
      await tester.tap(find.descendant(of: find.byKey(const Key('pack-0.vvm#2')), matching: find.byType(InkWell)).first);
      await tester.pumpAndSettle();
      expect(vs.prefs.packVoice?.id, '0.vvm#2');
      final special = cat.slots.firstWhere((s) => s.age == 'special');
      await tester.tap(find.text(special.labelFa ?? special.id).first);
      await tester.pumpAndSettle();
      expect(vs.prefs.packVoice, isNull);
      expect(vs.prefs.selection.slot, special.id);
    });

    testWidgets('nothing downloaded: a clear hint where to download more voices', (tester) async {
      await pump(tester, const []);
      expect(find.textContaining('از «تنظیمات ← صدا» دانلود کنید'), findsOneWidget);
      expect(find.byKey(const Key('pack-0.vvm#2')), findsNothing);
    });
  });

  group('one speaker icon in the app bar', () {
    testWidgets('VoiceMenuButton opens the frosted picker', (tester) async {
      VoiceService.instance = (await tester.runAsync(_service))!;
      await tester.pumpWidget(MaterialApp(home: Scaffold(appBar: AppBar(actions: const [VoiceMenuButton()]))));
      await tester.tap(find.byKey(const Key('voice-menu')));
      await tester.pumpAndSettle();
      expect(find.byType(FrostedSheet), findsOneWidget);
      expect(find.byType(VoicePicker), findsOneWidget);
      expect(find.text('برای همه‌ی صفحه‌ها'), findsOneWidget);
    });

    testWidgets('no voice service: the icon is not shown (no dead button)', (tester) async {
      await tester.pumpWidget(MaterialApp(home: Scaffold(appBar: AppBar(actions: const [VoiceMenuButton()]))));
      expect(find.byKey(const Key('voice-menu')), findsNothing);
    });

    for (final (name, screen) in [('conversation', const ConversationScreen()), ('my sentence', const CustomPracticeScreen())]) {
      testWidgets('$name screen: app-bar speaker icon, no per-screen voice controls', (tester) async {
        VoiceService.instance = (await tester.runAsync(_service))!;
        await tester.pumpWidget(MaterialApp(home: screen));
        await tester.pump(const Duration(milliseconds: 600));
        expect(find.descendant(of: find.byType(AppBar), matching: find.byKey(const Key('voice-menu'))), findsOneWidget);
        expect(find.byType(AudioControls), findsNothing);
      });
    }
  });
}
