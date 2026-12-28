// slang-3 performance check (2026-12-28): the packs grew to ~900–1,000 entries each, so the lists must stay smooth well
// beyond that. A synthetic 5,000-entry pack (the real slang-ja entries repeated with new ids) is
//   • parsed and indexed (SlangPack.parse builds the flat SlangIndex, off the UI thread through OffMain on devices),
//   • searched with SlangSearch.filterIndex (the function the screen sends to a background isolate for packs of
//     600+ entries) — kana, romaji, Persian meaning and English gloss queries,
//   • shown in the real SlangScreen: the list stays lazy (only a screenful of tiles built), scrolls end to end without
//     exceptions, and the search box filters it.
// Timings are printed (VM test runner, not a device) and bounded loosely so a regression to O(n²) work fails.
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/slang/slang_model.dart';
import 'package:crimson_noir/features/slang/slang_screen.dart';
import 'package:crimson_noir/features/slang/slang_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'slang_pack_test.dart' show DiskBundle;

const _n = 5000;

Map<String, dynamic> _bigPack() {
  final j = jsonDecode(File(SlangStore.assetOf('slang-ja')).readAsStringSync()) as Map<String, dynamic>;
  final src = (j['entries'] as List).cast<Map<String, dynamic>>();
  final out = <Map<String, dynamic>>[];
  for (var i = 0; i < _n; i++) {
    final e = Map<String, dynamic>.of(src[i % src.length]);
    e['id'] = 'perf-$i-${e['id']}';
    if (i >= src.length) e['word'] = '${e['word']}${i ~/ src.length}';
    out.add(e);
  }
  return {...j, 'version': 999, 'entries': out};
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final big = _bigPack();
  final raw = jsonEncode(big);

  test('5,000 entries: parse + index and every kind of search stay fast', () {
    final sw = Stopwatch()..start();
    final p = SlangPack.parse(raw);
    final parseMs = sw.elapsedMilliseconds;
    expect(p.entries.length, _n);
    expect(p.index.keys.length, _n);
    final times = <String, int>{};
    for (final q in ['やばい', 'yabai', 'خفن', 'cool', 'ま', '']) {
      sw.reset();
      final hits = SlangSearch.filterIndex(p.index, query: q);
      times[q.isEmpty ? '(all)' : q] = sw.elapsedMicroseconds;
      expect(hits, isNotEmpty, reason: q);
      // same ranking as the entry-based filter
      if (q.isNotEmpty) expect([for (final i in hits.take(20)) p.entries[i].id], [for (final e in SlangSearch.filter(p.entries, query: q).take(20)) e.id]);
    }
    sw.reset();
    SlangSearch.filterIndex(p.index, query: 'ka', cat: 'youth');
    times['ka+youth'] = sw.elapsedMicroseconds;
    // ignore: avoid_print
    print('PERF 5000: parse+index ${parseMs}ms; search µs $times');
    expect(parseMs, lessThan(8000));
    for (final t in times.values) {
      expect(t, lessThan(400000), reason: 'a search over 5,000 entries must not take 0.4 s even in the test VM');
    }
  });

  group('screen with 5,000 entries', () {
    late SlangStore store;
    late Directory tmp;

    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      tmp = Directory.systemTemp.createTempSync('cn-slang3-perf-');
      Directory('${tmp.path}/slang').createSync();
      // a "downloaded" pack with a higher version is preferred over the bundled one (SlangStore.load)
      File('${tmp.path}/slang/slang-ja.json').writeAsStringSync(raw);
      store = SlangStore(bundle: DiskBundle(), supportDir: () async => tmp, baseUrl: () => '', fetch: (u) async => throw StateError('offline'));
      await store.load('slang-ja');
      await store.favorites();
    });

    tearDownAll(() {
      tmp.deleteSync(recursive: true);
      AppSideController.I.debugSet(AppSide.fa);
    });

    testWidgets('lazy list scrolls end to end and the search box filters it', (tester) async {
      AppSideController.I.debugSet(AppSide.fa);
      tester.view.physicalSize = const Size(1080, 2200);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);
      expect(store.pack('slang-ja')!.entries.length, _n);
      await tester.pumpWidget(MaterialApp(
        theme: CNTheme.dark(),
        home: Directionality(textDirection: TextDirection.rtl, child: SlangScreen(store: store, section: 'slang')),
      ));
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byKey(const Key('slang-word')).evaluate().length, lessThan(40));
      final list = find.byKey(const Key('slang-list'));
      final last = store.pack('slang-ja')!.entries.last.word;
      var drags = 0;
      final sw = Stopwatch()..start();
      while (find.text(last).evaluate().isEmpty && drags++ < 2000) {
        await tester.fling(list, const Offset(0, -6000), 20000);
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 300));
      }
      sw.stop();
      // ignore: avoid_print
      print('PERF 5000: scrolled to the end in $drags flings (${sw.elapsedMilliseconds} ms test time)');
      expect(find.text(last), findsWidgets);
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('slang-word')).evaluate().length, lessThan(40), reason: 'still lazy at the end');

      await tester.enterText(find.byKey(const Key('slang-search')), 'خفن');
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 150));
      }
      for (var i = 0; i < 40 && find.text('ヤバい').evaluate().isEmpty; i++) {
        await tester.fling(list, const Offset(0, 6000), 20000);
        await tester.pump(const Duration(milliseconds: 300));
      }
      expect(find.text('ヤバい'), findsWidgets, reason: 'the search box filters the 5,000-entry list');
      expect(tester.takeException(), isNull);
    });
  });
}
