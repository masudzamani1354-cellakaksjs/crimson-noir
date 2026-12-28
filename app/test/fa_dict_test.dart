// Japanese side: the Persian-headword dictionary (fa_dict.json.gz): sources labelled, search by Persian (harakat /
// ZWNJ / Arabic letter forms folded), by Latin reading and by Japanese word; the screen; no guessed readings.
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/features/fa_dict/fa_dict.dart';
import 'package:crimson_noir/features/fa_dict/fa_dict_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final bytes = File('assets/content/fa_dict.json.gz').readAsBytesSync();
  final m = decodeFaDict(bytes);
  final rows = (m['e'] as List).cast<List<dynamic>>();
  final idx = FaDictIndex(rows);
  FaDictEntry first(String q) => FaDictEntry.fromRow(rows[idx.search(q).first]);

  test('size and labelled sources', () {
    expect(rows.length, greaterThan(30000));
    final codes = {for (final s in (m['sources'] as List)) (s as Map)['code']};
    expect(codes, containsAll(['wt', 'jm']));
    for (final r in rows.take(5000)) {
      for (final x in (r[5] as List)) {
        expect(['wt', 'jm'], contains(x[2]));
      }
    }
  });
  test('Persian search: exact word first, with Japanese meanings', () {
    final e = first('گربه');
    expect(e.fa, 'گربه');
    expect(e.ja.map((x) => x.ja), contains('猫'));
    expect(e.reading, 'gorbe');
    expect(first('گُربه').fa, 'گربه', reason: 'harakat ignored');
    expect(first('كتاب').fa, 'کتاب', reason: 'Arabic kaf folded');
  });
  test('Latin reading and Japanese word find the Persian', () {
    expect(idx.search('gorbe').map((i) => rows[i][0]), contains('گربه'));
    expect(idx.search('猫').map((i) => rows[i][0]), contains('گربه'));
  });
  test('readings come only from Wiktionary\'s Iranian pronunciation (no Classical forms like kitāb)', () {
    expect(first('کتاب').reading, 'ketāb');
    for (final r in rows) {
      expect(RegExp(r'[īūōē]').hasMatch(r[2] as String), isFalse, reason: '${r[0]} ${r[2]}');
    }
  });
  testWidgets('screen: type a word, open it', (t) async {
    AppSideController.I.debugSet(AppSide.ja); // set() awaits SharedPreferences, which never answers inside testWidgets
    addTearDown(() => AppSideController.I.debugSet(AppSide.fa));
    FaDictWorker.loadAsset = () async => bytes;
    FaDictWorker.useIsolate = false;
    FaDictWorker.instance.resetForTests();
    t.view.physicalSize = const Size(420, 1800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(theme: CNTheme.dark(), home: const FaDictScreen()));
    await t.runAsync(() => FaDictWorker.instance.start());
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('fadict-about')), findsOneWidget);
    await t.enterText(find.byKey(const Key('fadict-search')), 'گربه');
    await t.pump(const Duration(milliseconds: 200));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const Key('fadict-hit-0')), findsOneWidget);
    await t.tap(find.byKey(const Key('fadict-hit-0')));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(const Key('fadict-head')), findsOneWidget);
    expect(find.text('猫'), findsWidgets);
    expect(jsonEncode(m['counts']), contains('headwords'));
  });
}
