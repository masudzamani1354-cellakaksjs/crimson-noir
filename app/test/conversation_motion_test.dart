// «مکالمه» (feedback 2026-12-25, item 2): chat by default; the upside-down Japanese half is a separate toggle, OFF by
// default and remembered; new messages animate in (not under reduced motion); a waiting bubble shows; words are shown
// exactly as the server sent them (no masking, SPEC §3).
import 'package:crimson_noir/audio/speech_input.dart';
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/voice/conversation_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoSpeech implements SpeechInput {
  @override
  bool get listening => false;
  @override
  Future<bool> supports(String lang) async => false;
  @override
  Future<SttResult> listen(String lang, {void Function(String)? onPartial}) async => const SttResult(SttOutcome.unavailable);
  @override
  Future<void> stop() async {}
}

class _Api implements VoiceApi {
  static const ja = 'くそったれ！ふざけんなよ。', fa = 'لعنتی! مسخره‌بازی درنیار، عوضی.';
  @override
  Future<Map<String, dynamic>> converse(Map<String, dynamic> body) async => {
    'transcript': body['text'] ?? '',
    'japanese': ja,
    'persian': fa,
    'segments': [
      {'ja': ja, 'fa': fa},
    ],
    'variants': [],
  };
  @override
  Future<Map<String, dynamic>> tts(Map<String, dynamic> body) async => {};
}

Widget _app(Widget child, {bool reduce = false}) => MaterialApp(
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
      child: Directionality(textDirection: TextDirection.rtl, child: child),
    ),
  ),
);

