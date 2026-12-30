// Screenshots of the AI tab 2026-12-31 with MOCKED streaming replies (no network): intro with the memory line, the
// typing dots, an answer streaming in (cursor), the finished answer with «به خاطر بسپارم؟» / 「おぼえておく？」, the
// sentence being read aloud, the memory screen. Phone 393×851, dark and light, both sides. Real fonts.
// Skipped unless CN_SCREENSHOTS=1; output CN_SHOTS_DIR (default build/ai_1231_shots).
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/core/api/sse.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/assistant/assistant_screen.dart';
import 'package:crimson_noir/features/assistant/assistant_service.dart';
import 'package:crimson_noir/features/assistant/assistant_voice.dart';
import 'package:crimson_noir/features/assistant/assistant_voice_logic.dart';
import 'package:dio/dio.dart' show CancelToken;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    if (File(f).existsSync()) l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

class _Stream implements AssistantApi, AssistantStreamApi {
  _Stream(this.ja);
  final bool ja;
  List<String> get pieces => ja
      ? const ['こんにちは、さくらさん！😊 ', 'エザーフェは、名詞《めいし》のあとにつける短《みじか》い「エ」の音《おと》です。', '「〜の」に近《ちか》い意味《いみ》になります。\n\nکتابِ من\n', '「わたしの本《ほん》」\n\nگلِ سرخ\n「赤《あか》い花《はな》」']
      : const ['سلام مسعود! 😊 ', '«は» موضوع جمله را می‌گوید و «が» کسی را که تازه معرفی می‌شود. ', 'چون برای N4 می‌خوانی، این مثال را ببین:\n\n私《わたし》は学生《がくせい》です。\n', 'من دانشجو هستم.\n\n誰《だれ》が来《き》ましたか。\nچه کسی آمد؟'];
  Map<String, dynamic> get done => {
        'reply': pieces.join().trim(),
        'off_topic': false,
        'words': ja
            ? [
                {'text': '名詞', 'reading': 'めいし'},
                {'text': '意味', 'reading': 'いみ'},
              ]
            : [
                {'text': '私', 'reading': 'わたし'},
                {'text': '学生', 'reading': 'がくせい'},
                {'text': '誰', 'reading': 'だれ'},
              ],
        'quick_replies': ja ? ['もっと例《れい》を', 'もっとやさしく'] : ['یک مثال دیگر', 'ساده‌تر بگو'],
        'remember': ja ? ['名前《なまえ》はさくら', 'ペルシア語《ご》は初級《しょきゅう》'] : ['اسمم مسعود است', 'برای JLPT N4 می‌خوانم'],
      };
  @override
  Future<Map<String, dynamic>> assistant(Map<String, dynamic> body) async => done;
  @override
  Stream<AssistantStreamEvent> assistantStream(Map<String, dynamic> body, {CancelToken? cancelToken}) async* {
    await Future<void>.delayed(const Duration(milliseconds: 600));
    for (final p in pieces) {
      yield AssistantStreamEvent.delta(p);
      await Future<void>.delayed(const Duration(milliseconds: 700));
    }
    yield AssistantStreamEvent.done(done);
  }
}

class _Voice implements ReaderBackend {
  final ValueNotifier<Playback> st = ValueNotifier(const Playback());
  @override
  ValueListenable<Playback> get state => st;
  @override
  Future<void> speak(SpeakRequest r) async => st.value = Playback(key: r.key, playing: true, engine: r.lang == 'fa' ? 'edge' : 'voicevox');
  @override
  Future<void> stop() async => st.value = Playback(key: st.value.key);
  @override
  Future<SpeakRequest> requestFor(SpeechUnit u, String key, {double? rate}) async => SpeakRequest(u.speak, lang: u.lang, key: key);
}

List<String> _dict(String s) => const {
      '私': ['わたし'],
      '学生': ['がくせい'],
      '誰': ['だれ'],
      '名詞': ['めいし'],
      '意味': ['いみ'],
      '短い': ['みじかい'],
      '音': ['おと', 'おん'],
      '近い': ['ちかい'],
      '本': ['ほん'],
      '赤い': ['あかい'],
      '花': ['はな'],
    }[s] ??
    const [];

