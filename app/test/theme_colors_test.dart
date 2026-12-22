// Brand-colour guard and WCAG contrast checks.
//  1. Source scan: no hard-coded colours outside the theme (lib/app/theme.dart). Exceptions: the
//     splash logo artwork (burgundy CN1 logo, white outline on black, chosen by the user) and the
//     audio package (lib/audio/**, owned by the voice work: turquoise speaker, karaoke yellow).
//  2. Theme scan: every ColorScheme colour is a brand colour or a blend of two brand colours.
//  3. Screen scan: every colour painted by text, icons and decorations on the main screens is a
//     brand colour (any opacity) or a blend of two.
//  4. Contrast: text tiers keep WCAG AA on Obsidian / Graphite.
import 'dart:io';
import 'dart:math' as math;

import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:crimson_noir/features/dictionary/user_store.dart';
import 'package:crimson_noir/features/translator/translator_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

double _lum(Color c) {
  double f(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
}

/// Contrast of [fg] (alpha-composited on [bg]) against [bg].
double contrast(Color fg, Color bg) {
  final c = Color.alphaBlend(fg, bg);
  final a = _lum(c), b = _lum(bg);
  return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
}

/// True when [c] (RGB, alpha ignored) is a palette colour or lies on the line between two of them.
bool onBrand(Color c) {
  final x = [c.r * 255, c.g * 255, c.b * 255];
  for (final p in CN.palette) {
    for (final q in CN.palette) {
      final a = [p.r * 255, p.g * 255, p.b * 255];
      final b = [q.r * 255, q.g * 255, q.b * 255];
      final d = [for (var i = 0; i < 3; i++) b[i] - a[i]];
      final dd = d.fold<double>(0, (s, v) => s + v * v);
      var t = dd == 0 ? 0.0 : [for (var i = 0; i < 3; i++) (x[i] - a[i]) * d[i]].fold<double>(0, (s, v) => s + v) / dd;
      t = t.clamp(0.0, 1.0);
      var ok = true;
      for (var i = 0; i < 3; i++) {
        if ((a[i] + t * d[i] - x[i]).abs() > 4) ok = false;
      }
      if (ok) return true;
    }
  }
  return false;
}

String hex(Color c) => '#${c.toARGB32().toRadixString(16).padLeft(8, '0')}';

void main() {
  group('contrast (WCAG AA)', () {
    final surfaces = {'obsidian': CN.obsidian, 'graphite': CN.graphite, 'graphiteHigh': CN.graphiteHigh};
    final body = {'pearl': CN.pearl, 'pearlDim': CN.pearlDim, 'pearlFaint': CN.pearlFaint, 'gold': CN.gold, 'crimsonText': CN.crimsonText, 'audio': CN.audio};
    for (final s in surfaces.entries) {
      for (final f in body.entries) {
        test('${f.key} on ${s.key} ≥ 4.5', () => expect(contrast(f.value, s.value), greaterThanOrEqualTo(4.5)));
      }
      test('crimson (large text, icons) on ${s.key} ≥ 3', () => expect(contrast(CN.crimson, s.value), greaterThanOrEqualTo(3)));
    }
    test('crimson body text on obsidian ≥ 4.5', () => expect(contrast(CN.crimson, CN.obsidian), greaterThanOrEqualTo(4.5)));
    for (final bg in {'pearl': CN.pearl, 'gold': CN.gold, 'salmon': CN.salmon, 'audio': CN.audio}.entries) {
      test('obsidian text on ${bg.key} ≥ 4.5', () => expect(contrast(CN.obsidian, bg.value), greaterThanOrEqualTo(4.5)));
    }
    // Pearl on the crimson translate button: the brand pairing. Labels there are bold 15–16.5 sp;
    // it passes the 3:1 bar for large text / UI components, not 4.5 (documented in APP_NOTES).
    test('pearl on crimson ≥ 3 (button labels)', () => expect(contrast(CN.pearl, CN.crimson), greaterThanOrEqualTo(3)));
  });

  test('no hard-coded colours outside the theme', () {
    final bad = <String>[];
    final allowFiles = {'lib/app/theme.dart', 'lib/app/splash_screen.dart'};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final p = f.path.replaceAll('\\', '/');
      if (!p.endsWith('.dart') || p.endsWith('.g.dart') || p.startsWith('lib/audio/') || allowFiles.contains(p)) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        if (l.trimLeft().startsWith('//')) continue;
        for (final m in RegExp(r'\bColors\.(\w+)').allMatches(l)) {
          if (m.group(1) != 'transparent') bad.add('$p:${i + 1}: ${m.group(0)}');
        }
        if (RegExp(r'\bColor\(0x|Color\.fromARGB|Color\.fromRGBO').hasMatch(l)) bad.add('$p:${i + 1}: ${l.trim()}');
      }
    }
    expect(bad, isEmpty, reason: 'use CN.* tokens:\n${bad.join('\n')}');
  });

  test('every ColorScheme / component colour is on-brand', () {
    final s = CNTheme.dark().colorScheme;
    final all = {
      'primary': s.primary, 'onPrimary': s.onPrimary, 'primaryContainer': s.primaryContainer, 'secondary': s.secondary,
      'secondaryContainer': s.secondaryContainer, 'tertiary': s.tertiary, 'error': s.error, 'errorContainer': s.errorContainer,
      'surface': s.surface, 'onSurface': s.onSurface, 'onSurfaceVariant': s.onSurfaceVariant, 'surfaceDim': s.surfaceDim,
      'surfaceBright': s.surfaceBright, 'surfaceContainerLowest': s.surfaceContainerLowest, 'surfaceContainerLow': s.surfaceContainerLow,
      'surfaceContainer': s.surfaceContainer, 'surfaceContainerHigh': s.surfaceContainerHigh,
      'surfaceContainerHighest': s.surfaceContainerHighest, 'outline': s.outline, 'outlineVariant': s.outlineVariant,
      'inverseSurface': s.inverseSurface, 'inversePrimary': s.inversePrimary, 'shadow': s.shadow,
    };
    final off = [for (final e in all.entries) if (!onBrand(e.value)) '${e.key} ${hex(e.value)}'];
    expect(off, isEmpty);
    expect(s.surfaceTint.a, 0, reason: 'no crimson tint on elevated surfaces');
  });

  group('screens paint only brand colours', () {
    final asset = File('assets/db/dict.sqlite.gz');
    setUpAll(() {
      if (!asset.existsSync()) return;
      final dir = Directory.systemTemp.createTempSync('cn_colors');
      final f = File('${dir.path}/dict.sqlite')..writeAsBytesSync(gzip.decode(asset.readAsBytesSync()));
      DictDb.debugUse(DictDb.openFile(f.path));
    });
    setUp(() {
      TranslatorController.resetShared();
      UserStore.debugUse(UserStore.inMemory());
    });
    for (final route in ['/', '/translator', '/academy', '/academy/hiragana', '/academy/kanji', '/academy/practice?char=あ', '/dictionary', '/history', '/settings', '/reports', '/manga', '/favorites', '/vocabulary']) {
      testWidgets(route, (t) async {
        t.view.physicalSize = const Size(393, 851) * 2.75;
        t.view.devicePixelRatio = 2.75;
        addTearDown(t.view.reset);
        await t.runAsync(() async => buildTestEnv());
        await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: route)));
        for (var i = 0; i < 25; i++) {
          await t.pump(const Duration(milliseconds: 80));
        }
        final off = <String>{};
        void check(Color? c, String what) {
          if (c == null || c.a == 0) return;
          if (!onBrand(c)) off.add('$what ${hex(c)}');
        }

        void span(InlineSpan s) {
          if (s is TextSpan) {
            check(s.style?.color, 'text «${(s.text ?? '').characters.take(12)}»');
            check(s.style?.backgroundColor, 'text background');
            s.children?.forEach(span);
          }
        }

        for (final e in find.byType(RichText).evaluate()) {
          final ro = e.renderObject;
          if (ro is RenderParagraph) span(ro.text);
        }
        for (final e in find.byType(Icon).evaluate()) {
          final w = e.widget as Icon;
          check(w.color ?? IconTheme.of(e).color, 'icon ${w.icon?.codePoint.toRadixString(16)}');
        }
        void deco(Decoration? d, String w) {
          if (d is BoxDecoration) {
            check(d.color, '$w color');
            final b = d.border;
            if (b is Border && b.top.style != BorderStyle.none) check(b.top.color, '$w border');
            d.gradient?.colors.forEach((c) => check(c, '$w gradient'));
            d.boxShadow?.forEach((s) => check(s.color, '$w shadow'));
          }
        }

        for (final e in find.byType(DecoratedBox).evaluate()) {
          deco((e.widget as DecoratedBox).decoration, 'box');
        }
        for (final e in find.byType(Material).evaluate()) {
          check((e.widget as Material).color, 'material');
        }
        expect(off, isEmpty, reason: off.join('\n'));
      });
    }
  });
}
