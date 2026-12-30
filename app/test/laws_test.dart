// «قوانین ژاپن» / 「イランの法律」 (lib/features/laws): pack validators (every entry sourced, an official source, dates,
// https links, the right country per side, comparisons), the «جدید / 新» rule, side registration (each screen only on
// its own side) and widget tests of both screens: list, search, category filter, detail with comparison, history,
// pending change and sources; phone and desktop, light and dark, two palettes.
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/core/widgets/cn_widgets.dart';
import 'package:crimson_noir/core/widgets/ruby_label.dart';
import 'package:crimson_noir/features/laws/laws_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> readPack(String n) => jsonDecode(File('assets/content/$n.json').readAsStringSync()) as Map<String, dynamic>;

final _date = RegExp(r'^\d{4}-\d{2}-\d{2}$');
final _persian = RegExp(r'[\u0600-\u06FF]');
final _kana = RegExp(r'[\u3040-\u30FF]');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final fa = readPack('laws_fa');
  final ja = readPack('laws_ja');

  group('packs', () {
    for (final (name, pack, country) in [('laws_fa', fa, 'jp'), ('laws_ja', ja, 'ir')]) {
      test('$name: 60+ entries of $country, each with sources, an official one, dates and https links', () {
        expect(pack['version'], isA<int>());
        expect(pack['updated'], matches(_date));
        expect(pack['src_sha256'], matches(RegExp(r'^[0-9a-f]{64}$')));
        expect((pack['note'] as String).trim(), isNotEmpty);
        final entries = (pack['entries'] as List).cast<Map>();
        expect(entries.length, greaterThanOrEqualTo(60));
        final cats = {for (final c in (pack['cats'] as List).cast<Map>()) c['id']};
        expect(cats, contains('emergency'));
        final ids = <String>{};
        for (final e in entries) {
          final id = e['id'] as String;
          expect(ids.add(id), isTrue, reason: 'duplicate $id');
          expect(id, startsWith('$country.'));
          expect(cats, contains(e['cat']), reason: id);
          expect(['info', 'warning', 'fine', 'prison', 'death'], contains(e['severity']), reason: id);
          for (final k in ['title', 'summary', 'example', 'refs']) {
            expect((e[k] as String).trim(), isNotEmpty, reason: '$id.$k');
          }
          expect((e['body'] as List), isNotEmpty, reason: id);
          expect(e['checked'], matches(_date), reason: id);
          expect(e['updated'], matches(_date), reason: id);
          final src = (e['sources'] as List).cast<Map>();
          expect(src, isNotEmpty, reason: id);
          expect(src.any((s) => s['official'] == true), isTrue, reason: '$id needs an official source');
          for (final s in src) {
            expect(s['url'], startsWith('https://'), reason: id);
            expect(s['checked'], matches(_date), reason: id);
            expect((s['title'] as String).trim(), isNotEmpty, reason: id);
          }
          final c = e['compare'] as Map?;
          if (c != null) {
            expect(c['country'], country == 'jp' ? 'ir' : 'jp', reason: id);
            expect((c['summary'] as String).trim(), isNotEmpty, reason: id);
            expect((c['sources'] as List), isNotEmpty, reason: id);
          }
          if (e['status'] == 'pending_change') expect(e['pending'], isA<Map>(), reason: id);
        }
      });
    }

    test('each side speaks its own language: Persian explanations on the Persian side, Japanese on the Japanese side', () {
      for (final e in (fa['entries'] as List).cast<Map>()) {
        expect(_persian.hasMatch(e['summary'] as String), isTrue, reason: e['id']);
      }
      for (final e in (ja['entries'] as List).cast<Map>()) {
        expect(_kana.hasMatch(e['summary'] as String), isTrue, reason: e['id']);
        // furigana markup only as base《reading》 with a kana reading
        for (final m in RegExp(r'《([^》]*)》').allMatches('${e['title']} ${e['summary']} ${(e['body'] as List).join(' ')}')) {
          expect(m[1], matches(RegExp(r'^[\u3041-\u309F\u30A0-\u30FFー]+$')), reason: '${e['id']}: ${m[0]}');
        }
      }
    });

    test('most topics are compared with the other country', () {
      final withCmp = (fa['entries'] as List).cast<Map>().where((e) => e['compare'] != null).length;
      final withCmpJa = (ja['entries'] as List).cast<Map>().where((e) => e['compare'] != null).length;
      expect(withCmp, greaterThanOrEqualTo(45));
      expect(withCmpJa, greaterThanOrEqualTo(45));
    });

    test('core everyday topics are present on both sides', () {
      for (final t in ['emergency', 'overstay', 'police_stop', 'drugs', 'alcohol', 'driving_licence', 'currency', 'marriage', 'internet', 'theft']) {
        expect((fa['entries'] as List).cast<Map>().any((e) => e['topic'] == t), isTrue, reason: 'fa $t');
        expect((ja['entries'] as List).cast<Map>().any((e) => e['topic'] == t), isTrue, reason: 'ja $t');
      }
    });
  });

  group('new badge', () {
    test('a changed entry is new for $kLawNewDays days; a server update stays new', () {
      final pack = {
        'entries': [
          {'id': 'a', 'changed': true, 'updated': '2026-12-01'},
          {'id': 'b', 'changed': false, 'updated': '2026-12-01'},
          {'id': 'c', 'changed': true, 'updated': '2026-01-01'},
          {'id': 'd', '_new': true, 'updated': '2020-01-01'},
        ],
      };
      final out = lawEntries(pack, now: DateTime(2026, 12, 28));
      expect([for (final e in out) e['_new'] == true], [true, false, false, true]);
    });

    test('search finds entries by kana reading and by Persian words', () {
      final e = (ja['entries'] as List).cast<Map<String, dynamic>>().firstWhere((e) => e['id'] == 'ir.theft');
      expect(lawSearchKey(e), contains('窃盗'));
      expect(lawSearchKey(e), contains('せっとう'));
      final f = (fa['entries'] as List).cast<Map<String, dynamic>>().firstWhere((e) => e['id'] == 'jp.alcohol');
      expect(lawSearchKey(f), contains('الکل'));
    });
  });

  group('sides', () {
    test('the Persian side has /laws only, the Japanese side /ja/laws only', () {
      final f = SideFeatures.byId('laws')!;
      final j = SideFeatures.byId('laws-ja')!;
      expect(f.on(AppSide.fa), isTrue);
      expect(f.on(AppSide.ja), isFalse);
      expect(j.on(AppSide.ja), isTrue);
      expect(j.on(AppSide.fa), isFalse);
      expect(f.route, '/laws');
      expect(j.route, '/ja/laws');
      expect(f.places, containsAll([SidePlace.home, SidePlace.academy]));
    });
  });

  group('screens', () {
    tearDown(() {
      ThemeController.I.debugReset();
      AppSideController.I.debugSet(AppSide.fa);
    });

    Finder list() => find.descendant(of: find.byKey(const Key('laws-list')), matching: find.byType(Scrollable)).first;
    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 8; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    Future<void> tapCat(WidgetTester t, String id) async {
      await t.ensureVisible(find.byKey(Key('laws-cat-$id')));
      await t.pump();
      await t.tap(find.byKey(Key('laws-cat-$id')));
      await settle(t);
    }

    Future<void> tapEntry(WidgetTester t, String id) async {
      await t.scrollUntilVisible(find.byKey(Key('law-$id')), 200, scrollable: list());
      await t.tap(find.byKey(Key('law-$id')));
      await settle(t);
    }

    Future<void> pump(WidgetTester t, Widget child, {Size size = const Size(393, 851), bool rtl = true}) async {
      t.view.physicalSize = size * 2;
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(
        theme: CNTheme.dark(),
        debugShowCheckedModeBanner: false,
        home: Directionality(textDirection: rtl ? TextDirection.rtl : TextDirection.ltr, child: Scaffold(body: child)),
      ));
      await t.pump(const Duration(milliseconds: 400));
      await t.pump(const Duration(milliseconds: 400));
    }

    testWidgets('Persian side: list, search, category, detail with Iran comparison and sources', (t) async {
      await pump(t, LawsList(pack: fa, ja: false, now: DateTime(2026, 12, 28)));
      expect(find.text('قانون‌های روزمره‌ی ژاپن'), findsOneWidget);
      expect(find.byKey(const Key('law-jp.emergency')), findsOneWidget);
      // category filter
      await tapCat(t, 'substances');
      expect(find.byKey(const Key('law-jp.drugs')), findsOneWidget);
      expect(find.byKey(const Key('law-jp.emergency')), findsNothing);
      await tapCat(t, 'all');
      // search
      await t.enterText(find.byType(TextField), 'حشیش');
      await t.pump(const Duration(milliseconds: 500));
      expect(find.byKey(const Key('law-jp.emergency')), findsNothing);
      await tapEntry(t, 'jp.cannabis');
      expect(find.byKey(const Key('law-detail-jp.cannabis')), findsOneWidget);
      await t.scrollUntilVisible(find.byKey(const Key('law-compare')), 300, scrollable: find.descendant(of: find.byKey(const Key('law-detail-jp.cannabis')), matching: find.byType(Scrollable)).first);
      expect(find.text('در ایران چطور است؟'), findsOneWidget);
      await t.scrollUntilVisible(find.byKey(const Key('law-history')), 300, scrollable: find.descendant(of: find.byKey(const Key('law-detail-jp.cannabis')), matching: find.byType(Scrollable)).first);
      await t.tap(find.byKey(const Key('law-history')));
      await settle(t);
      await t.scrollUntilVisible(find.byKey(const Key('law-sources')), 300, scrollable: find.descendant(of: find.byKey(const Key('law-detail-jp.cannabis')), matching: find.byType(Scrollable)).first);
      expect(find.textContaining('e-gov.go.jp'), findsWidgets);
      expect(find.text('رسمی'), findsWidgets);
    });

    testWidgets('Japanese side: furigana list, pending change, Japan comparison', (t) async {
      AppSideController.I.debugSet(AppSide.ja);
      await pump(t, LawsList(pack: ja, ja: true, now: DateTime(2026, 12, 28)), rtl: false);
      expect(find.byType(RubyLabel), findsWidgets);
      await t.enterText(find.byType(TextField), 'ヒジャブ');
      await t.pump(const Duration(milliseconds: 500));
      await tapEntry(t, 'ir.dress');
      expect(find.byKey(const Key('law-pending')), findsOneWidget);
      await t.scrollUntilVisible(find.byKey(const Key('law-compare')), 300, scrollable: find.descendant(of: find.byKey(const Key('law-detail-ir.dress')), matching: find.byType(Scrollable)).first);
      expect(find.byKey(const Key('law-compare')), findsOneWidget);
    });

    testWidgets('changed entries carry the new badge', (t) async {
      await pump(t, LawsList(pack: fa, ja: false, now: DateTime(2026, 12, 28)));
      await tapCat(t, 'tax');
      await t.scrollUntilVisible(find.byKey(const Key('law-jp.consumption_tax')), 200, scrollable: list());
      expect(find.text('جدید \u2066${faDigits('2026-12-28')}\u2069'), findsWidgets);
    });

    final palettes = [cnThemes.first, cnThemes.last];
    for (final p in palettes) {
      for (final dark in [true, false]) {
        for (final (form, size) in [('phone', const Size(393, 851)), ('desktop', const Size(1440, 900))]) {
          testWidgets('renders ${p.id} ${dark ? 'dark' : 'light'} $form, both sides, no overflow', (t) async {
            ThemeController.I.debugReset(palette: p, dark: dark);
            await pump(t, LawsList(pack: fa, ja: false), size: size);
            expect(t.takeException(), isNull);
            AppSideController.I.debugSet(AppSide.ja);
            await pump(t, LawsList(pack: ja, ja: true), size: size, rtl: false);
            expect(t.takeException(), isNull);
            await tapEntry(t, 'ir.emergency');
            expect(t.takeException(), isNull);
          });
        }
      }
    }
  });
}
