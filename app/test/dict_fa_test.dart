// Persian dictionary glosses («معنی فارسی واژه‌نامه», tools/dict_fa): the offline Persian lines shipped in
// dict.sqlite (sense.gloss_fa + fa_gloss) are read, searched with the Persian normalisation (ZWNJ/space/none,
// Arabic ي/ك, harakat), and shown Persian first with English beside / under it, labelled «ترجمه‌ی ماشینی»,
// in every theme (light and dark). Databases without the columns (older builds, fixtures) keep working.
import 'dart:io';

import 'package:crimson_noir/app/theme.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:crimson_noir/features/dictionary/dict_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

const _schema = '''
CREATE TABLE meta(key TEXT PRIMARY KEY, value TEXT);
CREATE TABLE tag(code TEXT PRIMARY KEY, description TEXT);
CREATE TABLE entry(id INTEGER PRIMARY KEY, common INTEGER, rank INTEGER, jlpt INTEGER);
CREATE TABLE form(entry_id INTEGER, kind INTEGER, ord INTEGER, text TEXT, info TEXT, pri TEXT, restr TEXT, romaji TEXT);
CREATE TABLE example(entry_id INTEGER, sense_ord INTEGER, ex_text TEXT, ja TEXT, en TEXT, source TEXT);
CREATE TABLE kanji(literal TEXT PRIMARY KEY, meanings TEXT, onyomi TEXT, kunyomi TEXT, nanori TEXT, strokes INTEGER,
  grade INTEGER, freq INTEGER, jlpt INTEGER, radical INTEGER, components TEXT, meanings_fa TEXT);
CREATE TABLE kanji_word(kanji TEXT NOT NULL, ord INTEGER NOT NULL, entry_id INTEGER NOT NULL, PRIMARY KEY(kanji, ord));
CREATE TABLE stroke(ch TEXT PRIMARY KEY, data BLOB NOT NULL);
''';

/// [withFa]: the new schema (sense.gloss_fa + fa_gloss) as data/build_dict.py writes it.
String faDict({bool withFa = true}) {
  final path = '${Directory.systemTemp.createTempSync('cn_dictfa').path}/d.sqlite';
  final db = sqlite3.open(path);
  db.execute(_schema);
  db.execute(
    'CREATE TABLE sense(entry_id INTEGER, ord INTEGER, pos TEXT, misc TEXT, field TEXT, dial TEXT, info TEXT, gloss TEXT, '
    'xref TEXT, ant TEXT, stagk TEXT, stagr TEXT, lsource TEXT${withFa ? ', gloss_fa TEXT' : ''})',
  );
  if (withFa) db.execute('CREATE TABLE fa_gloss(entry_id INTEGER PRIMARY KEY, norm TEXT NOT NULL)');
  db.execute('''
INSERT INTO meta VALUES('schema_version','1');
INSERT INTO entry VALUES(1584000,1,3,4),(1467640,1,1,5),(1196900,1,20,3),(2000010,0,99,NULL),(1358280,1,2,5),(1311110,1,10,4);
INSERT INTO form VALUES(1467640,0,0,'猫',NULL,'ichi1',NULL,NULL),(1467640,1,0,'ねこ',NULL,'ichi1',NULL,'neko'),
  (1196900,0,0,'家猫',NULL,'news1',NULL,NULL),(1196900,1,0,'いえねこ',NULL,'news1',NULL,'ieneko'),
  (2000010,0,0,'猫舌',NULL,NULL,NULL,NULL),(2000010,1,0,'ねこじた',NULL,NULL,NULL,'nekojita'),
  (1584000,0,0,'過ごす',NULL,'ichi1',NULL,NULL),(1584000,1,0,'すごす',NULL,'ichi1',NULL,'sugosu'),
  (1358280,0,0,'食べる',NULL,'ichi1',NULL,NULL),(1358280,1,0,'たべる',NULL,'ichi1',NULL,'taberu'),
  (1311110,0,0,'先生',NULL,'ichi1',NULL,NULL),(1311110,1,0,'せんせい',NULL,'ichi1',NULL,'sensei');
''');
  final senses = [
    (1467640, 0, 'n', 'cat (esp. the domestic cat, Felis catus)', 'گربه (به‌ویژه گربهٔ خانگی)'),
    (1467640, 1, 'n', 'shamisen', 'شامیسن'),
    (1196900, 0, 'n', 'house cat; domestic cat', 'گربهٔ خانگی، گربهٔ اهلی'),
    (2000010, 0, 'n', 'aversion to very hot food', null), // not covered: English only
    (1358280, 0, 'v1,vt', 'to eat', 'خوردن'),
    (1584000, 0, 'v5s,vt', 'to pass (time); to spend', 'گذراندن، دیگر به‌ سر بردن'),
    (1358280, 1, 'v1,vt', 'to live on (e.g. a salary); to live off', 'گذران کردن با (مثلاً حقوق)، امرار معاش کردن از'),
    (1311110, 0, 'n', 'teacher; instructor; master', 'معلّم، آموزگار، استاد'),
  ];
  final ins = db.prepare(withFa
      ? 'INSERT INTO sense VALUES(?,?,?,NULL,NULL,NULL,NULL,?,NULL,NULL,NULL,NULL,NULL,?)'
      : 'INSERT INTO sense VALUES(?,?,?,NULL,NULL,NULL,NULL,?,NULL,NULL,NULL,NULL,NULL)');
  final byEntry = <int, List<String>>{};
  for (final (id, ord, pos, en, fa) in senses) {
    ins.execute(withFa ? [id, ord, pos, en, fa] : [id, ord, pos, en]);
    if (fa != null) byEntry.putIfAbsent(id, () => []).add(fa);
  }
  ins.dispose();
  if (withFa) {
    // what build_dict.py stores: the lines joined with « ؛ », normalised like normalizePersian (ZWNJ -> space,
    // no harakat)
    for (final MapEntry(:key, :value) in byEntry.entries) {
      final norm = value.join(' ؛ ').replaceAll('\u200c', ' ').replaceAll(RegExp('[\u064B-\u065F\u0670\u0640]'), '');
      db.execute('INSERT INTO fa_gloss VALUES(?,?)', [key, norm]);
    }
  }
  db.dispose();
  return path;
}

