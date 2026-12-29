import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:go_router/go_router.dart';

import '../audio/voice_service.dart';
import '../core/offline_queue.dart';
import '../core/services.dart';
import '../core/widgets/cn_widgets.dart';
import '../core/mode/app_side.dart';
import 'desktop_layout.dart';
import 'theme.dart';
import '../core/widgets/ruby_label.dart';

class _NavItem {
  const _NavItem(this.icon, this.activeIcon, this.labelFa, this.labelJa);
  final IconData icon;
  final IconData activeIcon;
  final String labelFa, labelJa;
  String get label => tr(labelFa, labelJa);
}

// The tabs are the same on both sides; what each tab shows follows the side (Academy = what this side learns).
const _items = [
  _NavItem(Icons.home_outlined, Icons.home_rounded, 'خانه', 'ホーム'),
  _NavItem(Icons.translate_outlined, Icons.translate_rounded, 'مترجم', 'ほんやく'),
  // the course sits in the middle, right next to the Academy (user 2026-12-29)
  _NavItem(Icons.school_outlined, Icons.school_rounded, 'صفر تا صد', 'ゼロから'),
  _NavItem(Icons.draw_outlined, Icons.draw_rounded, 'آکادمی', 'まなぶ'),
  _NavItem(Icons.menu_book_outlined, Icons.menu_book_rounded, 'واژه‌نامه', 'じしょ'),
  _NavItem(Icons.history_outlined, Icons.history_rounded, 'تاریخچه', 'りれき'),
];

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.shell});
  final StatefulNavigationShell shell;
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  StreamSubscription<QueueCompletion>? _sub;
  ValueNotifier<Playback>? _voiceState;
  String? _shownNotice;

  /// A chosen engine that could not speak an item (e.g. Irodori has no clip for free text) is said in Persian.
  void _onVoice() {
    final pb = _voiceState?.value;
    final n = pb?.notice;
    final id = n == null ? null : '${pb!.key}|$n';
    if (n == null || id == _shownNotice || !mounted) return;
    _shownNotice = id;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(duration: const Duration(seconds: 5), content: Text(n)));
  }
  late final _keys = DesktopKeys(onTab: _go, router: () => GoRouter.of(context));

  @override
  void initState() {
    super.initState();
    _voiceState = VoiceService.maybe?.state?..addListener(_onVoice);
    _keys.attach();
    if (AppServices.isReady) {
      _sub = AppServices.I.queue.completed.listen((c) {
        if (!mounted) return;
        Haptics.medium();
        final m = ScaffoldMessenger.of(context);
        m.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 6),
            content: Row(
              children: [
                Icon(Icons.cloud_done_rounded, color: CN.accent, size: 20),
                SizedBox(width: 10),
                Expanded(child: RubyLabel(tr('اتصال برقرار شد؛ ترجمه‌ی در صف آماده است.', 'つながりました。翻訳《ほんやく》待ちの文の準備ができています。'))),
              ],
            ),
            action: SnackBarAction(
              label: tr('نمایش', '見る'),
              textColor: CN.primary,
              onPressed: () => context.go('/history/item/${c.historyId}'),
            ),
          ),
        );
      });
    }
  }

  @override
  void dispose() {
    _voiceState?.removeListener(_onVoice);
    _keys.detach();
    _sub?.cancel();
    super.dispose();
  }

  void _go(int i) {
    Haptics.tap();
    widget.shell.goBranch(i, initialLocation: i == widget.shell.currentIndex);
  }

  @override
  Widget build(BuildContext context) {
    if (isWideLayout(context)) {
      // desktop / wide window: side rail + the tab's page (no floating bottom bar, so no bottom inset for it)
      return Scaffold(
        body: Row(
          children: [
            SideRail(
              tabs: [for (final it in _items) RailEntry(it.icon, it.activeIcon, it.label)],
              index: widget.shell.currentIndex,
              onTab: _go,
              queue: AppServices.isReady ? AppServices.I.queue : null,
            ),
            Expanded(child: widget.shell),
          ],
        ),
      );
    }
    return Scaffold(
      extendBody: true,
      body: FloatingNavScope(child: widget.shell),
      bottomNavigationBar: _NavBar(index: widget.shell.currentIndex, onTap: _go),
    );
  }
}

