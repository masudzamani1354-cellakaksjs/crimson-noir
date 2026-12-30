// Second sweep: the detail and data screens the route sweep does not reach on its own (translation
// result and details, dictionary entry, kanji / kana detail, credits, history, favorites,
// vocabulary, download packs, the one-time setup sheet, reports) on a small 3-button phone and on a
// gesture phone with large text, plus the error / offline states. Each case checks:
//  * no exception and no overflow;
//  * nothing tappable is left behind the system bar or the floating nav bar at the end of the scroll;
//  * every tap target on screen is at least 48x48 dp (Android tap-target guideline);
//  * Persian text is laid out right-to-left and Japanese / romaji left-to-right;
//  * error states show their Persian message.
import 'dart:io';

import 'package:crimson_noir/app/app.dart';
import 'package:crimson_noir/app/router.dart';
import 'package:crimson_noir/core/api/api_errors.dart';
import 'package:crimson_noir/core/models/models.dart';
import 'package:crimson_noir/features/academy/character_detail_screen.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:crimson_noir/features/dictionary/dict_widgets.dart';
import 'package:crimson_noir/features/dictionary/entry_detail_screen.dart';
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

bool _hitsItself(WidgetTester t, RenderObject ro, Offset at) {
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

const phones = [
  ('3-button 360x640', Size(360, 640), 3.0, 48.0, 48.0, 1.0),
  ('gesture 393x851 text 1.3', Size(393, 851), 2.75, 24.0, 32.0, 1.3),
];

final _persian = RegExp(r'[\u0600-\u06FF]');
final _japanese = RegExp(r'[\u3040-\u30FF\u3400-\u9FFF]');
// a romaji line: Latin words (macrons allowed) with a space or end punctuation
final _romaji = RegExp(r"^[a-zA-Zāīūēōʼ'/-]+([ ,.!?…]+[a-zA-Zāīūēōʼ'/-]+)*[.!?…]?$");

/// One sweep case: where the app starts, what is seeded, what is opened, and what must show.
class Case {
  const Case(this.name, this.route, {this.seed, this.open, this.underShell = false, this.expectTexts = const []});
  final String name;
  final String Function(Map<String, int> ids) route;
  final Future<void> Function(TestEnv env, Map<String, int> ids)? seed;
  final Future<void> Function(WidgetTester t, Map<String, int> ids)? open;
  final bool underShell;
  final List<String> expectTexts;
}

Future<void> _push(WidgetTester t, Type onTopOf, Widget page) async {
  final ctx = t.element(find.byType(onTopOf).last);
  Navigator.of(ctx).push(cnRoute<void>(page));
  await frames(t, 12);
}

Future<void> _translate(WidgetTester t, String text) async {
  await t.enterText(find.byKey(const Key('translator-input')), text);
  await frames(t, 3);
  // as a user would: scroll the button to the middle of the screen, then tap it
  final b = find.byKey(const Key('translate-button'));
  await t.runAsync(() => Scrollable.ensureVisible(t.element(b), alignment: 0.5));
  await frames(t, 3);
  await t.tap(b);
  await frames(t, 25);
}

Future<int> _seedHistory(TestEnv env, String text) =>
    env.services.db.addHistory(TranslationResult.fromJson(sampleResultJson(text)));

late UserStore store;

int _entry(String q) => DictDb.instance.searchJapanese(q, limit: 5).first.id;

final cases = <Case>[
  Case('translation result', (_) => '/translator', underShell: true, open: (t, _) => _translate(t, 'お金がないので、今日は家で本を読みます。')),
  Case('translation details', (ids) => '/history/item/${ids['h']}', underShell: true, seed: (env, ids) async {
    ids['h'] = await _seedHistory(env, '金がない。本日本人が来た。この字は読めない。');
  }),
  Case('favorite translation details', (ids) => '/favorites/item/${ids['h']}', seed: (env, ids) async {
    ids['h'] = await _seedHistory(env, '猫が好きです。');
    await env.services.db.setFavorite(ids['h']!, true);
  }),
  Case('history with items', (_) => '/history', underShell: true, seed: (env, _) async {
    for (final s in ['猫が好きです。', 'ナルト：俺は火影になる！', '明日は雨が降るでしょう。']) {
      await _seedHistory(env, s);
    }
  }),
  Case('history empty', (_) => '/history', underShell: true),
  Case('favorites with items', (_) => '/favorites', seed: (env, _) async {
    final id = await _seedHistory(env, '猫が好きです。');
    await env.services.db.setFavorite(id, true);
  }),
  Case('favorites empty', (_) => '/favorites'),
  Case('vocabulary with words', (_) => '/vocabulary', seed: (env, _) async {
    final u = store;
    final c = u.createCollection('مانگا');
    for (final q in ['猫', '金', '日本人', '字']) {
      final id = _entry(q);
      u.setFavorite(id, true);
      u.setInCollection(c, id, true);
    }
  }),
  Case('dictionary entry detail', (_) => '/dictionary', underShell: true, open: (t, _) => _push(t, Scaffold, EntryDetailScreen(entryId: _entry('金')))),
  Case('dictionary entry detail (long)', (_) => '/dictionary', underShell: true, open: (t, _) => _push(t, Scaffold, EntryDetailScreen(entryId: _entry('取る')))),
  Case('kanji detail', (_) => '/academy/kanji', underShell: true, open: (t, _) => _push(t, Scaffold, const CharacterDetailScreen(character: '金'))),
  Case('kana detail', (_) => '/academy/hiragana', underShell: true, open: (t, _) => _push(t, Scaffold, const CharacterDetailScreen(character: 'あ'))),
  Case('home', (_) => '/', underShell: true),
  Case('academy hub', (_) => '/academy', underShell: true),
  Case('hiragana list', (_) => '/academy/hiragana', underShell: true),
  Case('katakana list', (_) => '/academy/katakana', underShell: true),
  Case('kanji list', (_) => '/academy/kanji', underShell: true),
  Case('dictionary', (_) => '/dictionary', underShell: true),
  Case('settings', (_) => '/settings'),
  Case('manga', (_) => '/manga'),
  Case('credits', (_) => '/credits'),
  Case('download packs', (_) => '/packs'),
  Case('setup sheet', (_) => '/settings', open: (t, _) async {
    final b = find.text('راه‌اندازی یک‌باره');
    await _scrollTo(t, b);
    await t.ensureVisible(b.first);
    await frames(t, 4);
    await t.tap(b.first);
    await frames(t, 15);
  }, expectTexts: ['کلید Gemini API']),
  Case('setup sheet: both fields empty', (_) => '/settings', open: (t, _) async {
    final b = find.text('راه‌اندازی یک‌باره');
    await _scrollTo(t, b);
    await t.ensureVisible(b.first);
    await frames(t, 4);
    await t.tap(b.first);
    await frames(t, 15);
    final submit = find.text('ثبت و دریافت توکن');
    await t.ensureVisible(submit.last);
    await frames(t, 3);
    await t.tap(submit.last);
    await frames(t, 8);
  }, expectTexts: ['هر دو فیلد لازم است.']),
  Case('reports ok', (_) => '/reports'),
  // error / offline states
  for (final (k, what) in [
    (ApiErrorKind.serverUnreachable, 'server unreachable'),
    (ApiErrorKind.quotaExhausted, '429'),
    (ApiErrorKind.modelOverloaded, '503'),
    (ApiErrorKind.timeout, 'timeout'),
  ]) ...[
    Case('reports: ping $what', (_) => '/reports', seed: (env, _) async => env.api.pingFail = k, expectTexts: [k.titleFa]),
    Case('reports: health $what', (_) => '/reports', seed: (env, _) async => env.api.healthFail = k, expectTexts: [k.titleFa]),
    // network failures are queued (the queued card says why, in Persian); the rest show the error panel
    Case('translator: $what', (_) => '/translator', underShell: true, seed: (env, _) async => env.api.alwaysFail = k, open: (t, _) => _translate(t, '猫が好き'),
        expectTexts: [k == ApiErrorKind.timeout ? 'پاسخ سرور دیر رسید' : k.titleFa]),
  ],
  Case('translator: offline', (_) => '/translator', underShell: true, open: (t, _) => _translate(t, '猫が好き'), expectTexts: [ApiErrorKind.offline.titleFa]),
  Case('reports: offline', (_) => '/reports', expectTexts: [ApiErrorKind.offline.titleFa]),
];

void main() {
  final asset = File('assets/db/dict.sqlite.gz');
  setUpAll(() {
    if (!asset.existsSync()) return;
    final dir = Directory.systemTemp.createTempSync('cn_sweep2');
    final f = File('${dir.path}/dict.sqlite')..writeAsBytesSync(gzip.decode(asset.readAsBytesSync()));
    DictDb.debugUse(DictDb.openFile(f.path));
  });
  setUp(() {
    TranslatorController.resetShared();
    UserStore.debugUse(store = UserStore.inMemory());
  });

  for (final phone in phones) {
    for (final c in cases) {
      testWidgets('${phone.$1} ${c.name}', (t) async {
        final (_, size, dpr, sysBottom, gestBottom, textScale) = phone;
        t.view.physicalSize = size * dpr;
        t.view.devicePixelRatio = dpr;
        t.view.viewPadding = FakeViewPadding(top: 24 * dpr, bottom: sysBottom * dpr);
        t.view.padding = FakeViewPadding(top: 24 * dpr, bottom: sysBottom * dpr);
        t.view.systemGestureInsets = FakeViewPadding(bottom: gestBottom * dpr);
        t.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final semantics = t.ensureSemantics();
        final errors = <String>[];
        final problems = <String>[];
        final old = FlutterError.onError;
        FlutterError.onError = (d) {
          final txt = '$d\n${d.informationCollector?.call().join('\n') ?? ''}';
          final where = RegExp(r'lib/[\w/]+\.dart:\d+').firstMatch(txt)?.group(0) ??
              RegExp(r'creator: ([^\n]*\n[^\n]*)').firstMatch(txt)?.group(1)?.replaceAll(RegExp(r'\s+'), ' ') ??
              '?';
          errors.add('${d.exceptionAsString().split('\n').first} @ $where');
        };
        try {
          final ids = <String, int>{};
          final offline = c.name.contains('offline');
          await t.runAsync(() async {
            final env = await buildTestEnv(online: !offline);
            if (c.seed != null) await c.seed!(env, ids);
          });
          await t.pumpWidget(CrimsonNoirApp(router: buildRouter(initialLocation: c.route(ids))));
          await frames(t, 25);
          if (c.open != null) await c.open!(t, ids);
          await frames(t, 6);

          for (final s in c.expectTexts) {
            if (find.textContaining(s, findRichText: true).evaluate().isEmpty) problems.add('missing text «$s»');
          }

          Future<void> checkView(String when) async {
            // tap targets on screen
            final tap = await androidTapTargetGuideline.evaluate(t);
            if (!tap.passed) {
              // one entry per node; selectable read-only text (long-press to select) is text, not a button
              for (final node in tap.reason!.split(RegExp(r'\n(?=SemanticsNode)'))) {
                if (!node.startsWith('SemanticsNode') || node.contains('isTextField')) continue;
                problems.add('$when tap target: ${node.replaceAll(RegExp(r'\s+'), ' ').replaceAll(RegExp(r' See also:.*'), '')}');
              }
            }
            // text direction of everything on screen
            final screen = Offset.zero & size;
            for (final e in find.byWidgetPredicate((w) => w is RichText).evaluate()) {
              final ro = e.renderObject;
              if (ro is! RenderParagraph || !ro.hasSize || !ro.attached) continue;
              Rect r;
              try {
                r = MatrixUtils.transformRect(ro.getTransformTo(null), Offset.zero & ro.size);
              } catch (_) {
                continue;
              }
              if (!screen.overlaps(r)) continue;
              final s = ro.text.toPlainText().trim();
              if (s.length < 2) continue;
              final fa = _persian.hasMatch(s), ja = _japanese.hasMatch(s);
              final dir = ro.textDirection;
              if (ja && !fa && dir == TextDirection.rtl && (s.length >= 4 || RegExp(r'[\sA-Za-z0-9。、！？!?.,]').hasMatch(s))) {
                problems.add('$when Japanese laid out RTL: «${s.length > 40 ? s.substring(0, 40) : s}»');
              } else if (!fa && !ja && dir == TextDirection.rtl && s.contains(' ') && _romaji.hasMatch(s) && s == s.toLowerCase()) {
                problems.add('$when romaji laid out RTL: «${s.length > 40 ? s.substring(0, 40) : s}»');
              } else if (fa && !ja && dir == TextDirection.ltr && RegExp(r'[\u0600-\u06FF]{2,}\s+[\u0600-\u06FF]{2,}').hasMatch(s)) {
                problems.add('$when Persian laid out LTR: «${s.length > 40 ? s.substring(0, 40) : s}»');
              }
            }
          }

          await checkView('top');

          final underShell = c.underShell && find.byType(BottomSheet).evaluate().isEmpty;
          final limit = size.height - sysBottom - (underShell ? 76 : 0);
          for (var pass = 0; pass < 4; pass++) {
            for (final s in t.stateList<ScrollableState>(find.byType(Scrollable, skipOffstage: false))) {
              final p = s.position;
              if (p.hasContentDimensions && p.axis == Axis.vertical && p.maxScrollExtent > 0 && p.maxScrollExtent.isFinite) p.jumpTo(p.maxScrollExtent);
            }
            await frames(t, 4);
          }
          await checkView('end');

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
            Rect r;
            try {
              r = MatrixUtils.transformRect(ro.getTransformTo(null), Offset.zero & ro.size);
            } catch (_) {
              continue;
            }
            if (r.center.dy < limit - 40 || r.center.dy > size.height || r.center.dx < 0 || r.center.dx > size.width) continue;
            if (!_hitsItself(t, ro, r.center)) {
              String? label;
              void visit(Element x) {
                if (label != null) return;
                final w = x.widget;
                if (w is Text) label = w.data;
                if (w is Tooltip) label = w.message;
                if (w is Icon) label = w.icon.toString();
                x.visitChildren(visit);
              }
              visit(e);
              problems.add('${e.widget.runtimeType} «${label ?? '?'}» ${r.center.dy > limit + 0.5 ? 'behind a bar' : 'covered'} at ${r.center.dy.toStringAsFixed(0)} (limit ${limit.toStringAsFixed(0)})');
            }
          }
          await t.pumpWidget(const SizedBox());
          await t.pump(const Duration(seconds: 2));
        } finally {
          FlutterError.onError = old;
          semantics.dispose();
        }
        expect(errors, isEmpty, reason: '${c.name}: ${errors.toSet().join(' | ')}');
        expect(problems, isEmpty, reason: '${c.name}:\n${problems.toSet().join('\n')}');
      });
    }
  }
}

/// Settings is a lazy list: rows far below the fold are not built until scrolled to.
Future<void> _scrollTo(WidgetTester t, Finder f) async {
  final v = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down);
  for (var i = 0; i < 40 && f.evaluate().isEmpty && v.evaluate().isNotEmpty; i++) {
    await t.drag(v.first, const Offset(0, -250), warnIfMissed: false);
    await t.pump(const Duration(milliseconds: 100));
  }
}
