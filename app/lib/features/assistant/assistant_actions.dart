// In-chat setting buttons of the AI helper. The model may only PROPOSE an action; it is drawn as a button, applied
// only when the user taps it, and only when it is on this allow-list (the server filters with the same list,
// backend/src/assistant.ts ACTION_RULES — the app checks again and never trusts the network for settings).
// Nothing outside the list can change: not the server address, not the access token, not the course age group.
//   theme          <theme id>                  ThemeController.select
//   dark           on | off                    ThemeController.setDark
//   voice_gender   male | female               the Japanese AND Persian voices (voice_sheet.dart)
//   voice_speed    0.5 | 0.75 | 1 | 1.25 | 1.5 VoicePrefs.setRate
//   voice_autoplay on | off                    VoicePrefs.setAutoPlay
//   voice_repeat   on | off                    VoicePrefs.setLoop
//   notify         <section>:on|off            SectionNotify.set (this side)
//   server_check   now                         re-check the server connection (no change)
//   open           <screen id>                 opens that screen (settings, voice, packs, notifications…)
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/themes/registry.dart';
import '../../app/themes/theme_controller.dart';
import '../../audio/fa/fa_voices.dart';
import '../../audio/fa/piper_device.dart';
import '../../audio/voice_prefs.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/voice_sheet.dart';
import '../../core/mode/app_side.dart';
import '../../core/notify/section_notify.dart';
import '../../core/services.dart';
import 'assistant_logic.dart' show AiAction;

class AiActions {
  AiActions._();

  static const speeds = ['0.5', '0.75', '1', '1.25', '1.5'];
  static const openRoutes = {
    'settings': '/settings',
    'voice': '/voice',
    'packs': '/packs',
    'notifications': '/notifications',
    'academy': '/academy',
    'course': '/course',
    'dictionary': '/dictionary',
    'conversation': '/conversation',
  };

  static bool allowed(String type, String value) {
    switch (type) {
      case 'theme':
        return cnThemes.any((t) => t.id == value);
      case 'dark':
      case 'voice_autoplay':
      case 'voice_repeat':
        return value == 'on' || value == 'off';
      case 'voice_gender':
        return value == 'male' || value == 'female';
      case 'voice_speed':
        return speeds.contains(value);
      case 'notify':
        final p = value.split(':');
        return p.length == 2 && kNotifySections.contains(p[0]) && (p[1] == 'on' || p[1] == 'off');
      case 'server_check':
        return value == 'now';
      case 'open':
        return value == 'ency' || openRoutes.containsKey(value);
      default:
        return false;
    }
  }

  /// The button's label in the side's language (ruby markup allowed on the Japanese side).
  static String label(AiAction a, {required bool ja}) {
    final on = a.value == 'on' || a.value.endsWith(':on');
    switch (a.type) {
      case 'theme':
        final name = cnThemes.firstWhere((t) => t.id == a.value, orElse: () => cnThemes.first).name;
        return ja ? 'テーマを「$name」にする' : 'تم را «$name» کن';
      case 'dark':
        return ja ? (on ? 'ダークモードにする' : 'ライトモードにする') : (on ? 'حالت تاریک' : 'حالت روشن');
      case 'voice_gender':
        final m = a.value == 'male';
        return ja ? (m ? '男性の声にする' : '女性の声にする') : (m ? 'صدای مرد' : 'صدای زن');
      case 'voice_speed':
        return ja ? '声の速さを ${a.value}× にする' : 'سرعت صدا ${a.value}×';
      case 'voice_autoplay':
        return ja ? (on ? '自動で読み上げ：オン' : '自動で読み上げ：オフ') : (on ? 'پخش خودکار: روشن' : 'پخش خودکار: خاموش');
      case 'voice_repeat':
        return ja ? (on ? 'くりかえし：オン' : 'くりかえし：オフ') : (on ? 'تکرار: روشن' : 'تکرار: خاموش');
      case 'notify':
        final s = notifyInfo(a.value.split(':').first);
        return ja ? '${rubyBase(s.ja)}のお知らせ：${on ? 'オン' : 'オフ'}' : 'یادآور «${s.fa}»: ${on ? 'روشن' : 'خاموش'}';
      case 'server_check':
        return ja ? 'サーバーの接続を確かめる' : 'بررسی اتصال سرور';
      case 'open':
        const fa = {'settings': 'تنظیمات', 'voice': 'تنظیم صدا', 'packs': 'بسته‌های دانلودی', 'notifications': 'یادآورها', 'academy': 'آکادمی', 'ency': 'دانشنامه', 'course': 'صفر تا صد', 'dictionary': 'واژه‌نامه', 'conversation': 'مکالمه'};
        const jaL = {'settings': '設定', 'voice': '声の設定', 'packs': 'ダウンロード', 'notifications': 'お知らせ', 'academy': 'まなぶ', 'ency': '事典', 'course': 'ゼロから', 'dictionary': 'じしょ', 'conversation': '会話'};
        return ja ? '「${jaL[a.value]}」を開く' : 'باز کردن «${fa[a.value]}»';
    }
    return a.type;
  }

