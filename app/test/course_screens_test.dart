// Course screens, both sides: the tab in the middle of the bottom bar next to the Academy, the Home card, the age gate
// before the course starts, lessons, practice (answers logged), analysis («why»), remedial, dialects, own lessons.
// With CN_SCREENSHOTS=1 also writes phone screenshots (light + dark, both sides) to CN_SHOTS_DIR (build/course_shots).
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/course/course_model.dart';
import 'package:crimson_noir/features/course/course_screens.dart';
import 'package:crimson_noir/features/course/course_store.dart';
import 'package:crimson_noir/features/learn/learn_pack.dart';
import 'package:crimson_noir/features/study/srs.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    if (File(f).existsSync()) l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

// Futures completed outside the fake-async zone (asset loads) deliver their callbacks on the real event loop, so each
// batch of frames first lets that loop run briefly.
Future<void> frames(WidgetTester t, [int n = 12]) async {
  for (var i = 0; i < n; i++) {
    if (i % 4 == 0) await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// Scrolls the screen on top until [f] is built, then brings it to the middle (lazy lists build only what is shown).
Future<void> reveal(WidgetTester t, Finder f) async {
  for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
    final sc = find.byType(Scrollable).hitTestable();
    if (sc.evaluate().isEmpty) break;
    await t.drag(sc.last, const Offset(0, -300), warnIfMissed: false);
    await frames(t, 2);
  }
  if (f.evaluate().isNotEmpty) {
    unawaited(Scrollable.ensureVisible(t.element(f.first), alignment: 0.4));
    await frames(t, 3);
  }
}

void main() {
  final shots = Platform.environment['CN_SCREENSHOTS'] == '1';
  final dir = Platform.environment['CN_SHOTS_DIR'] ?? 'build/course_shots';

  setUpAll(() async {
    if (!shots) return;
    await _font('Vazirmatn', ['assets/fonts/Vazirmatn-Regular.ttf', 'assets/fonts/Vazirmatn-Medium.ttf', 'assets/fonts/Vazirmatn-Bold.ttf']);
    await _font('NotoSansJP', ['assets/fonts/NotoSansJP-Regular.ttf', 'assets/fonts/NotoSansJP-Bold.ttf']);
    await _font('MaterialIcons', ['${Platform.environment['FLUTTER_ROOT'] ?? ''}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf']);
    Directory(dir).createSync(recursive: true);
  });

  setUp(() {
    CourseStore.inMemory();
    SrsStore.inMemory();
    LearnPacks.clearForTests();
  });
  tearDown(() {
    CourseStore.debugReset();
    SrsStore.debugReset();
    CourseAge.debugSet(AppSide.fa, null);
    CourseAge.debugSet(AppSide.ja, null);
  });
  tearDownAll(() {
    ThemeController.I.debugReset();
    AppSideController.I.debugSet(AppSide.fa);
  });

  Future<void> save(WidgetTester t, String name) async {
    if (!shots) return;
    final img = await captureImage(find.byType(MaterialApp).evaluate().first);
    await t.runAsync(() async {
      final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
      File('$dir/$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  Future<void> boot(WidgetTester t, String loc, AppSide side, {bool dark = true}) async {
    ThemeController.I.debugReset(palette: cnThemes.first, dark: dark);
    t.view.physicalSize = const Size(393, 851) * 2.5;
    t.view.devicePixelRatio = 2.5;
    addTearDown(t.view.reset);
    AppSideController.I.debugSet(side, chosen: true);
    await t.runAsync(() async => buildTestEnv());
    await t.runAsync(() => loadCourse(side));
    await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: loc)));
    await frames(t);
  }

  Future<CoursePack> pack(WidgetTester t, AppSide s) async => (await t.runAsync(() => loadCourse(s)))!;

  for (final side in AppSide.values) {
    final ja = side == AppSide.ja;
    final tagSide = side.name;

    testWidgets('$tagSide: tab in the middle next to the Academy; Home card in the middle; age gate first', (t) async {
      await boot(t, '/', side);
      // bottom bar: 6 tabs, the course is the third (middle), right before the Academy
      final labels = ja ? ['ホーム', 'ほんやく', 'ゼロから', 'まなぶ', 'じしょ', 'りれき'] : ['خانه', 'مترجم', 'صفر تا صد', 'آکادمی', 'واژه‌نامه', 'تاریخچه'];
      for (final l in labels) {
        expect(find.text(l), findsWidgets, reason: l);
      }
      final xs = [for (final l in labels) t.getCenter(find.text(l).last).dx];
      final order = ja ? xs : xs.reversed.toList(); // RTL on the Persian side
      for (var i = 1; i < order.length; i++) {
        expect(order[i], greaterThan(order[i - 1]));
      }
      expect(find.byKey(const Key('course-hero')), findsOneWidget);
      await save(t, '${tagSide}_phone_dark_0_home');
      await t.tap(find.byKey(const Key('course-hero')));
      await frames(t, 20);
      expect(find.byKey(const Key('course-age-gate')), findsOneWidget);
      await save(t, '${tagSide}_phone_dark_1_agegate');
      await t.tap(find.byKey(const Key('age-adult')));
      await frames(t, 10);
      expect(CourseAge.of(side), AgeGroup.adult);
      expect(find.byKey(const Key('course-age-gate')), findsNothing);
      expect(find.byKey(const Key('course-continue')), findsOneWidget);
      // the other side's course is never shown
      expect(find.text(ja ? 'آموزش صفر تا صد ژاپنی' : 'ゼロから学ぶペルシア語'), findsNothing);
    });

    for (final dark in [true, false]) {
      final tag = dark ? 'dark' : 'light';
      testWidgets('$tagSide $tag: course home, lesson, practice, analysis, remedial, dialects', (t) async {
        CourseAge.debugSet(side, AgeGroup.teen);
        await boot(t, '/course', side, dark: dark);
        expect(find.byKey(const Key('course-age-gate')), findsNothing);
        // the metro overview sits above the first line now: scroll to the first line header
        await reveal(t, find.byKey(Key('level-${ja ? 'A1' : 'N5'}')));
        expect(find.byKey(Key('level-${ja ? 'A1' : 'N5'}')), findsOneWidget);
        // 18+ lessons hidden for 14–17
        final p = await pack(t, side);
        final adult = p.lessons.firstWhere((l) => l.age == 18);
        expect(find.byKey(Key('lesson-${adult.id}')), findsNothing);
        await save(t, '${tagSide}_phone_${tag}_2_course');
        // lesson
        final first = p.lessons.firstWhere((l) => l.words.any((w) => w.image != null));
        // lessons open in order: the target lesson is locked until the ones before it are passed
        final visible = p.lessonsFor(14);
        final idx = visible.indexWhere((l) => l.id == first.id);
        await reveal(t, find.byKey(Key('lesson-${first.id}')));
        if (idx > 0) {
          expect(find.byKey(Key('locked-${first.id}')), findsOneWidget);
          for (final l in visible.take(idx)) {
            CourseStore.instanceOrNull!.markLesson(side, l.id, 0.8);
          }
          await frames(t, 6);
          expect(find.byKey(Key('locked-${first.id}')), findsNothing);
        }
        await reveal(t, find.byKey(Key('lesson-${first.id}')));
        await t.tap(find.byKey(Key('lesson-${first.id}')));
        await frames(t, 14);
        expect(find.byKey(const Key('lesson-explain')), findsOneWidget);
        await save(t, '${tagSide}_phone_${tag}_3_lesson');
        await reveal(t, find.byKey(const Key('lesson-words')));
        await frames(t, 4);
        await save(t, '${tagSide}_phone_${tag}_3b_words');
        // practice: answer the first question → logged
        await t.tap(find.byKey(const Key('start-practice')));
        await frames(t, 14);
        await save(t, '${tagSide}_phone_${tag}_4_practice');
        if (find.byKey(const Key('opt-0')).evaluate().isNotEmpty) {
          await t.tap(find.byKey(const Key('opt-0')));
          await frames(t, 6);
          expect(CourseStore.instanceOrNull!.attempts(side), isNotEmpty);
          await save(t, '${tagSide}_phone_${tag}_4b_feedback');
        }
        // analysis with a seeded log: listening + grammar problems
        final s = CourseStore.instanceOrNull!;
        final w = first.words.first, w2 = first.words[1];
        final t0 = DateTime.now().subtract(const Duration(hours: 2));
        s.log(side, Attempt(item: w.id, type: 'pickMeaning', skill: Skill.vocab, ctx: AnsCtx.read, correct: true, ms: 2000, at: t0, lesson: first.id));
        for (var k = 0; k < 3; k++) {
          s.log(side, Attempt(item: w.id, type: 'listenWord', skill: Skill.listening, ctx: AnsCtx.heard, correct: false, ms: 4000, at: t0.add(Duration(minutes: k + 1)), lesson: first.id));
        }
        for (final it in first.sentences.take(3)) {
          s.log(side, Attempt(item: it.id, type: 'fillBlank', skill: Skill.grammar, ctx: AnsCtx.read, correct: false, ms: 5000, at: t0, pattern: first.id, lesson: first.id));
        }
        s.log(side, Attempt(item: w2.id, type: 'pickWord', skill: Skill.vocab, ctx: AnsCtx.read, correct: true, ms: 1500, at: t0, lesson: first.id));
        final nav = Navigator.of(t.element(find.byType(Scaffold).last));
        nav.popUntil((r) => r.isFirst);
        await frames(t, 8);
        unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => AnalysisScreen(pack: p, side: side, maxAge: 14))));
        await frames(t, 14);
        await reveal(t, find.byKey(const Key('finding-grammar')));
        expect(find.byKey(const Key('finding-grammar')), findsOneWidget);
        await reveal(t, find.byKey(const Key('finding-listening')));
        expect(find.byKey(const Key('finding-listening')), findsOneWidget);
        await save(t, '${tagSide}_phone_${tag}_5_analysis');
        await reveal(t, find.byKey(const Key('fix-listening')));
        await t.tap(find.byKey(const Key('fix-listening')));
        await frames(t, 14);
        expect(find.byKey(const Key('remedial-start')), findsOneWidget);
        await save(t, '${tagSide}_phone_${tag}_6_remedial');
        nav.popUntil((r) => r.isFirst);
        await frames(t, 6);
        unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => DialectScreen(pack: p))));
        await frames(t, 10);
        expect(find.byKey(Key('dialect-${ja ? 'tehrani' : 'kansai'}')), findsOneWidget);
        await save(t, '${tagSide}_phone_${tag}_7_dialects');
        nav.popUntil((r) => r.isFirst);
        await frames(t, 4);
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('$tagSide: sensitive items show meaning, intensity and when it is OK (18+)', (t) async {
      CourseAge.debugSet(side, AgeGroup.adult);
      await boot(t, '/course', side, dark: true);
      final p = await pack(t, side);
      final l = p.lessons.firstWhere((l) => l.age == 14 && l.sens.isNotEmpty);
      final nav = Navigator.of(t.element(find.byType(Scaffold).last));
      unawaited(nav.push(MaterialPageRoute<void>(builder: (_) => LessonScreen(pack: p, lesson: l, side: side, maxAge: 18))));
      await frames(t, 12);
      await reveal(t, find.byKey(Key('sens-${l.sens.first.id}')));
      expect(find.byKey(Key('sens-${l.sens.first.id}')), findsOneWidget);
      await frames(t, 4);
      expect(find.textContaining(ja ? '5' : '۵'), findsWidgets);
      await save(t, '${tagSide}_phone_dark_8_sensitive');
    });
  }

  test('assistant gets the age group of the side', () {
    CourseAge.debugSet(AppSide.fa, AgeGroup.teen);
    expect(CourseAge.apiFieldFor(AppSide.fa), '14-17');
    expect(CourseAge.apiFieldFor(AppSide.ja), isNull);
  });
}
