// Runs against the real generated dictionary (app/assets/db/dict.sqlite.gz, built by
// data/build_assets.sh). Skipped when the asset has not been built.
import 'dart:io';

import 'package:crimson_noir/features/academy/stroke_engine.dart';
import 'package:crimson_noir/features/dictionary/dict_db.dart';
import 'package:crimson_noir/features/dictionary/user_store.dart';
import 'package:crimson_noir/romaji/romaji_engine.dart';
import 'package:crimson_noir/romaji/reading_tables.g.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final asset = File('assets/db/dict.sqlite.gz');
  final skip = asset.existsSync() ? false : 'dict.sqlite.gz not built (run data/build_assets.sh)';
  late DictDb db;

  setUpAll(() {
    if (skip != false) return;
    final dir = Directory.systemTemp.createTempSync('cn_dict');
    final f = File('${dir.path}/dict.sqlite')..writeAsBytesSync(gzip.decode(asset.readAsBytesSync()));
    db = DictDb.openFile(f.path);
  });

  group('dict.sqlite', () {
    test('Japanese exact search ranks the common word first', () {
      final r = db.searchJapanese('学校');
      expect(r.first.kanji, '学校');
      expect(r.first.romaji, 'gakkō');
      expect(r.first.common, isTrue);
      expect(r.first.jlpt, 5);
    });
    test('Mecari pitch for kanji example words (橋 はしꜜ vs 箸 はꜜし, 東京 flat), when the data build had pymecari', () {
      int? nucleus(String w) {
        final e = db.searchJapanese(w).firstWhere((e) => e.kanji == w);
        return db.mecariPitch(e.id)?.$2;
      }

      final hasTable = db.db.select("SELECT 1 FROM sqlite_master WHERE name = 'mecari_pitch'").isNotEmpty;
      if (!hasTable) return; // built without pymecari: the app shows plain readings
      expect(nucleus('橋'), 2);
      expect(nucleus('箸'), 1);
      expect(nucleus('東京'), 0);
      expect(nucleus('学校'), 0);
    });
    test('kana and katakana variants', () {
      expect(db.searchJapanese('たべる').map((e) => e.kanji), contains('食べる'));
      expect(db.searchJapanese('テレビ').first.kana, 'テレビ');
    });
    test('romaji search (Hepburn and wāpuro)', () {
      expect(db.searchRomaji('taberu').map((e) => e.kanji), contains('食べる'));
      expect(db.searchRomaji('toukyou').map((e) => e.kanji), contains('東京'));
      expect(db.searchRomaji('tōkyō').map((e) => e.kanji), contains('東京'));
    });
    test('English gloss search puts exact glosses first', () {
      final r = db.searchEnglish('to eat').take(5).map((e) => e.kanji).toList();
      expect(r, contains('食べる'));
      expect(db.searchEnglish('school').take(5).map((e) => e.kanji), contains('学校'));
    });
    test('entry detail: senses, POS, usage tags, examples', () {
      final id = db.searchJapanese('食べる').first.id;
      final e = db.entry(id)!;
      expect(e.senses.first.pos, contains('v1'));
      expect(e.senses.first.glosses.first, 'to eat');
      expect(e.examples, isNotEmpty);
      expect(e.toExplainJson()['senses'], isNotEmpty);
      // usage tags survive: one sense of 掘る is marked slang + vulgar in JMdict
      final horu = db.entry(db.searchJapanese('掘る').first.id)!;
      expect(horu.senses.expand((s) => s.misc), containsAll(['sl', 'vulg']));
    });
    test('antonyms / cross references resolve', () {
      final e = db.entry(db.searchJapanese('暑い').first.id)!;
      final refs = [
        for (final s in e.senses) ...[...s.xref, ...s.ant],
      ];
      expect(refs, isNotEmpty);
      expect(refs.map(db.resolveXref).whereType<int>(), isNotEmpty);
    });
    test('kanji info, JLPT lists, words and components', () {
      final k = db.kanji('学')!;
      expect(k.strokes, 8);
      expect(k.onyomi, contains('ガク'));
      expect(k.kunyomi, contains('まな.ぶ'));
      expect(k.jlpt, 5);
      expect(k.components.map((c) => c.element), contains('子'));
      expect(db.kanjiByJlpt(5).length, greaterThan(70));
      expect(db.wordsForKanji('学').map((w) => w.kanji), contains('学校'));
      expect(db.searchKanji('yama').map((k) => k.literal), contains('山'));
      expect(db.searchKanji('mountain').map((k) => k.literal), contains('山'));
    });
    test('kanji carry Persian meanings', () {
      final k = db.kanji('学')!;
      expect(k.meaningsFa, isNotEmpty);
      expect(k.meaningsFa.join(' '), contains('یادگیری'));
    });
    test('kanji Persian meanings are complete (one per KANJIDIC sense, no 1-4 cap)', () {
      final k = db.kanji('行')!; // going; journey; carry out; conduct; act; line; row; bank
      expect(k.meaningsFa.length, greaterThanOrEqualTo(6));
      expect(db.kanji('代')!.meaningsFa.length, greaterThanOrEqualTo(10)); // 11 senses
      final all = [...db.kanjiByJlpt(5), ...db.kanjiByJlpt(1)];
      expect(all.where((k) => k.meaningsFa.isEmpty && k.meanings.isNotEmpty), isEmpty);
      for (final k in all) {
        expect(k.meaningsFa.join(), isNot(matches(RegExp('[يك]'))), reason: k.literal);
      }
    });
    test('stroke data for kana and kanji parses into ordered strokes', () {
      for (final (ch, n) in [('あ', 3), ('ア', 2), ('学', 8), ('書', 10), ('ゃ', 3)]) {
        final s = db.strokes(ch)!;
        expect(s.paths.length, n, reason: ch);
        expect(s.numberPositions.length, n, reason: ch);
        final p = ParsedStroke.parse(s.paths.first);
        expect(p.points.length, greaterThan(2));
      }
    });
    test('Dart Hepburn matches the Python build-time romaji (twin implementations)', () {
      final rows = db.db.select(
          "SELECT f.text, f.romaji, (SELECT group_concat(text, '|') FROM form k WHERE k.entry_id = f.entry_id AND k.kind = 0) AS k "
          "FROM form f WHERE f.kind = 1 AND f.romaji IS NOT NULL AND f.text NOT LIKE '%う' AND f.text NOT LIKE '%ウ' "
          'ORDER BY f.entry_id LIMIT 20000');
      String? dart(String kana, String? kanji) {
        // the build marks morpheme boundaries from JmdictFurigana (小売 = こ|うり = kouri)
        for (final k in (kanji ?? '').split('|')) {
          for (final m in boundaryReadings[k] ?? const <String>[]) {
            if (m.replaceAll('|', '') == kana) return readingToHepburn(m);
          }
        }
        return readingToHepburn(kana);
      }
      final bad = [
        for (final r in rows)
          if (dart(r['text'] as String, r['k'] as String?) != r['romaji'] && readingToHepburn(r['text'] as String) != r['romaji'])
            '${r['text']}: ${dart(r['text'] as String, r['k'] as String?)} != ${r['romaji']}',
      ];
      expect(bad, isEmpty);
      final kouri = db.db.select(
          "SELECT f.romaji FROM form f JOIN form k ON k.entry_id = f.entry_id AND k.kind = 0 WHERE k.text = '小売' AND f.text = 'こうり'");
      expect(kouri.first['romaji'], 'kouri');
    });
    test('readingsOf feeds the romaji fallback', () {
      expect(db.readingsOf('東京'), contains('とうきょう'));
    });
  }, skip: skip);

  group('stroke comparison', () {
    test('drawing the template itself scores 100 with no weak points', () {
      if (skip != false) return;
      final t = [for (final d in db.strokes('木')!.paths) ParsedStroke.parse(d).points];
      // the user draws at 3x scale and shifted: alignment must absorb it
      final user = [for (final s in t) s.map((p) => p * 3 + const Offset(20, 40)).toList()];
      final r = compareStrokes(t, user);
      expect(r.weak, isEmpty);
      expect(r.score, greaterThanOrEqualTo(95));
      expect(r.explainFa().single, contains('عالی'));
    });
    test('reversed stroke, wrong order and a missing stroke are reported', () {
      if (skip != false) return;
      final t = [for (final d in db.strokes('木')!.paths) ParsedStroke.parse(d).points];
      final reversed = [t[0].reversed.toList(), t[1], t[2], t[3]];
      expect(compareStrokes(t, reversed).perStroke[0].issues, contains(StrokeIssue.direction));
      final swapped = [t[1], t[0], t[2], t[3]];
      final rs = compareStrokes(t, swapped);
      expect(rs.orderOk, isFalse);
      final missing = [t[0], t[1], t[3]];
      final rm = compareStrokes(t, missing);
      expect(rm.countOk, isFalse);
      expect(rm.perStroke[2].issues, contains(StrokeIssue.missing));
      expect(rm.perStroke[3].issues, isNot(contains(StrokeIssue.order)));
      expect(rm.explainFa().first, contains('کم'));
    });
    test('a scribble has a bad shape', () {
      if (skip != false) return;
      final t = [for (final d in db.strokes('一')!.paths) ParsedStroke.parse(d).points];
      final r = compareStrokes(t, [
        [const Offset(50, 10), const Offset(55, 100)],
      ]);
      expect(r.shapeOk, isFalse);
      expect(r.score, lessThan(60));
    });
  });

  group('user store', () {
    test('favorites, collections, review boxes, Persian cache', () {
      final u = UserStore.inMemory();
      u.setFavorite(1206730, true);
      expect(u.favorites(), [1206730]);
      expect(u.dueCount(), 1);
      final c = u.createCollection('مانگا');
      u.setInCollection(c, 1579110, true);
      expect(u.collections().single.count, 1);
      u.answer(1206730, true);
      expect(u.dueCount(), 1); // only the collection word is still due
      u.answer(1206730, false);
      expect(u.dueCards(includeNotDue: true).firstWhere((x) => x.entryId == 1206730).box, 1);
      u.cachePersian(1206730, {
        'senses': [
          {
            'sense_index': 0,
            'meanings_fa': ['مدرسه'],
          },
        ],
      });
      expect(u.persianGloss(1206730), 'مدرسه');
      u.deleteCollection(c);
      expect(u.dueCards(includeNotDue: true).map((x) => x.entryId), isNot(contains(1579110)));
      u.logPractice('あ', 72);
      u.logPractice('あ', 91);
      expect(u.bestScore('あ'), 91);
    });
  });

  test('romaji engine uses the dictionary fallback when registered', () async {
    if (skip != false) return;
    RomajiEngine.instance.useWorker = false;
    RomajiEngine.instance.fallbackLookup = (s) async => db.readingsOf(s);
    final r = await RomajiEngine.instance.convert('東京');
    expect(r.romaji, 'Tōkyō');
    RomajiEngine.instance.fallbackLookup = null;
  });
}
