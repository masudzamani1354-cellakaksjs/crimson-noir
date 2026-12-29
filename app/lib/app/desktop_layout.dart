// Wide-window layout (desktop windows, tablets in landscape): a side rail instead of the floating bottom bar,
// pages centred at a readable width, and keyboard shortcuts. Below [kWideBreakpoint] nothing here changes the
// phone layout.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../core/offline_queue.dart';
import '../core/platform/desktop.dart';
import '../core/widgets/cn_widgets.dart';
import 'theme.dart';
import '../core/mode/app_side.dart';

/// Windows at least this wide (logical px) get the side rail.
const double kWideBreakpoint = 900;

/// Pages never get wider than this; the rest of the window is background.
const double kContentMaxWidth = 1100;

bool isWideLayout(BuildContext context) => MediaQuery.sizeOf(context).width >= kWideBreakpoint;

/// Centres [child] at [kContentMaxWidth] when there is more room, and tells it (MediaQuery size) how wide it
/// really is, so grids and breakpoints inside a page measure the page, not the window.
class DesktopFrame extends StatelessWidget {
  const DesktopFrame({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        if (!box.hasBoundedWidth || box.maxWidth <= kContentMaxWidth) return child;
        final mq = MediaQuery.of(context);
        return ColoredBox(
          color: CN.bg,
          child: Center(
            child: SizedBox(
              width: kContentMaxWidth,
              child: MediaQuery(data: mq.copyWith(size: Size(kContentMaxWidth, mq.size.height)), child: child),
            ),
          ),
        );
      },
    );
  }
}

class RailEntry {
  const RailEntry(this.icon, this.activeIcon, this.label, {this.route, this.branch});
  final IconData icon;
  final IconData activeIcon;
  final String label;

  /// A full-screen page pushed on top ([route]) or a shell tab ([branch]).
  final String? route;
  final int? branch;
}

/// Pages reachable from the rail besides the five tabs (the same ones Home lists).
const railMore = [
  RailEntry(Icons.record_voice_over_outlined, Icons.record_voice_over_rounded, 'مکالمه', route: '/conversation'),
  RailEntry(Icons.auto_stories_outlined, Icons.auto_stories_rounded, 'مانگا و داستان', route: '/manga'),
  RailEntry(Icons.bookmarks_outlined, Icons.bookmarks_rounded, 'واژگان من', route: '/vocabulary'),
  RailEntry(Icons.favorite_outline_rounded, Icons.favorite_rounded, 'علاقه‌مندی‌ها', route: '/favorites'),
  RailEntry(Icons.graphic_eq_outlined, Icons.graphic_eq_rounded, 'صدا', route: '/voice'),
  RailEntry(Icons.download_outlined, Icons.download_rounded, 'بسته‌های دانلودی', route: '/packs'),
  RailEntry(Icons.monitor_heart_outlined, Icons.monitor_heart_rounded, 'گزارش‌ها', route: '/reports'),
  RailEntry(Icons.tune_outlined, Icons.tune_rounded, 'تنظیمات', route: '/settings'),
];

