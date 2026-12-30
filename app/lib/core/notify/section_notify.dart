// Local notifications for every section («یادآورها» / 「お知らせ」), separate on each side:
//   daily        — a short study reminder
//   course       — the next lesson of «صفر تا صد» / 「ゼロから」
//   words        — review the words you saved (flashcards)
//   academy      — kana / kanji writing (fa side) · Persian letters (ja side)
//   slang        — a slang word of the day (everyday categories only, so nothing crude lands on a lock screen)
//   proverbs     — a proverb of the day
//   cooking      — a dish or sweet of the day
//   ency         — an encyclopedia article of the day
//   conversation — a nudge to practise speaking
//   streak       — keep the run of study days going (skipped on a day the user already studied)
//   quest        — the daily 5-minute quest (skipped once it is done today)
//   wotd         — a word of the day from the course (Japanese word on the fa side, Persian word on the ja side)
//   capsule      — a culture capsule of the day (Japan on the fa side, Iran on the ja side)
//   reviews      — flashcards due (SRS; fires when the next card falls due — study/review_reminder.dart)
//   packs        — new content downloaded (posted once per update, no time)
//   update       — a new app version is available (posted once per build, no time)
// Each section has its own switch and time. The whole plan goes to Android (SectionNotify.kt) which keeps it,
// fires once a day per section with a text from a 14-day rotation, re-arms after a reboot / update / clock
// change, and opens the section when tapped. Android 13+ asks for POST_NOTIFICATIONS from the screen.
// Linux: while the app runs, a timer shows the text with `notify-send`. Windows: shown inside the app while it
// runs (no system toast here). Texts are taken from the bundled content, as written (no translation).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../mode/app_side.dart';
import '../off_main.dart';
import '../platform/desktop.dart';

/// Section ids the AI's `notify` action may switch (backend/src/assistant.ts NOTIFY_SECTIONS has the same list).
const kNotifySections = ['daily', 'course', 'words', 'academy', 'slang', 'proverbs', 'cooking', 'ency', 'conversation'];

/// Every notification type of the screen (the AI's list plus the newer ones, switched from the screen).
List<String> get kNotifyAll => [for (final s in kNotifyInfo) s.id];

/// daily: one alarm a day at the chosen time · reviews: when SRS cards fall due · event: posted at once when it
/// happens (new content, app update).
enum NotifyKind { daily, reviews, event }

class NotifySection {
  const NotifySection(this.id, this.fa, this.ja, this.routeFa, this.routeJa, this.hour, this.minute,
      {this.kind = NotifyKind.daily, this.skipWhenDone = false, this.defaultOn = false, this.hintFa = '', this.hintJa = ''});
  final String id, fa, ja, routeFa, routeJa;
  final int hour, minute;
  final NotifyKind kind;

  /// The reminder is skipped on a day the user already did it ([SectionNotify.markDone]).
  final bool skipWhenDone;
  final bool defaultOn;
  final String hintFa, hintJa;
  String hint(bool jaSide) => jaSide ? hintJa : hintFa;
  String title(bool jaSide) => jaSide ? ja : fa;
  String route(bool jaSide) => jaSide ? routeJa : routeFa;
}

