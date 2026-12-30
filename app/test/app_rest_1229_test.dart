// wip/app-rest-1229: AI tab upgrade (history, quick replies, quiz, allow-listed setting buttons), section
// notifications, global voice controls (mini-player, voice sheet, media commands), encyclopedia v2 browser.
// Fakes only: never a real Gemini / TTS call.
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/app/themes/registry.dart';
import 'package:crimson_noir/audio/media_controls.dart';
import 'package:crimson_noir/audio/voice_prefs.dart';
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/core/notify/section_notify.dart';
import 'package:crimson_noir/features/assistant/assistant_actions.dart';
import 'package:crimson_noir/features/assistant/assistant_logic.dart';
import 'package:crimson_noir/features/assistant/assistant_screen.dart';
import 'package:crimson_noir/features/assistant/assistant_service.dart';
import 'package:crimson_noir/features/ency/ency_body.dart';
import 'package:crimson_noir/features/ency/ency_screen.dart';
import 'package:crimson_noir/features/learn/culture_screen.dart' show encyItems;
import 'package:crimson_noir/features/learn/learn_pack.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Api implements AssistantApi {
  _Api(this.answer);
  Map<String, dynamic> Function(Map<String, dynamic> body) answer;
  final List<Map<String, dynamic>> bodies = [];
  @override
  Future<Map<String, dynamic>> assistant(Map<String, dynamic> body) async {
    bodies.add(body);
    return answer(body);
  }
}

class _NotifyPlatform implements NotifyPlatform {
  List<Map<String, dynamic>> plan = [];
  bool allow = true;
  int requests = 0;
  @override
  Future<bool> enabled() async => allow;
  @override
  Future<bool> request() async {
    requests++;
    return allow;
  }

  @override
  Future<void> setPlan(List<Map<String, dynamic>> p) async => plan = p;
  @override
  Future<String?> launchRoute() async => '/slang';
  @override
  void onOpen(void Function(String route) f) {}
  final List<Map<String, dynamic>> shown = [];
  bool exact = true;
  @override
  Future<void> show(Map<String, dynamic> n) async => shown.add(n);
  @override
  Future<bool> exactAllowed() async => exact;
  @override
  Future<bool> requestExact() async => exact;
}

Map<String, dynamic> readJson(String path) => jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;