class _NavBar extends StatelessWidget {
  const _NavBar({required this.index, required this.onTap});
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final queue = AppServices.isReady ? AppServices.I.queue : null;
    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        height: 66,
        decoration: BoxDecoration(
          color: CN.surface.withValues(alpha: 0.96),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: CN.line),
          boxShadow: [BoxShadow(color: CN.bg.withValues(alpha: 0.8), blurRadius: 24, offset: const Offset(0, 8))],
        ),
        child: Stack(
          children: [
            // the selected-tab pill glides between tabs (with a soft crimson glow and a dot below)
            _NavIndicator(index: index, count: _items.length),
            Row(
          children: [
            for (var i = 0; i < _items.length; i++)
              Expanded(
                child: _NavButton(
                  item: _items[i],
                  selected: i == index,
                  onTap: () => onTap(i),
                  badge: i == 1 && queue != null
                      ? ListenableBuilder(
                          listenable: queue,
                          builder: (_, _) => queue.pendingCount == 0
                              ? const SizedBox.shrink()
                              : Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                  decoration: BoxDecoration(color: CN.accent, borderRadius: BorderRadius.circular(8)),
                                  child: Text(
                                    faDigits(queue.pendingCount),
                                    style: TextStyle(fontSize: 10, color: CN.onAccent, fontWeight: FontWeight.w800),
                                  ),
                                ).animate().scale(curve: Curves.easeOutBack),
                        )
                      : null,
                ),
              ),
          ],
        ),
          ],
        ),
      ),
    );
  }
}

class _NavIndicator extends StatelessWidget {
  const _NavIndicator({required this.index, required this.count});
  final int index;
  final int count;

  @override
  Widget build(BuildContext context) {
    final reduce = CN.reduceMotion(context);
    final d = reduce ? Duration.zero : const Duration(milliseconds: 460);
    final x = count <= 1 ? 0.0 : -1 + 2 * index / (count - 1);
    return Positioned.fill(
      child: RepaintBoundary(
        child: Stack(
          children: [
            AnimatedAlign(
              alignment: AlignmentDirectional(x, -1),
              duration: d,
              curve: Curves.easeOutBack,
              child: FractionallySizedBox(
                widthFactor: 1 / count,
                child: Padding(
                  padding: const EdgeInsets.only(top: 6.5),
                  child: Center(
                    heightFactor: 1,
                    child: Container(
                      key: const Key('nav-indicator'),
                      width: 54,
                      height: 34,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [CN.primary.withValues(alpha: 0.28), CN.primary.withValues(alpha: 0.12)],
                        ),
                        border: Border.all(color: CN.primary.withValues(alpha: 0.35)),
                        boxShadow: [BoxShadow(color: CN.primary.withValues(alpha: 0.25), blurRadius: 14, spreadRadius: -2)],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            AnimatedAlign(
              alignment: AlignmentDirectional(x, 1),
              duration: reduce ? Duration.zero : const Duration(milliseconds: 560),
              curve: Curves.easeOutCubic,
              child: FractionallySizedBox(
                widthFactor: 1 / count,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Center(
                    heightFactor: 1,
                    child: Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: CN.primary,
                        boxShadow: [BoxShadow(color: CN.primary.withValues(alpha: 0.8), blurRadius: 6)],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({required this.item, required this.selected, required this.onTap, this.badge});
  final _NavItem item;
  final bool selected;
  final VoidCallback onTap;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      label: item.label,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                AnimatedContainer(
                  duration: CN.medium,
                  curve: Curves.easeOutBack,
                  padding: EdgeInsets.symmetric(horizontal: selected ? 16 : 8, vertical: 5),
                  child: AnimatedSwitcher(
                    duration: CN.fast,
                    transitionBuilder: (c, a) => ScaleTransition(
                      scale: CurvedAnimation(parent: a, curve: Curves.easeOutBack),
                      child: RotationTransition(turns: Tween<double>(begin: -0.08, end: 0).animate(a), child: c),
                    ),
                    child: Icon(
                      selected ? item.activeIcon : item.icon,
                      key: ValueKey(selected),
                      color: selected ? CN.primary : CN.textDim,
                      size: 23,
                    ),
                  ),
                ),
                if (badge != null) PositionedDirectional(top: -4, end: -2, child: badge!),
              ],
            ),
            const SizedBox(height: 3),
            AnimatedDefaultTextStyle(
              duration: CN.fast,
              style: TextStyle(
                fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont],
                fontSize: 11,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? CN.text : CN.textFaint,
              ),
              // one line, shrunk if needed: six tabs at large text sizes must not grow the bar (2026-12-29)
              child: FittedBox(fit: BoxFit.scaleDown, child: Text(item.label, maxLines: 1, softWrap: false)),
            ),
          ],
        ),
      ),
    );
  }
}
