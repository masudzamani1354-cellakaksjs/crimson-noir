// «هوش مصنوعی» / 「AIアシスタント」: session memory, the dictionary check of AI readings, the reply line split, the two
// separate side registrations, and the chat screen on both sides with a fake API (never the network).
import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/core/api/api_errors.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/core/mode/side_features.dart';
import 'package:crimson_noir/core/widgets/bidi_text.dart';
import 'package:crimson_noir/core/widgets/ruby_label.dart';
import 'package:crimson_noir/features/assistant/assistant_logic.dart';
import 'package:crimson_noir/features/assistant/assistant_screen.dart';
import 'package:crimson_noir/features/assistant/assistant_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeAssistantApi implements AssistantApi {
  FakeAssistantApi(this.answer);
  Map<String, dynamic> Function(Map<String, dynamic> body) answer;
  final List<Map<String, dynamic>> bodies = [];
  Object? error;
  @override
  Future<Map<String, dynamic>> assistant(Map<String, dynamic> body) async {
    bodies.add(body);
    if (error != null) throw error!;
    return answer(body);
  }
}

// a tiny stand-in for the JMdict readings table
List<String> dict(String s) => const {
      '私': ['わたし', 'わたくし'],
      '学生': ['がくせい'],
      '話す': ['はなす'],
      '生': ['なま', 'せい'],
      '今日': ['きょう', 'こんにち'],
    }[s] ??
    const [];

const faReply = {
  'reply': '«は» موضوع جمله را نشان می‌دهد.\n私《わたし》は学生《がくせい》です。\nمن دانشجو هستم.\n今日《こんにち》は話《はな》す日。',
  'off_topic': false,
  'words': [
    {'text': '私', 'reading': 'わたし'},
    {'text': '学生', 'reading': 'がくせい'},
    {'text': '今日', 'reading': 'こんにち'},
  ],
  'label': 'پاسخ هوش مصنوعی — ممکن است اشتباه باشد',
  'cached': false,
};

const jaReply = {
  'reply': 'エザーフェは名詞《めいし》をつなぐ音《おと》です。\nکتابِ من\n「わたしの本」という意味です。',
  'off_topic': false,
  'words': <Map<String, String>>[],
};

Widget app(Widget child, {required bool ja}) => MaterialApp(
      theme: CNTheme.dark(),
      debugShowCheckedModeBanner: false,
      builder: (c, w) => Directionality(textDirection: ja ? TextDirection.ltr : TextDirection.rtl, child: w!),
      home: child,
    );

String rubyTexts(WidgetTester t) => [for (final w in t.widgetList<RubyLabel>(find.byType(RubyLabel))) w.markup].join('\n');
String bidiTexts(WidgetTester t) => [for (final w in t.widgetList<BidiText>(find.byType(BidiText))) w.text].join('\n');
String plainTexts(WidgetTester t) => [for (final w in t.widgetList<Text>(find.byType(Text))) w.data ?? ''].join('\n');

