// Offline dictionary database (JMdict + KANJIDIC2 + KanjiVG), built by data/build_assets.sh.
//
// The APK carries assets/db/dict.sqlite.gz; on first launch (or when dict.version changes) it is
// streamed to the app-support directory and opened read-only with the bundled SQLite (FTS5).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../core/off_main.dart';
import '../../romaji/kana_hepburn.dart';
import '../../romaji/romaji_engine.dart';
import 'user_store.dart' show normalizePersian, persianJoined, faSqlNorm, faSqlJoined;
import '../../core/mode/app_side.dart';

// ---------------------------------------------------------------------------------------------
// Models

class EntrySummary {
  EntrySummary({
    required this.id,
    required this.kana,
    this.kanji,
    this.romaji,
    required this.gloss,
    required this.common,
    required this.rank,
    this.jlpt,
    this.glossFa,
  });
  final int id;
  final String? kanji;
  final String kana;
  final String? romaji;
  final String gloss; // first sense, English
  /// First sense in Persian: machine translation shipped in dict.sqlite (sense.gloss_fa, tools/dict_fa), or null.
  final String? glossFa;
  final bool common;
  final int rank;
  final int? jlpt;
  String get headword => kanji ?? kana;
}

class DictForm {
  DictForm({required this.text, required this.isKanji, this.info = const [], this.pri = const [], this.restr, this.romaji});
  final String text;
  final bool isKanji;
  final List<String> info;
  final List<String> pri;
  final List<String>? restr; // null = applies to all kanji forms; empty list = reading has no kanji
  final String? romaji;
  bool get common => pri.any(const {'news1', 'ichi1', 'spec1', 'spec2', 'gai1'}.contains);
}

class DictSense {
  DictSense({
    required this.ord,
    required this.glosses,
    this.pos = const [],
    this.misc = const [],
    this.field = const [],
    this.dial = const [],
    this.info,
    this.xref = const [],
    this.ant = const [],
    this.lsource = const [],
    this.glossFa,
  });
  final int ord;
  final List<String> glosses;
  /// This sense in Persian (machine translation of the English glosses, shipped offline) or null.
  final String? glossFa;
  final List<String> pos, misc, field, dial, xref, ant, lsource;
  final String? info;
}

class DictExample {
  DictExample({required this.senseOrd, required this.ja, this.en, this.exText});
  final int senseOrd;
  final String ja;
  final String? en;
  final String? exText;
}

class DictEntry {
  DictEntry({
    required this.id,
    required this.kanjiForms,
    required this.kanaForms,
    required this.senses,
    required this.examples,
    required this.common,
    required this.rank,
    this.jlpt,
  });
  final int id;
  final List<DictForm> kanjiForms;
  final List<DictForm> kanaForms;
  final List<DictSense> senses;
  final List<DictExample> examples;
  final bool common;
  final int rank;
  final int? jlpt;
  String get headword => kanjiForms.isNotEmpty ? kanjiForms.first.text : kanaForms.first.text;
  String get reading => kanaForms.first.text;
  String? get romaji => kanaForms.first.romaji;

  /// True when every sense has the offline Persian line (no AI call needed for the meaning).
  bool get hasOfflineFa => senses.isNotEmpty && senses.every((s) => s.glossFa != null);

  /// Payload for POST /v1/dictionary/explain (the backend refuses without the JMdict data).
  Map<String, dynamic> toExplainJson() => {
    'kanji': [for (final k in kanjiForms) k.text],
    'kana': [for (final k in kanaForms) k.text],
    'senses': [
      for (final s in senses)
        {
          'glosses': s.glosses,
          'pos': s.pos,
          'misc': s.misc,
          'field': s.field,
          'dial': s.dial,
          if (s.info != null) 'info': [s.info],
        },
    ],
    'examples': [
      for (final e in examples.take(6)) {'ja': e.ja, if (e.en != null) 'en': e.en},
    ],
  };
}

class KanjiInfo {
  KanjiInfo({
    required this.literal,
    required this.meanings,
    this.meaningsFa = const [],
    required this.onyomi,
    required this.kunyomi,
    required this.nanori,
    this.strokes,
    this.grade,
    this.freq,
    this.jlpt,
    this.radical,
    this.components = const [],
  });
  final String literal;
  /// English meanings from KANJIDIC2.
  final List<String> meanings;