  /// Applies [a] after the user tapped it. Returns a short confirmation (or why not), in the side's language.
  /// Throws nothing; an action that is not allowed does nothing.
  static Future<String> apply(BuildContext context, AiAction a, {required bool ja}) async {
    if (!allowed(a.type, a.value)) return ja ? 'この操作はできません。' : 'این کار مجاز نیست.';
    final done = ja ? '変更しました：${rubyBase(label(a, ja: true))}' : 'انجام شد: ${label(a, ja: false)}';
    switch (a.type) {
      case 'theme':
        await ThemeController.I.select(a.value);
      case 'dark':
        await ThemeController.I.setDark(a.value == 'on');
      case 'voice_gender':
        final g = a.value == 'male' ? 'm' : 'f';
        final vs = VoiceService.maybe;
        if (vs != null) await setJapaneseVoiceGender(vs.prefs, vs, g);
        final installed = await PiperDevice.instance.installedIds().catchError((_) => <String>{});
        await setPersianVoiceGender(await FaVoicePrefs.load(), g, piperInstalled: installed);
      case 'voice_speed':
        await (VoiceService.maybe?.prefs ?? await VoicePrefs.load()).setRate(double.parse(a.value));
      case 'voice_autoplay':
        await (VoiceService.maybe?.prefs ?? await VoicePrefs.load()).setAutoPlay(a.value == 'on');
      case 'voice_repeat':
        await (VoiceService.maybe?.prefs ?? await VoicePrefs.load()).setLoop(a.value == 'on');
      case 'notify':
        final p = a.value.split(':');
        final ok = await SectionNotify.I.set(ja ? AppSide.ja : AppSide.fa, p[0], p[1] == 'on');
        if (!ok && p[1] == 'on') return ja ? '通知が許可されていません。端末の設定でオンにしてください。' : 'اجازه‌ی اعلان داده نشده؛ در تنظیمات گوشی روشنش کن.';
      case 'server_check':
        if (!AppServices.isReady) return ja ? 'サーバーが設定されていません。' : 'سرور تنظیم نشده است.';
        final ok = await AppServices.I.connectivity.checkServer().then((_) => true).catchError((_) => false);
        return ok ? (ja ? 'サーバーを確かめました。' : 'اتصال سرور بررسی شد.') : (ja ? 'サーバーにつながりません。' : 'به سرور وصل نمی‌شویم.');
      case 'open':
        if (!context.mounted) return done;
        final route = a.value == 'ency' ? (ja ? '/ja/learn/ency' : '/learn/ency') : openRoutes[a.value]!;
        if (route == '/course' || route == '/academy' || route == '/dictionary') {
          context.go(route);
        } else {
          context.push(route);
        }
    }
    return done;
  }
}
