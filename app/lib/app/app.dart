import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';

import '../audio/widgets/mini_player.dart';
import '../core/mode/app_side.dart';
import '../core/notify/section_notify.dart';
import 'router.dart';
import 'splash_screen.dart' show SplashGate;
import 'theme.dart';

/// The app's root ScaffoldMessenger (in-app notices that are not tied to one page).
final rootMessengerKey = GlobalKey<ScaffoldMessengerState>(debugLabel: 'root-messenger');

/// The tab roots: a notification for one of them switches tabs instead of pushing a second copy.
const kTabRoots = {'/translator', '/course', '/academy', '/dictionary', '/history'};

class CrimsonNoirApp extends StatefulWidget {
  const CrimsonNoirApp({super.key, this.router});
  final GoRouter? router;
  @override
  State<CrimsonNoirApp> createState() => _CrimsonNoirAppState();
}

class _CrimsonNoirAppState extends State<CrimsonNoirApp> {
  late final GoRouter _router = widget.router ?? buildRouter();
  late ThemeData _theme = CNTheme.dark();

  @override
  void initState() {
    super.initState();
    ThemeController.I.addListener(_onTheme);
    AppSideController.I.addListener(_onSide);
    applySystemBars();
    // a tapped section notification opens its section (also when it started the app)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pl = SectionNotify.I.platform;
      if (pl is DesktopNotifyPlatform) pl.inApp = _showInAppNotice;
      SectionNotify.I.start(_openFromNotification);
    });
  }

  /// A tapped notification: once the intro has handed over (at once when the app was already open), a tab root is
  /// switched to (go), any other page is pushed over the current tab.
  Future<void> _openFromNotification(String route) async {
    await SplashGate.handedOver.future.timeout(const Duration(seconds: 15), onTimeout: () {});
    if (!mounted) return;
    if (_router.routerDelegate.currentConfiguration.uri.path == '/update') return; // a required update comes first
    if (route == '/' || kTabRoots.contains(route)) {
      _router.go(route);
    } else {
      unawaited(_router.push(route));
    }
  }

  /// Desktop without a system notifier (Windows): the reminder shows as a snackbar with «open».
  void _showInAppNotice(NotifyText t, String route) {
    final m = rootMessengerKey.currentState;
    if (m == null) return;
    final ja = AppSideController.I.value == AppSide.ja;
    m.showSnackBar(SnackBar(
      content: Text('${rubyBase(t.title)}\n${rubyBase(t.body)}', maxLines: 4, overflow: TextOverflow.ellipsis),
      duration: const Duration(seconds: 8),
      action: SnackBarAction(label: ja ? '開く' : 'باز کن', onPressed: () => _openFromNotification(route)),
    ));
  }

  /// Side switch (Settings «زبان من»): new locale + text direction, and every open page rebuilds so labels
  /// read through tr() follow at once.
  void _onSide() {
    if (!mounted) return;
    setState(() {});
    void rebuild(Element e) {
      e.markNeedsBuild();
      e.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
  }

  @override
  void dispose() {
    ThemeController.I.removeListener(_onTheme);
    AppSideController.I.removeListener(_onSide);
    super.dispose();
  }

  /// Hot-swap: new ThemeData, and every element rebuilds so widgets that read CN.* pick up the new
  /// tokens on all open pages (state, scroll positions and routes are kept).
  ///
  /// Only what is on screen is rebuilt in the switch frame: subtrees under an [Offstage] that is hidden (the other
  /// tabs of the IndexedStack) are rebuilt one per frame right after it, before anyone can see them. Rebuilding every
  /// element of every open tab in one frame was the theme switch's long frame (perf tour, 2026-12-28).
  void _onTheme() {
    if (!mounted) return;
    setState(() => _theme = CNTheme.dark());
    final hidden = <Element>[];
    void rebuild(Element e) {
      e.markNeedsBuild();
      final w = e.widget;
      if (w is Offstage && w.offstage) {
        hidden.add(e);
        return;
      }
      e.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
    _rebuildLater(hidden);
    applySystemBars();
  }

  /// Rebuilds the hidden subtrees [hidden] one per frame (each is marked, with all its descendants).
  void _rebuildLater(List<Element> hidden) {
    if (hidden.isEmpty) return;
    final gen = ++_themeGen;
    var i = 0;
    void next(Duration _) {
      if (!mounted || gen != _themeGen) return; // a newer switch took over (it marks everything again)
      if (i >= hidden.length) return;
      final root = hidden[i++];
      if (root.mounted) {
        void mark(Element e) {
          e.markNeedsBuild();
          e.visitChildren(mark);
        }

        root.visitChildren(mark);
      }
      if (i < hidden.length) SchedulerBinding.instance.scheduleFrameCallback(next, rescheduling: false);
      SchedulerBinding.instance.scheduleFrame();
    }

    // after the switch frame (and its cross-fade's first frame) has been drawn
    SchedulerBinding.instance.addPostFrameCallback((_) => SchedulerBinding.instance.scheduleFrameCallback(next));
  }

  int _themeGen = 0;

  @override
  Widget build(BuildContext context) {
    final side = AppSideController.I.value;
    return AppSideScope(child: MaterialApp.router(
      title: 'Crimson Noir',
      scaffoldMessengerKey: rootMessengerKey,
      debugShowCheckedModeBanner: false,
      theme: _theme,
      darkTheme: _theme,
      themeMode: CN.isDark ? ThemeMode.dark : ThemeMode.light,
      themeAnimationDuration: const Duration(milliseconds: 300),
      themeAnimationCurve: Curves.easeOutCubic,
      locale: side.locale,
      supportedLocales: const [Locale('fa'), Locale('ja'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: _router,
      builder: (context, child) => Directionality(
        textDirection: side.textDirection,
        // the global mini-player floats over every screen while the app's voice plays
        child: MiniPlayerHost(navigatorContext: () => rootNavigatorKey.currentContext, child: ThemeSwapFade(child: child ?? const SizedBox())),
      ),
    ));
  }
}

/// Status / navigation bar colours from the active theme.
void applySystemBars() {
  final dark = CN.isDark;
  SystemChrome.setSystemUIOverlayStyle(
    SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: CN.bg,
      systemNavigationBarIconBrightness: dark ? Brightness.light : Brightness.dark,
    ),
  );
}

/// Cross-fades the whole screen when the theme changes: the last frame is snapshotted just before
/// the switch and fades out over the new colours (300 ms, no flicker). Off under reduced motion.
class ThemeSwapFade extends StatefulWidget {
  const ThemeSwapFade({super.key, required this.child});
  final Widget child;

  /// Cross-fades a snapshot of the current frame out over whatever is shown next ([duration], with a slight
  /// zoom). The splash calls it right before it navigates, so the intro dissolves into Home instead of cutting.
  /// Returns false when nothing was captured (no app shell, reduced motion).
  static bool Function(Duration duration, {double zoom})? crossFadeHook;
  @override
  State<ThemeSwapFade> createState() => _ThemeSwapFadeState();
}

class _ThemeSwapFadeState extends State<ThemeSwapFade> with SingleTickerProviderStateMixin {
  final _key = GlobalKey();
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 300))
    ..addStatusListener((s) {
      if (s == AnimationStatus.completed) _drop();
    });
  ui.Image? _snap;
  double _zoom = 0;

  @override
  void initState() {
    super.initState();
    ThemeController.I.beforeChange = _capture;
    ThemeSwapFade.crossFadeHook = _crossFade;
  }

  void _capture() => _snapshot(const Duration(milliseconds: 300), 0);

  bool _crossFade(Duration d, {double zoom = 0}) => _snapshot(d, zoom);

  bool _snapshot(Duration d, double zoom) {
    if (!mounted || CN.reduceMotion(context)) return false;
    try {
      final ro = _key.currentContext?.findRenderObject();
      if (ro is! RenderRepaintBoundary || !ro.hasSize || ro.debugNeedsPaint) return false;
      final img = ro.toImageSync(pixelRatio: MediaQuery.devicePixelRatioOf(context));
      _snap?.dispose();
      _c.duration = d;
      setState(() {
        _snap = img;
        _zoom = zoom;
      });
      _c.forward(from: 0);
      return true;
    } catch (_) {
      return false;
    }
  }

  void _drop() {
    final s = _snap;
    if (s == null) return;
    setState(() => _snap = null);
    s.dispose();
  }

  @override
  void dispose() {
    if (ThemeController.I.beforeChange == _capture) ThemeController.I.beforeChange = null;
    if (ThemeSwapFade.crossFadeHook == _crossFade) ThemeSwapFade.crossFadeHook = null;
    _c.dispose();
    _snap?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snap = _snap;
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(key: _key, child: widget.child),
        if (snap != null)
          IgnorePointer(
            child: AnimatedBuilder(
              animation: _c,
              builder: (_, _) => Opacity(
                opacity: 1 - Curves.easeOutCubic.transform(_c.value),
                child: Transform.scale(
                  scale: 1 + _zoom * Curves.easeInCubic.transform(_c.value),
                  child: RawImage(image: snap, fit: BoxFit.fill),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