const kNotifyInfo = <NotifySection>[
  NotifySection('daily', 'یادآور روزانه‌ی درس', '毎日《まいにち》の勉強《べんきょう》', '/', '/', 19, 0),
  NotifySection('course', 'درس بعدی «صفر تا صد»', '「ゼロから」の次《つぎ》のレッスン', '/course', '/course', 18, 30),
  NotifySection('words', 'مرور واژه‌های ذخیره‌شده', '保存《ほぞん》した言葉《ことば》の復習《ふくしゅう》', '/study', '/study', 20, 0),
  NotifySection('academy', 'آکادمی (نوشتن حروف)', 'ペルシア文字《もじ》', '/academy', '/academy', 17, 30),
  NotifySection('slang', 'اصطلاح روز', '今日《きょう》のスラング', '/slang', '/slang', 13, 0),
  NotifySection('proverbs', 'ضرب‌المثل روز', '今日のことわざ', '/proverbs', '/proverbs', 9, 0),
  NotifySection('cooking', 'غذا یا شیرینی روز', '今日の料理《りょうり》・お菓子《かし》', '/learn/cooking', '/ja/learn/cooking', 12, 0),
  NotifySection('ency', 'مقاله‌ی روز دانشنامه', '今日の事典《じてん》の記事《きじ》', '/learn/ency', '/ja/learn/ency', 21, 0),
  NotifySection('conversation', 'تمرین مکالمه', '会話《かいわ》の練習《れんしゅう》', '/conversation', '/conversation', 16, 0),
  NotifySection('streak', 'روزهای پشت سر هم', '連続《れんぞく》学習《がくしゅう》', '/course', '/course', 20, 30,
      skipWhenDone: true, hintFa: 'اگر امروز تمرین کرده باشی، نمی‌آید.', hintJa: '今日《きょう》もう勉強《べんきょう》したら、届《とど》きません。'),
  NotifySection('quest', 'مأموریت روزانه', '今日《きょう》のクエスト', '/course', '/course', 18, 0,
      skipWhenDone: true, hintFa: 'وقتی مأموریت امروز انجام شده باشد، نمی‌آید.', hintJa: '今日のクエストが終《お》わっていたら、届きません。'),
  NotifySection('wotd', 'واژه‌ی روز', '今日の単語《たんご》', '/course', '/course', 10, 0),
  NotifySection('capsule', 'کپسول فرهنگی روز', '今日の文化《ぶんか》カプセル', '/learn/culture', '/ja/learn/culture', 11, 0),
  NotifySection('reviews', 'مرور کارت‌ها (وقتی موعدشان برسد)', '復習《ふくしゅう》カード（時間《じかん》になったら）', '/study', '/study', 0, 0,
      kind: NotifyKind.reviews, defaultOn: true, hintFa: 'وقتی کارت‌های مرور آماده شوند، بین ۹ صبح تا ۹ شب.', hintJa: '復習カードの時間になったら（9時〜21時）。'),
  NotifySection('packs', 'محتوای تازه', '新《あたら》しいコンテンツ', '/packs', '/packs', 0, 0,
      kind: NotifyKind.event, defaultOn: true, hintFa: 'وقتی بسته‌ی تازه‌ای دانلود شد، یک بار.', hintJa: '新しいパックが届《とど》いたとき、1回《かい》だけ。'),
  NotifySection('update', 'نسخه‌ی تازه‌ی برنامه', 'アプリの新しいバージョン', '/', '/', 0, 0,
      kind: NotifyKind.event, defaultOn: true, hintFa: 'وقتی نسخه‌ی تازه آماده شد، یک بار.', hintJa: '新しいバージョンが出《で》たとき、1回だけ。'),
];

NotifySection notifyInfo(String id) => kNotifyInfo.firstWhere((s) => s.id == id);

/// One notification text.
class NotifyText {
  const NotifyText(this.title, this.body);
  final String title, body;
  Map<String, String> toJson() => {'title': title, 'body': body};
}

/// The platform part (tests replace it).
abstract class NotifyPlatform {
  Future<bool> enabled();
  Future<bool> request();
  Future<void> setPlan(List<Map<String, dynamic>> plan);
  Future<String?> launchRoute();
  void onOpen(void Function(String route) f);

  /// Posts one notification now ([NotifyKind.event] sections).
  Future<void> show(Map<String, dynamic> n);

  /// Exact alarms allowed (Android 12+ «Alarms & reminders»; true elsewhere).
  Future<bool> exactAllowed();

  /// Opens the system page that allows exact alarms; true when they already are.
  Future<bool> requestExact();
}

