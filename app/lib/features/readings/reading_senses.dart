// The meanings of ONE reading of a word, from the offline JMdict (dict.sqlite).
//
// A kanji form can belong to several entries (生物: せいぶつ "living thing" and なまもの "raw food"),
// and inside one entry a sense can be limited to some spellings (stagk) or readings (stagr), and a
// reading to some spellings (re_restr). Only the senses that apply to this exact spelling + reading
// are returned, so tapping "namamono" never shows "organism".
import 'dart:convert';

import '../dictionary/dict_db.dart';
import '../dictionary/user_store.dart';

class ReadingSense {
  ReadingSense({required this.entryId, required this.ord, required this.glosses, this.pos = const [], this.misc = const [], this.fa});
  final int entryId;
  final int ord;
  final List<String> glosses;
  final List<String> pos;
  final List<String> misc;

  /// Persian meanings of this sense, if the dictionary's AI Persian rendering is cached.
  final List<String>? fa;
}

List<String> _split(Object? v, [String sep = ',']) =>
    v == null || (v as String).isEmpty ? const [] : v.split(sep).where((x) => x.isNotEmpty).toList();

String _toHira(String s) => String.fromCharCodes(s.runes.map((r) => (r >= 0x30A1 && r <= 0x30F6) ? r - 0x60 : r));

/// Senses of [lemma] read as [reading] (hiragana or katakana). Empty when the dictionary is not
/// ready or has no such pair.
List<ReadingSense> sensesForReading(String lemma, String reading, {DictDb? dict, UserStore? user}) {
  final d = dict ?? DictDb.instance;
  if (!d.isReady) return const [];
  final r = _toHira(reading);
  final entries = d.db.select(
    'SELECT DISTINCT k.entry_id AS id FROM form k JOIN form f ON f.entry_id = k.entry_id AND f.kind = 1 '
    "WHERE k.kind = 0 AND k.text = ? AND f.text = ? AND (f.restr IS NULL OR instr('|' || f.restr || '|', '|' || ? || '|') > 0) "
    'ORDER BY (SELECT rank FROM entry WHERE id = k.entry_id)',
    [lemma, r, lemma],
  );
  final out = <ReadingSense>[];
  for (final e in entries) {
    final id = e['id'] as int;
    Map<int, List<String>>? fa;
    final cachedFa = user?.cachedPersian(id);
    if (cachedFa != null) {
      fa = {};
      for (final s in (cachedFa['senses'] as List? ?? const []).whereType<Map>()) {
        final idx = s['sense_index'];
        final m = (s['meanings_fa'] as List?)?.map((x) => '$x').toList();
        if (idx is int && m != null && m.isNotEmpty) fa[idx] = m;
      }
    }
    for (final s in d.db.select('SELECT ord, pos, misc, gloss, stagk, stagr FROM sense WHERE entry_id = ? ORDER BY ord', [id])) {
      final stagk = _split(s['stagk'], '|');
      final stagr = _split(s['stagr'], '|');
      if (stagk.isNotEmpty && !stagk.contains(lemma)) continue;
      if (stagr.isNotEmpty && !stagr.contains(r)) continue;
      final ord = s['ord'] as int;
      out.add(ReadingSense(entryId: id, ord: ord, glosses: _split(s['gloss'], '; '), pos: _split(s['pos']), misc: _split(s['misc']), fa: fa?[ord]));
    }
  }
  return out;
}

/// First English glosses of a reading (sent to the backend for a short Persian gloss).
List<String> englishGlosses(String lemma, String reading, {int max = 6}) {
  try {
    final out = <String>[];
    for (final s in sensesForReading(lemma, reading)) {
      for (final g in s.glosses) {
        if (out.length >= max) return out;
        if (!out.contains(g)) out.add(g);
      }
    }
    return out;
  } catch (_) {
    return const [];
  }
}

/// True when every reading leads to exactly the same senses (明日 あした / あす / みょうにち).
bool sameMeaning(List<List<ReadingSense>> perReading) {
  if (perReading.length < 2 || perReading.any((l) => l.isEmpty)) return false;
  String sig(List<ReadingSense> l) => jsonEncode([for (final s in l) '${s.entryId}:${s.ord}']);
  final first = sig(perReading.first);
  return perReading.every((l) => sig(l) == first);
}
