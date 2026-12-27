// Practice tests made ONLY from the app's own content — never official JLPT questions, and the screens say so.
//   Persian-speaker side (learns Japanese): N5–N1, JLPT-style sections built from the grammar pack (848 points with
//   checked readings and audio), the particles pack and the keigo table:
//     vocab     — the reading (kana) of a word from a level example (readings come from the reviewed tokens)
//     grammar   — which grammar point a sentence uses
//     particle  — fill the particle (N5, N4)
//     keigo     — the honorific / humble form (N4, N3)
//     reading   — the Persian meaning of a Japanese sentence
//     listening — the meaning of a sentence you only hear (its bundled clip; the text shows after answering)
//   Japanese-speaker side (learns Persian): three levels built from the Persian conjugation engine, the culture
//   phrases and the encyclopedia names:
//     faConj    — the right form of a verb for a person and tense
//     faPhrase  — the Japanese meaning of a Persian phrase
//     faWord    — which Persian name a Japanese name is
// Everything is deterministic for a (level, stage) seed, so a stage is the same test each time and its best score
// means something. Pure Dart; tested in test/learn_exams_test.dart.
import 'dart:math';

import '../fa/fa_conjugator.dart';
import '../keigo_screen.dart' show buildKeigoDrill;
import '../learn_widgets.dart' show maps;
import '../particles_screen.dart' show buildParticleDrill;

enum ExamKind { vocab, grammar, particle, keigo, reading, listening, faConj, faPhrase, faWord }

class ExamQ {
  ExamQ({required this.kind, required this.stem, required this.options, required this.answer, this.focus, this.sub, this.explain, this.clipId, this.speak, this.example});
  final ExamKind kind;

  /// The sentence or word asked about (Japanese for the Persian side, Persian for the Japanese side).
  final String stem;

  /// Part of [stem] to underline (vocab).
  final String? focus;

  /// A hint line (meaning, transliteration, the asked person/tense).
  final String? sub;
  final List<String> options;
  final int answer;
  final String? explain;

  /// Listening: bundled clip id; [speak] the text to synthesise when the clip is missing.
  final String? clipId, speak;
  final Map<String, dynamic>? example;
}

const kJlptLevels = ['N5', 'N4', 'N3', 'N2', 'N1'];

/// Stages per level and questions per stage.
const kStagesPerLevel = 10;
const kStageSize = 10;

/// Mock exam: questions per section and minutes (this app's choice for practice, not the official timing).
const kMockSections = {ExamKind.vocab: 8, ExamKind.grammar: 8, ExamKind.reading: 7, ExamKind.listening: 7};
const kMockMinutes = {'N5': 30, 'N4': 35, 'N3': 45, 'N2': 50, 'N1': 55};

final _kanji = RegExp(r'[\u3400-\u9fff]');

int examSeed(String level, int stage) => level.codeUnitAt(1) * 1000 + stage * 37 + 11;

List<String> _pick(Random rnd, String right, Iterable<String> pool, int n) {
  final out = <String>{right};
  final p = pool.where((x) => x != right).toSet().toList()..shuffle(rnd);
  for (final x in p) {
    if (out.length >= n) break;
    out.add(x);
  }
  return out.toList()..shuffle(rnd);
}

class _Ex {
  _Ex(this.point, this.e);
  final Map<String, dynamic> point, e;
}

/// All reviewed examples of a level.
List<_Ex> _examples(Map<String, dynamic> grammar, String level) => [
      for (final p in maps(grammar['points']))
        if (p['level'] == level && p['ready'] != false)
          for (final e in maps(p['examples']))
            if (e['rv'] == null || e['rv'] == 'ok')
              if ((e['ja'] as String? ?? '').isNotEmpty && (e['fa'] as String? ?? '').isNotEmpty) _Ex(p, e),
    ];

List<ExamQ> vocabQs(Map<String, dynamic> grammar, String level, Random rnd, int n) {
  final exs = _examples(grammar, level)..shuffle(rnd);
  final cands = <(_Ex, String, String)>[];
  final kanaPool = <String>[];
  for (final x in exs) {
    for (final t in (x.e['tok'] as List? ?? const []).cast<List>()) {
      final s = t[0] as String, k = t.length > 2 ? t[2] as String : '';
      if (_kanji.hasMatch(s) && k.isNotEmpty && k != s && k.length >= 2 && !_kanji.hasMatch(k)) {
        cands.add((x, s, k));
        kanaPool.add(k);
      }
    }
  }
  final seen = <String>{};
  final out = <ExamQ>[];
  for (final (x, s, k) in cands) {
    if (out.length >= n) break;
    if (!seen.add(s)) continue;
    final similar = kanaPool.where((o) => (o.length - k.length).abs() <= 1 && o != k).toList();
    final opts = _pick(rnd, k, similar.length >= 3 ? similar : kanaPool, 4);
    if (opts.length < 4) continue;
    out.add(ExamQ(kind: ExamKind.vocab, stem: x.e['ja'] as String, focus: s, options: opts, answer: opts.indexOf(k), sub: x.e['fa'] as String?, explain: '$s = $k', example: x.e));
  }
  return out;
}

