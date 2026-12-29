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
import '../platform/desktop.dart';

/// Section ids (the AI's `notify` action uses the same list; backend/src/assistant.ts NOTIFY_SECTIONS).
const kNotifySections = ['daily', 'course', 'words', 'academy', 'slang', 'proverbs', 'cooking', 'ency', 'conversation'];

class NotifySection {
  const NotifySection(this.id, this.fa, this.ja, this.routeFa, this.routeJa, this.hour, this.minute);
  final String id, fa, ja, routeFa, routeJa;
  final int hour, minute;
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
          if (texts.isNotEmpty) {
            final t = texts[notifyDayIndex(DateTime.now(), texts.length)];
            final nt = NotifyText(t['title'] as String, t['body'] as String);
            if (hostOs == 'linux') {
              try {
                await Process.run('notify-send', ['-a', 'Crimson Noir', nt.title, nt.body]);
              } catch (_) {
                inApp?.call(nt, it['route'] as String);
              }
            } else {
              inApp?.call(nt, it['route'] as String);
            }
          }
          arm();
        }));
      }

      arm();
    }
  }

  @override
  Future<String?> launchRoute() async => null;
  @override
  void onOpen(void Function(String route) f) {}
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

  Future<bool> isOn(AppSide side, String id) async => (await _prefs).getBool(_k(side, id, 'on')) ?? false;
  Future<(int, int)> timeOf(AppSide side, String id) async {
    final p = await _prefs;
    final d = notifyInfo(id);
    return (p.getInt(_k(side, id, 'h')) ?? d.hour, p.getInt(_k(side, id, 'm')) ?? d.minute);
  }

  /// Turns a section on/off (on Android 13+ the first «on» asks for the permission). Returns false when the
  /// system does not allow notifications (the switch is kept, the screen shows how to allow them).
  Future<bool> set(AppSide side, String id, bool on) async {
    if (!kNotifySections.contains(id)) return false;
    await (await _prefs).setBool(_k(side, id, 'on'), on);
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

  /// The plan for the CURRENT side (the other side's switches stay saved for when the user switches back).
  Future<List<Map<String, dynamic>>> buildPlan(AppSide side) async {
    final texts = await (textsOverride ?? notifyTexts)(side);
    final ja = side == AppSide.ja;
    final plan = <Map<String, dynamic>>[];
    for (final (i, s) in kNotifyInfo.indexed) {
      if (!await isOn(side, s.id)) continue;
      final (h, m) = await timeOf(side, s.id);
      final ts = texts[s.id] ?? const <NotifyText>[];
      if (ts.isEmpty) continue;
      plan.add({
        'id': i + 1,
        'section': s.id,
        'hour': h,
        'minute': m,
        'channel': rubyBase(s.title(ja)),
        'route': s.route(ja),
        'texts': [for (final t in ts) t.toJson()],
      });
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

  @visibleForTesting
  void debugReset() {
    platformOverride = null;
    textsOverride = null;
    _p = null;
  }
}

// ----------------------------------------------------------------------------------------------- texts

Future<Map<String, dynamic>?> _json(String asset) async {
  try {
    return jsonDecode(await rootBundle.loadString(asset)) as Map<String, dynamic>;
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

String _short(String s) => s.length <= 140 ? s : '${s.substring(0, 138)}…';
