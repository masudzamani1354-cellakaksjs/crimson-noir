// Screenshots of «هوش مصنوعی» (Persian side) and 「AIアシスタント」 (Japanese side) with MOCKED replies (no network):
// phone (393×851), dark and light: 1 intro with starter questions, 2 a chat (Japanese with furigana, Persian lines,
// word chips, a reading that differs from the dictionary), 3 the quota-out message. Real fonts.
// Skipped unless CN_SCREENSHOTS=1; output CN_SHOTS_DIR (default build/ai_shots).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/core/api/api_errors.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/assistant/assistant_screen.dart';
import 'package:crimson_noir/features/assistant/assistant_service.dart';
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

class _Fake implements AssistantApi {
  _Fake(this.ja);
  final bool ja;
  Object? error;
  int n = 0;
  @override
  Future<Map<String, dynamic>> assistant(Map<String, dynamic> body) async {
    if (error != null) throw error!;
    n++;
    if (ja) {
      return n == 1
          ? {
              'reply': 'エザーフェは、名詞《めいし》のあとにつける短《みじか》い「エ」の音《おと》です。「〜の」に近《ちか》い意味《いみ》になります。\n\nکتابِ من\n「わたしの本《ほん》」\n\nگلِ سرخ\n「赤《あか》い花《はな》」\n\n文字《もじ》ではふつう書《か》きませんが、読《よ》むときは必《かなら》ず言います。',
              'off_topic': false,
              'words': [
                {'text': '名詞', 'reading': 'めいし'},
                {'text': '意味', 'reading': 'いみ'},
              ],
            }
          : {'reply': 'ごめんなさい、このアプリの内容《ないよう》についてだけ手伝《てつだ》えます。', 'off_topic': true, 'words': []};
    }
    return {
      'reply': '«は» موضوع جمله را می‌گوید («درباره‌ی… »)، «が» کسی یا چیزی را که تازه معرفی می‌شود یا تأکید دارد.\n\n私《わたし》は学生《がくせい》です。\nمن دانشجو هستم. (موضوع: من)\n\n誰《だれ》が来《き》ましたか。 — 田中《たなか》さんが来《き》ました。\nچه کسی آمد؟ — تاناکا آمد. (تأکید روی «تاناکا»)\n\n今日《こんじつ》は暑《あつ》いです。',
      'off_topic': false,
      'words': [
        {'text': '私', 'reading': 'わたし'},
        {'text': '学生', 'reading': 'がくせい'},
        {'text': '誰', 'reading': 'だれ'},
        {'text': '今日', 'reading': 'こんじつ'},
      ],
    };
  }
}

// readings of the stand-in dictionary (the real app reads its JMdict database)
List<String> _dict(String s) => const {
      '私': ['わたし', 'わたくし'],
      '学生': ['がくせい'],
      '誰': ['だれ', 'たれ'],
      '来ました': <String>[],
      '来': <String>[],
      '今日': ['きょう', 'こんにち'],
      '暑い': ['あつい'],
      '名詞': ['めいし'],
      '意味': ['いみ'],
      '短い': ['みじかい'],
      '音': ['おと', 'おん', 'ね'],
      '近い': ['ちかい'],
      '本': ['ほん', 'もと'],
      '赤い': ['あかい'],
      '花': ['はな'],
      '文字': ['もじ', 'もんじ'],
      '書きます': <String>[],
      '書き': <String>[],
      '書く': ['かく'],
      '読む': ['よむ'],
      '必ず': ['かならず'],
    }[s] ??
    const [];

void main() {
  final on = Platform.environment['CN_SCREENSHOTS'] == '1';
  final dir = Platform.environment['CN_SHOTS_DIR'] ?? 'build/ai_shots';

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
  });

  Future<void> frames(WidgetTester t, [int n = 10]) async {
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

  for (final dark in [true, false]) {
    final tag = dark ? 'dark' : 'light';
    for (final ja in [false, true]) {
      final side = ja ? 'ja' : 'fa';
      testWidgets('phone $tag $side', (t) async {
        if (!on) return;
        ThemeController.I.debugReset(palette: cnThemes.first, dark: dark);
        AppSideController.I.debugSet(ja ? AppSide.ja : AppSide.fa);
        final fake = _Fake(ja);
        AssistantService.I
          ..debugReset()
          ..apiOverride = fake
          ..lookupOverride = _dict
          ..onlineOverride = () => true;
        t.view.physicalSize = const Size(393, 851) * 2;
        t.view.devicePixelRatio = 2;
        addTearDown(t.view.reset);
        await t.pumpWidget(MaterialApp(
          theme: CNTheme.dark(),
          debugShowCheckedModeBanner: false,
          locale: Locale(side),
          builder: (c, child) => Directionality(textDirection: ja ? TextDirection.ltr : TextDirection.rtl, child: child!),
          home: ja ? const AssistantScreenJa() : const AssistantScreen(),
        ));
        await frames(t, 8);
        await save(t, '${side}_phone_${tag}_1_intro');
        await Scrollable.ensureVisible(t.element(find.byKey(const Key('assistant-starter-2'))), alignment: 0.5);
        await t.pump();
        await t.tap(find.byKey(const Key('assistant-starter-2')));
        await frames(t, 8);
        if (ja) {
          // an off-topic question too, to show the polite refusal
          await t.enterText(find.byKey(const Key('assistant-input')), '明日の東京の天気は？');
          await t.tap(find.byKey(const Key('assistant-send')));
          await frames(t, 8);
          final pos = t.state<ScrollableState>(find.byType(Scrollable).first).position;
          pos.jumpTo(0);
          await frames(t, 4);
        }
        await save(t, '${side}_phone_${tag}_2_chat');
        if (!ja) {
          final pos = t.state<ScrollableState>(find.byType(Scrollable).first).position;
          pos.jumpTo(pos.maxScrollExtent);
          await frames(t, 4);
          await save(t, '${side}_phone_${tag}_2b_readings');
        }
        fake.error = ApiException(ApiErrorKind.quotaExhausted, httpStatus: 429, resetAt: DateTime.now().add(const Duration(hours: 5)));
        await t.enterText(find.byKey(const Key('assistant-input')), ja ? 'もう一つ例をください' : 'یک مثال دیگر بده');
        await t.tap(find.byKey(const Key('assistant-send')));
        await frames(t, 8);
        await save(t, '${side}_phone_${tag}_3_quota');
        await t.pump(const Duration(seconds: 2));
      });
    }
  }
}
