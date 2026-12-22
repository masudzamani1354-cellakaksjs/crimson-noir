import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';

import 'router.dart';
import 'theme.dart';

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
    applySystemBars();
  }

  @override
  void dispose() {
    ThemeController.I.removeListener(_onTheme);
    super.dispose();
  }

  /// Hot-swap: new ThemeData, and every element rebuilds so widgets that read CN.* pick up the new
  /// tokens on all open pages (state, scroll positions and routes are kept).
  void _onTheme() {
    if (!mounted) return;
    setState(() => _theme = CNTheme.dark());
    void rebuild(Element e) {
      e.markNeedsBuild();
      e.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
    applySystemBars();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'Crimson Noir',
      debugShowCheckedModeBanner: false,
      theme: _theme,
      darkTheme: _theme,
      themeMode: CN.isDark ? ThemeMode.dark : ThemeMode.light,
      themeAnimationDuration: const Duration(milliseconds: 300),
      themeAnimationCurve: Curves.easeOutCubic,
      locale: const Locale('fa'),
      supportedLocales: const [Locale('fa'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: _router,
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: ThemeSwapFade(child: child ?? const SizedBox()),
      ),
    );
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

  @override
  void initState() {
    super.initState();
    ThemeController.I.beforeChange = _capture;
  }

  void _capture() {
    if (!mounted || CN.reduceMotion(context)) return;
    try {
      final ro = _key.currentContext?.findRenderObject();
      if (ro is! RenderRepaintBoundary || !ro.hasSize || ro.debugNeedsPaint) return;
      final img = ro.toImageSync(pixelRatio: MediaQuery.devicePixelRatioOf(context));
      _snap?.dispose();
      setState(() => _snap = img);
      _c.forward(from: 0);
    } catch (_) {}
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
                child: RawImage(image: snap, fit: BoxFit.fill),
              ),
            ),
          ),
      ],
    );
  }
}
