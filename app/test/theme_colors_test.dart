// Theme engine guard, for EVERY registered theme × light/dark:
//  1. WCAG AA: text tiers on background / surface / raised surface, button text on primary /
//     secondary / accent / audio / copy buttons.
//  2. Source scan: no hard-coded colour in lib/ outside the theme files (lib/app/theme.dart,
//     lib/app/themes/**). lib/audio/** (voice work, merged separately) is reported, not failed.
//  3. ColorScheme: every colour is a token or a blend of two tokens.
//  4. Screens paint only theme colours (several themes, both modes).
//  5. Hot-swap and persistence; first-launch picker flow.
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
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers.dart';

double contrast(Color fg, Color bg) => ThemeTokens.contrast(fg, bg);

/// True when [c] (RGB) is a token of [t] or lies between two of them (any opacity allowed).
bool onTheme(Color c, ThemeTokens t, [List<Color> extra = const []]) {
  final pal = [...t.palette, ...extra, const Color(0xFF000000), const Color(0xFFFFFFFF)];
  final x = [c.r * 255, c.g * 255, c.b * 255];
  for (final p in pal) {
    for (final q in pal) {
      final a = [p.r * 255, p.g * 255, p.b * 255];
      final b = [q.r * 255, q.g * 255, q.b * 255];
      final d = [for (var i = 0; i < 3; i++) b[i] - a[i]];
      final dd = d.fold<double>(0, (s, v) => s + v * v);
      var k = dd == 0 ? 0.0 : [for (var i = 0; i < 3; i++) (x[i] - a[i]) * d[i]].fold<double>(0, (s, v) => s + v) / dd;
      k = k.clamp(0.0, 1.0);
      if ([for (var i = 0; i < 3; i++) (a[i] + k * d[i] - x[i]).abs()].reduce(math.max) <= 4) return true;
    }
  }
  return false;
}

String hex(Color c) => '#${c.toARGB32().toRadixString(16).padLeft(8, '0')}';

