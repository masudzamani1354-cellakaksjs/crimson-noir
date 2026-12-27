// Screenshots of «مکالمه» without limits (2026-12-27): chat with a long multi-piece message, sending a long text piece by
// piece, the quota notice, saved sessions, the empty screen — phone (1080×2280) and desktop (1600×1000), dark and light.
// Skipped unless CN_SCREENSHOTS=1; run with --update-goldens to write test/goldens/converse/*.png (CI: converse-shots.yml).
import 'dart:async';
import 'dart:io';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/app/themes/theme_controller.dart';
import 'package:crimson_noir/audio/speech_input.dart';
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/core/api/api_errors.dart';
import 'package:crimson_noir/features/voice/conversation_screen.dart';
import 'package:crimson_noir/features/voice/conversation_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

class _NoSpeech implements SpeechInput {
  @override
  bool get listening => false;
  @override
  Future<bool> supports(String lang) async => true;
  @override
  Future<SttResult> listen(String lang, {void Function(String)? onPartial}) async => const SttResult(SttOutcome.cancelled);
  @override
  Future<void> stop() async {}
}

Map<String, dynamic> _t(String src, String ja, String fa, {List<String> notes = const []}) => {
  'transcript': src,
  'detected': 'fa',
  'japanese': ja,
  'japanese_kana': '',
  'persian': fa,
  'english': '',
  'segments': [
    {'ja': ja, 'fa': fa, 'en': ''},
  ],
  'variants': [],
  'notes_fa': notes,
  'warnings_fa': [],
};

class _Api implements VoiceApi {
  ApiException? fail;
  Completer<void>? hold; // keeps the 2nd piece of a long text waiting (progress shot)
  int n = 0;
  @override
  Future<Map<String, dynamic>> converse(Map<String, dynamic> body) async {
    if (fail != null) throw fail!;
    n++;
    if (hold != null && n >= 2) await hold!.future;
    final text = body['text'] as String? ?? '';
    return _t(text, '（第$n部）長い説明を続けます。', text.length > 60 ? '${text.substring(0, 60)}…' : text);
  }

  @override
  Future<Map<String, dynamic>> tts(Map<String, dynamic> body) async => {};
}

Future<MemoryConversationStore> _seeded() async {
  final s = MemoryConversationStore();
  final a = await s.createSession(title: 'هتل شینجوکو — پذیرش');
  await s.addTurn(a.id, mine: true, data: _t('سلام، من رزرو دارم به اسم رضا.', 'こんにちは、レザという名前で予約しています。', 'سلام، من به اسم رضا رزرو دارم.'));
  await s.addTurn(a.id, mine: false, data: _t('レザ様ですね。パスポートをお願いします。', 'レザ様ですね。パスポートをお願いします。', 'آقای رضا هستید؟ لطفاً پاسپورتتان را بدهید.', notes: ['«様» احترام رسمی پذیرش هتل است.']));
  await s.addTurn(a.id, mine: true, data: {
    ..._t(
      'بفرمایید. راستش یه سؤال دیگه هم دارم: فردا صبح زود باید برم ایستگاه توکیو، قطار شینکانسن ساعت هفت حرکت می‌کنه، چمدونم هم سنگینه. می‌شه یه تاکسی برام رزرو کنید و صبحونه رو هم زودتر آماده کنید؟',
      'どうぞ。実はもう一つ質問があります。明日の朝早く東京駅に行かなければなりません。新幹線は七時発で、スーツケースも重いです。タクシーを予約して、朝食も早めに用意していただけますか。',
      'بفرمایید. راستش یه سؤال دیگه هم دارم: فردا صبح زود باید برم ایستگاه توکیو؛ شینکانسن ساعت هفت حرکت می‌کنه و چمدونم سنگینه. می‌شه تاکسی رزرو کنید و صبحونه رو زودتر آماده کنید؟',
    ),
    'parts': 2,
  });
  await s.addTurn(a.id, mine: false, data: _t('かしこまりました。六時にタクシーを手配いたします。', 'かしこまりました。六時にタクシーを手配いたします。', 'چشم. ساعت شش براتون تاکسی هماهنگ می‌کنم.'));
  await s.createSession(title: 'رستوران رامن — سفارش');
  await s.createSession(title: 'گم کردن کیف در مترو');
  return s;
}

