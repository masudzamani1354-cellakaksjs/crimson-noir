// Context choice for words with several readings.
//
// The on-device engine (romaji_engine.dart) never guesses: 生物 comes back with BOTH seibutsu and
// namamono. This service asks the backend which one fits the sentence — inside the translation
// request when there is one (reading_queries in /v1/translate, no extra call), otherwise through
// POST /v1/readings in batches of up to 20 sentences — and keeps every answer in a small SQLite
// cache so it is asked once. Offline, nothing is asked: the UI shows every candidate unresolved.
// The backend accepts only one of the candidates the app sent; anything else comes back null.
import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../core/api/api_client.dart';
import '../../core/models/models.dart';
import '../../core/widgets/ja_text.dart';
import '../../romaji/romaji_engine.dart';
import 'reading_senses.dart';

/// One ambiguous word in its sentence.
class ReadingQuery {
  ReadingQuery({required this.sentence, required this.surface, required this.occurrence, required this.candidates, this.context});
  final String sentence;
  final String surface;

  /// Which occurrence of [surface] in [sentence] (0 = first).
  final int occurrence;
  final List<ReadingCand> candidates;

  /// Text just before the sentence (helps the model; not part of the key).
  final String? context;

  /// Cache key: the sentence, the word's position in it and its candidate set.
  String get key => '${sha1.convert(utf8.encode(sentence)).toString().substring(0, 20)}|$surface|$occurrence|${candidates.map((c) => c.reading).join(',')}';

  /// Short id for the wire (deterministic).
  String get id => sha1.convert(utf8.encode(key)).toString().substring(0, 16);
}

/// The model's choice for one query.
class ReadingChoice {
  ReadingChoice({required this.reading, required this.confidence, this.reasonFa = ''});
  final String reading; // katakana, one of the candidates
  final String confidence; // high | medium | low
  final String reasonFa;
}

/// Splits [paragraph]'s ambiguous tokens into per-sentence queries (same split the UI uses).
/// Returns token index -> query.
Map<int, ReadingQuery> queriesForParagraph(String paragraph, RomajiResult r) {
  final out = <int, ReadingQuery>{};
  if (r.ambiguousIndexes.isEmpty) return out;
  // offsets of the tokens in the paragraph
  final starts = <int>[];
  var cursor = 0;
  for (final t in r.tokens) {
    final at = t.surface.isEmpty ? -1 : paragraph.indexOf(t.surface, cursor);
    starts.add(at < 0 ? cursor : at);
    if (at >= 0) cursor = at + t.surface.length;
  }
  // sentence spans
  final spans = <(int, int, String)>[];
  var c2 = 0;
  for (final s in splitJapaneseSentences(paragraph)) {
    final at = paragraph.indexOf(s, c2);
    if (at < 0) continue;
    spans.add((at, at + s.length, s));
    c2 = at + s.length;
  }
  for (final i in r.ambiguousIndexes) {
    final t = r.tokens[i];
    final pos = starts[i];
    final span = spans.firstWhere((sp) => pos >= sp.$1 && pos < sp.$2, orElse: () => (0, paragraph.length, paragraph.trim()));
    final sentence = span.$3;
    // occurrence of the surface inside the sentence before this position
    var occ = 0;
    var k = sentence.indexOf(t.surface);
    while (k >= 0 && span.$1 + k < pos) {
      occ++;
      k = sentence.indexOf(t.surface, k + 1);
    }
    final ctxStart = span.$1 > 160 ? span.$1 - 160 : 0;
    final context = paragraph.substring(ctxStart, span.$1).trim();
    out[i] = ReadingQuery(sentence: sentence, surface: t.surface, occurrence: occ, candidates: t.candidates, context: context.isEmpty ? null : context);
  }
  return out;
}