void main() {
  group('DictDb with Persian glosses', () {
    late DictDb db;
    setUpAll(() => db = DictDb.openFile(faDict()));

    test('summaries and entries carry the Persian line per sense', () {
      expect(db.hasFaGlosses, isTrue);
      expect(db.faGlossCount, 5);
      expect(db.summary(1467640)!.glossFa, 'گربه (به‌ویژه گربهٔ خانگی)');
      expect(db.summary(2000010)!.glossFa, isNull);
      final e = db.entry(1358280)!;
      expect([for (final s in e.senses) s.glossFa], ['خوردن', 'گذران کردن با (مثلاً حقوق)، امرار معاش کردن از']);
      expect(e.hasOfflineFa, isTrue);
      expect(db.entry(2000010)!.hasOfflineFa, isFalse);
    });

    test('Persian search: exact equivalent first, then prefix, then substring; common words first', () {
      final ids = [for (final s in db.searchPersian('گربه')) s.id];
      expect(ids.first, 1467640); // «گربه (…)» is an exact equivalent, 家猫 only starts with it
      expect(ids, contains(1196900));
      expect(ids, isNot(contains(2000010)));
      expect([for (final s in db.searchPersian('خوردن')) s.id], [1358280]);
    });

    test('Persian search folds ZWNJ/space/none, Arabic ي/ك and harakat', () {
      for (final q in ['گربهٔ خانگی', 'گربهٔ‌خانگی', 'گربهٔخانگی', 'گربهٔ  خانگی']) {
        expect([for (final s in db.searchPersian(q)) s.id], containsAll([1196900]), reason: q);
      }
      expect([for (final s in db.searchPersian('معلم')) s.id], [1311110]); // stored «معلّم» (shadda)
      expect([for (final s in db.searchPersian('مُعَلِّم')) s.id], [1311110]);
      expect([for (final s in db.searchPersian('امرار معاش كردن')) s.id], [1358280]); // Arabic kaf
      expect([for (final s in db.searchPersian('آموزگار')) s.id], [1311110]);
      expect(db.searchPersian('  '), isEmpty);
      // the joined form does not match across a word boundary: «گربه» is not in «دیگر به‌ سر بردن»
      expect([for (final s in db.searchPersian('گربه')) s.id], isNot(contains(1584000)));
    });

    test('dictSearch puts the offline Persian section first for a Persian query', () {
      final r = dictSearch(db, 'گربه');
      expect(r.sections.first.title, contains('معنی فارسی واژه‌نامه'));
      expect(r.sections.first.title, contains('ترجمه‌ی ماشینی'));
      expect(r.sections.first.items.first.id, 1467640);
    });
  });

  test('an older database without gloss_fa / fa_gloss still works (English only)', () {
    final db = DictDb.openFile(faDict(withFa: false));
    expect(db.hasFaGlosses, isFalse);
    expect(db.summary(1467640)!.glossFa, isNull);
    expect(db.summary(1467640)!.gloss, startsWith('cat'));
    expect(db.entry(1358280)!.senses.first.glossFa, isNull);
    expect(db.searchPersian('گربه'), isEmpty);
  });

  group('list row: Persian first, English beside / under, badge', () {
    final db = DictDb.openFile(faDict());

    Widget host(Widget child, double width) => MaterialApp(
      theme: ThemeData(brightness: ThemeController.I.dark ? Brightness.dark : Brightness.light),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: Scaffold(
          body: Center(child: SizedBox(width: width, child: SingleChildScrollView(child: child))),
        ),
      ),
    );

    testWidgets('narrow phone: Persian then English under it, with «ترجمه‌ی ماشینی»', (t) async {
      await t.pumpWidget(host(EntryTile(entry: db.summary(1467640)!, onTap: () {}), 360));
      await t.pumpAndSettle();
      expect(find.text('گربه (به‌ویژه گربهٔ خانگی)'), findsOneWidget);
      expect(find.text('cat (esp. the domestic cat, Felis catus)'), findsOneWidget);
      expect(find.text('ترجمه‌ی ماشینی'), findsOneWidget);
      expect(find.byKey(const Key('fa-en-narrow')), findsOneWidget);
      final fa = t.getTopLeft(find.text('گربه (به‌ویژه گربهٔ خانگی)'));
      final en = t.getTopLeft(find.text('cat (esp. the domestic cat, Felis catus)'));
      expect(en.dy, greaterThan(fa.dy)); // English directly under the Persian
    });

    testWidgets('wide screen: Persian and English side by side on one row', (t) async {
      t.view.physicalSize = const Size(1400, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(host(EntryTile(entry: db.summary(1196900)!, onTap: () {}), 900));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('fa-en-wide')), findsOneWidget);
      final fa = t.getRect(find.text('گربهٔ خانگی، گربهٔ اهلی'));
      final en = t.getRect(find.text('house cat; domestic cat'));
      expect((fa.top - en.top).abs(), lessThan(12)); // same row
      expect(fa.left, greaterThan(en.right)); // RTL: Persian on the right (first), English beside it
    });

    testWidgets('a word without Persian shows English only, no badge', (t) async {
      await t.pumpWidget(host(EntryTile(entry: db.summary(2000010)!, onTap: () {}), 360));
      await t.pumpAndSettle();
      expect(find.text('aversion to very hot food'), findsOneWidget);
      expect(find.text('ترجمه‌ی ماشینی'), findsNothing);
    });

    testWidgets('a cached AI meaning is shown when there is no offline Persian', (t) async {
      await t.pumpWidget(host(EntryTile(entry: db.summary(2000010)!, persian: 'زبان حساس به غذای داغ', onTap: () {}), 360));
      await t.pumpAndSettle();
      expect(find.text('زبان حساس به غذای داغ'), findsOneWidget);
      expect(find.text('ترجمه‌ی ماشینی'), findsOneWidget);
    });

    testWidgets('every theme, light and dark: renders, and the Persian, English and badge text meet AA', (t) async {
      for (final p in cnThemes) {
        for (final dark in [false, true]) {
          ThemeController.I.debugReset(palette: p, dark: dark);
          await t.pumpWidget(host(EntryTile(entry: db.summary(1467640)!, onTap: () {}), 360));
          await t.pump(const Duration(seconds: 1));
          expect(t.takeException(), isNull, reason: '${p.name} $dark');
          final tok = p.tokens(dark);
          for (final bg in [tok.background, tok.surface, tok.surfaceHigh]) {
            final faStyle = t.widget<Text>(find.text('گربه (به‌ویژه گربهٔ خانگی)')).style!;
            final enStyle = t.widget<Text>(find.text('cat (esp. the domestic cat, Felis catus)')).style!;
            final badgeStyle = t.widget<Text>(find.text('ترجمه‌ی ماشینی')).style!;
            for (final (what, c) in [('fa', faStyle.color!), ('en', enStyle.color!), ('badge', badgeStyle.color!)]) {
              expect(ThemeTokens.contrast(c, bg), greaterThanOrEqualTo(4.5), reason: '${p.name} ${dark ? 'dark' : 'light'} $what');
            }
          }
        }
      }
      ThemeController.I.debugReset();
    });
  });
}