void main() {
  tearDown(() => ThemeController.I.debugReset());

  test('18 themes in three categories, English names, unique ids', () {
    expect(cnThemes.length, 18);
    expect(cnThemes.first.name, 'Crimson Noir');
    expect(cnThemes.map((t) => t.id).toSet().length, 18);
    expect(cnThemes.where((t) => t.category == ThemeCategory.special).length, 13);
    expect(cnThemes.where((t) => t.category == ThemeCategory.minimal).length, 4);
    for (final t in cnThemes) {
      expect(RegExp(r'^[A-Za-z ]+$').hasMatch(t.name), isTrue, reason: t.name);
    }
    expect(themeById('rainbow').spectrum, isNotNull);
    expect(themeById('nope').id, 'crimson_noir');
  });

  group('WCAG AA', () {
    for (final p in cnThemes) {
      for (final dark in [false, true]) {
        test('${p.name} ${dark ? 'dark' : 'light'}', () {
          final t = p.tokens(dark);
          final bad = <String>[];
          void need(String what, Color fg, Color bg, double r) {
            final c = contrast(fg, bg);
            if (c < r) bad.add('$what ${c.toStringAsFixed(2)} < $r');
          }

          for (final (bn, bg) in [('background', t.background), ('surface', t.surface), ('surfaceHigh', t.surfaceHigh)]) {
            for (final (n, fg) in [
              ('textPrimary', t.textPrimary), ('textSecondary', t.textSecondary), ('textFaint', t.textFaint),
              ('primaryText', t.primaryText), ('secondaryText', t.secondaryText), ('accentText', t.accentText),
              ('errorText', t.errorText), ('candidate', t.candidate),
            ]) {
              need('$n on $bn', fg, bg, 4.5);
            }
            for (final (n, fg) in [('audio', t.audio), ('error', t.error), ('success', t.success)]) {
              need('$n (icon) on $bn', fg, bg, 3);
            }
          }
          need('buttonText on primary', t.buttonText, t.primary, 4.5);
          need('onSecondary on secondary', t.onSecondary, t.secondary, 4.5);
          need('onAccent on accent', t.onAccent, t.accent, 4.5);
          need('onAudio on audio', t.onAudio, t.audio, 4.5);
          need('onCopyAll on copyAll', t.onCopyAll, t.copyAll, 4.5);
          need('onCopySection on copySection', t.onCopySection, t.copySection, 4.5);
          expect(bad, isEmpty, reason: bad.join('\n'));
        });
      }
    }
  });

  test('no hard-coded colours outside the theme files', () {
    final bad = <String>[];
    final audio = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      final p = f.path.replaceAll('\\', '/');
      if (!p.endsWith('.dart') || p.endsWith('.g.dart') || p == 'lib/app/theme.dart' || p.startsWith('lib/app/themes/')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        if (l.trimLeft().startsWith('//')) continue;
        final hits = [
          for (final m in RegExp(r'\bColors\.(\w+)').allMatches(l))
            if (m.group(1) != 'transparent') m.group(0)!,
          if (RegExp(r'\bColor\(0x|Color\.fromARGB|Color\.fromRGBO|\bCN\.(crimson|obsidian|graphite|gold|pearl)\b').hasMatch(l)) l.trim(),
        ];
        for (final h in hits) {
          (p.startsWith('lib/audio/') ? audio : bad).add('$p:${i + 1}: $h');
        }
      }
    }
    if (audio.isNotEmpty) {
      // ignore: avoid_print
      print('lib/audio still uses fixed colours (voice work, to move to CN tokens when merged):\n${audio.join('\n')}');
    }
    expect(bad, isEmpty, reason: 'use CN.* tokens:\n${bad.join('\n')}');
  });

  test('every ColorScheme colour is a theme token or a blend', () {
    for (final p in cnThemes) {
      for (final dark in [false, true]) {
        ThemeController.I.debugReset(palette: p, dark: dark);
        final s = CNTheme.dark().colorScheme;
        final t = p.tokens(dark);
        expect(s.brightness, dark ? Brightness.dark : Brightness.light);
        final all = {
          'primary': s.primary, 'onPrimary': s.onPrimary, 'primaryContainer': s.primaryContainer, 'secondary': s.secondary,
          'onSecondary': s.onSecondary, 'secondaryContainer': s.secondaryContainer, 'tertiary': s.tertiary, 'error': s.error,
          'errorContainer': s.errorContainer, 'surface': s.surface, 'onSurface': s.onSurface, 'onSurfaceVariant': s.onSurfaceVariant,
          'surfaceBright': s.surfaceBright, 'surfaceContainerLow': s.surfaceContainerLow, 'surfaceContainerHighest': s.surfaceContainerHighest,
          'outline': s.outline, 'outlineVariant': s.outlineVariant, 'inverseSurface': s.inverseSurface,
        };
        final off = [for (final e in all.entries) if (!onTheme(e.value, t)) '${e.key} ${hex(e.value)}'];
        expect(off, isEmpty, reason: '${p.name} ${dark ? 'dark' : 'light'}: $off');
        expect(s.surfaceTint.a, 0);
      }
    }
  });

  group('screens paint only theme colours', () {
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
    final combos = [('crimson_noir', true), ('crimson_noir', false), ('rainbow', false), ('manga', true), ('ocean', false), ('miku', true)];
    final routes = ['/', '/translator', '/academy', '/academy/kanji', '/academy/practice?char=あ', '/dictionary', '/history', '/settings', '/reports', '/manga', '/appearance'];
    for (final (id, dark) in combos) {
      for (final route in routes) {
        testWidgets('$id ${dark ? 'dark' : 'light'} $route', (t) async {
          ThemeController.I.debugReset(palette: themeById(id), dark: dark);
          t.view.physicalSize = const Size(393, 851) * 2.75;
          t.view.devicePixelRatio = 2.75;
          addTearDown(t.view.reset);
          await t.runAsync(() async => buildTestEnv());
          await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: route)));
          for (var i = 0; i < 25; i++) {
            await t.pump(const Duration(milliseconds: 80));
          }
          final tok = CN.t;
          final extra = <Color>[...?CN.spectrum, for (final p in cnThemes) ...[p.light.primary, p.light.secondary, p.light.accent, p.dark.primary, p.dark.secondary, p.dark.accent]];
          final off = <String>{};
          // theme cards on /appearance show other themes' circles: allowed via [extra]
          void check(Color? c, String what) {
            if (c == null || c.a == 0) return;
            if (!onTheme(c, tok, route == '/appearance' ? [...extra, for (final p in cnThemes) ...[...p.tokens(dark).palette, ...?p.spectrum]] : CN.spectrum ?? const [])) {
              off.add('$what ${hex(c)}');
            }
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
          for (final e in find.byType(DecoratedBox).evaluate()) {
            final d = (e.widget as DecoratedBox).decoration;
            if (d is BoxDecoration) {
              check(d.color, 'box color');
              final b = d.border;
              if (b is Border && b.top.style != BorderStyle.none) check(b.top.color, 'box border');
              d.gradient?.colors.forEach((c) => check(c, 'gradient'));
            }
          }
          for (final e in find.byType(Material).evaluate()) {
            check((e.widget as Material).color, 'material');
          }
          expect(off, isEmpty, reason: off.join('\n'));
        });
      }
    }
  });

  group('hot-swap, persistence, first launch', () {
    setUp(() {
      TranslatorController.resetShared();
      UserStore.debugUse(UserStore.inMemory());
    });

    Future<void> frames(WidgetTester t, [int n = 12]) async {
      for (var i = 0; i < n; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
        await t.pump(const Duration(milliseconds: 60));
      }
    }

    testWidgets('picking a theme and dark mode hot-swaps open pages and is saved', (t) async {
      t.view.physicalSize = const Size(393, 1400) * 2.75;
      t.view.devicePixelRatio = 2.75;
      addTearDown(t.view.reset);
      await t.runAsync(() async => buildTestEnv());
      await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: '/appearance')));
      await frames(t, 20);
      Color scaffoldBg() => Theme.of(t.element(find.byType(Scaffold).last)).scaffoldBackgroundColor;
      expect(scaffoldBg(), crimsonNoirPalette.dark.background);

      await t.tap(find.byKey(const Key('theme-tab-minimal')));
      await frames(t);
      await t.tap(find.byKey(const Key('theme-card-ocean')));
      await frames(t, 12);
      expect(ThemeController.I.palette.id, 'ocean');
      expect(scaffoldBg(), oceanPalette.dark.background);
      // a widget that reads CN.* directly was rebuilt with the new tokens
      final title = t.widget<Text>(find.descendant(of: find.byKey(const Key('theme-preview')), matching: find.text('Ocean')));
      expect(title.style?.color, oceanPalette.dark.buttonText);

      await t.tap(find.byKey(const Key('theme-dark-switch')));
      await frames(t, 12);
      expect(ThemeController.I.dark, isFalse);
      expect(scaffoldBg(), oceanPalette.light.background);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString(ThemeController.keyTheme), 'ocean');
      expect(prefs.getBool(ThemeController.keyDark), isFalse);

      // a restart restores it before the first frame
      ThemeController.I.debugReset();
      ThemeController.I.restore(prefs);
      expect(ThemeController.I.palette.id, 'ocean');
      expect(ThemeController.I.dark, isFalse);
    });

    testWidgets('first launch: splash → picker → «شروع» → home, then never again', (t) async {
      t.view.physicalSize = const Size(393, 851) * 2.75;
      t.view.devicePixelRatio = 2.75;
      addTearDown(t.view.reset);
      await t.runAsync(() async => buildTestEnv(prefs: {'intro_mode': 'off'}));
      final prefs = await SharedPreferences.getInstance();
      ThemeController.I.restore(prefs); // no hasSelectedTheme yet
      expect(ThemeController.I.hasSelectedTheme, isFalse);
      final router = buildRouter();
      await t.pumpWidget(CrimsonNoirApp(router: router));
      await frames(t, 20);
      expect(router.routerDelegate.currentConfiguration.uri.path, '/theme-setup');
      expect(find.byKey(const Key('theme-preview')), findsOneWidget);
      await t.tap(find.byKey(const Key('theme-tab-special')));
      await frames(t);
      await t.ensureVisible(find.byKey(const Key('theme-card-miku')));
      await t.tap(find.byKey(const Key('theme-card-miku')));
      await frames(t);
      await t.tap(find.byKey(const Key('theme-start')));
      await frames(t, 20);
      expect(router.routerDelegate.currentConfiguration.uri.path, '/');
      expect(prefs.getBool(ThemeController.keySelected), isTrue);
      expect(prefs.getString(ThemeController.keyTheme), 'miku');

      ThemeController.I.restore(prefs);
      expect(ThemeController.I.hasSelectedTheme, isTrue);
    });
  });
}
