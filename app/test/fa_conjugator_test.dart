// Persian conjugation engine (lib/features/learn/fa/fa_conjugator.dart), reverse mode.
//  • Against the Wiktionary tables of every bundled verb (literary + colloquial Tehrani; test/fa_conj_check.dart
//    says exactly how the comparison treats spelling variants and the reference's own errors).
//  • Hand-checked table: negatives (not in the reference), آ/ا-initial stems, preverbs, colloquial forms such as
//    میرم / میخوام, Finglish.
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/features/learn/fa/fa_conjugator.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fa_conj_check.dart';

Map<String, FaVerb> loadVerbs() => {
      for (final v in (jsonDecode(File('assets/content/fa_verbs.json').readAsStringSync())['verbs'] as List).cast<Map>()) v['inf'] as String: FaVerb.fromJson(v),
    };

void main() {
  test('matches the Wiktionary reference tables (literary + colloquial)', () {
    final r = compareFaConjugator('assets/content/fa_verbs.json', 'test/fixtures/fa_conj_reference.json.gz');
    expect(r.compared, greaterThan(20000));
    expect(r.scriptMismatch, isEmpty, reason: r.scriptMismatch.take(20).join('\n'));
    expect(r.refErrorWrong, isEmpty, reason: r.refErrorWrong.take(20).join('\n'));
    // two reference translits drop a vowel (bífarinand for بیافرینند, bíndišand for بیندیشند); nothing else differs
    expect(r.trMismatch.where((m) => !m.startsWith('آفریدن subj_pres 5') && !m.startsWith('اندیشیدن subj_pres 5')), isEmpty, reason: r.trMismatch.join('\n'));
  });

  test('hand-checked forms', () {
    final v = loadVerbs();
    FaForm f(String inf, String id, int p) => FaConjugator(v[inf]!).form(id, p);
    const cases = <(String, String, int, String, String)>[
      ('رفتن', 'pres', 0, 'می‌روم', 'mi-ravam'),
      ('رفتن', 'pres_neg', 0, 'نمی‌روم', 'nemi-ravam'),
      ('رفتن', 'past_neg', 2, 'نرفت', 'naraft'),
      ('رفتن', 'subj_neg', 0, 'نروم', 'naravam'),
      ('رفتن', 'imp_neg', 1, 'نرو', 'narav'),
      ('رفتن', 'future_neg', 0, 'نخواهم رفت', 'naxâham raft'),
      ('رفتن', 'c_pres', 0, 'می‌رم', 'mi-ram'),
      ('رفتن', 'c_pres_neg', 2, 'نمی‌ره', 'nemi-re'),
      ('خواستن', 'c_pres', 0, 'می‌خوام', 'mi-xâm'),
      ('خواستن', 'c_pres', 2, 'می‌خواد', 'mi-xâd'),
      ('گفتن', 'c_pres', 0, 'می‌گم', 'mi-gam'),
      ('گفتن', 'pres', 2, 'می‌گوید', 'mi-guyad'),
      ('آمدن', 'subj_pres', 0, 'بیایم', 'biyâyam'),
      ('آمدن', 'past_neg', 0, 'نیامدم', 'nayâmadam'),
      ('آمدن', 'imp', 1, 'بیا', 'biyâ'),
      ('افتادن', 'subj_pres', 2, 'بیفتد', 'biyoftad'),
      ('کردن', 'pres_perf', 2, 'کرده است', 'karde ast'),
      ('کردن', 'pluperf', 0, 'کرده بودم', 'karde budam'),
      ('دیدن', 'pres_prog', 0, 'دارم می‌بینم', 'dâram mi-binam'),
      ('خوردن', 'past_prog', 3, 'داشتیم می‌خوردیم', 'dâštim mi-xordim'),
      ('برگشتن', 'subj_pres', 0, 'بر بگردم', 'bar begardam'),
    ];
    final bad = <String>[];
    for (final (inf, id, p, fa, tr) in cases) {
      final g = f(inf, id, p);
      if (g.fa != fa || g.tr != tr) bad.add('$inf $id $p: got $g want $fa ($tr)');
    }
    expect(bad, isEmpty, reason: bad.join('\n'));
  });

  test('بودن and داشتن have their own tables', () {
    expect(kFaSpecial['بودن']!['pres']![0].$1, 'هستم');
    expect(kFaSpecial['بودن']!['pres_neg']![2].$1, 'نیست');
    expect(kFaSpecial['داشتن']!['pres']![0].$1, 'دارم');
    expect(kFaSpecial['داشتن']!['imp']![1].$1, 'داشته باش');
  });

  test('Finglish', () {
    expect(finglish('salâm'), 'salam');
    expect(finglish('xâne'), 'khane');
    expect(finglish('mi-xâm'), 'mi-kham');
    expect(finglish('šab-e yaldâ'), 'shab-e yalda');
    expect(finglish('ġazâ'), 'ghaza');
  });

  test('every bundled verb conjugates in every tense without an error', () {
    final v = loadVerbs();
    expect(v.length, greaterThan(200));
    var n = 0;
    for (final verb in v.values) {
      final c = FaConjugator(verb);
      for (final t in kFaTenses) {
        for (final f in c.table(t.id)) {
          if (!f.isEmpty) {
            expect(f.fa, isNot(contains('null')));
            n++;
          }
        }
      }
    }
    expect(n, greaterThan(20000));
  });
}