class AndroidNotifyPlatform implements NotifyPlatform {
  static const _ch = MethodChannel('crimson_noir/notify');
  @override
  Future<bool> enabled() async => (await _ch.invokeMapMethod<String, Object?>('status'))?['enabled'] == true;
  @override
  Future<bool> request() async => await _ch.invokeMethod<bool>('request') ?? false;
  @override
  Future<void> setPlan(List<Map<String, dynamic>> plan) => _ch.invokeMethod('setPlan', {'plan': jsonEncode(plan)});
  @override
  Future<String?> launchRoute() => _ch.invokeMethod<String>('launchRoute');
  @override
  void onOpen(void Function(String route) f) => _ch.setMethodCallHandler((c) async {
        if (c.method == 'open' && c.arguments is String) f(c.arguments as String);
      });
  @override
  Future<void> show(Map<String, dynamic> n) => _ch.invokeMethod('show', n);
  @override
  Future<bool> exactAllowed() async => (await _ch.invokeMapMethod<String, Object?>('status'))?['exact'] != false;
  @override
  Future<bool> requestExact() async => await _ch.invokeMethod<bool>('requestExact') ?? true;
}

/// Desktop: timers while the app runs; Linux shows them with notify-send, others through [inApp].
class DesktopNotifyPlatform implements NotifyPlatform {
  final List<Timer> _timers = [];
  void Function(NotifyText t, String route)? inApp;
  @override
  Future<bool> enabled() async => true;
  @override
  Future<bool> request() async => true;
  @override
  Future<void> setPlan(List<Map<String, dynamic>> plan) async {
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    for (final it in plan) {
      void arm() {
        final now = DateTime.now();
        var at = DateTime(now.year, now.month, now.day, it['hour'] as int, it['minute'] as int);
        if (!at.isAfter(now.add(const Duration(seconds: 30)))) at = at.add(const Duration(days: 1));
        _timers.add(Timer(at.difference(now), () async {
          final texts = (it['texts'] as List).cast<Map<String, dynamic>>();
          final skip = it['skipIfDone'] as String?;
          var skipped = false;
          if (skip != null) {
            try {
              final p = await SharedPreferences.getInstance();
              await p.reload();
              skipped = p.getString(skip) == notifyDayKey(DateTime.now());
            } catch (_) {}
          }
          if (texts.isNotEmpty && !skipped) {
            final t = resolveNotifyText(it, texts[notifyDayIndex(DateTime.now(), texts.length)], DateTime.now());
            await _post(t, it['route'] as String);
          }
          arm();
        }));
      }

      arm();
    }
  }

  Future<void> _post(NotifyText nt, String route) async {
    if (hostOs == 'linux') {
      try {
        await Process.run('notify-send', ['-a', 'Crimson Noir', nt.title, nt.body]);
        return;
      } catch (_) {}
    }
    inApp?.call(nt, route);
  }

  @override
  Future<String?> launchRoute() async => null;
  @override
  void onOpen(void Function(String route) f) {}
  @override
  Future<void> show(Map<String, dynamic> n) => _post(NotifyText('${n['title']}', '${n['body']}'), '${n['route'] ?? '/'}');
  @override
  Future<bool> exactAllowed() async => true;
  @override
  Future<bool> requestExact() async => true;
}

/// Local date as the Kotlin side writes / compares it (yyyy-MM-dd).
String notifyDayKey(DateTime t) => '${t.year.toString().padLeft(4, '0')}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