List<ExamQ> grammarQs(Map<String, dynamic> grammar, String level, Random rnd, int n) {
  final exs = _examples(grammar, level)..shuffle(rnd);
  final patterns = {for (final x in exs) x.point['pattern'] as String};
  final used = <String>{};
  final out = <ExamQ>[];
  for (final x in exs) {
    if (out.length >= n) break;
    final pat = x.point['pattern'] as String;
    if (!used.add(pat)) continue;
    final opts = _pick(rnd, pat, patterns, 4);
    if (opts.length < 4) continue;
    out.add(ExamQ(kind: ExamKind.grammar, stem: x.e['ja'] as String, options: opts, answer: opts.indexOf(pat), sub: x.e['fa'] as String?, explain: '$pat: ${x.point['meaning_fa']}', example: x.e));
  }
  return out;
}

List<ExamQ> meaningQs(Map<String, dynamic> grammar, String level, Random rnd, int n, {required bool listening}) {
  final exs = _examples(grammar, level)..shuffle(rnd);
  final pool = [for (final x in exs) x.e['fa'] as String];
  final out = <ExamQ>[];
  final seen = <String>{};
  for (final x in exs) {
    if (out.length >= n) break;
    final fa = x.e['fa'] as String;
    if (!seen.add(fa)) continue;
    if (!listening && (x.e['ja'] as String).length < 8) continue; // reading: a real sentence
    final opts = _pick(rnd, fa, pool, 4);
    if (opts.length < 4) continue;
    out.add(ExamQ(
      kind: listening ? ExamKind.listening : ExamKind.reading,
      stem: x.e['ja'] as String,
      options: opts,
      answer: opts.indexOf(fa),
      explain: '${x.e['ja']}\n${x.e['romaji'] ?? ''}',
      clipId: listening ? x.e['id'] as String? : null,
      speak: listening ? x.e['ja'] as String : null,
      example: x.e,
    ));
  }
  return out;
}

List<ExamQ> particleQs(Map<String, dynamic> particles, String level, Random rnd, int n) {
  final lv = {...particles}..['items'] = [for (final p in maps(particles['items'])) if (p['level'] == level) p];
  return [
    for (final d in buildParticleDrill(lv, rnd.nextInt(1 << 30)).take(n))
      ExamQ(kind: ExamKind.particle, stem: d.prompt, options: d.options, answer: d.answer, sub: d.fa, explain: d.explain, example: d.example),
  ];
}

List<ExamQ> keigoQs(Map<String, dynamic> keigo, Random rnd, int n) => [
      for (final q in buildKeigoDrill(keigo, rnd.nextInt(1 << 30)).take(n))
        ExamQ(
          kind: ExamKind.keigo,
          stem: q.verb['plain'] as String,
          sub: '${q.verb['fa']} — ${q.honorific ? 'برای کارِ دیگری (بالا بردن)' : 'برای کارِ خودم (فروتنی)'}',
          options: q.options,
          answer: q.answer,
          explain: 'بالا بردن: ${q.verb['son']}\nفروتنی: ${q.verb['ken']}',
        ),
    ];

/// One stage of a level (Persian side): a mix of every kind the level has.
List<ExamQ> buildJlptStage({required Map<String, dynamic> grammar, required Map<String, dynamic> particles, required Map<String, dynamic> keigo, required String level, required int stage}) {
  final rnd = Random(examSeed(level, stage));
  // each stage draws a different slice: skip earlier stages' picks by advancing the generator
  for (var i = 0; i < stage * 7; i++) {
    rnd.nextInt(1000);
  }
  final qs = <ExamQ>[
    ...vocabQs(grammar, level, rnd, 3),
    ...grammarQs(grammar, level, rnd, 3),
    if (level == 'N5' || level == 'N4') ...particleQs(particles, level, rnd, 1),
    if (level == 'N4' || level == 'N3') ...keigoQs(keigo, rnd, 1),
    ...meaningQs(grammar, level, rnd, 2, listening: false),
    ...meaningQs(grammar, level, rnd, 2, listening: true),
  ];
  return qs.take(kStageSize).toList();
}

