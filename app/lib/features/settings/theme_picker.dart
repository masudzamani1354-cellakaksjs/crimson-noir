// Theme picker: live Telegram-like preview, dark-mode switch, category tabs (عادی / ویژه / مینیمال)
// and theme cards (English name, LTR, with primary / secondary / accent circles). Used by the
// first-launch setup (/theme-setup) and by Settings ← ظاهر و تم (/appearance). Every tap hot-swaps
// the whole app (ThemeController), with a 300 ms cross-fade.
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/splash_screen.dart' show CNLogo;
import '../../app/theme.dart';
import '../tour/first_run_tour.dart';
import '../../core/services.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/ruby_label.dart';

const _anim = Duration(milliseconds: 300);

/// Preview + dark switch + tabs + cards.
class ThemePickerPanel extends StatefulWidget {
  const ThemePickerPanel({super.key});
  @override
  State<ThemePickerPanel> createState() => _ThemePickerPanelState();
}

class _ThemePickerPanelState extends State<ThemePickerPanel> {
  late ThemeCategory _tab = ThemeController.I.palette.category;

  @override
  Widget build(BuildContext context) {
    final c = ThemeController.I;
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const ThemePreview(),
          const SizedBox(height: 14),
          _DarkSwitch(value: c.dark, onChanged: (v) {
            Haptics.tap();
            c.setDark(v);
          }),
          const SizedBox(height: 12),
          _Tabs(value: _tab, onChanged: (t) => setState(() => _tab = t)),
          const SizedBox(height: 12),
          AnimatedSwitcher(
            duration: _anim,
            switchInCurve: Curves.easeOutCubic,
            transitionBuilder: (w, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(position: Tween(begin: const Offset(0, 0.04), end: Offset.zero).animate(a), child: w),
            ),
            child: _Grid(
              key: ValueKey(_tab),
              themes: [for (final t in cnThemes) if (t.category == _tab) t],
              selected: c.palette.id,
              dark: c.dark,
              onTap: (p) {
                Haptics.tap();
                c.select(p.id);
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _DarkSwitch extends StatelessWidget {
  const _DarkSwitch({required this.value, required this.onChanged});
  final bool value;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: _anim,
    decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: CN.line)),
    child: Material(
      type: MaterialType.transparency,
      child: SwitchListTile(
      key: const Key('theme-dark-switch'),
      value: value,
      onChanged: onChanged,
      secondary: AnimatedSwitcher(
        duration: _anim,
        transitionBuilder: (w, a) => RotationTransition(turns: Tween<double>(begin: 0.6, end: 1).animate(a), child: FadeTransition(opacity: a, child: w)),
        child: Icon(value ? Icons.dark_mode_rounded : Icons.light_mode_rounded, key: ValueKey(value), color: CN.accentText),
      ),
      title: Text(tr('حالت تاریک', 'ダークモード'), style: TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(value ? tr('روشن است', 'オン') : tr('خاموش است', 'オフ'), style: TextStyle(color: CN.textDim, fontSize: 12.5)),
      ),
    ),
  );
}

class _Tabs extends StatelessWidget {
  const _Tabs({required this.value, required this.onChanged});
  final ThemeCategory value;
  final ValueChanged<ThemeCategory> onChanged;
  @override
  Widget build(BuildContext context) {
    final cats = ThemeCategory.values;
    final i = cats.indexOf(value);
    return Container(
      height: 48,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: CN.line)),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: CN.reduceMotion(context) ? Duration.zero : _anim,
            curve: Curves.easeOutCubic,
            alignment: AlignmentDirectional(-1 + 2 * i / (cats.length - 1), 0),
            child: FractionallySizedBox(
              widthFactor: 1 / cats.length,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  gradient: LinearGradient(colors: CN.gradient.length > 2 ? CN.gradient : [CN.primary, CN.primary]),
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final c in cats)
                Expanded(
                  // a tab that is already open reads as selected (screen readers, QA sweep), not as a dead button
                  child: Semantics(
                    selected: c == value,
                    button: true,
                    child: InkWell(
                    key: Key('theme-tab-${c.name}'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => onChanged(c),
                    child: Center(
                      child: AnimatedDefaultTextStyle(
                        duration: _anim,
                        style: TextStyle(
                          fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont],
                          fontWeight: c == value ? FontWeight.w800 : FontWeight.w600,
                          color: c == value ? CN.onPrimary : CN.textDim,
                          fontSize: 14,
                        ),
                        child: Text(c.labelFa),
                      ),
                    ),
                  ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Grid extends StatelessWidget {
  const _Grid({super.key, required this.themes, required this.selected, required this.dark, required this.onTap});
  final List<ThemePalette> themes;
  final String selected;
  final bool dark;
  final ValueChanged<ThemePalette> onTap;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final cols = box.maxWidth > 520 ? 3 : 2;
      final w = (box.maxWidth - (cols - 1) * 10) / cols;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final (i, t) in themes.indexed)
            SizedBox(width: w, child: _ThemeCard(palette: t, dark: dark, selected: t.id == selected, onTap: () => onTap(t)).stagger(i, stepMs: 35)),
        ],
      );
    },
  );
}

class _ThemeCard extends StatelessWidget {
  const _ThemeCard({required this.palette, required this.dark, required this.selected, required this.onTap});
  final ThemePalette palette;
  final bool dark;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = palette.tokens(dark);
    return Semantics(
      button: true,
      selected: selected,
      label: palette.name,
      child: AnimatedScale(
        scale: selected ? 1.0 : 0.98,
        duration: _anim,
        curve: Curves.easeOutBack,
        child: AnimatedContainer(
          key: Key('theme-card-${palette.id}'),
          duration: _anim,
          curve: Curves.easeOutCubic,
          decoration: BoxDecoration(
            color: t.surface,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: selected ? CN.primary : t.border, width: selected ? 2.2 : 1),
            boxShadow: selected ? [BoxShadow(color: CN.primary.withValues(alpha: 0.3), blurRadius: 16, spreadRadius: -2)] : const [],
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 64),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              palette.name,
                              textDirection: TextDirection.ltr,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontWeight: FontWeight.w800, fontSize: 14.5, color: t.textPrimary),
                            ),
                            const SizedBox(height: 8),
                            Row(
                              textDirection: TextDirection.ltr,
                              children: [
                                if (palette.spectrum != null)
                                  Container(
                                    width: 58,
                                    height: 16,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(8),
                                      gradient: LinearGradient(colors: palette.spectrum!),
                                    ),
                                  )
                                else
                                  for (final col in [t.primary, t.secondary, t.accent])
                                    Container(
                                      width: 16,
                                      height: 16,
                                      margin: const EdgeInsets.only(right: 5),
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: col,
                                        border: Border.all(color: t.textPrimary.withValues(alpha: 0.25)),
                                      ),
                                    ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      AnimatedSwitcher(
                        duration: _anim,
                        transitionBuilder: (w, a) => ScaleTransition(scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack), child: w),
                        child: selected
                            ? Icon(Icons.check_circle_rounded, key: const ValueKey(1), color: CN.primary, size: 22)
                            : const SizedBox(key: ValueKey(0), width: 22),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A small Telegram-like mockup in the active theme: header bar, card with title / subtitle,
/// primary + secondary buttons, accent badge and an animated progress bar. Colours animate (300 ms).
class ThemePreview extends StatelessWidget {
  const ThemePreview({super.key});
  @override
  Widget build(BuildContext context) {
    final grad = CN.gradient;
    return AnimatedContainer(
      key: const Key('theme-preview'),
      duration: _anim,
      curve: Curves.easeOutCubic,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: CN.bg,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: CN.border),
        boxShadow: CN.softShadow(CN.primary),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // header bar
          AnimatedContainer(
            duration: _anim,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(gradient: LinearGradient(colors: grad.length > 2 ? grad : [CN.primary, CN.primary])),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(color: CN.bg, shape: BoxShape.circle),
                  child: const CNLogo(size: 28),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(CN.palette.name, textDirection: TextDirection.ltr, style: TextStyle(fontWeight: FontWeight.w800, color: CN.onPrimary, fontSize: 15)),
                      Text(tr('پیش‌نمایش زنده', 'その場で見る'), style: TextStyle(color: CN.onPrimary.withValues(alpha: 0.85), fontSize: 11.5)),
                    ],
                  ),
                ),
                Icon(Icons.more_vert_rounded, color: CN.onPrimary),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: AnimatedContainer(
              duration: _anim,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: CN.line)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text('猫が好きです。', textDirection: TextDirection.ltr, textAlign: TextAlign.right, style: TextStyle(fontFamily: CN.jaFont, fontWeight: FontWeight.w700, fontSize: 16, color: CN.text))),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(color: CN.accent, borderRadius: BorderRadius.circular(10)),
                        child: Text('N5', style: TextStyle(color: CN.onAccent, fontSize: 11, fontWeight: FontWeight.w800)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(tr('گربه دوست دارم. — neko ga suki desu', 'ネコが好きです。— گربه دوست دارم'), style: TextStyle(color: CN.textDim, fontSize: 12.5)),
                  const SizedBox(height: 10),
                  const _PreviewProgress(),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: SizedBox(
                          height: 40,
                          child: FilledButton(
                            onPressed: () {},
                            style: FilledButton.styleFrom(backgroundColor: CN.primary, foregroundColor: CN.onPrimary, padding: EdgeInsets.zero),
                            child: RubyLabel(tr('ترجمه کن', '翻訳《ほんやく》する')),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: SizedBox(
                          height: 40,
                          child: OutlinedButton(
                            onPressed: () {},
                            style: OutlinedButton.styleFrom(foregroundColor: CN.secondaryText, side: BorderSide(color: CN.secondaryText), padding: EdgeInsets.zero),
                            child: Text(tr('ذخیره', '保存')),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewProgress extends StatefulWidget {
  const _PreviewProgress();
  @override
  State<_PreviewProgress> createState() => _PreviewProgressState();
}

class _PreviewProgressState extends State<_PreviewProgress> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (CN.reduceMotion(context)) {
      _c.value = 0.62;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Container(
      height: 6,
      decoration: BoxDecoration(color: CN.text.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(4)),
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => FractionallySizedBox(
          alignment: AlignmentDirectional.centerStart,
          widthFactor: 0.15 + 0.85 * Curves.easeInOutCubic.transform(_c.value),
          child: DecoratedBox(
            decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), gradient: LinearGradient(colors: CN.gradient)),
          ),
        ),
      ),
    ),
  );
}

/// First launch: shown once after the splash, until «شروع».
class ThemeSetupScreen extends StatelessWidget {
  const ThemeSetupScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
              children: [
                const Center(child: CNLogo(size: 64)),
                const SizedBox(height: 8),
                Text(tr('رنگ‌های خودتان را انتخاب کنید', '好きな色をえらんでください'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(tr('بعداً هم از «تنظیمات ← ظاهر و تم» عوض می‌شود.', 'あとで「設定 → 見た目とテーマ」から変えられます。'), textAlign: TextAlign.center, style: TextStyle(color: CN.textDim, fontSize: 13)),
                const SizedBox(height: 16),
                const ThemePickerPanel(),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 12 + MediaQuery.viewPaddingOf(context).bottom * 0),
            child: SizedBox(
              width: double.infinity,
              height: 56,
              child: FilledButton(
                key: const Key('theme-start'),
                onPressed: () async {
                  Haptics.medium();
                  await ThemeController.I.confirmFirstChoice();
                  if (context.mounted) context.go(FirstRunTour.home());
                },
                child: Text(tr('شروع', 'はじめる'), style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Settings ← ظاهر و تم.
class AppearanceScreen extends StatelessWidget {
  const AppearanceScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('ظاهر و تم', '見た目とテーマ'))),
    body: ListView(
      padding: EdgeInsets.fromLTRB(16, 8, 16, cnBottomInset(context)),
      children: const [ThemePickerPanel()],
    ),
  );
}