  /// Persian meanings: AI translation of the KANJIDIC2 English (data/kanji_fa.json); empty when missing.
  final List<String> meaningsFa;
  final List<String> onyomi, kunyomi, nanori;
  final int? strokes, grade, freq, jlpt, radical;

  /// The meaning to show first: Persian when available, otherwise English.
  String? get mainMeaning => meaningsFa.isNotEmpty ? meaningsFa.first : (meanings.isNotEmpty ? meanings.first : null);
  final List<KanjiComponent> components;
}

class KanjiComponent {
  KanjiComponent(this.element, this.position, this.radical);
  final String element;
  final String? position;
  final String? radical;
}

class StrokeSet {
  StrokeSet(this.character, this.paths, this.numberPositions);
  final String character;
  final List<String> paths; // SVG path data in KanjiVG 109x109 space, in stroke order
  final List<(double, double)> numberPositions;
}

enum SearchKind { japanese, romaji, english, persian }

class SearchHit {
  SearchHit(this.entry, this.via);
  final EntrySummary entry;
  final SearchKind via;
}

// ---------------------------------------------------------------------------------------------

enum DictStatus { idle, preparing, ready, missing, failed }

/// One titled group of search results.
typedef DictSearchSection = ({String title, List<EntrySummary> items, String? note});

/// What the dictionary screen shows for one query.
typedef DictSearchResult = ({List<DictSearchSection> sections, List<KanjiInfo> kanji});

/// Every local search of the dictionary screen for [q]. [cachedFaIds] (entries whose cached AI Persian meaning
/// matched) and [readingLemmas] (words whose cached reading gloss matched) come from the user's own stores.
DictSearchResult dictSearch(DictDb db, String q, {List<int> cachedFaIds = const [], List<String> readingLemmas = const []}) {
  final sections = <DictSearchSection>[];
  var kanji = const <KanjiInfo>[];
  if (DictDb.hasPersian(q)) {
    final fa = normalizePersian(q);
    final offline = db.searchPersian(q);
    if (offline.isNotEmpty) sections.add((title: trp('از معنی فارسی واژه‌نامه (ترجمه‌ی ماشینی)', '辞書のペルシア語の意味から（機械翻訳《きかいほんやく》）'), items: offline, note: null));
    final seen = {for (final e in offline) e.id};
    final cached = db.summaries(cachedFaIds).where((e) => seen.add(e.id)).toList();
    if (cached.isNotEmpty) sections.add((title: tr('از معنی‌های فارسی ذخیره‌شده', '保存したペルシア語の意味から'), items: cached, note: null));
    final viaReadings = db.searchCandidates(readingLemmas).where((e) => seen.add(e.id)).toList();
    if (viaReadings.isNotEmpty) sections.add((title: tr('از معنی خوانش‌ها', '読みの意味から'), items: viaReadings, note: null));
    kanji = db.searchKanji(fa, limit: 40);
    final single = db.searchCandidates([for (final k in kanji.take(12)) k.literal]).where((e) => seen.add(e.id)).toList();
    if (single.isNotEmpty) sections.add((title: tr('واژه‌های تک‌کانجی با این معنی', 'この意味の一字の漢字の言葉'), items: single, note: null));
  } else if (DictDb.hasJapanese(q)) {
    sections.add((title: tr('ژاپنی', '日本語'), items: db.searchJapanese(q), note: null));
  } else {
    final ro = db.searchRomaji(q);
    if (ro.isNotEmpty) sections.add((title: tr('از روماجی', 'ローマ字から'), items: ro, note: romajiToHiragana(q)));
    final en = db.searchEnglish(q);
    final seen = {for (final e in ro) e.id};
    final enOnly = en.where((e) => !seen.contains(e.id)).toList();
    if (enOnly.isNotEmpty) sections.add((title: tr('از معنی انگلیسی', '英語の意味から'), items: enOnly, note: null));
  }
  return (sections: sections, kanji: kanji);
}

/// [dictSearch] on a background isolate with its own read-only connection (audit 2026-12-27: LIKE scans over the
/// 70 MB dictionary ran on the UI thread on every keystroke). Inline in tests or for an in-memory database.
Future<DictSearchResult> dictSearchInBackground(DictDb db, String q, {List<int> cachedFaIds = const [], List<String> readingLemmas = const []}) {
  final path = db.path;
  if (!OffMain.enabled || path == null) return Future.sync(() => dictSearch(db, q, cachedFaIds: cachedFaIds, readingLemmas: readingLemmas));
  return OffMain.run(() {
    final d = DictDb.openFile(path);
    try {
      return dictSearch(d, q, cachedFaIds: cachedFaIds, readingLemmas: readingLemmas);
    } finally {
      d.close();
    }
  }, debugName: 'cn-dict-search');
}