/// The text to show for a plan item on day [now]; the streak item switches to its «start again» texts when the last
/// study day was not yesterday, and fills {n} with the run length (same rule as SectionNotify.kt).
NotifyText resolveNotifyText(Map<String, dynamic> item, Map<String, dynamic> t, DateTime now) {
  var title = '${t['title']}', body = '${t['body']}';
  final last = item['streakLast'] as String?;
  if (last != null) {
    final y = now.subtract(const Duration(days: 1));
    final alt = (item['textsAlt'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    if (last != notifyDayKey(DateTime(y.year, y.month, y.day)) && alt.isNotEmpty) {
      final a = alt[notifyDayIndex(now, alt.length)];
      title = '${a['title']}';
      body = '${a['body']}';
    }
    final n = '${item['nText'] ?? ''}';
    title = title.replaceAll('{n}', n);
    body = body.replaceAll('{n}', n);
  }
  return NotifyText(title, body);
}

/// Same rotation as SectionNotify.kt: days since the epoch (UTC) modulo the number of texts.
int notifyDayIndex(DateTime t, int n) => n <= 0 ? 0 : (t.toUtc().millisecondsSinceEpoch ~/ 86400000) % n;

class SectionNotify extends ChangeNotifier {
  SectionNotify._();
  static final SectionNotify I = SectionNotify._();

  NotifyPlatform? platformOverride;
  NotifyPlatform? _platform;
  NotifyPlatform? get platform {
    if (platformOverride != null) return platformOverride;
    if (kIsWeb) return null;
    if (_platform != null) return _platform;
    try {
      if (Platform.isAndroid) return _platform = AndroidNotifyPlatform();
      if (isDesktop) return _platform = DesktopNotifyPlatform();
    } catch (_) {}
    return null;
  }

  /// Tests: the content used for the texts (else the bundled packs).
  Future<Map<String, List<NotifyText>>> Function(AppSide side)? textsOverride;

  SharedPreferences? _p;
  Future<SharedPreferences> get _prefs async => _p ??= await SharedPreferences.getInstance();

  String _k(AppSide s, String id, String what) => 'notify.${s.name}.$id.$what';

  /// The flashcard reminder's switch is the flashcards' own setting (srs.remind, shared by both sides).
  static const reviewsPref = 'srs.remind';

  /// Tells the flashcard module that the reviews switch changed (set by study_entry.dart).
  static void Function(bool on)? reviewsChanged;

  Future<bool> isOn(AppSide side, String id) async {
    final p = await _prefs;
    if (id == 'reviews') return p.getBool(reviewsPref) ?? true;
    return p.getBool(_k(side, id, 'on')) ?? notifyInfo(id).defaultOn;
  }

  /// SharedPreferences key holding the local date the user last did [id] on [side] (read by SectionNotify.kt as
  /// "flutter." + key, so a reminder is skipped on a day it is already done).
  static String doneKey(AppSide side, String id) => 'notify.done.${side.name}.$id';
  static String _daysKey(AppSide side) => 'notify.days.${side.name}';

  /// Marks [id] (quest …) done today on [side].
  Future<void> markDone(AppSide side, String id) async {
    try {
      final p = await _prefs;
      final today = notifyDayKey(DateTime.now());
      if (p.getString(doneKey(side, id)) == today) return;
      await p.setString(doneKey(side, id), today);
    } catch (_) {}
  }

  /// The user studied today on [side] (a lesson stage, a review, a quest, a game …): keeps the streak reminder
  /// quiet today and extends the run of study days. Cheap after the first call of the day.
  Future<void> markStudied(AppSide side) async {
    try {
      final p = await _prefs;
      final today = notifyDayKey(DateTime.now());
      if (p.getString(doneKey(side, 'streak')) == today) return;
      await p.setString(doneKey(side, 'streak'), today);
      final days = [...(p.getStringList(_daysKey(side)) ?? const <String>[]).where((d) => d != today), today];
      await p.setStringList(_daysKey(side), days.length > 400 ? days.sublist(days.length - 400) : days);
      if (await isOn(side, 'streak')) unawaited(reschedule());
    } catch (_) {}
  }

  /// Consecutive study days ending on the last study day, and that day (null when none yet).
  Future<(int, String?)> streak(AppSide side) async {
    final days = ((await _prefs).getStringList(_daysKey(side)) ?? const <String>[]).toSet();
    if (days.isEmpty) return (0, null);
    final last = (days.toList()..sort()).last;
    final parts = last.split('-').map(int.parse).toList();
    var d = DateTime(parts[0], parts[1], parts[2]);
    var n = 0;
    while (days.contains(notifyDayKey(d))) {
      n++;
      d = DateTime(d.year, d.month, d.day - 1);
    }
    return (n, last);
  }
  Future<(int, int)> timeOf(AppSide side, String id) async {
    final p = await _prefs;
    final d = notifyInfo(id);
    return (p.getInt(_k(side, id, 'h')) ?? d.hour, p.getInt(_k(side, id, 'm')) ?? d.minute);
  }

  /// Turns a section on/off (on Android 13+ the first «on» asks for the permission). Returns false when the
  /// system does not allow notifications (the switch is kept, the screen shows how to allow them).
  Future<bool> set(AppSide side, String id, bool on) async {
    if (!kNotifyAll.contains(id)) return false;
    if (id == 'reviews') {
      await (await _prefs).setBool(reviewsPref, on);
      reviewsChanged?.call(on);
    } else {
      await (await _prefs).setBool(_k(side, id, 'on'), on);
    }
    var allowed = true;
    if (on) allowed = await (platform?.request() ?? Future.value(true)).catchError((_) => false);
    await reschedule();
    notifyListeners();
    return allowed;
  }

  Future<void> setTime(AppSide side, String id, int hour, int minute) async {
    final p = await _prefs;
    await p.setInt(_k(side, id, 'h'), hour.clamp(0, 23));
    await p.setInt(_k(side, id, 'm'), minute.clamp(0, 59));
    await reschedule();
    notifyListeners();
  }

  Future<bool> systemAllowed() async => await (platform?.enabled() ?? Future.value(true)).catchError((_) => false);

  /// Exact alarms allowed (Android 12+; when not, reminders still come, a few minutes late at most).
  Future<bool> exactAllowed() async => await (platform?.exactAllowed() ?? Future.value(true)).catchError((_) => true);
  Future<bool> requestExact() async => await (platform?.requestExact() ?? Future.value(true)).catchError((_) => true);

  /// Posts an [NotifyKind.event] notification now (when its switch is on). [once]: a key that is posted only once
  /// ever (a build number, a pack version), so a restart never repeats it.
  Future<bool> event(AppSide side, String id, NotifyText t, {String? route, String? once}) async {
    final pl = platform;
    if (pl == null || !await isOn(side, id)) return false;
    final p = await _prefs;
    if (once != null) {
      final k = 'notify.once.$id.$once';
      if (p.getBool(k) == true) return false;
      await p.setBool(k, true);
    }
    final s = notifyInfo(id);
    final ja = side == AppSide.ja;
    try {
      await pl.show({
        'id': 100 + kNotifyAll.indexOf(id),
        'section': id,
        'channel': rubyBase(s.title(ja)),
        'title': rubyBase(t.title),
        'body': rubyBase(t.body),
        'route': route ?? s.route(ja),
      });
      return true;
    } catch (e) {
      debugPrint('[notify] not shown: $e');
      return false;
    }
  }

  final List<String> _arrived = [];
  Timer? _arrivedTimer;

  /// New content was downloaded ([label] = the pack's name on this side): one notification for a burst of packs.
  void packsArrived(String labelFa, String labelJa, {required String once}) {
    _textCache.clear(); // the daily texts are taken from the content: build them again
    if (platform == null || !notifyPackForSide(once.split('.v').first, AppSideController.I.value)) return;
    final ja = AppSideController.I.value == AppSide.ja;
    _arrived.add(ja ? labelJa : labelFa);
    _onceKeys.add(once);
    _arrivedTimer?.cancel();
    _arrivedTimer = Timer(const Duration(seconds: 3), () {
      final names = _arrived.toSet().join(ja ? '、' : '، ');
      final key = (_onceKeys.toList()..sort()).join('+');
      _arrived.clear();
      _onceKeys.clear();
      unawaited(event(
        AppSideController.I.value,
        'packs',
        ja ? NotifyText('新しいコンテンツが届きました', names) : NotifyText('محتوای تازه رسید', names),
        once: key,
      ));
      unawaited(reschedule());
    });
  }

  final Set<String> _onceKeys = {};

  /// The plan for the CURRENT side (the other side's switches stay saved for when the user switches back).
  Future<List<Map<String, dynamic>>> buildPlan(AppSide side) async {
    final texts = await (textsOverride ?? _cachedTexts)(side);
    final ja = side == AppSide.ja;
    final plan = <Map<String, dynamic>>[];
    for (final (i, s) in kNotifyInfo.indexed) {
      if (s.kind != NotifyKind.daily) continue;
      if (!await isOn(side, s.id)) continue;
      final (h, m) = await timeOf(side, s.id);
      final ts = texts[s.id] ?? const <NotifyText>[];
      if (ts.isEmpty) continue;
      final item = <String, dynamic>{
        'id': i + 1,
        'section': s.id,
        'hour': h,
        'minute': m,
        'channel': rubyBase(s.title(ja)),
        'route': s.route(ja),
        'texts': [for (final t in ts) t.toJson()],
        if (s.skipWhenDone) 'skipIfDone': doneKey(side, s.id),
      };
      if (s.id == 'streak') {
        final (n, last) = await streak(side);
        item['streakLast'] = last ?? '0000-00-00';
        item['nText'] = ja ? '$n' : _faDigits('$n');
        item['textsAlt'] = [for (final t in texts['streak_alt'] ?? const <NotifyText>[]) t.toJson()];
      }
      plan.add(item);
    }
    return plan;
  }

  /// Sends the current side's plan to the platform (after a switch, a time change, a side change, app start).
  Future<void> reschedule() async {
    final pl = platform;
    if (pl == null) return;
    try {
      await pl.setPlan(await buildPlan(AppSideController.I.value));
    } catch (e) {
      debugPrint('[notify] plan not set: $e');
    }
  }

  /// App start: re-sends the plan (texts refresh with newly downloaded content) and routes a tapped notification.
  Future<void> start(void Function(String route) open) async {
    final pl = platform;
    if (pl == null) return;
    pl.onOpen(open);
    unawaited(reschedule());
    try {
      final r = await pl.launchRoute();
      if (r != null && r.isNotEmpty) open(r);
    } catch (_) {}
  }

  // the texts come from MB-sized packs: built once per side (again after new content arrives)
  final Map<AppSide, Future<Map<String, List<NotifyText>>>> _textCache = {};
  Future<Map<String, List<NotifyText>>> _cachedTexts(AppSide side) => _textCache.putIfAbsent(side, () {
        final f = notifyTexts(side);
        f.then((_) {}, onError: (Object _) {
          _textCache.remove(side);
        });
        return f;
      });

  @visibleForTesting
  void debugReset() {
    platformOverride = null;
    textsOverride = null;
    _p = null;
    _textCache.clear();
    _arrived.clear();
    _onceKeys.clear();
    _arrivedTimer?.cancel();
  }
}

// ----------------------------------------------------------------------------------------------- texts

Future<Map<String, dynamic>?> _json(String asset) async {
  try {
    return (await OffMain.decodeJson(await rootBundle.loadString(asset, cache: false))) as Map<String, dynamic>;
  } catch (_) {
    return null;
  }
}

List<Map<String, dynamic>> _entries(Map<String, dynamic>? j, String key) => [for (final e in (j?[key] as List? ?? const [])) if (e is Map) e.cast<String, dynamic>()];

/// 14 texts per section from the bundled content, picked with a fixed seed (the same list every day until the
/// content changes). Slang: everyday categories only (youth / colloquial / net / school / street), never the insult
/// or sexual categories, because a notification can show on a lock screen.
Future<Map<String, List<NotifyText>>> notifyTexts(AppSide side) async {
  final ja = side == AppSide.ja;
  final rnd = Random(1229);
  List<T> pick<T>(List<T> l, int n) => (List<T>.of(l)..shuffle(rnd)).take(n).toList();
  final out = <String, List<NotifyText>>{};
  out['daily'] = [
    for (final b in ja
        ? const ['5分だけペルシア語をやってみませんか？', '今日の1文、声に出して読んでみましょう。', '少しずつで大丈夫。今日も続けましょう！']
        : const ['فقط ۵ دقیقه ژاپنی؟ همین الان شروع کن.', 'امروز یک جمله‌ی ژاپنی را بلند بخوان.', 'کم‌کم ولی هر روز؛ امروز هم ادامه بده!'])
      NotifyText(ja ? 'Crimson Noir' : 'Crimson Noir', b),
  ];
  out['course'] = [NotifyText(ja ? 'ゼロから学ぶペルシア語' : 'آموزش صفر تا صد', ja ? '次のレッスンが待っています。' : 'درس بعدی منتظر توست.')];
  out['words'] = [NotifyText(ja ? '言葉の復習' : 'مرور واژه‌ها', ja ? '保存した言葉をカードで復習しましょう。' : 'واژه‌های ذخیره‌شده‌ات را با کارت‌ها مرور کن.')];
  out['academy'] = [NotifyText(ja ? 'ペルシア文字' : 'آکادمی', ja ? '今日は文字を1つ書いてみましょう。' : 'امروز یک حرف یا کانجی را با انگشت بنویس.')];
  out['conversation'] = [NotifyText(ja ? '会話の練習' : 'تمرین مکالمه', ja ? '声で1分だけ話してみませんか？' : 'یک دقیقه با صدا حرف بزن؛ تلفظت بهتر می‌شود.')];

  // streak ({n} = the run of study days, filled at fire time) and its «start again» texts after a missed day
  out['streak'] = [
    for (final b in ja
        ? const ['{n}日連続で勉強中！今日もちょっとだけやって、記録を伸ばしましょう。', '連続{n}日。今日の1問で記録がつながります。', '{n}日続いています。5分だけ、今日も！']
        : const ['{n} روز پشت سر هم تمرین کرده‌ای! امروز هم کمی تمرین کن تا رشته نشکند.', 'رشته‌ی {n} روزه‌ات منتظر امروز است؛ یک تمرین کوتاه کافی است.', '{n} روز پیوسته! فقط ۵ دقیقه، امروز هم.'])
      NotifyText(ja ? '連続学習' : 'روزهای پشت سر هم', b),
  ];
  out['streak_alt'] = [
    for (final b in ja
        ? const ['今日からまた始めましょう。1日目は5分で十分です。', '新しい連続記録、今日の1問から。']
        : const ['از امروز دوباره شروع کن؛ روز اول با ۵ دقیقه هم حساب است.', 'یک رشته‌ی تازه، با یک تمرین امروز.'])
      NotifyText(ja ? '連続学習' : 'روزهای پشت سر هم', b),
  ];
  out['quest'] = [
    for (final b in ja
        ? const ['今日の5分クエストがまだです。単語を少し復習しましょう。', '今日のクエスト、まだ間に合います！', '5分で終わる今日のクエストが待っています。']
        : const ['مأموریت ۵ دقیقه‌ای امروز هنوز مانده؛ چند واژه مرور کن.', 'هنوز به مأموریت امروز می‌رسی!', 'مأموریت امروز فقط ۵ دقیقه است.'])
      NotifyText(ja ? '今日のクエスト' : 'مأموریت روزانه', b),
  ];

  // word of the day: words of the course (everyday lessons, age 0), as recorded there (reading + meaning)
  final course = await _json(ja ? 'assets/content/course_fa.json' : 'assets/content/course_ja.json');
  final words = <Map<String, dynamic>>[
    for (final lv in _entries(course, 'levels'))
      for (final ch in _entries(lv, 'chapters'))
        for (final u in _entries(ch, 'units'))
          for (final l in _entries(u, 'lessons'))
            if ((l['age'] as int? ?? 0) == 0)
              for (final w in _entries(l, 'w'))
                if ('${w['t'] ?? ''}'.isNotEmpty && '${w['m'] ?? ''}'.isNotEmpty) w,
  ];
  out['wotd'] = [
    for (final w in pick(words, 14))
      ja
          ? NotifyText('今日の単語：${w['t']}', '${'${w['r'] ?? ''}'.isEmpty ? '' : '${w['r']} — '}${rubyBase('${w['m']}')}')
          : NotifyText('واژه‌ی روز: ${rubyBase('${w['t']}')}', '${[if ('${w['k'] ?? ''}'.isNotEmpty) w['k'], if ('${w['r'] ?? ''}'.isNotEmpty) w['r']].join(' · ')} — ${w['m']}'),
  ];

  // culture capsule: Japan on the Persian side, Iran on the Japanese side (culture.json, sourced)
  final culture = await _json('assets/content/culture.json');
  out['capsule'] = [
    for (final t in pick(_entries(culture, 'topics'), 14))
      if ('${t[ja ? 'title_ja' : 'title_fa'] ?? ''}'.isNotEmpty)
        ja
            ? NotifyText('文化カプセル：${rubyBase('${t['title_ja']}')}', _short(rubyBase('${t['iran_ja'] ?? ''}')))
            : NotifyText('کپسول فرهنگی: ${t['title_fa']}', _short('${t['japan_fa'] ?? ''}')),
  ];

  final slang = await _json(ja ? 'assets/content/slang_fa.json' : 'assets/content/slang_ja.json');
  const everyday = {'youth', 'colloquial', 'colloq', 'net', 'school', 'street'};
  out['slang'] = [
    for (final e in pick([for (final e in _entries(slang, 'entries')) if (everyday.contains(e['cat'])) e], 14))
      ja ? NotifyText('今日のスラング：${e['word']}', '${e['ja'] ?? ''}') : NotifyText('اصطلاح روز: ${e['word']}', '${e['fa'] ?? ''}'),
  ];
  final prov = await _json(ja ? 'assets/content/proverb_fa.json' : 'assets/content/proverb_ja.json');
  out['proverbs'] = [
    for (final e in pick(_entries(prov, 'entries'), 14))
      ja ? NotifyText('今日のことわざ', '${e['word']} — ${rubyBase('${e['ja'] ?? ''}')}') : NotifyText('ضرب‌المثل روز', '${e['word']} — ${e['fa'] ?? e['fa_meaning'] ?? ''}'),
  ];
  final cook = await _json(ja ? 'assets/content/cooking_ja.json' : 'assets/content/cooking_fa.json');
  out['cooking'] = [
    for (final e in pick(_entries(cook, 'entries'), 14))
      ja ? NotifyText('今日の料理', rubyBase('${e['name_ja']}（${e['name_fa']}）')) : NotifyText('غذای روز', '${e['name_fa']} (${rubyBase('${e['name_ja']}')})'),
  ];
  final ency = await _json('assets/content/ency.json');
  out['ency'] = [
    for (final e in pick([for (final e in _entries(ency, 'items')) if (e['origin'] == (ja ? 'ir' : 'jp')) e], 14))
      ja ? NotifyText('今日の事典：${rubyBase('${e['name_ja']}')}', _short(rubyBase('${e['ja'] ?? ''}'))) : NotifyText('دانشنامه: ${e['name_fa']}', _short('${e['fa'] ?? ''}')),
  ];
  return out;
}

String _faDigits(String s) => s.replaceAllMapped(RegExp(r'[0-9]'), (m) => '۰۱۲۳۴۵۶۷۸۹'[int.parse(m[0]!)]);

String _short(String s) => s.length <= 140 ? s : '${s.substring(0, 138)}…';

/// A pack's name as the user knows it (Persian side, Japanese side), for the «new content» notification.
(String, String) notifyPackLabel(String name) {
  final base = name.replaceAll(RegExp(r'[-_](fa|ja)$'), '');
  return switch (base) {
    'course' => ('درس‌های «صفر تا صد»', 'ゼロからのレッスン'),
    'cooking' => ('آشپزی و شیرینی', '料理とお菓子'),
    'laws' => ('قانون‌ها', '法律'),
    'culture' => ('فرهنگ', '文化'),
    'ency' => ('دانشنامه', '事典'),
    'slang' => ('اصطلاحات', 'スラング'),
    'proverb' => ('ضرب‌المثل‌ها', 'ことわざ'),
    'kinaye' => ('کنایه‌ها', '慣用句'),
    _ => ('محتوای آموزشی', '学習コンテンツ'),
  };
}

/// Whether pack [name] is shown on [side] (the packs' names follow their language, not the side: the Persian side
/// reads course_ja, cooking_fa, laws_fa, slang-ja …). Packs without a side suffix belong to both.
bool notifyPackForSide(String name, AppSide side) {
  const faSide = {'course_ja', 'cooking_fa', 'laws_fa', 'slang-ja', 'kinaye-ja', 'proverb-ja', 'slang_ja', 'kinaye_ja', 'proverb_ja'};
  const jaSide = {'course_fa', 'cooking_ja', 'laws_ja', 'slang-fa', 'kinaye-fa', 'proverb-fa', 'slang_fa', 'kinaye_fa', 'proverb_fa'};
  if (faSide.contains(name)) return side == AppSide.fa;
  if (jaSide.contains(name)) return side == AppSide.ja;
  return true;
}