class ReadingResolver {
  ReadingResolver._(this._db) {
    _db.execute('''
CREATE TABLE IF NOT EXISTS reading_choice(key TEXT PRIMARY KEY, reading TEXT NOT NULL, confidence TEXT NOT NULL,
  reason_fa TEXT, at INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS reading_gloss(lemma TEXT NOT NULL, reading TEXT NOT NULL, fa TEXT NOT NULL, at INTEGER NOT NULL,
  PRIMARY KEY(lemma, reading));
''');
  }

  static ReadingResolver? _instance;
  static Future<ReadingResolver>? _opening;

  /// The open resolver, or null before [open] finished (the UI then shows candidates unresolved).
  static ReadingResolver? get instanceOrNull => _instance;

  static Future<ReadingResolver> open() {
    final i = _instance;
    if (i != null) return Future.value(i);
    return _opening ??= () async {
      final dir = await getApplicationSupportDirectory();
      return _instance = ReadingResolver._(sqlite3.open('${dir.path}/reading_choices.sqlite'));
    }().catchError((Object e) {
      _opening = null;
      throw e;
    });
  }

  @visibleForTesting
  static ReadingResolver inMemory() => ReadingResolver._(sqlite3.openInMemory());

  @visibleForTesting
  static void debugUse(ReadingResolver? r) => _instance = r;

  final Database _db;

  /// Backend; null = never ask (offline-only build or tests).
  ReadingsApi? api;

  /// Whether the device can reach the server right now.
  bool Function() isOnline = () => true;

  /// Persian glosses per candidate are requested too (built only from the JMdict glosses sent).
  bool wantGlossFa = true;

  /// Bumped whenever new choices or glosses arrive.
  final ValueNotifier<int> revision = ValueNotifier(0);

  final Map<String, ReadingQuery> _pending = {};
  final Set<String> _inFlight = {};

  /// Asked without an answer → when. Not asked again for [retryAfter] (audit 2026-12-27: this was a session-long
  /// "never again", so one failed call — server waking up, a flaky network — left words unresolved for hours).
  final Map<String, DateTime> _failed = {};
  Timer? _debounce;

  /// Queries sent and not yet answered/absorbed, by id (answers inside a translation look them up). LRU-capped.
  final Map<String, ReadingQuery> _byId = {};

  static const maxSentencesPerCall = 20;

  /// The server answers at most this many words per sentence item; more are sent as further items.
  static const maxQueriesPerItem = 12;

  /// How long a failed question waits before it is asked again.
  static Duration retryAfter = const Duration(seconds: 90);

  /// Rows kept in each cache table (oldest dropped beyond this); checked every [pruneEvery] writes.
  static int maxRows = 20000;
  static const pruneEvery = 200;
  static const maxById = 2000;
  int _writes = 0;

  /// Clock (tests).
  DateTime Function() now = DateTime.now;

  // ---------------------------------------------------------------------------------------------
  // cache

  ReadingChoice? cached(ReadingQuery q) {
    final rows = _db.select('SELECT reading, confidence, reason_fa FROM reading_choice WHERE key = ?', [q.key]);
    if (rows.isEmpty) return null;
    final r = rows.first;
    final reading = r['reading'] as String;
    if (!q.candidates.any((c) => c.reading == reading)) return null;
    return ReadingChoice(reading: reading, confidence: r['confidence'] as String, reasonFa: (r['reason_fa'] as String?) ?? '');
  }

  void store(ReadingQuery q, ReadingChoice c) {
    if (!q.candidates.any((x) => x.reading == c.reading)) return; // never keep a non-candidate
    _db.execute('INSERT OR REPLACE INTO reading_choice VALUES(?, ?, ?, ?, ?)', [q.key, c.reading, c.confidence, c.reasonFa, now().millisecondsSinceEpoch]);
    _failed.remove(q.key);
    _wrote();
  }

  void _wrote() {
    if (++_writes % pruneEvery == 0) pruneTables();
  }

  /// Keeps each cache table at [maxRows] rows, dropping the oldest (a 7-hour session no longer grows it forever).
  void pruneTables() {
    for (final t in const ['reading_choice', 'reading_gloss']) {
      _db.execute('DELETE FROM $t WHERE rowid IN (SELECT rowid FROM $t ORDER BY at DESC LIMIT -1 OFFSET ?)', [maxRows]);
    }
  }

