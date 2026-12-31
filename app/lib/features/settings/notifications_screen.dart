// «یادآورها» (Persian side) / 「お知《し》らせ」 (Japanese side): one switch + time per section (see
// core/notify/section_notify.dart). Each side keeps its own switches. Android 13+ asks for the notification
// permission on the first switch turned on; when the system does not allow notifications the screen says how.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../core/mode/app_side.dart';
import '../../core/notify/section_notify.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../core/widgets/ruby_label.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final Map<String, bool> _on = {};
  final Map<String, (int, int)> _time = {};
  bool _allowed = true;
  bool _exact = true;
  bool _loaded = false;

  AppSide get _side => AppSide.of(context);
  bool get _ja => _side == AppSide.ja;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_loaded) _load();
  }

  Future<void> _load() async {
    _loaded = true;
    final side = _side;
    for (final s in kNotifyInfo) {
      _on[s.id] = await SectionNotify.I.isOn(side, s.id);
      _time[s.id] = await SectionNotify.I.timeOf(side, s.id);
    }
    _allowed = await SectionNotify.I.systemAllowed();
    _exact = await SectionNotify.I.exactAllowed();
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: _recheck);
  }

  late final AppLifecycleListener _life;

  @override
  void dispose() {
    _life.dispose();
    super.dispose();
  }

  // back from the system settings: read the permissions again
  Future<void> _recheck() async {
    final a = await SectionNotify.I.systemAllowed();
    final e = await SectionNotify.I.exactAllowed();
    if (!mounted) return;
    if (a != _allowed || e != _exact) {
      setState(() {
        _allowed = a;
        _exact = e;
      });
      if (a) unawaited(SectionNotify.I.reschedule());
    }
  }

  Future<void> _askPermission() async {
    final ok = await SectionNotify.I.platform?.request().catchError((_) => false) ?? true;
    if (!mounted) return;
    setState(() => _allowed = ok);
    if (ok) unawaited(SectionNotify.I.reschedule());
  }

  Future<void> _toggle(String id, bool v) async {
    setState(() => _on[id] = v);
    final ok = await SectionNotify.I.set(_side, id, v);
    if (!mounted) return;
    if (v) setState(() => _allowed = ok);
    if (v && !ok) {
      showCnSnack(context, rubyBase(_ja ? '通知《つうち》が許可《きょか》されていません。端末《たんまつ》の設定で Crimson Noir の通知をオンにしてください。' : 'اجازه‌ی اعلان داده نشده. در تنظیمات گوشی، اعلان‌های Crimson Noir را روشن کن.'), icon: Icons.notifications_off_rounded);
    }
  }

  Future<void> _pickTime(String id) async {
    final (h, m) = _time[id]!;
    // the picker's own buttons follow the side, not the system language (QA 12-31: «OK» in English on the ja side)
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: h, minute: m),
      helpText: _ja ? '時間をえらぶ' : 'انتخاب ساعت',
      confirmText: _ja ? 'はい' : 'تأیید',
      cancelText: _ja ? 'やめる' : 'انصراف',
    );
    if (t == null || !mounted) return;
    setState(() => _time[id] = (t.hour, t.minute));
    await SectionNotify.I.setTime(_side, id, t.hour, t.minute);
  }

  @override
  Widget build(BuildContext context) {
    final ja = _ja;
    TextStyle st(double s, {FontWeight w = FontWeight.w400, Color? c}) => ja ? JaText.style(size: s, weight: w, color: c ?? CN.text) : TextStyle(fontSize: s, fontWeight: w, color: c ?? CN.text);
    return Scaffold(
      key: Key(ja ? 'notifications-ja' : 'notifications-fa'),
      appBar: AppBar(title: ja ? RubyLabel('お知《し》らせ', style: JaText.style(size: 18, weight: FontWeight.w700)) : const Text('یادآورها')),
      body: !_loaded || _on.length < kNotifyInfo.length
          ? const Center(child: CNLoader(size: 22))
          : ListView(padding: cnPagePadding(context, top: 10), children: [
              Row(children: [
                FeatureNewBadge(ja: ja),
                const SizedBox(width: 8),
                Expanded(
                  child: ja
                      ? RubyLabel('セクションごとに、1日1回お知らせします。時間《じかん》も選《えら》べます。端末《たんまつ》を再起動《さいきどう》しても続《つづ》きます。', style: st(13.5, c: CN.textDim).copyWith(height: 1.6))
                      : Text('برای هر بخش جدا، روزی یک بار یادآوری می‌کنیم و ساعتش را خودت انتخاب می‌کنی. بعد از خاموش و روشن کردن گوشی هم ادامه دارد.', style: st(13.5, c: CN.textDim).copyWith(height: 1.7)),
                ),
              ]),
              if (!_allowed)
                Container(
                  key: const Key('notify-not-allowed'),
                  margin: const EdgeInsets.only(top: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: CN.warning.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    ja
                        ? RubyLabel('通知が許可《きょか》されていません。下《した》のボタンで許可するか、端末の設定 → アプリ → Crimson Noir → 通知 でオンにしてください。', style: st(13))
                        : Text('اعلان‌ها اجازه ندارند. با دکمه‌ی زیر اجازه بده، یا در تنظیمات گوشی ← برنامه‌ها ← Crimson Noir ← اعلان‌ها روشنش کن.', style: st(13)),
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FilledButton.icon(
                        key: const Key('notify-allow'),
                        onPressed: _askPermission,
                        icon: const Icon(Icons.notifications_active_rounded, size: 18),
                        label: ja ? RubyLabel('通知を許可《きょか》する', style: JaText.style(size: 13.5, weight: FontWeight.w700, color: CN.on(CN.primary))) : const Text('اجازه‌ی اعلان'),
                      ),
                    ),
                  ]),
                ),
              if (_allowed && !_exact && _on.entries.any((e) => e.value && notifyInfo(e.key).kind == NotifyKind.daily))
                Container(
                  key: const Key('notify-exact'),
                  margin: const EdgeInsets.only(top: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: CN.surfaceHigh, borderRadius: BorderRadius.circular(12), border: Border.all(color: CN.line)),
                  child: Row(children: [
                    Icon(Icons.alarm_rounded, color: CN.accent),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ja
                          ? RubyLabel('今《いま》は数分《すうふん》遅《おく》れて届《とど》くことがあります。ぴったりの時間にするには「アラームとリマインダー」を許可してください。', style: st(12.5))
                          : Text('یادآورها الان ممکن است چند دقیقه دیرتر بیایند. برای سر وقت آمدن، «هشدارها و یادآورها» را اجازه بده.', style: st(12.5)),
                    ),
                    TextButton(
                      key: const Key('notify-exact-open'),
                      onPressed: () => SectionNotify.I.requestExact(),
                      child: ja ? RubyLabel('設定《せってい》', style: JaText.style(size: 13, weight: FontWeight.w700, color: CN.accentText)) : const Text('تنظیم'),
                    ),
                  ]),
                ),
              const SizedBox(height: 8),
              for (final (i, s) in kNotifyInfo.indexed)
                Card(
                  key: Key('notify-${s.id}'),
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Column(children: [
                    SwitchListTile(
                      key: Key('notify-switch-${s.id}'),
                      title: ja ? RubyLabel(s.ja, style: st(15, w: FontWeight.w700)) : Text(s.fa, style: st(15, w: FontWeight.w700)),
                      subtitle: s.hint(ja).isEmpty ? null : (ja ? RubyLabel(s.hintJa, style: st(12, c: CN.textDim)) : Text(s.hintFa, style: st(12, c: CN.textDim))),
                      value: _on[s.id] ?? false,
                      onChanged: (v) => _toggle(s.id, v),
                    ),
                    AnimatedSize(
                      duration: CNMotion.short,
                      curve: CNMotion.standard,
                      alignment: Alignment.topCenter,
                      child: _on[s.id] == true && s.kind == NotifyKind.daily
                          ? ListTile(
                              key: Key('notify-time-${s.id}'),
                              dense: true,
                              leading: const Icon(Icons.schedule_rounded),
                              title: Text(
                                ja ? '時間：${_fmt(_time[s.id]!)}' : 'ساعت: ${faDigitsAlways(_fmt(_time[s.id]!))}',
                                style: st(13.5),
                              ),
                              onTap: () => _pickTime(s.id),
                            )
                          : const SizedBox(width: double.infinity),
                    ),
                  ]),
                ).stagger(i),
            ]),
    );
  }

  String _fmt((int, int) t) => '${t.$1.toString().padLeft(2, '0')}:${t.$2.toString().padLeft(2, '0')}';
}
