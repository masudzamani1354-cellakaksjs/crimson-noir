// Screenshots of the AI helper's voice features, both sides, phone (393×851), dark and light, real fonts:
//  1 an answer being read aloud (sentence highlighted, speaker/pause, «بگو و مقایسه کن» / 「まねして言う」, mic + language)
//  2 the pronunciation lab result (scores per part, mora / letter cells)
//  3 the same result further down (both pitch lines, what to fix, the labelled AI feedback)
// Everything outside is faked: mocked AI replies, a fake voice engine (no TTS), fixture recordings measured by the
// REAL on-device check (pron_check.dart), a mocked /v1/pron_feedback. Skipped unless CN_SCREENSHOTS=1;
// output CN_SHOTS_DIR (default build/ai_voice_shots).
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/audio/speech_input.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/assistant/assistant_screen.dart';
import 'package:crimson_noir/features/assistant/assistant_service.dart';
import 'package:crimson_noir/features/assistant/assistant_voice.dart';
import 'package:crimson_noir/features/assistant/assistant_voice_logic.dart';
import 'package:crimson_noir/features/pronounce/pron_check.dart';
import 'package:crimson_noir/features/pronounce/pron_lab.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'pron_fixtures.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    if (File(f).existsSync()) l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

class _HoldBackend implements ReaderBackend {
  final ValueNotifier<Playback> st = ValueNotifier(const Playback());
  @override
  ValueListenable<Playback> get state => st;
  @override
  Future<void> speak(SpeakRequest r) async => st.value = Playback(key: r.key, playing: true, engine: r.lang == 'fa' ? 'Edge' : 'VOICEVOX');
  @override
  Future<void> stop() async => st.value = Playback(key: st.value.key);
  @override
  Future<SpeakRequest> requestFor(SpeechUnit u, String key, {double? rate}) async => SpeakRequest(u.speak, lang: u.lang, key: key, rate: rate);
}

class _NoStt implements SpeechInput {
  @override
  Future<bool> supports(String lang) async => true;
  @override
  Future<SttResult> listen(String lang, {void Function(String)? onPartial}) async => const SttResult(SttOutcome.cancelled);
  @override
  Future<void> stop() async {}
  @override
  bool get listening => false;
}

class _Api implements AssistantApi {
  _Api(this.ja);
  final bool ja;
  @override
  Future<Map<String, dynamic>> assistant(Map<String, dynamic> body) async => ja
      ? {
          'reply': 'エザーフェは、名詞《めいし》のあとにつける短《みじか》い「エ」の音《おと》です。\nکتابِ من\n「わたしの本《ほん》」\nگلِ سرخ\n「赤《あか》い花《はな》」',
          'off_topic': false,
          'words': [
            {'text': '名詞', 'reading': 'めいし'},
          ],
        }
      : {
          'reply': '«は» موضوع جمله را می‌گوید و «が» چیزی را که تازه معرفی می‌شود.\n私《わたし》は学生《がくせい》です。\nمن دانشجو هستم.\n誰《だれ》が来《き》ましたか。\nچه کسی آمد؟',
          'off_topic': false,
          'words': [
            {'text': '私', 'reading': 'わたし'},
            {'text': '学生', 'reading': 'がくせい'},
          ],
        };
}

List<String> _dict(String s) => const {
      '私': ['わたし'],
      '学生': ['がくせい'],
      '誰': ['だれ'],
      '名詞': ['めいし'],
      '本': ['ほん'],
    }[s] ??
    const [];

class _Rec implements TakeRecorder {
  _Rec(this.wav);
  final Uint8List wav;
  String? p;
  @override
  Future<bool> hasPermission() async => true;
  @override
  Future<void> start(String path) async => p = path;
  @override
  Future<String?> stop() async {
    File(p!).writeAsBytesSync(wav);
    return p;
  }
}

class _FileStt implements FileRecognizer {
  _FileStt(this.text);
  final String text;
  @override
  Future<SttResult> recognize(String path, String lang) async => SttResult(SttOutcome.text, text: text, onDevice: true);
}

