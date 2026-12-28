// Comparison of the Persian conjugation engine with the Wiktionary reference tables (pure Dart; used by
// test/fa_conjugator_test.dart). Rules of the comparison, all deliberate and documented:
//  • Persian script is compared exactly, after removing harakat from the reference (its tables vocalise a few stems).
//  • Transliteration is compared after removing stress marks and folding variants that are spellings of the same
//    pronunciation in Wiktionary's own data: bo-/be- (vowel harmony of the subjunctive ب, both heard), bi-a/biy-a,
//    ô/av (šô/šav), nb/mb. In colloquial forms, the short vowels e/o are ignored (Wiktionary writes reduced
//    pronunciations such as šnavam for شنوم).
//  • Reference cells with two translits ("šenow, šonowam") only check the script.
//  • Wiktionary's module writes the subjunctive/imperative of stems that start with ا/آ as «ب + آ…» (بآشوبم، بافتم),
//    which is not standard Persian spelling; standard is بیاشوبم، بیفتم (as the same tables do for آمدن and آوردن).
//    Those cells are counted as reference errors; the engine must give the بی/نی spelling there.
import 'dart:convert';
import 'dart:io';

import 'package:crimson_noir/features/learn/fa/fa_conjugator.dart';

String normTr(String s, {bool col = false}) {
  var x = faTrPlain(s)
      .replaceAllMapped(RegExp(r'(^| )bo'), (m) => '${m[1]}be')
      .replaceAllMapped(RegExp(r'(^| )bi([âaeiou])'), (m) => '${m[1]}biy${m[2]}')
      .replaceAll('ô', 'av')
      .replaceAll('ā', 'â')
      .replaceAll('nb', 'mb')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (col) x = x.replaceAll(RegExp('[eo]'), '');
  return x;
}

String noHarakat(String s) => s.replaceAll(RegExp('[\u064B-\u0652]'), '');

/// Colloquial tables that contradict themselves (header stem vs. forms, or two stems mixed across rows):
/// نشستن/نشاندن (نشین in the header, شین/شون in the forms), گذاشتن (گذار in one row, ذار in the others).
const kColloquialTableInconsistent = {'نشستن', 'نشاندن', 'گذاشتن'};

const kColIds = {'aorist': 'c_aorist', 'pres': 'c_pres', 'past': 'c_past', 'subj_pres': 'c_subj', 'imp': 'c_imp', 'pres_prog': 'c_pres_prog'};

class FaConjReport {
  int compared = 0, refErrors = 0;
  final List<String> scriptMismatch = [], trMismatch = [], refErrorWrong = [];
}

FaConjReport compareFaConjugator(String versPath, String refPath) {
  final verbs = {
    for (final v in (jsonDecode(File(versPath).readAsStringSync())['verbs'] as List).cast<Map>()) v['inf'] as String: FaVerb.fromJson(v),
  };
  final ref = (jsonDecode(utf8.decode(gzip.decode(File(refPath).readAsBytesSync())))['verbs'] as List).cast<Map>();
  final r = FaConjReport();
  for (final x in ref) {
    final v = verbs[x['inf']];
    if (v == null) continue;
    final c = FaConjugator(v);
    for (final (tbl, col) in [(x['lit'], false), (x['col'], true)]) {
      if (tbl == null) continue;
      (tbl as Map).forEach((k, rows) {
        final id = col ? kColIds[k] : k as String;
        if (id == null) return;
        for (var p = 0; p < 6; p++) {
          final want = ((rows as List)[p] as List).cast<String>();
          if (want[0].isEmpty) continue;
          final got = c.form(id, p);
          if (const {'subj_pres', 'imp', 'c_subj', 'c_imp'}.contains(id) && RegExp('^([^ ]+ )?[بن][اآ]').hasMatch(want[0])) {
            r.refErrors++;
            if (!RegExp('^([^ ]+ )?[بن]ی').hasMatch(got.fa)) r.refErrorWrong.add('${x['inf']} $id $p: ${got.fa}');
            continue;
          }
          if (col && kColloquialTableInconsistent.contains(x['inf'])) continue;
          r.compared++;
          if (got.fa != noHarakat(want[0])) {
            r.scriptMismatch.add('${x['inf']} $id $p: got ${got.fa} want ${want[0]}');
          } else if (!want[1].contains(',') && normTr(got.tr, col: col) != normTr(want[1], col: col)) {
            r.trMismatch.add('${x['inf']} $id $p: got ${got.tr} want ${want[1]}');
          }
        }
      });
    }
  }
  return r;
}
