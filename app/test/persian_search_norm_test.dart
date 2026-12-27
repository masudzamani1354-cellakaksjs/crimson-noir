// Persian search normalisation (audit 2026-12-27): a query typed with a ZWNJ, a space or nothing between the parts,
// with Arabic ي/ك/ى, with harakat or with a tatweel must find the same stored text — and the SQL side
// (faSqlNorm / faSqlJoined, used on stored meanings) must normalise exactly like the Dart side.
// Needs snippets/user_store_persian_norm.dart (main has only a 4-rule normalizePersian and no faSqlNorm/persianJoined).
import 'package:crimson_noir/features/dictionary/user_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

const zwnj = '\u200c';

void main() {
  group('normalizePersian', () {
    test('ZWNJ, ZWJ and direction marks become one space; runs of spaces collapse', () {
      expect(normalizePersian('بی${zwnj}نظمی'), 'بی نظمی');
      expect(normalizePersian('بی\u200dنظمی'), 'بی نظمی');
      expect(normalizePersian('می\u200f\u200eخورم'), 'می خورم');
      expect(normalizePersian('بی   نظمی'), 'بی نظمی');
    });

    test('Arabic yeh, alef maksura and kaf become Persian ی / ک', () {
      expect(normalizePersian('علي'), 'علی');
      expect(normalizePersian('موسى'), 'موسی');
      expect(normalizePersian('كتاب'), 'کتاب');
    });

    test('harakat, superscript alef and tatweel are dropped', () {
      expect(normalizePersian('مُعَلِّم'), 'معلم');
      expect(normalizePersian('كِتابٌ'), 'کتاب');
      expect(normalizePersian('رحمٰن'), 'رحمن');
      expect(normalizePersian('بیـــنظمی'), 'بینظمی');
    });

    test('every way of typing «بی‌نظمی» joins to the same key', () {
      final forms = ['بی${zwnj}نظمی', 'بی نظمی', 'بینظمی', 'بي${zwnj}نظمي', 'بیـنظمی', 'بِی نَظمی'];
      expect({for (final f in forms) persianJoined(f)}, {'بینظمی'});
    });

    test('plain Persian and non-Persian text are left as they are', () {
      expect(normalizePersian('سلام دنیا'), 'سلام دنیا');
      expect(normalizePersian('食べる taberu'), '食べる taberu');
    });
  });

  group('SQL side matches the Dart side', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      db.execute('CREATE TABLE t(id INTEGER, v TEXT)');
      final stored = [
        'بی${zwnj}نظمی', // stored with ZWNJ (455 kanji meanings look like this)
        'كتاب', // Arabic kaf
        'مُعَلِّم', // with harakat
        'بیـنظمی', // tatweel
        'علي', // Arabic yeh
        'می\u200dخورم', // ZWJ
      ];
      for (var i = 0; i < stored.length; i++) {
        db.execute('INSERT INTO t VALUES(?, ?)', [i, stored[i]]);
      }
    });
    tearDown(() => db.dispose());

    for (final row in db0Rows()) {
      test('stored «${row.$1}» found from «${row.$2}»', () {
        expect(db.select("SELECT ${faSqlNorm("'${row.$1}'")} AS n").first['n'], normalizePersian(row.$1));
      });
    }

    Set<int> find(String q) {
      final v = normalizePersian(q).trim();
      return {
        for (final r in db.select(
          'SELECT id FROM t WHERE ${faSqlNorm('v')} LIKE ? OR ${faSqlJoined('v')} LIKE ?',
          ['%$v%', '%${persianJoined(v)}%'],
        ))
          r['id'] as int,
      };
    }

    test('queries in every form find the stored rows', () {
      expect(find('بی نظمی'), {0, 3});
      expect(find('بینظمی'), {0, 3});
      expect(find('بي${zwnj}نظمي'), {0, 3});
      expect(find('کتاب'), {1});
      expect(find('كتاب'), {1});
      expect(find('معلم'), {2});
      expect(find('علی'), {4});
      expect(find('می خورم'), {5});
      expect(find('میخورم'), {5});
    });
  });

  test('UserStore.searchPersianCache finds a cached meaning stored with a ZWNJ from a query typed without one', () {
    final s = UserStore.inMemory();
    s.cachePersian(7, {
      'senses': [
        {
          'meanings_fa': ['می${zwnj}خورم', 'بی${zwnj}نظمی'],
        },
      ],
    });
    s.cachePersian(8, {
      'senses': [
        {
          'meanings_fa': ['کتاب'],
        },
      ],
    });
    expect(s.searchPersianCache('میخورم'), [7]);
    expect(s.searchPersianCache('بي نظمي'), [7]);
    expect(s.searchPersianCache('كتاب'), [8]);
    expect(s.searchPersianCache('   '), isEmpty);
  });
}

/// (stored text, what a user might type) — the SQL normalisation of the stored text must equal the Dart one.
List<(String, String)> db0Rows() => const [
  ('بی\u200cنظمی', 'بی نظمی'),
  ('كتاب', 'کتاب'),
  ('مُعَلِّم', 'معلم'),
  ('بیـنظمی', 'بینظمی'),
  ('علي', 'علی'),
  ('موسى', 'موسی'),
  ('می\u200dخورم', 'می خورم'),
  ('رحمٰن', 'رحمن'),
];
