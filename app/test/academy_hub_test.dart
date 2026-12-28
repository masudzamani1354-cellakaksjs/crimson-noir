// Academy tab (feedback 2026-12-25, item 8): «نوشتن» and «زبان و شنیدن» sections; grammar, dialogues, phrasebook
// and «جمله‌ی خودم» each have an entry; the audio counts come from the bundled content; each sample button plays a
// real bundled clip; each card opens its screen.
import 'dart:io';

import 'package:crimson_noir/audio/voice_catalog.dart';
import 'package:crimson_noir/audio/voice_prefs.dart';
import 'package:crimson_noir/audio/voice_service.dart';
import 'package:crimson_noir/audio/widgets/speak.dart';
import 'package:crimson_noir/audio/widgets/voice_picker.dart' show faCount;
import 'package:crimson_noir/features/home/academy_hub_screen.dart';
import 'package:crimson_noir/features/learn/learn_hub_section.dart';
import 'package:crimson_noir/features/learn/learn_routes.dart';
import 'package:crimson_noir/features/voice/content.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'voice_section_test.dart' show FakePlayer, FakeTts;

class _DiskBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(File(key).readAsBytesSync());
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late VoiceService vs;

  setUpAll(() async {
    ContentStore.bundle = _DiskBundle();
    ContentStore.clear();
    for (final n in ['grammar', 'dialogues', 'phrasebook']) {
      await ContentStore.load(n); // real async (large JSON is decoded off the test clock)
    }
    SharedPreferences.setMockInitialValues({});
    final clips = ClipLibrary();
    await clips.load(_DiskBundle());
    vs = VoiceService(
      prefs: await VoicePrefs.load(),
      catalog: VoiceCatalog.parse(File('assets/voice/voices.json').readAsStringSync()),
      player: FakePlayer(),
      tts: FakeTts(),
      clips: clips,
    );
    VoiceService.instance = vs;
  });

  tearDownAll(() {
    VoiceService.instance = null;
    ContentStore.bundle = rootBundle;
    ContentStore.clear();
  });

  final opened = <String>[];
  Widget app() => MaterialApp.router(
    routerConfig: GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => const AcademyHubScreen()),
      for (final r in ['/grammar', '/dialogues', '/phrasebook', '/my-sentence', '/slang', '/kinaye', '/proverbs', '/academy/hiragana', '/academy/katakana', '/academy/kanji', '/academy/practice', '/learn/particles', '/learn/verbs', '/learn/keigo', '/learn/culture', '/learn/exams'])
        GoRoute(path: r, builder: (_, _) {
          opened.add(r);
          return Scaffold(body: Text('page $r'));
        }),
    ]),
  );

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 6000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app());
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('two labelled sections and the four language entries with real audio counts', (tester) async {
    await pump(tester);
    expect(find.byKey(const Key('academy-section-writing')), findsOneWidget);
    expect(find.byKey(const Key('academy-section-language')), findsOneWidget);
    expect(find.text('نوشتن'), findsOneWidget);
    expect(find.text('زبان و شنیدن'), findsOneWidget);
    for (final k in ['academy-grammar', 'academy-dialogues', 'academy-phrasebook', 'academy-my-sentence', 'academy-slang', 'academy-kinaye', 'academy-proverbs']) {
      expect(find.byKey(Key(k)), findsOneWidget, reason: k);
    }
    expect(find.text('کتابچه‌ی سفر'), findsOneWidget);
    expect(find.byKey(const Key('voice-menu')), findsOneWidget);

    final pb = await tester.runAsync(() => ContentStore.load('phrasebook'));
    final n = [for (final s in pb!['scenarios'] as List) ...(s as Map)['items'] as List].length;
    expect(find.textContaining('${faCount(n)} جمله‌ی صوتی'), findsOneWidget);
    final dl = await tester.runAsync(() => ContentStore.load('dialogues'));
    expect(find.textContaining('${faCount((dl!['dialogues'] as List).length)} گفتگو'), findsOneWidget);
  });

  testWidgets('each sample button plays a bundled clip of its own section', (tester) async {
    await pump(tester);
    final p = vs.player as FakePlayer;
    for (final (k, prefix) in [('academy-grammar', 'asset:audio/gr/'), ('academy-dialogues', 'asset:audio/dl/'), ('academy-phrasebook', 'asset:audio/pb/')]) {
      p.played.clear();
      await tester.tap(find.descendant(of: find.byKey(Key(k)), matching: find.byType(SpeakButton)));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump();
      expect(p.played, hasLength(1), reason: k);
      expect(p.played.single, startsWith(prefix), reason: k);
      await tester.runAsync(vs.stop);
      await tester.pump(const Duration(milliseconds: 300));
    }
    expect(find.descendant(of: find.byKey(const Key('academy-my-sentence')), matching: find.byType(SpeakButton)), findsNothing);
  });

  testWidgets('each card opens its screen', (tester) async {
    for (final (k, route) in [('academy-grammar', '/grammar'), ('academy-dialogues', '/dialogues'), ('academy-phrasebook', '/phrasebook'), ('academy-my-sentence', '/my-sentence'), ('academy-slang', '/slang'), ('academy-kinaye', '/kinaye'), ('academy-proverbs', '/proverbs')]) {
      opened.clear();
      await pump(tester);
      await tester.tap(find.descendant(of: find.byKey(Key(k)), matching: find.byType(Text)).first);
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(opened, contains(route), reason: k);
    }
  });

  testWidgets('the «درس‌ها و آزمون‌ها» cards open their sections', (tester) async {
    // the Persian-side hub lists its own entries only (never /ja/... routes of the Japanese-speaker side)
    for (final route in [for (final e in kLearnHubEntries) if (kLearnScreens.containsKey(e.route)) e.route]) {
      opened.clear();
      await pump(tester);
      final key = Key('learn-${route.split('/').last}');
      expect(find.byKey(key), findsOneWidget, reason: route);
      await tester.tap(find.byKey(key));
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(opened, contains(route), reason: route);
    }
  });
}