class _Player implements TakePlayer {
  @override
  Future<void> playBytes(Uint8List wav) async {}
  @override
  Future<void> playFile(String path) async {}
  @override
  Future<void> stop() async {}
}

class _PronApi implements PronFeedbackApi {
  _PronApi(this.jaSide);
  final bool jaSide;
  @override
  Future<Map<String, dynamic>> pronFeedback(Map<String, dynamic> body) async => jaSide
      ? {
          'heard': 'کتب من',
          'overall': 58,
          'summary': '「کتاب」の「ا（アー）」が短くなって「کتب」に聞こえます。',
          'tips': [
            {'part': 'length', 'text': '「کتاب」の「ター」を、ほかの母音の2倍くらいのばしてください。'},
            {'part': 'stress', 'text': '「کتاب」は最後の音節を強く言います。最初を強く言っています。'},
          ],
        }
      : {
          'heard': 'こひい',
          'overall': 61,
          'summary': '«ー» بعد از «コ» کوتاه بود و «コーヒー» شبیه «コヒー» شنیده شد.',
          'tips': [
            {'part': 'length', 'text': '«コー» را به اندازه‌ی دو مورا بکش (کو‌و).'},
            {'part': 'pitch', 'text': 'بعد از «コ» صدا باید پایین بیاید؛ شما بالا بردید.'},
          ],
        };
}