  @visibleForTesting
  int rowCount(String table) => _db.select('SELECT count(*) AS n FROM $table').first['n'] as int;

  @visibleForTesting
  int get inFlightCount => _inFlight.length;

  @visibleForTesting
  int get byIdCount => _byId.length;

  /// AI Persian gloss of one reading (built from its JMdict glosses), if one was received.
  String? glossFa(String lemma, String dictReading) {
    final rows = _db.select('SELECT fa FROM reading_gloss WHERE lemma = ? AND reading = ?', [lemma, dictReading]);
    return rows.isEmpty ? null : rows.first['fa'] as String;
  }

  /// Words whose cached Persian reading gloss contains [q] (offline Persian dictionary search).
  List<String> lemmasForGloss(String q, {int limit = 30}) {
    final v = q.trim();
    if (v.isEmpty) return const [];
    final rows = _db.select('SELECT DISTINCT lemma FROM reading_gloss WHERE fa LIKE ? LIMIT ?', ['%$v%', limit]);
    return [for (final r in rows) r['lemma'] as String];
  }

  void storeGloss(String lemma, String dictReading, String fa) {
    if (fa.trim().isEmpty) return;
    _db.execute('INSERT OR REPLACE INTO reading_gloss VALUES(?, ?, ?, ?)', [lemma, dictReading, fa.trim(), now().millisecondsSinceEpoch]);
    _wrote();
  }

  bool isPending(ReadingQuery q) => _pending.containsKey(q.key) || _inFlight.contains(q.key);
  /// Asked recently without an answer (shown unresolved; asked again after [retryAfter]).
  bool hasFailed(ReadingQuery q) => _recentlyFailed(q.key);

  bool _recentlyFailed(String key) {
    final at = _failed[key];
    if (at == null) return false;
    if (now().difference(at) >= retryAfter) {
      _failed.remove(key);
      return false;
    }
    return true;
  }

  void _markFailed(Iterable<ReadingQuery> qs) {
    final t = now();
    for (final q in qs) {
      _failed[q.key] = t;
    }
    if (_failed.length > maxRows) _failed.remove(_failed.keys.first);
  }

  // ---------------------------------------------------------------------------------------------
  // asking