void main() {
  final on = Platform.environment['CN_SCREENSHOTS'] == '1';
  setUpAll(() async {
    if (!on) return;
    await _font('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Medium.ttf', 'assets/fonts/Vazirmatn-Bold.ttf']);
    await _font('NotoSansJP', ['assets/fonts/NotoSansJP-Regular.ttf', 'assets/fonts/NotoSansJP-Bold.ttf']);
    await _font('MaterialIcons', ['${Platform.environment['FLUTTER_ROOT'] ?? '/tmp/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
  });

  const sizes = {'phone': (Size(1080, 2280), 2.6), 'desktop': (Size(1600, 1000), 1.0)};

  for (final dark in [true, false]) {
    for (final e in sizes.entries) {
      final tag = '${e.key}_${dark ? 'dark' : 'light'}';
      Future<void> shot(WidgetTester t, String name, Future<void> Function(MemoryConversationStore store, _Api api) setup, {Future<void> Function(_Api api)? act}) async {
        ThemeController.I.debugReset(dark: dark);
        t.view.physicalSize = e.value.$1;
        t.view.devicePixelRatio = e.value.$2;
        addTearDown(t.view.reset);
        final store = await _seeded();
        final api = _Api();
        await setup(store, api);
        await t.pumpWidget(MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: CNTheme.dark(),
          home: Directionality(textDirection: TextDirection.rtl, child: ConversationScreen(api: api, speech: _NoSpeech(), geminiFallback: false, store: store)),
        ));
        for (var i = 0; i < 20; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        if (act != null) await act(api);
        for (var i = 0; i < 20; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('goldens/converse/${name}_$tag.png'));
        api.hold?.complete();
        for (var i = 0; i < 30; i++) {
          await t.pump(const Duration(milliseconds: 100)); // remaining pieces + their entrance animations
        }
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 1));
      }

      testWidgets('chat (resumed session, long message in pieces) $tag', (t) async {
        await shot(t, 'chat', (s, a) async => SharedPreferences.setMockInitialValues({'conv.session': 1}));
      }, skip: !on);

      testWidgets('long text sending piece by piece $tag', (t) async {
        await shot(t, 'progress', (s, a) async {
          SharedPreferences.setMockInitialValues({'conv.session': 1});
          a.hold = Completer<void>();
        }, act: (a) async {
          final long = List.generate(70, (i) => 'این جمله‌ی شماره‌ی ${i + 1} از یک توضیح خیلی طولانی است.').join(' ');
          await t.enterText(find.byType(TextField).first, long);
          await t.tap(find.byTooltip('ترجمه').first);
        });
      }, skip: !on);

      testWidgets('quota notice $tag', (t) async {
        await shot(t, 'quota', (s, a) async {
          SharedPreferences.setMockInitialValues({'conv.session': 1});
          a.fail = ApiException(ApiErrorKind.quotaExhausted, httpStatus: 429, resetAt: DateTime.now().add(const Duration(hours: 3, minutes: 20)));
        }, act: (a) async {
          await t.enterText(find.byType(TextField).first, 'آخرین قطار به یوکوهاما ساعت چنده؟');
          await t.tap(find.byTooltip('ترجمه').first);
        });
      }, skip: !on);

      testWidgets('saved sessions $tag', (t) async {
        await shot(t, 'sessions', (s, a) async => SharedPreferences.setMockInitialValues({'conv.session': 1}), act: (a) async {
          await t.tap(find.byKey(const Key('conv-menu')));
          for (var i = 0; i < 5; i++) {
            await t.pump(const Duration(milliseconds: 100));
          }
          await t.tap(find.byKey(const Key('conv-sessions')));
        });
      }, skip: !on);

      testWidgets('empty (new conversation, honest limits note) $tag', (t) async {
        await shot(t, 'empty', (s, a) async => SharedPreferences.setMockInitialValues({}));
      }, skip: !on);
    }
  }
}
