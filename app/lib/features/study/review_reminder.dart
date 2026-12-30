// Review reminders («N cards due»): when the app goes to the background and the system allows this app's
// notifications (the notifications screen asks for POST_NOTIFICATIONS on Android 13+), one alarm is set for when the
// next card falls due (exact when allowed, else the Doze-safe fallback — SectionNotify.kt armAt); tapping opens the
// review (/study). Desktop: no notifications; the due count shows in the app. The switch is shared by the flashcard
// settings and the notifications screen («مرور کارت‌ها» / 「復習カード」).
import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'learn_core.dart';
import 'srs.dart';
import '../../core/mode/app_side.dart';

class ReviewReminder with WidgetsBindingObserver {
  ReviewReminder._();
  static final ReviewReminder I = ReviewReminder._();
  static const _ch = MethodChannel('crimson_noir/reminder');
  bool _installed = false;

  /// Tests: platform override.
  static bool? debugIsAndroid;
  bool get _android => debugIsAndroid ?? Platform.isAndroid;

  void install() {
    if (_installed) return;
    _installed = true;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) unawaited(scheduleNext());
    if (state == AppLifecycleState.resumed) unawaited(cancel());
  }

  /// True only when the system already allows this app's notifications (never asks).
  Future<bool> allowed() async {
    if (!_android) return false;
    try {
      return await _ch.invokeMethod<bool>('enabled') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// When to remind: cards already due → in 4 hours (if the app is not opened before); else when the next card
  /// falls due, but not before 9:00 or after 21:00 local time. Null = nothing to remind about.
  static DateTime? plan(SrsStore s, DateTime now) {
    final next = s.nextDue();
    if (next == null) return null;
    var at = next.isAfter(now) ? next : now.add(const Duration(hours: 4));
    if (at.hour < 9) at = DateTime(at.year, at.month, at.day, 9);
    if (at.hour >= 21) at = DateTime(at.year, at.month, at.day + 1, 9);
    return at;
  }

  Future<void> scheduleNext() async {
    if (!SrsPrefs.reminders.value || !_android) return;
    final s = SrsStore.instanceOrNull;
    if (s == null) return;
    final at = plan(s, DateTime.now());
    if (at == null || !await allowed()) return;
    final n = s.dueBy(at);
    if (n <= 0) return;
    final ja = L.ja;
    try {
      await _ch.invokeMethod('schedule', {
        'at': at.millisecondsSinceEpoch,
        'title': ja ? '復習の時間です' : tr('وقت مرور واژه‌ها', '単語の復習の時間です'),
        'body': ja ? '$n 枚のカードが復習を待っています' : tr('${_fa(n)} کارت منتظر مرور است', '$n 枚のカードが復習を待っています'),
        'channel': ja ? '復習カード' : 'مرور کارت‌ها',
        'route': '/study',
      });
    } catch (_) {}
  }

  Future<void> cancel() async {
    if (!_android) return;
    try {
      await _ch.invokeMethod('cancel');
    } catch (_) {}
  }

  static String _fa(int n) => n.toString().replaceAllMapped(RegExp(r'\d'), (m) => '۰۱۲۳۴۵۶۷۸۹'[int.parse(m[0]!)]);
}