  /// Ask for every query without a cached choice (batched, debounced). Offline: nothing happens.
  void request(Iterable<ReadingQuery> queries) {
    if (api == null) return;
    var added = false;
    for (final q in queries) {
      if (cached(q) != null || _recentlyFailed(q.key) || _inFlight.contains(q.key)) continue;
      _pending[q.key] = q;
      added = true;
    }
    if (!added) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () => unawaited(flush()));
  }

  /// Send what is pending now (tests call this directly).
  Future<void> flush() async {
    _debounce?.cancel();
    final a = api;
    if (a == null || _pending.isEmpty) return;
    if (!isOnline()) {
      _pending.clear(); // offline: shown unresolved; asked again next time it is displayed online
      revision.value++;
      return;
    }
    final all = _pending.values.toList();
    _pending.clear();
    _inFlight.addAll(all.map((q) => q.key));
    revision.value++;
    // group by sentence; a sentence with more than 12 words becomes several items (the server answers ≤ 12 per
    // item — before, the 13th word on was never sent and stayed "in flight" for the rest of the session);
    // ≤ 20 items per call
    final bySentence = <String, List<ReadingQuery>>{};
    for (final q in all) {
      bySentence.putIfAbsent(q.sentence, () => []).add(q);
    }
    final items = <List<ReadingQuery>>[];
    for (final group in bySentence.values) {
      for (var k = 0; k < group.length; k += maxQueriesPerItem) {
        items.add(group.sublist(k, k + maxQueriesPerItem > group.length ? group.length : k + maxQueriesPerItem));
      }
    }
    for (var i = 0; i < items.length; i += maxSentencesPerCall) {
      final part = items.sublist(i, i + maxSentencesPerCall > items.length ? items.length : i + maxSentencesPerCall);
      final qs = [for (final it in part) ...it];
      try {
        final body = {
          'items': [
            for (final it in part)
              {
                'sentence': it.first.sentence,
                if (it.first.context != null) 'context': it.first.context,
                'queries': [for (final q in it) _wireQuery(q, withSentence: false)],
              },
          ],
          'want_gloss_fa': wantGlossFa,
        };
        final j = await a.readings(body);
        absorbAnswers(j['results'], qs);
        _markFailed(qs.where((q) => cached(q) == null));
      } catch (_) {
        _markFailed(qs);
      } finally {
        _inFlight.removeAll(qs.map((q) => q.key));
        for (final q in qs) {
          _byId.remove(q.id);
        }
        revision.value++;
      }
    }
  }

  Map<String, dynamic> _wireQuery(ReadingQuery q, {required bool withSentence}) {
    _byId.remove(q.id);
    _byId[q.id] = q;
    while (_byId.length > maxById) {
      _byId.remove(_byId.keys.first);
    }
    return {
      'id': q.id,
      if (withSentence) 'sentence': q.sentence,
      'surface': q.surface,
      'candidates': [
        for (final c in q.candidates)
          {
            'reading': toHiragana(c.reading),
            'romaji': c.romaji,
            if (wantGlossFa && glossFa(c.lemma, c.dictReading) == null) 'glosses': englishGlosses(c.lemma, c.dictReading, max: 6),
          },
      ],
    };
  }

  /// Store answers ([{id, reading(hiragana), confidence, reason_fa, gloss_fa: {reading: fa}}]).
  void absorbAnswers(Object? results, List<ReadingQuery> queries) {
    if (results is! List) return;
    final byId = {for (final q in queries) q.id: q};
    for (final r in results.whereType<Map>()) {
      final q = byId[r['id']] ?? _byId[r['id']];
      if (q == null) continue;
      final gloss = r['gloss_fa'];
      if (gloss is Map) {
        for (final e in gloss.entries) {
          for (final c in q.candidates) {
            if (toHiragana(c.reading) == e.key) storeGloss(c.lemma, c.dictReading, '${e.value}');
          }
        }
      }
      final reading = r['reading'];
      if (reading is! String) continue;
      final kata = toKatakana(reading);
      if (!q.candidates.any((c) => c.reading == kata)) continue; // not a candidate: ignored
      store(q, ReadingChoice(reading: kata, confidence: '${r['confidence'] ?? 'low'}', reasonFa: '${r['reason_fa'] ?? ''}'));
    }
    revision.value++;
  }

  // ---------------------------------------------------------------------------------------------
  // riding along a translation (no extra call)

  static const maxTranslateQueries = 40;

  /// Extra body for POST /v1/translate: the ambiguous words of a Japanese source text.
  Future<Map<String, dynamic>> translateExtras(TranslateRequest req) async {
    if (api == null || req.direction == TranslateDirection.faJa) return const {};
    if (!RegExp(r'[\u3040-\u30ff]').hasMatch(req.text)) return const {}; // not Japanese
    final qs = <ReadingQuery>[];
    final seen = <String>{};
    try {
      for (final p in splitParagraphs(req.text)) {
        final r = await RomajiMemo.of(p);
        for (final q in queriesForParagraph(p, r).values) {
          if (cached(q) != null || !seen.add(q.key)) continue;
          qs.add(q);
          if (qs.length >= maxTranslateQueries) break;
        }
        if (qs.length >= maxTranslateQueries) break;
      }
    } catch (_) {
      return const {};
    }
    if (qs.isEmpty) return const {};
    return {
      'reading_queries': [for (final q in qs) _wireQuery(q, withSentence: true)],
      'want_gloss_fa': wantGlossFa,
    };
  }

  /// Takes the readings answered inside a translation response.
  void absorbTranslation(Map<String, dynamic> json) {
    final r = json['readings'];
    if (r is List && r.isNotEmpty) absorbAnswers(r, const []);
  }
}