/// A full mock exam of a level, section by section (Persian side).
List<ExamQ> buildJlptMock({required Map<String, dynamic> grammar, required String level, required int seed}) {
  final rnd = Random(seed);
  return [
    ...vocabQs(grammar, level, rnd, kMockSections[ExamKind.vocab]!),
    ...grammarQs(grammar, level, rnd, kMockSections[ExamKind.grammar]!),
    ...meaningQs(grammar, level, rnd, kMockSections[ExamKind.reading]!, listening: false),
    ...meaningQs(grammar, level, rnd, kMockSections[ExamKind.listening]!, listening: true),
  ];
}

// ───────────── Japanese-speaker side: Persian tests

const kFaLevels = ['初級', '中級', '上級'];
const _faTensesByLevel = [
  ['pres', 'past', 'imp', 'pres_neg', 'past_neg'],
  ['pres_prog', 'past_impf', 'pres_perf', 'future', 'subj_pres', 'imp_neg'],
  ['pluperf', 'subj_past', 'past_prog', 'future_neg', 'c_pres', 'c_past', 'c_subj'],
];

List<ExamQ> faConjQs(List<FaVerb> verbs, int level, Random rnd, int n) {
  final tenses = [for (final t in kFaTenses) if (_faTensesByLevel[level].contains(t.id)) t];
  final out = <ExamQ>[];
  var guard = 0;
  while (out.length < n && guard++ < n * 20) {
    final v = verbs[rnd.nextInt(verbs.length)];
    final c = FaConjugator(v);
    final t = tenses[rnd.nextInt(tenses.length)];
    final p = rnd.nextInt(6);
    final right = c.form(t.id, p);
    if (right.fa.isEmpty) continue;
    final wrong = <String>[];
    for (final t2 in tenses) {
      for (var p2 = 0; p2 < 6; p2++) {
        final f = c.form(t2.id, p2);
        if (f.fa.isNotEmpty) wrong.add(f.fa);
      }
    }
    final opts = _pick(rnd, right.fa, wrong, 4);
    if (opts.length < 4) continue;
    out.add(ExamQ(
      kind: ExamKind.faConj,
      stem: v.inf,
      sub: '${kFaPersonsJa[p]}（${kFaPersonsFa[p]}）・${t.ja}',
      options: opts,
      answer: opts.indexOf(right.fa),
      explain: '${right.fa}  ${finglish(right.tr)}',
      speak: right.fa,
    ));
  }
  return out;
}

List<ExamQ> faPhraseQs(Map<String, dynamic> culture, Random rnd, int n) {
  final ps = [for (final t in maps(culture['topics'])) ...maps(t['ex_fa'])]..shuffle(rnd);
  final pool = [for (final p in ps) p['ja'] as String];
  return [
    for (final p in ps.take(n))
      () {
        final opts = _pick(rnd, p['ja'] as String, pool, 4);
        return ExamQ(kind: ExamKind.faPhrase, stem: p['fa'] as String, sub: p['latin'] as String, options: opts, answer: opts.indexOf(p['ja'] as String), speak: p['fa'] as String);
      }(),
  ];
}

List<ExamQ> faWordQs(Map<String, dynamic> ency, Random rnd, int n) {
  final es = [for (final e in maps(ency['items'])) if (e['origin'] == 'ir') e]..shuffle(rnd);
  final pool = [for (final e in es) e['name_fa'] as String];
  return [
    for (final e in es.take(n))
      () {
        final opts = _pick(rnd, e['name_fa'] as String, pool, 4);
        return ExamQ(kind: ExamKind.faWord, stem: e['name_ja'] as String, options: opts, answer: opts.indexOf(e['name_fa'] as String), explain: '${e['name_fa']}  ${e['r'] ?? ''}');
      }(),
  ];
}

List<ExamQ> buildFaStage({required List<FaVerb> verbs, required Map<String, dynamic> culture, required Map<String, dynamic> ency, required int level, required int stage}) {
  final rnd = Random(9000 + level * 100 + stage);
  return [
    ...faConjQs(verbs, level, rnd, 5),
    ...faPhraseQs(culture, rnd, 3),
    ...faWordQs(ency, rnd, 2),
  ];
}
