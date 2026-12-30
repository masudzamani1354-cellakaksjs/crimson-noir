// Notifications for every section (2026-12-31): the newer types (streak, daily quest, word of the day, culture
// capsule, flashcard reviews, new content, app update), skip-when-done, the streak texts, once-only events, the
// permission / exact-alarm screen, tapped routes that exist on their side, and the Android parts (exact alarm with
// fallback, skipIfDone, streak) kept in step with Dart.
import 'dart:io';

import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/core/notify/section_notify.dart';
import 'package:crimson_noir/features/settings/notifications_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Pl implements NotifyPlatform {
  List<Map<String, dynamic>> plan = [];
  final List<Map<String, dynamic>> shown = [];
  bool allow = true, exact = true;
  int requests = 0, exactRequests = 0;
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
  Future<String?> launchRoute() async => null;
  @override
  void onOpen(void Function(String route) f) {}
  @override
  Future<void> show(Map<String, dynamic> n) async => shown.add(n);
  @override
  Future<bool> exactAllowed() async => exact;
  @override
  Future<bool> requestExact() async {
    exactRequests++;
    return exact;
  }
}

Future<Map<String, List<NotifyText>>> _texts(AppSide side) async => {
      for (final s in kNotifyAll) s: [NotifyText('$s {n}', 'body {n}')],
      'streak_alt': [const NotifyText('again', 'start again')],
    };

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SectionNotify.I.debugReset();
    AppSideController.I.debugSet(AppSide.fa);
  });
  tearDown(() {
    SectionNotify.I.debugReset();
    AppSideController.I.debugSet(AppSide.fa);
  });

  test('every type is listed once, with titles on both sides; the AI list is a subset', () {
    final ids = kNotifyAll;
    expect(ids.toSet().length, ids.length);
    for (final id in ['daily', 'streak', 'quest', 'wotd', 'capsule', 'reviews', 'packs', 'update', 'words', 'cooking', 'ency']) {
      expect(ids, contains(id));
    }
    for (final s in kNotifySections) {
      expect(ids, contains(s));
    }
    for (final s in kNotifyInfo) {
      expect(s.fa.trim(), isNotEmpty);
      expect(s.ja.trim(), isNotEmpty);
      expect(RegExp(r'[\u0600-\u06FF]').hasMatch(s.ja), isFalse, reason: 'ja title of ${s.id} is Japanese');
      expect(RegExp(r'[\u3040-\u30FF\u4E00-\u9FFF]').hasMatch(s.fa), isFalse, reason: 'fa title of ${s.id} is Persian');
    }
  });

  test('defaults: event types and reviews on, timed reminders off until the user turns them on', () async {
    for (final s in kNotifyInfo) {
      expect(await SectionNotify.I.isOn(AppSide.fa, s.id), s.kind != NotifyKind.daily, reason: s.id);
    }
  });

  test('plan: only timed sections; quest/streak carry skipIfDone; streak switches texts after a missed day', () async {
    final pl = _Pl();
    SectionNotify.I
      ..platformOverride = pl
      ..textsOverride = _texts;
    await SectionNotify.I.set(AppSide.fa, 'quest', true);
    await SectionNotify.I.set(AppSide.fa, 'streak', true);
    await SectionNotify.I.set(AppSide.fa, 'wotd', true);
    final bySection = {for (final it in pl.plan) it['section']: it};
    expect(bySection.keys.toSet(), {'quest', 'streak', 'wotd'}); // reviews / packs / update are not daily alarms
    expect(bySection['quest']!['skipIfDone'], SectionNotify.doneKey(AppSide.fa, 'quest'));
    expect(bySection['streak']!['skipIfDone'], SectionNotify.doneKey(AppSide.fa, 'streak'));
    expect(bySection['wotd']!.containsKey('skipIfDone'), isFalse);
    // no study day yet: the «start again» texts
    final s0 = bySection['streak']!;
    expect(s0['streakLast'], '0000-00-00');
    expect(resolveNotifyText(s0, (s0['texts'] as List).first as Map<String, dynamic>, DateTime(2026, 12, 31, 20)).body, 'start again');

    // studied yesterday and the day before → tonight: «2 days in a row»
    final p = await SharedPreferences.getInstance();
    await p.setStringList('notify.days.fa', ['2026-12-29', '2026-12-30']);
    final (n, last) = await SectionNotify.I.streak(AppSide.fa);
    expect((n, last), (2, '2026-12-30'));
    await SectionNotify.I.reschedule();
    final s1 = pl.plan.firstWhere((it) => it['section'] == 'streak');
    expect(s1['nText'], '۲'); // Persian digits on the Persian side
    final t = resolveNotifyText(s1, (s1['texts'] as List).first as Map<String, dynamic>, DateTime(2026, 12, 31, 20));
    expect(t.title, 'streak ۲');
    expect(t.body, 'body ۲');
    // two days later the run is broken
    expect(resolveNotifyText(s1, (s1['texts'] as List).first as Map<String, dynamic>, DateTime(2027, 1, 2, 20)).body, 'start again');
  });

  test('markDone / markStudied write today\'s date where Android reads it (flutter.<key>), once a day', () async {
    SectionNotify.I.textsOverride = _texts;
    await SectionNotify.I.markDone(AppSide.ja, 'quest');
    await SectionNotify.I.markStudied(AppSide.ja);
    await SectionNotify.I.markStudied(AppSide.ja);
    final p = await SharedPreferences.getInstance();
    final today = notifyDayKey(DateTime.now());
    expect(p.getString(SectionNotify.doneKey(AppSide.ja, 'quest')), today);
    expect(p.getString(SectionNotify.doneKey(AppSide.ja, 'streak')), today);
    expect(p.getStringList('notify.days.ja'), [today]);
    expect(p.getString(SectionNotify.doneKey(AppSide.fa, 'quest')), isNull); // sides are separate
    expect(notifyDayKey(DateTime(2027, 3, 4)), '2027-03-04');
  });

  test('events: posted at once, only when switched on, a once-key never repeats, side language', () async {
    final pl = _Pl();
    SectionNotify.I.platformOverride = pl;
    expect(await SectionNotify.I.event(AppSide.fa, 'update', const NotifyText('نسخه‌ی تازه', 'x'), once: 'b40'), isTrue);
    expect(await SectionNotify.I.event(AppSide.fa, 'update', const NotifyText('نسخه‌ی تازه', 'x'), once: 'b40'), isFalse);
    expect(pl.shown.single['section'], 'update');
    expect(pl.shown.single['channel'], 'نسخه‌ی تازه‌ی برنامه');
    await SectionNotify.I.set(AppSide.ja, 'packs', false);
    expect(await SectionNotify.I.event(AppSide.ja, 'packs', const NotifyText('新しい', 'x'), once: 'p1'), isFalse);
    expect(await SectionNotify.I.event(AppSide.fa, 'packs', const NotifyText('محتوای تازه', 'x'), once: 'p1'), isTrue);
    expect(pl.shown.last['route'], '/packs');
    expect(pl.shown.last['channel'], 'محتوای تازه');
  });

  test('new content: one notification for a burst of packs, only packs of the current side', () async {
    final pl = _Pl();
    SectionNotify.I
      ..platformOverride = pl
      ..textsOverride = _texts;
    final (fa1, ja1) = notifyPackLabel('cooking_fa');
    SectionNotify.I.packsArrived(fa1, ja1, once: 'cooking_fa.v3');
    final (fa2, ja2) = notifyPackLabel('slang-ja');
    SectionNotify.I.packsArrived(fa2, ja2, once: 'slang-ja.v9');
    final (fa3, ja3) = notifyPackLabel('cooking_ja'); // the Japanese side's pack: not announced on the Persian side
    SectionNotify.I.packsArrived(fa3, ja3, once: 'cooking_ja.v2');
    await Future<void>.delayed(const Duration(milliseconds: 3300));
    expect(pl.shown, hasLength(1));
    expect(pl.shown.single['body'], 'آشپزی و شیرینی، اصطلاحات');
    expect(notifyPackForSide('course_ja', AppSide.fa), isTrue);
    expect(notifyPackForSide('course_ja', AppSide.ja), isFalse);
    expect(notifyPackForSide('culture', AppSide.ja), isTrue);
  });

  test('reviews switch is the flashcards\' reminder setting', () async {
    bool? told;
    SectionNotify.reviewsChanged = (v) => told = v;
    SectionNotify.I.platformOverride = _Pl();
    SectionNotify.I.textsOverride = _texts;
    expect(await SectionNotify.I.isOn(AppSide.fa, 'reviews'), isTrue);
    await SectionNotify.I.set(AppSide.fa, 'reviews', false);
    expect(told, isFalse);
    expect((await SharedPreferences.getInstance()).getBool('srs.remind'), isFalse);
    SectionNotify.reviewsChanged = null;
  });

  test('bundled texts: word of the day and culture capsule for both sides, quest/streak in the side\'s language', () async {
    final fa = await notifyTexts(AppSide.fa);
    final ja = await notifyTexts(AppSide.ja);
    for (final m in [fa, ja]) {
      expect(m['wotd'], hasLength(14));
      expect(m['capsule'], isNotEmpty);
      expect(m['quest'], isNotEmpty);
      expect(m['streak']!.every((t) => t.body.contains('{n}')), isTrue);
      expect(m['streak_alt'], isNotEmpty);
    }
    // fa side: Japanese words explained in Persian; ja side: Persian words explained in Japanese (no ruby markup)
    expect(fa['wotd']!.every((t) => t.title.startsWith('واژه‌ی روز')), isTrue);
    expect(ja['wotd']!.every((t) => t.title.startsWith('今日の単語')), isTrue);
    expect(ja['wotd']!.any((t) => RegExp(r'[\u0600-\u06FF]').hasMatch(t.title)), isTrue);
    for (final t in [...ja['wotd']!, ...ja['capsule']!, ...fa['wotd']!]) {
      expect(t.title.contains('《') || t.body.contains('《'), isFalse, reason: t.title);
    }
    expect(RegExp(r'[\u0600-\u06FF]').hasMatch(ja['quest']!.first.body), isFalse);
  });

  test('every notification opens a page that exists and is allowed on its side', () {
    final router = buildRouter(initialLocation: '/');
    for (final s in kNotifyInfo) {
      for (final ja in [false, true]) {
        final route = s.route(ja);
        final m = router.configuration.findMatch(Uri.parse(route));
        expect(m.isError || m.isEmpty, isFalse, reason: '${s.id} → $route');
        expect(SideFeatures.allowed(route, ja ? AppSide.ja : AppSide.fa), isTrue, reason: '${s.id} → $route');
      }
    }
    router.dispose();
  });

  test('Android: exact alarm with a Doze-safe fallback, skipIfDone and streak texts, exact-permission page', () {
    final kt = File('android/app/src/main/kotlin/com/crimsonnoir/crimson_noir/SectionNotify.kt').readAsStringSync();
    for (final s in ['setExactAndAllowWhileIdle', 'setAndAllowWhileIdle', 'canScheduleExactAlarms', 'skipIfDone', 'FlutterSharedPreferences', 'flutter.\$key', 'streakLast', 'textsAlt', 'nText', 'SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED', 'fun show(']) {
      expect(kt, contains(s), reason: s);
    }
    final main = File('android/app/src/main/kotlin/com/crimsonnoir/crimson_noir/MainActivity.kt').readAsStringSync();
    for (final s in ['"show"', '"requestExact"', 'REQUEST_SCHEDULE_EXACT_ALARM', '"exact"']) {
      expect(main, contains(s), reason: s);
    }
    final rr = File('android/app/src/main/kotlin/com/crimsonnoir/crimson_noir/ReviewReminderReceiver.kt').readAsStringSync();
    expect(rr, contains('SectionNotify.armAt'));
    expect(rr, contains('EXTRA_ROUTE'));
    final m = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(m, contains('android.permission.SCHEDULE_EXACT_ALARM'));
    expect(m, contains('android.app.action.SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED'));
  });

  group('screen', () {
    Widget host(Widget child, {bool ja = false}) => MaterialApp(
          theme: CNTheme.dark(),
          builder: (c, w) => Directionality(textDirection: ja ? TextDirection.ltr : TextDirection.rtl, child: w!),
          home: child,
        );

    testWidgets('lists every type; no time row for event types; allow button when the system refuses', (t) async {
      final pl = _Pl()..allow = false;
      SectionNotify.I
        ..platformOverride = pl
        ..textsOverride = _texts;
      // a tall window: every card is built without scrolling
      t.view.physicalSize = const Size(1080, 9000);
      t.view.devicePixelRatio = 3;
      addTearDown(t.view.reset);
      await t.pumpWidget(host(const NotificationsScreen()));
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const Key('notify-not-allowed')), findsOneWidget);
      await t.tap(find.byKey(const Key('notify-allow')));
      await t.pump();
      expect(pl.requests, 1);
      await t.pump(const Duration(milliseconds: 300));
      for (final s in kNotifyInfo) {
        expect(find.byKey(Key('notify-${s.id}')), findsOneWidget, reason: s.id);
        if (s.kind != NotifyKind.daily) expect(find.byKey(Key('notify-time-${s.id}')), findsNothing, reason: s.id);
      }
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    });

    testWidgets('exact alarms refused + a timed reminder on → the «alarms & reminders» row opens the system page', (t) async {
      final pl = _Pl()..exact = false;
      SectionNotify.I
        ..platformOverride = pl
        ..textsOverride = _texts;
      await SectionNotify.I.set(AppSide.ja, 'daily', true);
      AppSideController.I.debugSet(AppSide.ja);
      await t.pumpWidget(host(AppSideScope(child: const NotificationsScreen()), ja: true));
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const Key('notify-exact')), findsOneWidget);
      expect(find.byKey(const Key('notify-time-daily')), findsOneWidget);
      await t.tap(find.byKey(const Key('notify-exact-open')));
      await t.pump();
      expect(pl.exactRequests, 1);
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    });
  });
}
