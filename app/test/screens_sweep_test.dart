// Sweep over every non-voice screen on edge-to-edge phones (3-button bar; gesture bar with large
// text): it renders without exceptions or overflow, and at the end of its scroll no button is left
// behind the floating nav bar or the system bar (a tap there would hit the bar instead).
import 'dart:io';

import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:crimson_noir/features/dictionary/user_store.dart';
import 'package:crimson_noir/features/translator/translator_controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<void> frames(WidgetTester t, [int n = 12]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 80));
  }
}

bool _hitsItself(WidgetTester t, Element e, Offset at) {
  final ro = e.renderObject;
  if (ro == null) return true;
  final result = HitTestResult();
  t.binding.hitTestInView(result, at, t.view.viewId);
  for (final entry in result.path) {
    RenderObject? n = entry.target is RenderObject ? entry.target as RenderObject : null;
    while (n != null) {
      if (n == ro) return true;
      n = n.parent;
    }
  }
  return false;
}

/// Shell tabs and the pages pushed inside them sit under the floating nav bar.
const shellRoutes = ['/', '/translator', '/academy', '/academy/hiragana', '/academy/katakana', '/academy/kanji', '/academy/practice', '/dictionary', '/history'];
const rootRoutes = ['/manga', '/favorites', '/vocabulary', '/reports', '/settings'];

const phones = [
  ('3-button 360x640', Size(360, 640), 3.0, 48.0, 48.0, 1.0),
  ('gesture 393x851 text 1.3', Size(393, 851), 2.75, 24.0, 32.0, 1.3),
];

void main() {
  final asset = File('assets/db/dict.sqlite.gz');
  setUpAll(() {
    if (!asset.existsSync()) return;
    final dir = Directory.systemTemp.createTempSync('cn_sweep');
    final f = File('${dir.path}/dict.sqlite')..writeAsBytesSync(gzip.decode(asset.readAsBytesSync()));
    DictDb.debugUse(DictDb.openFile(f.path));
    UserStore.debugUse(UserStore.inMemory());
  });
  setUp(TranslatorController.resetShared);

  for (final phone in phones) {
    for (final route in [...shellRoutes, ...rootRoutes]) {
      testWidgets('${phone.$1} $route: renders, and nothing tappable is left behind a bar', (t) async {
        final (_, size, dpr, sysBottom, gestBottom, textScale) = phone;
        t.view.physicalSize = size * dpr;
        t.view.devicePixelRatio = dpr;
        t.view.viewPadding = FakeViewPadding(top: 24 * dpr, bottom: sysBottom * dpr);
        t.view.padding = FakeViewPadding(top: 24 * dpr, bottom: sysBottom * dpr);
        t.view.systemGestureInsets = FakeViewPadding(bottom: gestBottom * dpr);
        t.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final errors = <String>[];
        final old = FlutterError.onError;
        FlutterError.onError = (d) {
          final txt = '$d\n${d.informationCollector?.call().join('\n') ?? ''}';
          final where = RegExp(r'lib/[\w/]+\.dart:\d+').firstMatch(txt)?.group(0) ??
              RegExp(r'creator: ([^\n]*\n[^\n]*)').firstMatch(txt)?.group(1)?.replaceAll(RegExp(r'\s+'), ' ') ??
              '?';
          errors.add('${d.exceptionAsString().split('\n').first} @ $where');
        };
        final blocked = <String>[];
        try {
          await t.runAsync(() => buildTestEnv());
          await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: route)));
          await frames(t, 25);

          final underShell = shellRoutes.contains(route);
          final limit = size.height - sysBottom - (underShell ? 76 : 0);

          // scroll every vertical scrollable to its end
          // (repeated: a lazy list only knows its real extent once the last items are built)
          for (var pass = 0; pass < 4; pass++) {
            for (final s in t.stateList<ScrollableState>(find.byType(Scrollable, skipOffstage: false))) {
              final p = s.position;
              if (p.hasContentDimensions && p.axis == Axis.vertical && p.maxScrollExtent > 0 && p.maxScrollExtent.isFinite) p.jumpTo(p.maxScrollExtent);
            }
            await frames(t, 4);
          }

          final tappable = find.byWidgetPredicate(
            (w) =>
                (w is ButtonStyleButton && w.onPressed != null) ||
                (w is IconButton && w.onPressed != null) ||
                (w is InkWell && w.onTap != null) ||
                (w is ListTile && w.onTap != null),
            skipOffstage: false,
          );
          for (final e in tappable.evaluate()) {
            final ro = e.renderObject;
            if (ro is! RenderBox || !ro.hasSize || !ro.attached) continue;
            // offstage (kept-alive / other tab) subtrees are not laid out: skip them
            Rect r;
            try {
              r = MatrixUtils.transformRect(ro.getTransformTo(null), Offset.zero & ro.size);
            } catch (_) {
              continue;
            }
            // only what is on screen in the band where the bars are
            if (r.center.dy < limit - 40 || r.center.dy > size.height || r.center.dx < 0 || r.center.dx > size.width) continue;
            if (r.center.dy > limit + 0.5 && !_hitsItself(t, e, r.center)) {
              final label = e.widget.runtimeType.toString();
              blocked.add('$label at ${r.center.dy.toStringAsFixed(0)} (limit ${limit.toStringAsFixed(0)})');
            } else if (r.center.dy <= limit && !_hitsItself(t, e, r.center)) {
              // the shell's own nav bar buttons are expected to be on top of the page
              final inNav = underShell && r.center.dy > limit;
              if (!inNav) blocked.add('${e.widget.runtimeType} covered at ${r.center.dy.toStringAsFixed(0)}');
            }
          }
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(seconds: 2));
        } finally {
          FlutterError.onError = old;
        }
        expect(errors, isEmpty, reason: '$route: ${errors.toSet().join(' | ')}');
        expect(blocked, isEmpty, reason: '$route: ${blocked.join(', ')}');
      });
    }
  }
}