Widget app(Widget child, {required bool ja}) => MaterialApp(
      theme: CNTheme.dark(),
      debugShowCheckedModeBanner: false,
      builder: (c, w) => Directionality(textDirection: ja ? TextDirection.ltr : TextDirection.rtl, child: w!),
      home: child,
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AssistantService.I.debugReset();
  });
  tearDown(() {
    AssistantService.I.debugReset();
    SectionNotify.I.debugReset();
    AppSideController.I.debugSet(AppSide.fa);
  });

  group('AI: allow-listed actions', () {
    test('only listed types with valid values; never server address, token or age', () {
      expect(AiActions.allowed('theme', 'miku'), isTrue);
      expect(AiActions.allowed('theme', 'nope'), isFalse);
      expect(AiActions.allowed('dark', 'on'), isTrue);
      expect(AiActions.allowed('voice_speed', '1.25'), isTrue);
      expect(AiActions.allowed('voice_speed', '3'), isFalse);
      expect(AiActions.allowed('notify', 'cooking:on'), isTrue);
      expect(AiActions.allowed('notify', 'x:on'), isFalse);
      expect(AiActions.allowed('open', 'ency'), isTrue);
      for (final bad in ['base_url', 'token', 'age', 'age_group', 'server', 'access_token']) {
        expect(AiActions.allowed(bad, 'x'), isFalse, reason: bad);
      }
      // every theme of the app can be offered, and the backend list has the same ids
      final backend = File('../backend/src/assistant.ts').readAsStringSync();
      for (final t in cnThemes) {
        expect(backend, contains('"${t.id}"'), reason: t.id);
      }
      for (final s in kNotifySections) {
        expect(backend, contains('"$s"'), reason: s);
      }
    });

    test('server actions that are not on the app list are dropped from the answer', () {
      final m = messageFromJson({
        'reply': 'دکمه را بزن 🙂',
        'actions': [
          {'type': 'dark', 'value': 'on'},
          {'type': 'base_url', 'value': 'http://evil'},
          {'type': 'voice_speed', 'value': '9'},
        ],
        'quick_replies': ['ممنون', 'یک مثال دیگر'],
      });
      expect(m.actions, [const AiAction('dark', 'on')]);
      expect(m.quickReplies, ['ممنون', 'یک مثال دیگر']);
    });

    test('labels follow the side', () {
      expect(AiActions.label(const AiAction('voice_gender', 'male'), ja: false), 'صدای مرد');
      expect(AiActions.label(const AiAction('voice_gender', 'male'), ja: true), '男性の声にする');
    });
  });

  group('AI: chat history between launches', () {
    test('toJson / loadJson keeps messages, quiz answer, summary; readings re-checked', () {
      final s = AiSession();
      s.messages
        ..add(AiMessage.user('سلام', at: DateTime(2026, 12, 29)))
        ..add(AiMessage.ai('学生《がくせい》', words: [AiWord('学生', reading: 'がくせい')], quickReplies: const ['بیشتر'], quiz: AiQuiz(question: 'q', choices: const ['a', 'b'], answer: 1, picked: 0)));
      s.summary = 'notes';
      final j = jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>;
      final t = AiSession()..loadJson(j, lookup: (w) => w == '学生' ? ['がくせい'] : const []);
      expect(t.messages, hasLength(2));
      expect(t.messages.first.isUser, isTrue);
      expect(t.messages.last.quiz!.picked, 0);
      expect(t.messages.last.quiz!.correct, isFalse);
      expect(t.messages.last.words.single.check, ReadingCheck.matches);
      expect(t.summary, 'notes');
    });

    test('ask saves; a new service instance state loads it; clearHistory removes it', () async {
      final svc = AssistantService.I
        ..persist = true
        ..onlineOverride = (() => true)
        ..lookupOverride = ((_) => const [])
        ..apiOverride = _Api((_) => {'reply': 'سلام! چطوری؟', 'off_topic': false, 'quick_replies': ['خوبم']});
      await svc.ask(AppSide.fa, 'سلام');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final raw = (await SharedPreferences.getInstance()).getString('ai.chat.fa');
      expect(raw, isNotNull);
      svc.session(AppSide.fa).clear();
      svc.debugReset();
      svc.persist = true;
      await svc.ensureLoaded(AppSide.fa);
      expect(svc.session(AppSide.fa).messages.map((m) => m.text), ['سلام', 'سلام! چطوری؟']);
      expect(svc.session(AppSide.ja).messages, isEmpty, reason: 'sides are separate');
      await svc.clearHistory(AppSide.fa);
      expect((await SharedPreferences.getInstance()).getString('ai.chat.fa'), isNull);
    });

    test('quiz mode goes to the server as mode=quiz', () async {
      final api = _Api((_) => {
            'reply': 'بزن بریم!',
            'quiz': {'question': '«水» یعنی؟', 'choices': ['آب', 'آتش'], 'answer': 0, 'explain': 'آب'},
          });
      AssistantService.I
        ..apiOverride = api
        ..onlineOverride = (() => true)
        ..lookupOverride = ((_) => const []);
      final m = await AssistantService.I.ask(AppSide.fa, 'آزمونم کن', mode: 'quiz');
      expect(api.bodies.single['mode'], 'quiz');
      expect(m.quiz!.choices, ['آب', 'آتش']);
    });
  });

  group('AI: screen', () {
    testWidgets('fa side: quiz card, pick → result; quick replies; action button; clear history asks first', (t) async {
      AssistantService.I
        ..onlineOverride = (() => true)
        ..lookupOverride = ((_) => const [])
        ..apiOverride = _Api((b) => b['mode'] == 'quiz'
            ? {
                'reply': 'یک سؤال برایت دارم:',
                'quiz': {'question': 'は یا が؟', 'choices': ['は', 'が'], 'answer': 1, 'explain': 'فاعل تازه'},
                'quick_replies': ['یک مثال'],
              }
            : {
                'reply': 'حتماً! دکمه را بزن.',
                'actions': [
                  {'type': 'dark', 'value': 'off'},
                ],
                'quick_replies': ['ممنون'],
              });
      t.view.physicalSize = const Size(420, 1600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(app(const AssistantView(side: AppSide.fa), ja: false));
      await t.pump();
      await t.tap(find.byKey(const Key('assistant-quiz-me')));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('assistant-quiz')), findsOneWidget);
      await t.tap(find.byKey(const Key('assistant-quiz-choice-0')));
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('assistant-quiz-result')), findsOneWidget);
      expect(find.textContaining('جواب درست'), findsOneWidget);
      expect(find.byKey(const Key('assistant-quick-replies')), findsOneWidget);
      await t.enterText(find.byKey(const Key('assistant-input')), 'تم روشن کن');
      await t.tap(find.byKey(const Key('assistant-send')));
      await t.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('assistant-action-dark')), findsOneWidget);
      expect(find.text('حالت روشن'), findsOneWidget);
      await t.tap(find.byKey(const Key('assistant-new')));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('assistant-clear-yes')), findsOneWidget);
      await t.tap(find.byKey(const Key('assistant-clear-yes')));
      await t.pump(const Duration(milliseconds: 300));
      expect(AssistantService.I.session(AppSide.fa).messages, isEmpty);
      await t.pump(const Duration(seconds: 1));
    });

    testWidgets('reduced motion: messages appear without the slide animation', (t) async {
      AssistantService.I
        ..onlineOverride = (() => true)
        ..lookupOverride = ((_) => const [])
        ..apiOverride = _Api((_) => {'reply': 'سلام!'});
      await t.pumpWidget(MediaQuery(data: const MediaQueryData(disableAnimations: true), child: app(const AssistantView(side: AppSide.fa), ja: false)));
      await t.pump();
      await t.enterText(find.byKey(const Key('assistant-input')), 'سلام');
      await t.tap(find.byKey(const Key('assistant-send')));
      await t.pump(const Duration(milliseconds: 50));
      expect(find.byType(TweenAnimationBuilder<double>), findsNothing);
      await t.pump(const Duration(seconds: 1));
    });
  });

  group('notifications', () {
    test('per-section plan for the current side, permission asked on first switch, texts rotate', () async {
      final pl = _NotifyPlatform();
      SectionNotify.I
        ..debugReset()
        ..platformOverride = pl
        ..textsOverride = ((side) async => {
              for (final s in kNotifySections) s: [NotifyText(side == AppSide.ja ? 'ja-$s' : 'fa-$s', 'b1'), const NotifyText('t2', 'b2')],
            });
      expect(await SectionNotify.I.set(AppSide.fa, 'cooking', true), isTrue);
      expect(pl.requests, 1);
      await SectionNotify.I.setTime(AppSide.fa, 'cooking', 8, 15);
      expect(pl.plan, hasLength(1));
      expect(pl.plan.single['section'], 'cooking');
      expect(pl.plan.single['route'], '/learn/cooking');
      expect(pl.plan.single['hour'], 8);
      expect(pl.plan.single['minute'], 15);
      expect((pl.plan.single['texts'] as List).first['title'], 'fa-cooking');
      // the Japanese side's switches are its own
      AppSideController.I.debugSet(AppSide.ja);
      await SectionNotify.I.reschedule();
      expect(pl.plan, isEmpty);
      await SectionNotify.I.set(AppSide.ja, 'ency', true);
      expect(pl.plan.single['route'], '/ja/learn/ency');
      expect(notifyDayIndex(DateTime.utc(2026, 12, 29), 14), (DateTime.utc(2026, 12, 29).millisecondsSinceEpoch ~/ 86400000) % 14);
    });

    test('system refuses → set() reports false (the screen explains), unknown section ignored', () async {
      final pl = _NotifyPlatform()..allow = false;
      SectionNotify.I
        ..debugReset()
        ..platformOverride = pl
        ..textsOverride = ((_) async => {'daily': [const NotifyText('a', 'b')]});
      expect(await SectionNotify.I.set(AppSide.fa, 'daily', true), isFalse);
      expect(await SectionNotify.I.set(AppSide.fa, 'nope', true), isFalse);
    });

    test('bundled texts: 14 per content section, slang never from the insult / sexual categories', () async {
      final fa = await notifyTexts(AppSide.fa);
      final ja = await notifyTexts(AppSide.ja);
      for (final m in [fa, ja]) {
        for (final s in ['slang', 'proverbs', 'cooking', 'ency']) {
          expect(m[s], hasLength(14), reason: s);
        }
      }
      final slang = readJson('assets/content/slang_ja.json');
      final crude = {for (final e in (slang['entries'] as List).cast<Map>()) if (e['cat'] == 'insult' || e['cat'] == 'sexual') e['word']};
      for (final n in fa['slang']!) {
        expect(crude.any((w) => n.title.endsWith(': $w')), isFalse, reason: n.title);
      }
      // the Japanese side's texts are Japanese (Persian only as the learning content inside)
      expect(ja['daily']!.first.body, contains('ペルシア語'));
    }, skip: false);

    test('Android manifest: POST_NOTIFICATIONS, boot receiver, receivers registered', () {
      final m = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
      for (final s in ['android.permission.POST_NOTIFICATIONS', 'android.permission.RECEIVE_BOOT_COMPLETED', '.SectionNotifyReceiver', '.BootReceiver', 'android.intent.action.BOOT_COMPLETED', '.CnMediaReceiver']) {
        expect(m, contains(s), reason: s);
      }
    });
  });

  group('voice controls', () {
    test('speed / pitch / volume / auto-play prefs; «آهسته» and the speed are one setting', () async {
      final p = await VoicePrefs.load();
      expect(p.rate, 1.0);
      await p.setSlow(true);
      expect(p.rate, 0.72);
      await p.setRate(1.25);
      expect(p.rate, 1.25);
      expect(p.slow, isFalse);
      await p.setRate(0.5);
      expect(p.slow, isTrue);
      await p.setPitch(3);
      expect(p.pitch, 1.0);
      await p.setVolume(0);
      expect(p.volume, 0.2);
      await p.setAutoPlay(true);
      expect(p.autoPlay, isTrue);
    });

    test('voice queue: next sentence after the playing key', () {
      final owner = Object();
      VoiceQueue.I.set(owner, ['a', 'b'], [() => throw StateError('x'), () => throw StateError('y')]);
      expect(VoiceQueue.I.hasNext('a'), isTrue);
      expect(VoiceQueue.I.hasNext('b'), isFalse);
      expect(VoiceQueue.I.hasNext('zz'), isFalse);
      VoiceQueue.I.clear(Object());
      expect(VoiceQueue.I.hasNext('a'), isTrue, reason: 'only the owner clears');
      VoiceQueue.I.clear(owner);
      expect(VoiceQueue.I.hasNext('a'), isFalse);
    });
  });

  group('encyclopedia v2', () {
    final pack = readJson('assets/content/ency.json');
    final items = (pack['items'] as List).cast<Map<String, dynamic>>();
    final bodies = decodeEncyBodies(File('assets/content/ency_sections.json.gz').readAsBytesSync());

    test('schema: v2, cats valid (food-culture, no duplicate food), related exist, images attributed, bodies present', () {
      expect(pack['version'], 2);
      final cats = {for (final c in (pack['cats'] as List).cast<Map>()) c['id']};
      expect(cats, containsAll(['food', 'sweet', 'drink', 'remedy', 'smoke', 'food-culture', 'medicine', 'education', 'history']));
      final ids = {for (final e in items) e['id']};
      expect(ids.length, items.length);
      expect(items.length, greaterThan(600));
      for (final e in items) {
        expect(cats, contains(e['cat']), reason: '${e['id']}');
        expect((e['sources'] as List), isNotEmpty, reason: '${e['id']}');
        for (final r in (e['related'] as List? ?? const [])) {
          expect(ids, contains(r), reason: '${e['id']} → $r');
        }
        for (final im in (e['images'] as List? ?? const []).cast<Map>()) {
          for (final k in ['author', 'license', 'source_url']) {
            expect((im[k] as String? ?? '').trim(), isNotEmpty, reason: '${e['id']} image $k');
          }
        }
        if (e['body'] == true) {
          expect(bodies[e['id']], isNotNull, reason: '${e['id']} body');
          for (final s in bodies[e['id']]!) {
            expect((s['src'] as List?)?.isNotEmpty ?? false, isTrue, reason: '${e['id']} section src');
          }
        }
      }
      // every v1 entry is still there
      for (final id in ['ghormeh', 'anbarnesa', 'sushi', 'fugu', 'tobacco_jp']) {
        expect(ids, contains(id));
      }
    });

    test('sides: Persian side reads Japan, Japanese side reads Iran; sections per language', () {
      expect(encyItems(pack, ja: false).every((e) => e['origin'] != 'ir'), isTrue);
      expect(encyItems(pack, ja: true).every((e) => e['origin'] != 'jp'), isTrue);
      final kyoto = items.firstWhere((e) => e['origin'] == 'jp' && e['body'] == true);
      expect(sectionsFor(bodies[kyoto['id']]!, ja: false).every((s) => (s['fa'] as String).isNotEmpty), isTrue);
      expect(sectionsFor(bodies[kyoto['id']]!, ja: true).every((s) => (s['ja'] as String).isNotEmpty), isTrue);
    });

    test('search: Persian ي/ك and ZWNJ folded, katakana = hiragana, names first', () {
      final fa = encyItems(pack, ja: false);
      expect(encySearch(fa, 'فوگو', ja: false).first['id'], 'fugu');
      final ja = encyItems(pack, ja: true);
      expect(encySearch(ja, 'ペルセポリス', ja: true), isNotEmpty);
      expect(encyNorm('كتاب\u200cها'), 'کتاب ها');
      expect(encyNorm('ゴルメ'), 'ごるめ');
    });

    testWidgets('browser: category grid → list → article with sections, related links, image credit', (t) async {
      LearnPacks.clearForTests();
      EncyBodies.reset();
      EncyBodies.loaderOverride = () async => bodies;
      addTearDown(EncyBodies.reset);
      t.view.physicalSize = const Size(420, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(app(const EncyclopediaScreen(), ja: false));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1200)));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      // the 1.5 MB pack is decoded off the UI thread: wait for it on a busy runner
      for (var i = 0; i < 60 && find.byKey(const Key('ency-cat-history')).evaluate().isEmpty; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
        await t.pump(const Duration(milliseconds: 50));
      }
      expect(find.byKey(const Key('ency-cat-history')), findsOneWidget);
      await t.tap(find.byKey(const Key('ency-cat-history')));
      await t.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('ency-cat-chip')), findsOneWidget);
      final first = find.byType(EncyListTile).first;
      await t.tap(first);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await t.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('ency-section-0')), findsOneWidget);
      await t.pump(const Duration(seconds: 1));
    });
  });
}