/// The side navigation of the wide layout (on the right in RTL).
class SideRail extends StatelessWidget {
  const SideRail({super.key, required this.tabs, required this.index, required this.onTab, this.queue});
  final List<RailEntry> tabs;
  final int index;
  final ValueChanged<int> onTab;
  final TranslationQueue? queue;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).height < 640;
    return Container(
      width: 236,
      decoration: BoxDecoration(
        color: CN.surface,
        border: BorderDirectional(end: BorderSide(color: CN.line)),
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 18, 12, 16),
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(8, 0, 8, 14),
              child: Row(
                children: [
                  Icon(Icons.translate_rounded, color: CN.primary, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('Crimson Noir',
                        textDirection: TextDirection.ltr,
                        textAlign: TextAlign.start,
                        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: CN.text, letterSpacing: 0.4)),
                  ),
                  const NetIndicator(compact: true),
                ],
              ),
            ),
            for (var i = 0; i < tabs.length; i++)
              _RailTile(
                entry: tabs[i],
                selected: i == index,
                hint: 'Ctrl+${i + 1}',
                onTap: () => onTab(i),
                badge: i == 1 && queue != null
                    ? ListenableBuilder(
                        listenable: queue!,
                        builder: (_, _) => queue!.pendingCount == 0
                            ? const SizedBox.shrink()
                            : Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                decoration: BoxDecoration(color: CN.accent, borderRadius: BorderRadius.circular(8)),
                                child: Text(faDigits(queue!.pendingCount),
                                    style: TextStyle(fontSize: 11, color: CN.onAccent, fontWeight: FontWeight.w800)),
                              ),
                      )
                    : null,
              ),
            Padding(
              padding: EdgeInsets.symmetric(vertical: compact ? 6 : 12, horizontal: 8),
              child: Divider(height: 1, color: CN.line),
            ),
            // only this side's pages (the manga page is the Persian side's)
            for (final e in railMore.where((e) => e.route == null || SideFeatures.allowed(e.route!, AppSide.of(context))))
              _RailTile(
                entry: e,
                selected: false,
                dense: true,
                hint: e.route == '/settings' ? 'Ctrl+,' : null,
                onTap: () => context.push(e.route!),
              ),
          ],
        ),
      ),
    );
  }
}

class _RailTile extends StatelessWidget {
  const _RailTile({required this.entry, required this.selected, required this.onTap, this.hint, this.badge, this.dense = false});
  final RailEntry entry;
  final bool selected;
  final VoidCallback onTap;
  final String? hint;
  final Widget? badge;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final tile = Semantics(
      selected: selected,
      button: true,
      label: loc(entry.label),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Material(
          color: selected ? CN.primary.withValues(alpha: 0.16) : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: selected ? BorderSide(color: CN.primary.withValues(alpha: 0.35)) : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            mouseCursor: SystemMouseCursors.click,
            hoverColor: CN.text.withValues(alpha: 0.06),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 12, vertical: dense ? 8 : 11),
              child: Row(
                children: [
                  Icon(selected ? entry.activeIcon : entry.icon, size: dense ? 19 : 22, color: selected ? CN.primary : CN.textDim),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      loc(entry.label),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: dense ? 13.5 : 14.5,
                        fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                        color: selected ? CN.text : CN.textDim,
                      ),
                    ),
                  ),
                  ?badge,
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return hint == null ? tile : Tooltip(message: hint!, waitDuration: const Duration(milliseconds: 600), child: tile);
  }
}

/// App-wide desktop keys while the shell is on screen: Ctrl+1…6 switch tabs, Ctrl+, opens Settings. Uses the hardware keyboard handler, so it works whatever has focus.
class DesktopKeys {
  DesktopKeys({required this.onTab, required this.router});
  final ValueChanged<int> onTab;
  final GoRouter Function() router;
  bool _on = false;

  void attach() {
    if (_on || !isDesktop) return;
    _on = true;
    HardwareKeyboard.instance.addHandler(_handle);
  }

  void detach() {
    if (!_on) return;
    _on = false;
    HardwareKeyboard.instance.removeHandler(_handle);
  }

  static const _digits = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
  ];

  bool _handle(KeyEvent e) {
    if (e is! KeyDownEvent) return false;
    final kb = HardwareKeyboard.instance;
    if (kb.isControlPressed && !kb.isAltPressed && !kb.isShiftPressed) {
      final i = _digits.indexOf(e.logicalKey);
      if (i >= 0) {
        final r = router();
        // close pushed full-screen pages first, so the tab is what you see
        while (r.canPop() && !_isShellLocation(r)) {
          r.pop();
        }
        onTab(i);
        return true;
      }
      if (e.logicalKey == LogicalKeyboardKey.comma) {
        unawaited(router().push('/settings'));
        return true;
      }
    }
    return false;
  }

  static bool _isShellLocation(GoRouter r) {
    final loc = r.routerDelegate.currentConfiguration.uri.path;
    return loc == '/' || loc.startsWith('/translator') || loc.startsWith('/course') || loc.startsWith('/academy') || loc.startsWith('/dictionary') || loc.startsWith('/history');
  }
}