void main() {
  final on = Platform.environment['CN_SCREENSHOTS'] == '1';
  final dir = Platform.environment['CN_SHOTS_DIR'] ?? 'build/ai_voice_shots';
  final tmp = Directory('build/ai_voice_tmp');

  setUpAll(() async {
    if (!on) return;
    await _font('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Medium.ttf', 'assets/fonts/Vazirmatn-Bold.ttf']);
    await _font('NotoSansJP', ['assets/fonts/NotoSansJP-Regular.ttf', 'assets/fonts/NotoSansJP-Bold.ttf']);
    await _font('MaterialIcons', ['${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    Directory(dir).createSync(recursive: true);
    tmp.createSync(recursive: true);
  });

  tearDownAll(() {
    ThemeController.I.debugReset();
    AppSideController.I.debugSet(AppSide.fa);
    AssistantService.I.debugReset();
    AssistantVoicePrefs.debugValues = null;
  });

  Future<void> frames(WidgetTester t, [int n = 8]) async {
    for (var i = 0; i < n; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> save(WidgetTester t, String name) async {
    final img = await captureImage(find.byType(MaterialApp).evaluate().first);
    await t.runAsync(() async {
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  Widget app(Widget home, bool ja) => MaterialApp(
        theme: CNTheme.dark(),
        debugShowCheckedModeBanner: false,
        locale: Locale(ja ? 'ja' : 'fa'),
        builder: (c, child) => Directionality(textDirection: ja ? TextDirection.ltr : TextDirection.rtl, child: child!),
        home: home,
      );

  for (final dark in [true, false]) {
    final tag = dark ? 'dark' : 'light';
    for (final ja in [false, true]) {
      final side = ja ? 'ja' : 'fa';
      testWidgets('phone $tag $side', (t) async {
        if (!on) return;
        ThemeController.I.debugReset(palette: cnThemes.first, dark: dark);
        AppSideController.I.debugSet(ja ? AppSide.ja : AppSide.fa);
        AssistantVoicePrefs.debugValues = {};
        AssistantService.I
          ..debugReset()
          ..apiOverride = _Api(ja)
          ..lookupOverride = _dict
          ..onlineOverride = () => true;
        t.view.physicalSize = const Size(393, 851) * 2;
        t.view.devicePixelRatio = 2;
        addTearDown(t.view.reset);

        // 1) an answer being read aloud
        final reader = AssistantReader(backend: _HoldBackend());
        await t.pumpWidget(app(AssistantView(side: ja ? AppSide.ja : AppSide.fa, reader: reader, speech: _NoStt()), ja));
        await frames(t, 4);
        await t.enterText(find.byKey(const Key('assistant-input')), ja ? 'エザーフェってなに？' : 'فرق は و が چیست؟');
        await t.tap(find.byKey(const Key('assistant-send')));
        await frames(t, 4);
        await t.ensureVisible(find.byKey(const Key('assistant-speak')));
        await t.tap(find.byKey(const Key('assistant-speak')));
        await frames(t, 2);
        // move on to a sentence in the learned language (the 2nd/3rd unit)
        final hold = reader.backend! as _HoldBackend;
        for (var i = 0; i < (ja ? 1 : 4); i++) {
          hold.st.value = Playback(key: hold.st.value.key, engine: hold.st.value.engine);
          await frames(t, 2);
        }
        await t.enterText(find.byKey(const Key('assistant-input')), '');
        final pos = t.state<ScrollableState>(find.byType(Scrollable).first).position;
        pos.jumpTo(pos.maxScrollExtent);
        await frames(t, 3);
        await save(t, '${side}_phone_${tag}_1_read_aloud');
        await reader.stop();
        await frames(t, 2);

        // 2/3) the pronunciation lab with a measured fixture take
        final unit = ja
            ? const SpeechUnit(lang: 'fa', display: 'کتابِ من', speak: 'کتابِ من', line: 0)
            : const SpeechUnit(lang: 'ja', display: 'コーヒー', speak: 'コーヒー', line: 0);
        final ref = jaRef();
        final take = ja
            ? faFixture(stressAt: 0)
            : fixture([const Seg(100, 0, 0, ''), const Seg(30, 0, 0, 'noise'), const Seg(100, 160, 160, 'o'), const Seg(35, 200, 205, 'o'), const Seg(30, 0, 0, 'noise'), const Seg(100, 200, 198, 'i'), const Seg(130, 196, 190, 'i'), const Seg(100, 0, 0, '')]);
        final deps = PronDeps(
          recorder: _Rec(wavOf(take)),
          fileStt: _FileStt(ja ? 'کتب من' : 'コヒー'),
          liveStt: _NoStt(),
          player: _Player(),
          reference: (x, l, r) async => ja ? ReferenceAudio(wavOf(faFixture(stressAt: 2)), const [], 'piper') : ReferenceAudio(wavOf(ref.$1), ref.$2, 'voicevox'),
          readingOf: (s) async => RegExp(r'^[\u3040-\u30ffー]+$').hasMatch(s) ? kanaMoras(s) : null,
          accentOf: (s) async => (const [true, false, false, false], const <int>{}),
          api: _PronApi(ja),
          online: () => true,
          tempDir: () async => tmp.path,
        );
        await t.pumpWidget(app(PronLabScreen(unit: unit, jaSide: ja, deps: deps), ja));
        await frames(t, 3);
        await t.tap(find.byKey(const Key('pron-record')));
        await t.pump();
        await t.runAsync(() async {
          await t.tap(find.byKey(const Key('pron-record')));
          for (var i = 0; i < 60; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await t.pump();
            if (find.byKey(const Key('pron-scores')).evaluate().isNotEmpty) break;
          }
        });
        await frames(t, 3);
        await save(t, '${side}_phone_${tag}_2_pron_result');
        await t.ensureVisible(find.byKey(const Key('pron-ai-ask')));
        await t.runAsync(() async {
          await t.tap(find.byKey(const Key('pron-ai-ask')));
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await frames(t, 3);
        await t.ensureVisible(find.byKey(const Key('pron-pitch')));
        final p2 = t.state<ScrollableState>(find.byType(Scrollable).first).position;
        p2.jumpTo(p2.pixels + 0);
        await frames(t, 3);
        await save(t, '${side}_phone_${tag}_3_pron_detail');
        await t.pump(const Duration(seconds: 2));
      });
    }
  }
}
