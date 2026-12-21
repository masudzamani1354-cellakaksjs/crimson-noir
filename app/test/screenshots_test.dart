// Screenshots of the new voice screens (voice picker, conversation, grammar) rendered with the real fonts.
// Skipped unless CN_SCREENSHOTS=1; run with --update-goldens to write test/goldens/*.png.
import 'dart:io';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/audio/speech_input.dart';
import 'package:crimson_noir/audio/voice_catalog.dart';
import 'package:crimson_noir/audio/voice_prefs.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/audio/widgets/voice_picker.dart';
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/features/voice/content.dart';
import 'package:crimson_noir/features/voice/conversation_screen.dart';
import 'package:crimson_noir/features/voice/grammar_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> loadFont(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

class _Speech implements SpeechInput {
  @override
  bool get listening => false;
  @override
  Future<bool> supports(String lang) async => true;
  @override
  Future<SttResult> listen(String lang, {void Function(String)? onPartial}) async => const SttResult(SttOutcome.text, text: 'سلام، ایستگاه قطار کجاست؟');
  @override
  Future<void> stop() async {}
}

class _Api implements VoiceApi {
  @override
  Future<Map<String, dynamic>> converse(Map<String, dynamic> body) async => {
        'transcript': body['text'],
        'japanese': 'すみません、駅はどこですか。',
        'japanese_kana': 'すみません、えきはどこですか。',
        'persian': 'ببخشید، ایستگاه قطار کجاست؟',
        'english': 'Excuse me, where is the station?',
        'segments': [
          {'ja': 'すみません、', 'fa': 'ببخشید،', 'en': 'Excuse me,'},
          {'ja': '駅はどこですか。', 'fa': 'ایستگاه کجاست؟', 'en': 'where is the station?'},
        ],
        'variants': [
          {'style': 'casual', 'label_fa': 'خودمانی', 'emotion': 'happy', 'ja': '駅どこ？', 'kana': 'えきどこ', 'fa': 'ایستگاه کجاس؟'},
          {'style': 'rude', 'label_fa': 'بی‌ادبانه', 'emotion': 'angry', 'ja': 'おい、駅はどこだよ！', 'kana': 'おいえきはどこだよ', 'fa': 'هوی، ایستگاه کجاست!'},
        ],
        'notes_fa': ['در ژاپن قبل از سؤال «すみません» بگویید.'],
        'stt': body['stt'],
      };
  @override
  Future<Map<String, dynamic>> tts(Map<String, dynamic> body) async => {};
}

void main() {
  final on = Platform.environment['CN_SCREENSHOTS'] == '1';
  setUpAll(() async {
    if (!on) return;
    await loadFont('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Medium.ttf', 'assets/fonts/Vazirmatn-Bold.ttf']);
    await loadFont('NotoSansJP', ['assets/fonts/NotoSansJP-Regular.ttf', 'assets/fonts/NotoSansJP-Bold.ttf']);
    await loadFont('MaterialIcons', ['${Platform.environment['FLUTTER_ROOT'] ?? '/workspace/tools/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
  });

  Future<void> shot(WidgetTester t, Widget w, String name, {Future<void> Function()? act}) async {
    t.view.physicalSize = const Size(1080, 2280);
    t.view.devicePixelRatio = 2.6;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(debugShowCheckedModeBanner: false, theme: CNTheme.dark(), home: Directionality(textDirection: TextDirection.rtl, child: w)));
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    if (act != null) await act();
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/$name.png'));
  }

  testWidgets('voice picker', (t) async {
    SharedPreferences.setMockInitialValues({});
    late VoiceService vs;
    await t.runAsync(() async {
      vs = VoiceService(prefs: await VoicePrefs.load(), catalog: await VoiceCatalog.load());
      await vs.prefs.setSelection(const VoiceSelection(slot: 'f_young', emotion: 'happy', effect: 'none'));
    });
    await shot(t, Scaffold(body: SafeArea(child: VoicePicker(service: vs, embedded: true))), 'voice_picker');
  }, skip: !on);

  testWidgets('conversation', (t) async {
    await shot(t, ConversationScreen(api: _Api(), speech: _Speech(), geminiFallback: false), 'conversation', act: () async {
      await t.tap(find.byKey(const Key('mic-fa')));
    });
  }, skip: !on);

  testWidgets('grammar', (t) async {
    await t.runAsync(() async => ContentStore.load('grammar'));
    await shot(t, const GrammarScreen(), 'grammar');
  }, skip: !on);
}