void main() {
  late FakeAssistantApi api;

  setUp(() {
    AssistantService.I.debugReset();
    api = FakeAssistantApi((_) => faReply);
    AssistantService.I
      ..apiOverride = api
      ..lookupOverride = dict
      ..onlineOverride = () => true;
  });
  tearDown(() {
    AssistantService.I.debugReset();
    AppSideController.I.debugSet(AppSide.fa);
  });

  group('session memory', () {
    test('sends the last turns as they are and folds older ones into the summary once there are enough', () {
      final s = AiSession();
      var b = s.bodyFor('سلام', AppSide.fa);
      expect(b['side'], 'fa');
      expect(b.containsKey('history'), isFalse);
      expect(b.containsKey('summary_update'), isFalse);
      for (var i = 0; i < 8; i++) {
        s.messages
          ..add(AiMessage.user('q$i'))
          ..add(AiMessage.ai('a$i'));
      }
      b = s.bodyFor('next', AppSide.ja, context: const AssistantContext(kind: 'law', title: 'الکل'));
      expect(b['side'], 'ja');
      expect((b['history'] as List).length, AiSessionLimits.recentTurns);
      expect(((b['history'] as List).last as Map)['text'], 'a7');
      final su = b['summary_update'] as Map;
      expect((su['turns'] as List).length, 16 - AiSessionLimits.recentTurns);
      expect((b['context'] as Map)['kind'], 'law');
      s.applySummary('learns は/が');
      expect(s.summary, 'learns は/が');
      expect(s.folded, 6);
      b = s.bodyFor('again', AppSide.fa);
      expect(b['summary'], 'learns は/が');
      expect(b.containsKey('summary_update'), isFalse); // nothing new to fold yet
      s.clear();
      expect(s.messages, isEmpty);
      expect(s.summary, isEmpty);
    });

    test('a summary without a fold request is ignored', () {
      final s = AiSession();
      s.bodyFor('x', AppSide.fa);
      s.applySummary('should not stick');
      expect(s.summary, isEmpty);
    });
  });

  group('AI readings vs the dictionary', () {
    test('match, match with okurigana, differs, not in the dictionary', () {
      expect(checkReading('私', 'わたし', dict).check, ReadingCheck.matches);
      expect(checkReading('話', 'はな', dict, after: 'す日。').check, ReadingCheck.matches);
      final d = checkReading('今日', 'こんじつ', dict);
      expect(d.check, ReadingCheck.differs);
      expect(d.dictReadings, containsAll(['きょう', 'こんにち']));
      expect(checkReading('猫', 'ねこ', dict).check, ReadingCheck.unchecked);
      expect(checkReading('学生', 'ガクセイ', dict).check, ReadingCheck.matches); // katakana compared as hiragana
    });

    test('every furigana pair of a reply and every listed word is checked', () {
      final m = messageFromJson({
        ...faReply,
        'reply': '学生《がくせい》と生《しょう》と猫《ねこ》',
        'words': [
          {'text': '生', 'reading': 'しょう'},
          {'text': 'すし'},
        ],
      }, lookup: dict);
      expect(m.readings.map((r) => r.check), [ReadingCheck.matches, ReadingCheck.differs, ReadingCheck.unchecked]);
      expect(m.words.first.check, ReadingCheck.differs);
      expect(m.words.last.reading, isNull);
      expect(m.mismatches, 2);
    });
  });

  test('reply lines: furigana/Japanese → RubyLabel lines, Persian → BidiText lines; tap words from a line', () {
    final lines = splitReply(faReply['reply'] as String);
    expect(lines.map((l) => l.kind), [LineKind.persian, LineKind.japanese, LineKind.persian, LineKind.japanese]);
    expect(splitReply('a\n\n\nb\n\n').length, 3);
    expect(lookupWordsOf('私《わたし》は話《はな》す。', [AiWord('私')]), containsAll(['私', '話す']));
  });

  test('two separate entries: «هوش مصنوعی» only on the Persian side, 「AIアシスタント」 only on the Japanese side, both new', () {
    registerBuiltInSideFeatures();
    final fa = SideFeatures.forSide(AppSide.fa, SidePlace.home).map((f) => f.id).toList();
    final ja = SideFeatures.forSide(AppSide.ja, SidePlace.home).map((f) => f.id).toList();
    expect(fa, contains('ai'));
    expect(fa, isNot(contains('ai-ja')));
    expect(ja, contains('ai-ja'));
    expect(ja, isNot(contains('ai')));
    expect(SideFeatures.forSide(AppSide.ja, SidePlace.academy).map((f) => f.id), contains('ai-ja'));
    expect(SideFeatures.byId('ai')!.titleFa, 'هوش مصنوعی');
    expect(SideFeatures.byId('ai-ja')!.titleJa, 'AIアシスタント');
    expect(SideFeatures.byId('ai')!.isNew && SideFeatures.byId('ai-ja')!.isNew, isTrue);
    expect(SideFeatures.allowed('/ai', AppSide.ja), isFalse);
    expect(SideFeatures.allowed('/ja/ai', AppSide.fa), isFalse);
    expect(SideFeatures.allowed('/ai', AppSide.fa), isTrue);
  });

  group('screen', () {
    testWidgets('Persian side: starters, label, Persian via BidiText, Japanese via RubyLabel, readings checked, copy', (t) async {
      AppSideController.I.debugSet(AppSide.fa);
      t.view.physicalSize = const Size(393, 851) * 2;
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(app(const AssistantScreen(), ja: false));
      await t.pump();
      expect(find.byKey(const Key('assistant-intro')), findsOneWidget);
      expect(find.text('هوش مصنوعی'), findsWidgets);
      // the intro grew (wider scope + the new voice line): the starter may sit below the fold
      await t.scrollUntilVisible(find.byKey(const Key('assistant-starter-2')), 120, scrollable: find.byType(Scrollable).first);
      await Scrollable.ensureVisible(t.element(find.byKey(const Key('assistant-starter-2'))), alignment: 0.5);
      await t.pump();
      expect(bidiTexts(t), contains('فرق «は» و «が» چیست؟'));
      await t.tap(find.byKey(const Key('assistant-starter-2')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(api.bodies.single['side'], 'fa');
      expect(api.bodies.single['message'], 'فرق «は» و «が» چیست؟ با مثال ساده');
      expect(find.byKey(const Key('assistant-answer')), findsOneWidget);
      expect(plainTexts(t), contains('پاسخ هوش مصنوعی — ممکن است اشتباه باشد'));
      expect(rubyTexts(t), contains('私《わたし》は学生《がくせい》です。'));
      expect(bidiTexts(t), contains('من دانشجو هستم.'));
      // 今日《こんにち》 is in the dictionary as きょう/こんにち → matches; the readings line says they are AI readings
      expect(bidiTexts(t), contains('خوانش‌ها را هوش مصنوعی نوشته است.'));
      expect(find.byKey(const Key('assistant-word-私')), findsOneWidget);
      expect(find.byKey(const Key('assistant-copy')), findsOneWidget);
      expect(find.byKey(const Key('assistant-reading-diff')), findsNothing);
      // second question carries the first exchange as history
      await t.enterText(find.byKey(const Key('assistant-input')), 'یک مثال دیگر');
      api.answer = (_) => {
            ...faReply,
            'reply': 'مثال:\n今日《こんじつ》は晴れ。',
            'words': [
              {'text': '今日', 'reading': 'こんじつ'},
            ],
          };
      await t.tap(find.byKey(const Key('assistant-send')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect((api.bodies.last['history'] as List).length, 2);
      // the answer's DNA buttons make the first exchange taller: the second answer is reached by the scroll to the end
      for (var k = 0; k < 4; k++) {
        await t.pump(const Duration(milliseconds: 300));
      }
      expect(find.byKey(const Key('assistant-reading-diff')), findsOneWidget);
      expect(find.byKey(const Key('assistant-diff-今日')), findsOneWidget);
      expect(find.byWidgetPredicate((w) => w is Semantics && w.properties.label == '«今日»: هوش مصنوعی «こんじつ» نوشته، واژه‌نامه «きょう・こんにち»'), findsOneWidget);
      await t.pump(const Duration(seconds: 2));
    });

    testWidgets('Japanese side: Japanese label and intro with furigana, Persian lines isolated', (t) async {
      AppSideController.I.debugSet(AppSide.ja);
      api.answer = (_) => jaReply;
      t.view.physicalSize = const Size(393, 851) * 2;
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(app(const AssistantScreenJa(), ja: true));
      await t.pump();
      expect(find.text('AIアシスタント'), findsWidgets);
      expect(rubyTexts(t), contains('説明《せつめい》'));
      await t.scrollUntilVisible(find.byKey(const Key('assistant-starter-2')), 120, scrollable: find.byType(Scrollable).first);
      await Scrollable.ensureVisible(t.element(find.byKey(const Key('assistant-starter-2'))), alignment: 0.5);
      await t.pump();
      await t.tap(find.byKey(const Key('assistant-starter-2')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(api.bodies.single['side'], 'ja');
      expect(api.bodies.single['message'], 'エザーフェ（ـِ）ってなに？かんたんな例で');
      final label = t.widget<RubyLabel>(find.byKey(const Key('assistant-label')));
      expect(label.plain, 'AIの回答（かいとう）（まちがいの可能性（かのうせい）あり）');
      expect(rubyBase(label.markup), 'AIの回答（まちがいの可能性あり）');
      expect(rubyTexts(t), contains('名詞《めいし》'));
      expect(bidiTexts(t), contains('کتابِ من'));
      // no Persian UI text on the Japanese side (Persian only as content in the reply/starters)
      expect(plainTexts(t), isNot(contains('هوش مصنوعی')));
      await t.pump(const Duration(seconds: 2));
    });

    testWidgets('quota out: honest message with the time it comes back; nothing is lost', (t) async {
      AppSideController.I.debugSet(AppSide.fa);
      api.error = ApiException(ApiErrorKind.quotaExhausted, httpStatus: 429, resetAt: DateTime.now().add(const Duration(hours: 3)));
      await t.pumpWidget(app(const AssistantScreen(), ja: false));
      await t.enterText(find.byKey(const Key('assistant-input')), 'فرق は و が');
      await t.tap(find.byKey(const Key('assistant-send')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('assistant-error')), findsOneWidget);
      expect(bidiTexts(t), contains('سهمیه‌ی امروز هوش مصنوعی تمام شد.'));
      expect(bidiTexts(t), isNot(contains('نامحدود')));
      expect(AssistantService.I.session(AppSide.fa).messages, isEmpty);
      expect(find.byKey(const Key('assistant-retry')), findsOneWidget);
      // per-minute limit (no reset time): "wait a minute"
      api.error = ApiException(ApiErrorKind.quotaExhausted, httpStatus: 429);
      await t.tap(find.byKey(const Key('assistant-retry')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(bidiTexts(t), contains('یک دقیقه صبر کنید'));
    });

    testWidgets('Japanese side quota message', (t) async {
      AppSideController.I.debugSet(AppSide.ja);
      api.error = ApiException(ApiErrorKind.quotaExhausted, httpStatus: 429, resetAt: DateTime.now().add(const Duration(hours: 3)));
      await t.pumpWidget(app(const AssistantScreenJa(), ja: true));
      await t.enterText(find.byKey(const Key('assistant-input')), 'エザーフェ');
      await t.tap(find.byKey(const Key('assistant-send')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      final err = [for (final w in t.widgetList<RubyLabel>(find.descendant(of: find.byKey(const Key('assistant-error')), matching: find.byType(RubyLabel)))) rubyBase(w.markup)].join();
      expect(err, contains('今日のAI利用上限に達しました'));
    });

    testWidgets('offline: banner, and sending says the AI needs the internet', (t) async {
      AppSideController.I.debugSet(AppSide.fa);
      AssistantService.I.onlineOverride = () => false;
      await t.pumpWidget(app(const AssistantScreen(), ja: false));
      expect(find.byKey(const Key('assistant-offline')), findsOneWidget);
      await t.enterText(find.byKey(const Key('assistant-input')), 'سلام');
      await t.tap(find.byKey(const Key('assistant-send')));
      await t.pump();
      expect(find.byKey(const Key('assistant-error')), findsOneWidget);
      expect(api.bodies, isEmpty);
    });

    testWidgets('opened from an item: the item is preloaded and sent with the first question only', (t) async {
      AppSideController.I.debugSet(AppSide.fa);
      await t.pumpWidget(app(const AssistantScreen(initialContext: AssistantContext(kind: 'proverb', title: 'آب که از سر گذشت', text: 'meaning')), ja: false));
      await t.pump();
      expect(find.byKey(const Key('assistant-context')), findsOneWidget);
      expect(t.widget<TextField>(find.byKey(const Key('assistant-input'))).controller!.text, 'این را ساده توضیح بده.');
      await t.tap(find.byKey(const Key('assistant-send')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect((api.bodies.single['context'] as Map)['title'], 'آب که از سر گذشت');
      expect(find.byKey(const Key('assistant-context')), findsNothing);
      await t.enterText(find.byKey(const Key('assistant-input')), 'و مثل ژاپنی‌اش؟');
      await t.tap(find.byKey(const Key('assistant-send')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(api.bodies.last.containsKey('context'), isFalse);
      await t.pump(const Duration(seconds: 2));
    });

    testWidgets('off-topic answer is shown as such', (t) async {
      AppSideController.I.debugSet(AppSide.fa);
      api.answer = (_) => {'reply': 'ببخشید، من فقط درباره‌ی چیزهای همین برنامه کمک می‌کنم.', 'off_topic': true, 'words': []};
      await t.pumpWidget(app(const AssistantScreen(), ja: false));
      await t.enterText(find.byKey(const Key('assistant-input')), 'هوای فردای تهران؟');
      await t.tap(find.byKey(const Key('assistant-send')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      expect(plainTexts(t), contains('خارج از موضوع برنامه'));
      await t.pump(const Duration(seconds: 2));
    });
  });
}