void main() {
  final on = Platform.environment['CN_SCREENSHOTS'] == '1';
  final dir = Platform.environment['CN_SHOTS_DIR'] ?? 'build/ai_1231_shots';

  setUpAll(() async {
    if (!on) return;
    await _font('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Medium.ttf', 'assets/fonts/Vazirmatn-Bold.ttf']);
    await _font('NotoSansJP', ['assets/fonts/NotoSansJP-Regular.ttf', 'assets/fonts/NotoSansJP-Bold.ttf']);
    await _font('MaterialIcons', ['${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    Directory(dir).createSync(recursive: true);
  });

  tearDownAll(() {
    ThemeController.I.debugReset();
    AppSideController.I.debugSet(AppSide.fa);
    AssistantService.I.debugReset();
    AssistantVoicePrefs.debugValues = null;
  });

  Future<void> save(WidgetTester t, String name) async {
    final img = await captureImage(find.byType(MaterialApp).evaluate().first);
    await t.runAsync(() async {
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  for (final dark in [true, false]) {
    final tag = dark ? 'dark' : 'light';
    for (final ja in [false, true]) {
      final side = ja ? 'ja' : 'fa';
      testWidgets('ai tab $tag $side', (t) async {
        if (!on) return;
        ThemeController.I.debugReset(palette: cnThemes.first, dark: dark);
        AppSideController.I.debugSet(ja ? AppSide.ja : AppSide.fa);
        AssistantVoicePrefs.debugValues = {};
        AssistantService.I
          ..debugReset()
          ..apiOverride = _Stream(ja)
          ..lookupOverride = _dict
          ..onlineOverride = () => true;
        await AssistantService.I.memory.add(ja ? AppSide.ja : AppSide.fa, ja ? 'イランを旅行《りょこう》したい' : 'عاشق انیمه‌ام');
        t.view.physicalSize = const Size(393, 851) * 2;
        t.view.devicePixelRatio = 2;
        addTearDown(t.view.reset);
        final reader = AssistantReader(backend: _Voice());
        await t.pumpWidget(MaterialApp(
          theme: CNTheme.dark(),
          debugShowCheckedModeBanner: false,
          locale: Locale(side),
          builder: (c, child) => Directionality(textDirection: ja ? TextDirection.ltr : TextDirection.rtl, child: child!),
          home: AssistantView(side: ja ? AppSide.ja : AppSide.fa, reader: reader),
        ));
        for (var i = 0; i < 8; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        await save(t, '${side}_${tag}_1_intro');
        await t.enterText(find.byKey(const Key('assistant-input')), ja ? 'わたしはさくら。ペルシア語は初級です。エザーフェって？' : 'اسمم مسعود است و برای JLPT N4 می‌خوانم. فرق は و が چیست؟');
        await t.tap(find.byKey(const Key('assistant-send')));
        FocusManager.instance.primaryFocus?.unfocus();
        for (var i = 0; i < 4; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        await save(t, '${side}_${tag}_2_typing');
        for (var i = 0; i < 12; i++) {
          await t.pump(const Duration(milliseconds: 100)); // two pieces in
        }
        await save(t, '${side}_${tag}_3_streaming');
        for (var i = 0; i < 30; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        await save(t, '${side}_${tag}_4_done_remember');
        // read aloud: the sentence being read is highlighted
        await t.ensureVisible(find.byKey(const Key('assistant-speak')));
        await t.pump();
        await t.tap(find.byKey(const Key('assistant-speak')));
        await t.pump(const Duration(milliseconds: 50));
        await t.pump(const Duration(milliseconds: 50));
        await save(t, '${side}_${tag}_5_reading');
        await reader.stop();
        await t.pump(const Duration(milliseconds: 200));
        await t.ensureVisible(find.byKey(const Key('assistant-remember-yes-0')));
        await t.tap(find.byKey(const Key('assistant-remember-yes-0')));
        await t.pump(const Duration(milliseconds: 500));
        await t.tap(find.byKey(const Key('assistant-memory')));
        for (var i = 0; i < 10; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        await save(t, '${side}_${tag}_6_memory');
        await t.pump(const Duration(seconds: 4));
      });
    }
  }
}