class DictDb {
  DictDb._();
  static DictDb instance = DictDb._();

  /// Tests: make every screen use [db].
  @visibleForTesting
  static void debugUse(DictDb db) => instance = db;

  /// Tests: an unopened instance that goes through the real first-run unpack in [open].
  @visibleForTesting
  static DictDb fresh() => DictDb._();

  /// Test hook / alternative source: open a database file directly.
  static DictDb openFile(String path) {
    final d = DictDb._();
    d._db = sqlite3.open(path, mode: OpenMode.readOnly);
    d._path = path;
    d.status.value = DictStatus.ready;
    return d;
  }

  /// File of the open database (a background search opens its own read-only connection to it).
  String? get path => _path;
  String? _path;

  /// Closes the connection (background search connections).
  void close() {
    _db?.dispose();
    _db = null;
  }

  final ValueNotifier<DictStatus> status = ValueNotifier(DictStatus.idle);
  final ValueNotifier<double?> progress = ValueNotifier(null);
  String? error;
  Database? _db;
  Future<bool>? _opening;

  bool get isReady => _db != null;
  Database get db => _db ?? (throw StateError('dictionary not open'));

  /// Opens (extracting on first run). Returns false when the asset is not in this build.
  Future<bool> open() => _db != null
      ? Future.value(true)
      : _opening ??= _open().whenComplete(() {
          if (_db == null) _opening = null; // allow retry
        });

