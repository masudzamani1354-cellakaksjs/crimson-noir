// «یادآورها» (Persian side) / 「お知《し》らせ」 (Japanese side): one switch + time per section (see
// core/notify/section_notify.dart). Each side keeps its own switches. Android 13+ asks for the notification
// permission on the first switch turned on; when the system does not allow notifications the screen says how.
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
    if (mounted) setState(() {});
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
    final t = await showTimePicker(context: context, initialTime: TimeOfDay(hour: h, minute: m));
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
                  child: ja
                      ? RubyLabel('通知が許可《きょか》されていません。端末の設定 → アプリ → Crimson Noir → 通知 でオンにしてください。', style: st(13))
                      : Text('اعلان‌ها اجازه ندارند. تنظیمات گوشی ← برنامه‌ها ← Crimson Noir ← اعلان‌ها را روشن کن.', style: st(13)),
                ),
              const SizedBox(height: 8),
              for (final s in kNotifyInfo)
                Card(
                  key: Key('notify-${s.id}'),
                  margin: const EdgeInsets.only(bottom: 8),
                  child: Column(children: [
                    SwitchListTile(
                      key: Key('notify-switch-${s.id}'),
                      title: ja ? RubyLabel(s.ja, style: st(15, w: FontWeight.w700)) : Text(s.fa, style: st(15, w: FontWeight.w700)),
                      value: _on[s.id] ?? false,
                      onChanged: (v) => _toggle(s.id, v),
                    ),
                    if (_on[s.id] == true)
                      ListTile(
                        key: Key('notify-time-${s.id}'),
                        dense: true,
                        leading: const Icon(Icons.schedule_rounded),
                        title: Text(
                          ja ? '時間：${_fmt(_time[s.id]!)}' : 'ساعت: ${faDigitsAlways(_fmt(_time[s.id]!))}',
                          style: st(13.5),
                        ),
                        onTap: () => _pickTime(s.id),
                      ),
                  ]),
                ),
            ]),
    );
  }

  String _fmt((int, int) t) => '${t.$1.toString().padLeft(2, '0')}:${t.$2.toString().padLeft(2, '0')}';
}
