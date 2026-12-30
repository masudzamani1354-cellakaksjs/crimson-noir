// The only two places where the user chooses a side («زبان من / わたしの言葉»): the first-run picker and Settings.
// Each card speaks its own language, so a Persian speaker and a Japanese speaker can both read their choice.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../tour/first_run_tour.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ruby_label.dart';
import '../../core/widgets/bidi_text.dart';

/// Two big cards: «فارسی‌زبانم» and «日本語が母語».
class SidePickerCards extends StatelessWidget {
  const SidePickerCards({super.key, required this.selected, required this.onPick});
  final AppSide? selected;
  final ValueChanged<AppSide> onPick;

  @override
  Widget build(BuildContext context) => Column(children: [
        _SideCard(
          key: const Key('side-pick-fa'),
          selected: selected == AppSide.fa,
          onTap: () => onPick(AppSide.fa),
          glyph: 'あ',
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('فارسی‌زبانم', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w900)),
              const SizedBox(height: 4),
              Text('ژاپنی یاد می‌گیرم. همه‌چیز به فارسی توضیح داده می‌شود.', style: TextStyle(fontSize: 13, color: CN.textDim, height: 1.6)),
            ]),
          ),
        ),
        const SizedBox(height: 12),
        _SideCard(
          key: const Key('side-pick-ja'),
          selected: selected == AppSide.ja,
          onTap: () => onPick(AppSide.ja),
          glyph: 'ف',
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const RubyLabel('日本語《にほんご》が母語《ぼご》です', style: TextStyle(fontSize: 18)),
              const SizedBox(height: 4),
              RubyLabel('ペルシア語《ご》を学《まな》びます。説明《せつめい》はぜんぶ日本語《にほんご》です。', style: TextStyle(fontSize: 13, color: CN.textDim)),
            ]),
          ),
        ),
      ]);
}

class _SideCard extends StatelessWidget {
  const _SideCard({super.key, required this.selected, required this.onTap, required this.glyph, required this.child});
  final bool selected;
  final VoidCallback onTap;
  final String glyph;
  final Widget child;
  @override
  Widget build(BuildContext context) => Semantics(
        selected: selected,
        button: true,
        child: PressableCard(
          onTap: onTap,
          border: selected ? CN.accent : CN.line,
          child: Row(children: [
            Container(
              width: 52,
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: CN.surfaceHigh, borderRadius: BorderRadius.circular(14)),
              child: Text(glyph, textDirection: textDirOf(glyph), style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: CN.accentText)),
            ),
            const SizedBox(width: 14),
            Expanded(child: child),
            const SizedBox(width: 8),
            Icon(selected ? Icons.check_circle_rounded : Icons.circle_outlined, color: selected ? CN.accent : CN.textFaint),
          ]),
        ),
      );
}

/// First run: choose the side, then the theme picker (or Home when a theme is already set).
class SideSetupScreen extends StatefulWidget {
  const SideSetupScreen({super.key});
  @override
  State<SideSetupScreen> createState() => _SideSetupScreenState();
}

class _SideSetupScreenState extends State<SideSetupScreen> {
  AppSide? _pick;

  @override
  Widget build(BuildContext context) => Scaffold(
        key: const Key('side-setup'),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(padding: const EdgeInsets.fromLTRB(20, 32, 20, 24), shrinkWrap: true, children: [
                Image.asset('assets/brand/logo.png', height: 72, errorBuilder: (_, _, _) => const SizedBox(height: 72)),
                const SizedBox(height: 16),
                // Asked in both languages, each in its own direction (a Japanese line inside an RTL box would show
                // its 「？」 and 「。」 on the wrong end).
                const Directionality(
                  key: Key('side-setup-q-fa'),
                  textDirection: TextDirection.rtl,
                  child: Text('زبان شما کدام است؟', textAlign: TextAlign.center, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
                ),
                const SizedBox(height: 4),
                const Directionality(
                  key: Key('side-setup-q-ja'),
                  textDirection: TextDirection.ltr,
                  child: Center(child: RubyLabel('あなたの言葉《ことば》はどちらですか？', style: TextStyle(fontSize: 18))),
                ),
                const SizedBox(height: 20),
                SidePickerCards(selected: _pick, onPick: (s) => setState(() => _pick = s)),
                const SizedBox(height: 18),
                FilledButton(
                  key: const Key('side-setup-go'),
                  onPressed: _pick == null
                      ? null
                      : () async {
                          await AppSideController.I.set(_pick!);
                          if (!context.mounted) return;
                          context.go(ThemeController.I.hasSelectedTheme ? FirstRunTour.home() : '/theme-setup');
                        },
                  child: BidiText(switch (_pick) { AppSide.ja => 'はじめる', AppSide.fa => 'شروع', null => 'شروع / はじめる' }, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(height: 12),
                if (_pick != AppSide.ja)
                  Directionality(
                    key: const Key('side-setup-later-fa'),
                    textDirection: TextDirection.rtl,
                    child: Text('بعداً از «تنظیمات» عوض می‌شود.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12.5, color: CN.textFaint)),
                  ),
                if (_pick != AppSide.fa)
                  Directionality(
                    key: const Key('side-setup-later-ja'),
                    textDirection: TextDirection.ltr,
                    child: Center(child: RubyLabel('あとで「設定《せってい》」から変《か》えられます。', style: TextStyle(fontSize: 12.5, color: CN.textFaint))),
                  ),
              ]),
            ),
          ),
        ),
      );
}

/// Settings row «زبان من» / «わたしの言葉», opening the picker in a sheet.
class SideSettingsTile extends StatelessWidget {
  const SideSettingsTile({super.key});

  @override
  Widget build(BuildContext context) {
    final side = AppSide.of(context);
    return ListTile(
      key: const Key('settings-side'),
      leading: Icon(Icons.translate_rounded, color: CN.accentText),
      title: RubyLabel(tr('زبان من', 'わたしの言葉《ことば》')),
      subtitle: RubyLabel(tr('فارسی‌زبان — ژاپنی یاد می‌گیرم', '日本語《にほんご》 — ペルシア語《ご》を学《まな》ぶ')),
      trailing: Icon(side == AppSide.ja ? Icons.chevron_right_rounded : Icons.chevron_left_rounded),
      onTap: () => showSidePickerSheet(context),
    );
  }
}

Future<void> showSidePickerSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            RubyLabel(tr('زبان من را انتخاب کنید', 'わたしの言葉《ことば》をえらぶ'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 6),
            RubyLabel(
              tr('برنامه دو بخش جدا دارد. با عوض کردن زبان، همه‌ی صفحه‌ها عوض می‌شوند.', 'アプリは二《ふた》つに分《わ》かれています。言葉《ことば》を変《か》えると、すべての画面《がめん》が変《か》わります。'),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: CN.textDim),
            ),
            const SizedBox(height: 14),
            SidePickerCards(
              selected: AppSideController.I.value,
              onPick: (s) async {
                final changed = s != AppSideController.I.value;
                Navigator.of(sheet).pop();
                await AppSideController.I.set(s);
                if (changed && context.mounted) {
                  unawaited(Future<void>.delayed(const Duration(milliseconds: 50), () {
                    if (context.mounted) GoRouter.of(context).go('/');
                  }));
                }
              },
            ),
          ]),
        ),
      ),
    );