  Future<bool> _open() async {
    if (_db != null) return true;
    status.value = DictStatus.preparing;
    try {
      String version;
      try {
        version = (await rootBundle.loadString('assets/db/dict.version', cache: false)).trim();
      } catch (_) {
        status.value = DictStatus.missing;
        return false;
      }
      final dir = await getApplicationSupportDirectory();
      final file = File('${dir.path}/dict-$version.sqlite');
      // A file left broken by an interrupted first run is thrown away and extracted again.
      if (file.existsSync() && !_looksValid(file.path)) {
        try {
          file.deleteSync();
        } catch (_) {}
      }
      if (!file.existsSync()) {
        progress.value = 0;
        final data = await rootBundle.load('assets/db/dict.sqlite.gz');
        final bytes = TransferableTypedData.fromList([data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes)]);
        final tmpPath = '${file.path}.part';
        await Isolate.run(() => _gunzipTo(bytes, tmpPath));
        await File(tmpPath).rename(file.path);
        progress.value = 1;
        // drop older versions
        for (final f in dir.listSync().whereType<File>()) {
          final n = f.uri.pathSegments.last;
          // compare names, not paths: on Windows listSync() gives '\\' separators while file.path has '/', so
          // comparing paths deleted the file that had just been extracted (SqliteException 14 on first open)
          if (n.startsWith('dict-') && n.endsWith('.sqlite') && n != 'dict-$version.sqlite') {
            try {
              f.deleteSync();
            } catch (_) {}
          }
        }
      }
      _db = sqlite3.open(file.path, mode: OpenMode.readOnly);
      _path = file.path;
      status.value = DictStatus.ready;
      _registerRomajiFallback();
      return true;
    } catch (e) {
      error = e.toString();
      status.value = DictStatus.failed;
      return false;
    }
  }

  static bool _looksValid(String path) {
    try {
      final d = sqlite3.open(path, mode: OpenMode.readOnly);
      try {
        d.select('SELECT value FROM meta LIMIT 1');
        return true;
      } finally {
        d.close();
      }
    } catch (_) {
      return false;
    }
  }

  static Future<void> _gunzipTo(TransferableTypedData data, String path) async {
    final bytes = data.materialize().asUint8List();
    final sink = File(path).openWrite();
    await sink.addStream(Stream<List<int>>.value(bytes).transform(gzip.decoder));
    await sink.close();
  }

  void _registerRomajiFallback() {
    RomajiEngine.instance.fallbackLookup ??= (surface) async => readingsOf(surface);
  }

  // -------------------------------------------------------------------------------------------
  // Lookups

  /// All JMdict readings for an exact written form (used by the romaji engine for unknown words).
  List<String> readingsOf(String surface) {
    if (!isReady) return const [];
    final rows = db.select(
      "SELECT DISTINCT r.text FROM form k JOIN form r ON r.entry_id = k.entry_id AND r.kind = 1 "
      "WHERE k.kind = 0 AND k.text = ? AND (r.restr IS NULL OR instr('|' || r.restr || '|', '|' || ? || '|') > 0) LIMIT 8",
      [surface, surface],
    );
    return [for (final r in rows) r['text'] as String];
  }

  String get _summarySql => '''
SELECT e.id, e.common, e.rank, e.jlpt,
  (SELECT text FROM form WHERE entry_id = e.id AND kind = 0 AND ord = 0) AS k,
  (SELECT text FROM form WHERE entry_id = e.id AND kind = 1 AND ord = 0) AS r,
  (SELECT romaji FROM form WHERE entry_id = e.id AND kind = 1 AND ord = 0) AS ro,
  (SELECT gloss FROM sense WHERE entry_id = e.id AND ord = 0) AS g,
  ${hasFaGlosses ? '(SELECT gloss_fa FROM sense WHERE entry_id = e.id AND ord = 0)' : 'NULL'} AS gfa
FROM entry e''';

  bool? _hasFa, _hasFaSearch;

  /// The database carries the offline Persian glosses (sense.gloss_fa); older builds and test fixtures do not.
  bool get hasFaGlosses =>
      _hasFa ??= isReady && db.select('PRAGMA table_info(sense)').any((r) => r['name'] == 'gloss_fa');

  /// Persian search table over the offline glosses (fa_gloss).
  bool get hasFaSearch =>
      _hasFaSearch ??= isReady && db.select("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'fa_gloss'").isNotEmpty;

  /// How many entries have offline Persian glosses (0 when this build has none).
  int get faGlossCount => hasFaSearch ? db.select('SELECT count(*) AS n FROM fa_gloss').first['n'] as int : 0;

  EntrySummary _summary(Row r) => EntrySummary(
    id: r['id'] as int,
    kanji: r['k'] as String?,
    kana: (r['r'] as String?) ?? '',
    romaji: r['ro'] as String?,
    gloss: (r['g'] as String?) ?? '',
    common: (r['common'] as int) == 1,
    rank: r['rank'] as int,
    jlpt: r['jlpt'] as int?,
    glossFa: r['gfa'] as String?,
  );

  List<EntrySummary> summaries(List<int> ids) {
    if (ids.isEmpty || !isReady) return const [];
    final out = <int, EntrySummary>{};
    for (var i = 0; i < ids.length; i += 400) {
      final chunk = ids.sublist(i, i + 400 > ids.length ? ids.length : i + 400);
      final rows = db.select('$_summarySql WHERE e.id IN (${List.filled(chunk.length, '?').join(',')})', chunk);
      for (final r in rows) {
        final s = _summary(r);
        out[s.id] = s;
      }
    }
    return [for (final id in ids) ?out[id]];
  }

  EntrySummary? summary(int id) {
    final l = summaries([id]);
    return l.isEmpty ? null : l.first;
  }

  DictEntry? entry(int id) {
    if (!isReady) return null;
    final e = db.select('SELECT common, rank, jlpt FROM entry WHERE id = ?', [id]);
    if (e.isEmpty) return null;
    List<String> split(Object? v, [String sep = ',']) =>
        v == null || (v as String).isEmpty ? const [] : v.split(sep).where((x) => x.isNotEmpty).toList();
    final forms = db.select('SELECT kind, ord, text, info, pri, restr, romaji FROM form WHERE entry_id = ? ORDER BY kind, ord', [id]);
    final kanji = <DictForm>[], kana = <DictForm>[];
    for (final f in forms) {
      final restr = f['restr'] as String?;
      final form = DictForm(
        text: f['text'] as String,
        isKanji: f['kind'] == 0,
        info: split(f['info']),
        pri: split(f['pri']),
        restr: restr == null ? null : (restr == '-' ? const [] : restr.split('|')),
        romaji: f['romaji'] as String?,
      );
      (form.isKanji ? kanji : kana).add(form);
    }
    final senses = [
      for (final s in db.select('SELECT * FROM sense WHERE entry_id = ? ORDER BY ord', [id]))
        DictSense(
          ord: s['ord'] as int,
          glosses: split(s['gloss'], '; '),
          pos: split(s['pos']),
          misc: split(s['misc']),
          field: split(s['field']),
          dial: split(s['dial']),
          info: s['info'] as String?,
          xref: split(s['xref'], '|'),
          ant: split(s['ant'], '|'),
          lsource: split(s['lsource'], '|'),
          glossFa: hasFaGlosses ? s['gloss_fa'] as String? : null,
        ),
    ];
    final examples = [
      for (final x in db.select('SELECT sense_ord, ex_text, ja, en FROM example WHERE entry_id = ? ORDER BY sense_ord', [id]))
        DictExample(senseOrd: x['sense_ord'] as int, ja: x['ja'] as String, en: x['en'] as String?, exText: x['ex_text'] as String?),
    ];
    return DictEntry(
      id: id,
      kanjiForms: kanji,
      kanaForms: kana,
      senses: senses,
      examples: examples,
      common: e.first['common'] == 1,
      rank: e.first['rank'] as int,
      jlpt: e.first['jlpt'] as int?,
    );
  }

  Map<String, String>? _tags;

  /// JMdict tag code -> English description (e.g. "vulg" -> "vulgar expression or word").
  Map<String, String> get tagDescriptions =>
      _tags ??= {for (final r in db.select('SELECT code, description FROM tag')) r['code'] as String: r['description'] as String};

  /// Resolves a JMdict cross reference like "同上", "セーフ・3" or "あお・1" to an entry id.
  int? resolveXref(String xref) {
    final parts = xref.split('・');
    final words = parts.where((p) => int.tryParse(p) == null).toList();
    if (words.isEmpty) return null;
    final ids = _exactIds(words);
    return ids.isEmpty ? null : ids.first;
  }

  List<int> _exactIds(List<String> texts) {
    if (texts.isEmpty) return const [];
    final rows = db.select(
      'SELECT f.entry_id, count(*) AS n FROM form f JOIN entry e ON e.id = f.entry_id '
      'WHERE f.text IN (${List.filled(texts.length, '?').join(',')}) '
      'GROUP BY f.entry_id ORDER BY n DESC, e.common DESC, e.rank ASC LIMIT 30',
      texts,
    );
    return [for (final r in rows) r['entry_id'] as int];
  }

  // -------------------------------------------------------------------------------------------
  // Search

  static bool hasJapanese(String s) => s.runes.any((r) => isKanaChar(r) || isKanji(r));
  static bool hasPersian(String s) => RegExp(r'[\u0600-\u06FF]').hasMatch(s);

  /// Japanese (kanji / hiragana / katakana): exact, then prefix, then substring.
  List<EntrySummary> searchJapanese(String q, {int limit = 80}) {
    q = q.trim();
    if (q.isEmpty || !isReady) return const [];
    final variants = {q, toHiragana(q), toKatakana(q)}.toList();
    final ordered = <int>[];
    final seen = <int>{};
    void addAll(Iterable<int> ids) {
      for (final id in ids) {
        if (seen.add(id)) ordered.add(id);
      }
    }

    addAll(_exactIds(variants));
    final prefix = <int>[];
    for (final v in variants) {
      final rows = db.select(
        'SELECT DISTINCT f.entry_id FROM form f JOIN entry e ON e.id = f.entry_id '
        'WHERE f.text > ? AND f.text < ? ORDER BY e.common DESC, e.rank ASC, length(f.text) ASC LIMIT ?',
        [v, '$v\u{10FFFF}', limit],
      );
      prefix.addAll(rows.map((r) => r['entry_id'] as int));
    }
    addAll(_sortByRank(prefix));
    if (ordered.length < 25) {
      final like = q.replaceAll('%', '').replaceAll('_', '');
      final rows = db.select("SELECT DISTINCT entry_id FROM form WHERE text LIKE ? LIMIT 200", ['%$like%']);
      addAll(_sortByRank([for (final r in rows) r['entry_id'] as int]));
    }
    return summaries(ordered.take(limit).toList());
  }

  List<int> _sortByRank(List<int> ids) {
    if (ids.length < 2) return ids;
    final rows = db.select('SELECT id, common, rank FROM entry WHERE id IN (${List.filled(ids.length, '?').join(',')})', ids);
    final key = {for (final r in rows) r['id'] as int: ((r['common'] as int) == 1 ? 0 : 1000) + (r['rank'] as int)};
    final out = ids.toSet().toList();
    out.sort((a, b) => (key[a] ?? 9999).compareTo(key[b] ?? 9999));
    return out;
  }

  /// Romaji (Hepburn or wāpuro): kana conversion + the romaji FTS index.
  List<EntrySummary> searchRomaji(String q, {int limit = 60}) {
    if (!isReady) return const [];
    final out = <EntrySummary>[];
    final seen = <int>{};
    final hira = romajiToHiragana(q);
    if (hira != null) {
      for (final s in searchJapanese(hira, limit: limit)) {
        if (seen.add(s.id)) out.add(s);
      }
    }
    final key = foldRomaji(q);
    if (key.length >= 2) {
      final rows = db.select('SELECT rowid FROM romaji_fts WHERE romaji_fts MATCH ? LIMIT 300', ['"$key"*']);
      final ids = _sortByRank([for (final r in rows) r['rowid'] as int]).where(seen.add).take(limit).toList();
      out.addAll(summaries(ids));
    }
    return out.take(limit).toList();
  }

  /// English gloss search (FTS5), exact gloss matches first.
  List<EntrySummary> searchEnglish(String q, {int limit = 60}) {
    if (!isReady) return const [];
    final words = q.toLowerCase().split(RegExp(r'[^a-z0-9]+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return const [];
    final match = [for (var i = 0; i < words.length; i++) i == words.length - 1 ? '"${words[i]}"*' : '"${words[i]}"'].join(' ');
    final rows = db.select('SELECT rowid FROM gloss_fts WHERE gloss_fts MATCH ? LIMIT 600', [match]);
    final ids = [for (final r in rows) r['rowid'] as int];
    if (ids.isEmpty) return const [];
    final sums = summaries(ids);
    final needle = q.toLowerCase().trim();
    int score(EntrySummary s) {
      final glosses = s.gloss.toLowerCase().split('; ').map((g) => g.replaceFirst(RegExp(r'^to '), '')).toList();
      final exact = glosses.contains(needle) || glosses.contains(needle.replaceFirst(RegExp(r'^to '), ''));
      final first = glosses.isNotEmpty && glosses.first.contains(needle);
      return (exact ? 0 : (first ? 2000 : 4000)) + (s.common ? 0 : 1000) + s.rank;
    }

    sums.sort((a, b) => score(a).compareTo(score(b)));
    return sums.take(limit).toList();
  }

  /// Persian search over the offline Persian glosses (fa_gloss): ZWNJ/space/none, Arabic ي/ك/ى, harakat and
  /// tatweel all match, as in [normalizePersian]. A sense whose Persian line (or one of its «،»-separated
  /// equivalents) is exactly the query comes first, then one that starts with it, then the rest; within each,
  /// common and frequent words first.
  List<EntrySummary> searchPersian(String q, {int limit = 80}) {
    if (!isReady || !hasFaSearch) return const [];
    final fa = normalizePersian(q).trim();
    if (fa.isEmpty) return const [];
    final joined = persianJoined(fa);
    final rows = db.select(
      "SELECT entry_id, norm FROM fa_gloss WHERE norm LIKE ? OR replace(norm, ' ', '') LIKE ? LIMIT 1500",
      ['%$fa%', '%$joined%'],
    );
    if (rows.isEmpty) return const [];
    final best = <int, int>{};
    for (final r in rows) {
      // equivalents of every sense; "گربه (به‌ویژه گربهٔ خانگی)" also counts as an exact «گربه»
      final items = (r['norm'] as String)
          .replaceAll(RegExp(r'\s*[(（][^)）]*[)）]'), '')
          .split(RegExp(r'\s*[،؛,;]\s*'))
          .map((x) => x.trim())
          .toList();
      // The spaced form may match anywhere; the joined form («بینظمی» for «بی نظمی») only from the start of an
      // equivalent, so «گربه» does not match «دیگر به …» across a word boundary.
      int? sc = (r['norm'] as String).contains(fa) ? 2 : null;
      for (final it in items) {
        final itJ = it.replaceAll(' ', '');
        if (it == fa || itJ == joined) {
          sc = 0;
          break;
        }
        if (it.startsWith(fa) || itJ.startsWith(joined)) sc = 1;
      }
      if (sc != null) best[r['entry_id'] as int] = sc;
    }
    final sums = summaries(best.keys.toList());
    int score(EntrySummary s) => best[s.id]! * 10000 + (s.common ? 0 : 1000) + s.rank * 10 + (s.jlpt == null ? 5 : 5 - s.jlpt!);
    sums.sort((a, b) => score(a).compareTo(score(b)));
    return sums.take(limit).toList();
  }

  /// Japanese candidates (from a Persian query translated by the backend) -> local entries.
  List<EntrySummary> searchCandidates(List<String> words, {int limit = 40}) {
    if (!isReady) return const [];
    final out = <EntrySummary>[];
    final seen = <int>{};
    for (final w in words) {
      for (final s in summaries(_exactIds([w]))) {
        if (seen.add(s.id)) out.add(s);
      }
    }
    return out.take(limit).toList();
  }

  // -------------------------------------------------------------------------------------------
  // Kanji & strokes

  KanjiInfo _kanji(Row r) {
    List<String> sp(Object? v, String sep) => v == null || (v as String).isEmpty ? const [] : v.split(sep);
    final comps = <KanjiComponent>[];
    final c = r['components'] as String?;
    if (c != null) {
      for (final m in (jsonDecode(c) as List).cast<Map<String, dynamic>>()) {
        comps.add(KanjiComponent(m['e'] as String, m['p'] as String?, m['r'] as String?));
      }
    }
    return KanjiInfo(
      literal: r['literal'] as String,
      meanings: sp(r['meanings'], '; '),
      meaningsFa: sp(r['meanings_fa'], '؛ '), // NULL on databases built before the column existed
      onyomi: sp(r['onyomi'], '、'),
      kunyomi: sp(r['kunyomi'], '、'),
      nanori: sp(r['nanori'], '、'),
      strokes: r['strokes'] as int?,
      grade: r['grade'] as int?,
      freq: r['freq'] as int?,
      jlpt: r['jlpt'] as int?,
      radical: r['radical'] as int?,
      components: comps,
    );
  }

  KanjiInfo? kanji(String ch) {
    if (!isReady) return null;
    final rows = db.select('SELECT * FROM kanji WHERE literal = ?', [ch]);
    return rows.isEmpty ? null : _kanji(rows.first);
  }

  /// Kanji for a JLPT level (5..1), most frequent first. level 0 = everything else with stroke data.
  List<KanjiInfo> kanjiByJlpt(int level, {int limit = 4000}) {
    if (!isReady) return const [];
    final rows = level == 0
        ? db.select(
            'SELECT k.* FROM kanji k JOIN stroke s ON s.ch = k.literal WHERE k.jlpt IS NULL AND k.freq IS NOT NULL '
            'ORDER BY k.freq LIMIT ?',
            [limit],
          )
        : db.select('SELECT * FROM kanji WHERE jlpt = ? ORDER BY freq IS NULL, freq, strokes LIMIT ?', [level, limit]);
    return [for (final r in rows) _kanji(r)];
  }

  /// Kanji search by character, reading (kana/romaji), English meaning or Persian meaning.
  List<KanjiInfo> searchKanji(String q, {int limit = 120}) {
    q = q.trim();
    if (q.isEmpty || !isReady) return const [];
    final chars = q.runes.where(isKanji).map(String.fromCharCode).toList();
    if (chars.isNotEmpty) {
      final rows = db.select('SELECT * FROM kanji WHERE literal IN (${List.filled(chars.length, '?').join(',')})', chars);
      final m = {for (final r in rows) r['literal'] as String: _kanji(r)};
      return [for (final c in chars) ?m[c]];
    }
    final rows = <Row>[];
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(q)) {
      // ZWNJ/space/none, Arabic ي/ك/ى, harakat and tatweel all match (the stored meanings are normalised the same way
      // in SQL, so «مُعَلِّم» in the data is found by «معلم» and «بی‌نظمی» by «بی نظمی» or «بینظمی»).
      final fa = normalizePersian(q).trim();
      final m = faSqlNorm('meanings_fa');
      try {
        rows.addAll(
          db.select(
            "SELECT * FROM kanji WHERE ('؛ ' || $m || '؛') LIKE ? ORDER BY jlpt IS NULL, freq IS NULL, freq LIMIT ?",
            ['%؛ $fa%', limit],
          ),
        );
        rows.addAll(
          db.select(
            'SELECT * FROM kanji WHERE $m LIKE ? OR ${faSqlJoined('meanings_fa')} LIKE ? '
            'ORDER BY jlpt IS NULL, freq IS NULL, freq LIMIT ?',
            ['%$fa%', '%${persianJoined(fa)}%', limit],
          ),
        );
      } on SqliteException {
        // older database without meanings_fa
      }
      final seen = <String>{};
      return [
        for (final r in rows)
          if (seen.add(r['literal'] as String)) _kanji(r),
      ];
    }
    String? kana = hasJapanese(q) ? q : romajiToHiragana(q);
    if (kana != null) {
      final kata = toKatakana(kana), hira = toHiragana(kana);
      rows.addAll(
        db.select(
          "SELECT * FROM kanji WHERE ('、' || onyomi || '、') LIKE ? OR ('、' || replace(kunyomi, '.', '') || '、') LIKE ? "
          "OR ('、' || kunyomi || '、') LIKE ? ORDER BY freq IS NULL, freq LIMIT ?",
          ['%、$kata、%', '%、$hira、%', '%、$hira.%', limit],
        ),
      );
    }
    if (!hasJapanese(q)) {
      rows.addAll(
        db.select("SELECT * FROM kanji WHERE ('; ' || lower(meanings) || ';') LIKE ? ORDER BY freq IS NULL, freq LIMIT ?", [
          '%; ${q.toLowerCase()}%',
          limit,
        ]),
      );
    }
    final seen = <String>{};
    return [
      for (final r in rows)
        if (seen.add(r['literal'] as String)) _kanji(r),
    ];
  }

  /// Common words containing the kanji (precomputed, best ranked first).
  bool? _hasMecariPitch;

  /// Google Mecari pitch accent of a word (table mecari_pitch, written by tools/mecari/dict_pitch.py in the data
  /// build): (kana, nucleus) — only when Mecari's reading was the word's JMdict reading. Null = nothing to show.
  (String, int)? mecariPitch(int entryId) {
    if (!isReady) return null;
    _hasMecariPitch ??= db.select("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'mecari_pitch'").isNotEmpty;
    if (_hasMecariPitch != true) return null;
    final r = db.select('SELECT kana, nucleus FROM mecari_pitch WHERE entry_id = ?', [entryId]);
    if (r.isEmpty) return null;
    return (r.first['kana'] as String, r.first['nucleus'] as int);
  }

  List<EntrySummary> wordsForKanji(String ch, {int limit = 16}) {
    if (!isReady) return const [];
    final ids = [
      for (final r in db.select('SELECT entry_id FROM kanji_word WHERE kanji = ? ORDER BY ord LIMIT ?', [ch, limit])) r['entry_id'] as int,
    ];
    return summaries(ids);
  }

  /// Compound words that contain [headword] (for the entry page).
  List<EntrySummary> compoundsOf(String headword, {int limit = 12}) {
    if (!isReady || headword.isEmpty) return const [];
    final rows = db.select(
      "SELECT DISTINCT f.entry_id FROM form f JOIN entry e ON e.id = f.entry_id "
      "WHERE f.kind = 0 AND e.common = 1 AND f.text LIKE ? AND f.text <> ? ORDER BY e.rank, length(f.text) LIMIT ?",
      ['%$headword%', headword, limit],
    );
    return summaries([for (final r in rows) r['entry_id'] as int]);
  }

  StrokeSet? strokes(String ch) {
    if (!isReady) return null;
    final rows = db.select('SELECT data FROM stroke WHERE ch = ?', [ch]);
    if (rows.isEmpty) return null;
    final raw = rows.first['data'] as Uint8List;
    final j = jsonDecode(utf8.decode(zlib.decode(raw))) as Map<String, dynamic>;
    final d = (j['d'] as List).cast<String>();
    final n = <(double, double)>[for (final p in (j['n'] as List).cast<List>()) ((p[0] as num).toDouble(), (p[1] as num).toDouble())];
    return StrokeSet(ch, d, n);
  }

  Set<String>? _strokeChars;
  bool hasStrokes(String ch) {
    if (!isReady) return false;
    _strokeChars ??= {for (final r in db.select('SELECT ch FROM stroke')) r['ch'] as String};
    return _strokeChars!.contains(ch);
  }

  String? meta(String key) {
    if (!isReady) return null;
    final r = db.select('SELECT value FROM meta WHERE key = ?', [key]);
    return r.isEmpty ? null : r.first['value'] as String?;
  }
}