Future<void> _frames(WidgetTester tester, [int n = 15]) async {
  for (var i = 0; i < n; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _send(WidgetTester tester, String text) async {
  await tester.enterText(find.byType(TextField).first, text);
  await tester.tap(find.byTooltip('ترجمه').first);
  await tester.pump();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('chat layout by default; face-to-face is NOT upside down until the toggle is turned on (and it is kept)', (tester) async {
    await tester.pumpWidget(_app(ConversationScreen(api: _Api(), speech: _NoSpeech(), geminiFallback: false)));
    await _frames(tester, 5);
    expect(find.byKey(const Key('ja-half')), findsNothing, reason: 'chat by default');
    expect(find.byWidgetPredicate((w) => w is RotatedBox && w.quarterTurns == 2), findsNothing);

    await tester.tap(find.byKey(const Key('conv-layout')));
    await _frames(tester, 5);
    expect(tester.widget<RotatedBox>(find.byKey(const Key('ja-half'))).quarterTurns, 0, reason: 'face-to-face, upright');

    await tester.tap(find.byKey(const Key('conv-menu')));
    await _frames(tester, 5);
    await tester.tap(find.byKey(const Key('conv-flip')));
    await _frames(tester, 5);
    expect(tester.widget<RotatedBox>(find.byKey(const Key('ja-half'))).quarterTurns, 2);
    final p = await SharedPreferences.getInstance();
    expect(p.getBool('conv.flip'), isTrue);
    expect(p.getBool('conv.split'), isTrue);

    // a new screen restores both choices
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_app(ConversationScreen(api: _Api(), speech: _NoSpeech(), geminiFallback: false)));
    await _frames(tester, 5);
    expect(tester.widget<RotatedBox>(find.byKey(const Key('ja-half'))).quarterTurns, 2);
  });

  testWidgets('switching the layout back during its cross-fade: each chat list has its own scroll controller', (tester) async {
    // QA sweep 12-31: "ScrollController attached to multiple scroll views" (old and new chat list in the fade)
    await tester.pumpWidget(_app(ConversationScreen(api: _Api(), speech: _NoSpeech(), geminiFallback: false)));
    await _frames(tester, 5);
    // the upside-down choice is part of the layout key: toggled in chat mode, the old and the new chat list are
    // both on screen during the fade
    await tester.tap(find.byKey(const Key('conv-menu')));
    await _frames(tester, 5);
    await tester.tap(find.byKey(const Key('conv-flip')));
    await tester.pump(const Duration(milliseconds: 60));
    final lists = tester.widgetList<ListView>(find.byKey(const Key('conv-list'))).toList();
    expect(lists.length, 2, reason: 'old and new chat list during the fade');
    expect(identical(lists[0].controller, lists[1].controller), isFalse, reason: 'one controller per list');
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const Key('conv-layout')));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(find.byKey(const Key('conv-layout')));
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.takeException(), isNull);
    await _frames(tester, 10);
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('conv-list')), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });

  testWidgets('a new message animates in; the text is shown unmasked, word for word', (tester) async {
    final api = _Api();
    await tester.pumpWidget(_app(ConversationScreen(api: api, speech: _NoSpeech(), geminiFallback: false)));
    await _frames(tester, 3);
    await _send(tester, 'یه فحش بده');
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.byType(Animate), findsWidgets, reason: 'entrance animation running');
    await _frames(tester);
    expect(find.textContaining('くそったれ', findRichText: true), findsWidgets);
    expect(find.textContaining('عوضی', findRichText: true), findsWidgets);
    expect(find.textContaining('***', findRichText: true), findsNothing);
    // the same message is not re-animated when the next one arrives
    await _send(tester, 'دوباره');
    await _frames(tester);
    expect(find.textContaining('くそったれ', findRichText: true), findsWidgets);
  });

  testWidgets('reduced motion: messages appear without animation', (tester) async {
    await tester.pumpWidget(_app(ConversationScreen(api: _Api(), speech: _NoSpeech(), geminiFallback: false), reduce: true));
    await _frames(tester, 3);
    await _send(tester, 'سلام');
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.byType(Animate), findsNothing);
    await _frames(tester, 3);
    expect(find.textContaining('くそったれ', findRichText: true), findsWidgets);
  });

  testWidgets('Japanese side, face-to-face: the other half is the Persian speaker\'s and shows MY message in Persian', (tester) async {
    AppSideController.I.debugSet(AppSide.ja);
    addTearDown(() => AppSideController.I.debugSet(AppSide.fa));
    await tester.pumpWidget(_app(ConversationScreen(api: _Api(), speech: _NoSpeech(), geminiFallback: false)));
    await _frames(tester, 5);
    await tester.tap(find.byKey(const Key('conv-layout')));
    await _frames(tester, 5);
    expect(find.byKey(const Key('fa-half')), findsOneWidget, reason: 'partner half = Persian speaker');
    expect(find.byKey(const Key('ja-half')), findsNothing);
    expect(find.byKey(const ValueKey('hint-fa')), findsOneWidget, reason: 'the Persian speaker reads a Persian hint');
    expect(find.textContaining('به فارسی بنویسید'), findsOneWidget);
    expect(find.textContaining('日本語で書くか話してください'), findsOneWidget, reason: 'my half is in Japanese');

    await tester.enterText(find.byType(TextField).last, 'ふざけるな');
    await tester.tap(find.byTooltip('翻訳').last);
    await _frames(tester, 10);
    final big = find.descendant(of: find.byKey(const Key('fa-half')), matching: find.byKey(const Key('big-fa')));
    expect(big, findsOneWidget, reason: 'my Japanese message appears big in Persian on the partner half');
    expect(find.descendant(of: big, matching: find.text(_Api.fa)), findsOneWidget, reason: 'unmasked Persian, word for word');
  });

  testWidgets('Persian side keeps the Japanese half (ja-half) with the Japanese hint', (tester) async {
    await tester.pumpWidget(_app(ConversationScreen(api: _Api(), speech: _NoSpeech(), geminiFallback: false)));
    await _frames(tester, 5);
    await tester.tap(find.byKey(const Key('conv-layout')));
    await _frames(tester, 5);
    expect(find.byKey(const Key('ja-half')), findsOneWidget);
    expect(find.byKey(const ValueKey('hint-ja')), findsOneWidget);
    expect(find.byKey(const Key('fa-half')), findsNothing);
  });
}
