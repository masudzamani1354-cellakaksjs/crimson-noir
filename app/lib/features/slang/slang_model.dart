// «اصطلاحات» — slang packs for both directions (built by tools/slang/build_slang.py, bundled in
// assets/content/slang_{ja,fa}.json and updatable from the server: GET /v1/packs/slang-ja | slang-fa).
//
//  • slang-ja: Japanese slang for Persian speakers (若者言葉, school, ネットスラング, contractions, dialects,
//    insults, adult). Every entry is a JMdict entry/sense; its reading is JMdict's (checked against JmdictFurigana);
//    its romaji comes from the dictionary's Hepburn converter; sources and example source are recorded.
//  • slang-fa: Persian slang for Japanese learners (reverse-mode prep): en.wiktionary Persian slang/vulgar/
//    colloquial headwords with exact Finglish, a Japanese explanation and an example.
//
// Everything here is pure Dart (no Flutter), so parsing and search-key building run on a background isolate.
import 'dart:convert';

/// One category of a pack.
class SlangCategory {
  const SlangCategory(this.id, this.fa, this.ja);
  final String id, fa, ja;
}

class SlangSource {
  const SlangSource(this.name, this.url, {this.ref, this.license});
  final String name;
  final String? url, ref, license;
}

/// One slang entry (either direction). For slang-ja: [word] is Japanese, [meaning] Persian; for slang-fa: [word]
/// is Persian, [meaning] Japanese.
class SlangEntry {
  const SlangEntry({
    required this.id,
    required this.lang,
    required this.cat,
    required this.word,
    required this.meaning,
    required this.register,
    required this.exSrc,
    required this.exWord,
    required this.exGloss,
    required this.voice,
    required this.sources,
    this.reading = '',
    this.romaji = '',
    this.finglish = '',
    this.finglishBasis = '',
    this.alts = const [],
    this.era = 'current',
    this.eraBasis = '',
    this.dialect = const [],
    this.glossEn = const [],
    this.readingCheck = '',
    this.keys = const [],
    this.meaningRuby = '',
    this.exJaRuby = '',
    this.section = 'slang',
    this.literal = '',
    this.literalRuby = '',
    this.equiv,
    this.meaningSrc = 'editor',
    this.faMeaning = '',
    this.faMeaningSrc,
    this.age = 0,
    this.added = '',
  });

  /// Lowest age group that may see the entry (0, 14 or 18; matches AgeGroup.maxAge): explicit sexual slang 18,
  /// slang and rude / insulting idioms 14, other idioms and proverbs 0. Packs without the field: adult entries 18,
  /// everything else 0.
  final int age;

  /// The date the entry was added (YYYY-MM-DD), empty for entries older than the field.
  final String added;

  /// Persian meaning quoted from a source (schema 3, Persian packs): Dehkhoda «امثال و حکم», fa.wikiquote or
  /// fa.wiktionary — the source's own words, with [faMeaningSrc] as its citation. Empty = the source has none.
  final String faMeaning;
  final SlangSource? faMeaningSrc;

  /// True when the entry has a meaning taken from a source (Japanese or Persian); false = only the AI explanation.
  bool get hasSourcedMeaning => meaning.trim().isNotEmpty || faMeaning.trim().isNotEmpty;

  /// Where the meaning comes from: 'editor' (written for the app), 'jmdict-gloss' (written in plain Persian from the
  /// JMdict English gloss of this sense), 'source-def' (written in plain Japanese from the Wiktionary / wikiquote
  /// definition in [sources]) or 'none' (schema 3: no Japanese meaning; the app offers a labelled AI explanation).
  /// Never machine translation.
  final String meaningSrc;

  /// Schema-2 rows may come without an example.
  bool get hasExample => exWord.trim().isNotEmpty;

  /// 'slang' («اصطلاحات»), 'kinaye' («کنایه»: idioms / indirect expressions) or 'proverb' («ضرب‌المثل»).
  final String section;

  /// Word-for-word meaning (kinaye / proverb): Persian for a Japanese headword, Japanese for a Persian one.
  final String literal, literalRuby;

  /// The closest expression in the learner's own language (kinaye / proverb), or null when the pack gives none.
  final SlangEquiv? equiv;

  final String id;

  /// 'ja' (Japanese headword) or 'fa' (Persian headword).
  final String lang;
  final String cat;
  final String word;

  /// Japanese reading in kana (slang-ja only).
  final String reading;

  /// Hepburn romaji (slang-ja only).
  final String romaji;

  /// Finglish (slang-fa only), e.g. سلام = salam.
  final String finglish;
  final String finglishBasis;

  /// Persian meaning (slang-ja) or Japanese explanation (slang-fa).
  final String meaning;
  final List<String> register;

  /// Example in the headword's language and its translation.
  final String exWord, exGloss;

  /// `tatoeba:<id>` or 'editor' (written for Crimson Noir).
  final String exSrc;

  /// 'cheerful' | 'neutral' | 'adult_neutral' (voice rule; see slang_screen.dart).
  final String voice;
  final List<SlangSource> sources;
  final List<String> alts;
  final String era, eraBasis;
  final List<String> dialect;
  final List<String> glossEn;
  final String readingCheck;

  /// Search keys (normalized), built once when the pack is parsed.
  final List<String> keys;

  /// Japanese text with furigana markup «base《reading》» on the harder kanji (verified readings; empty = none):
  /// the Japanese explanation (slang-fa) and the Japanese example sentence (both packs).
  final String meaningRuby, exJaRuby;

  bool get isAdult => cat == 'sexual' || cat == 'adult' || register.contains('sexual');

  /// Shown with the «جدید / 新» badge: added in the pack's newest batch.
  bool isNewIn(SlangPack p) => added.isNotEmpty && p.newSince.isNotEmpty && added.compareTo(p.newSince) >= 0;
  bool get isDated => era != 'current';

  /// The text a Japanese voice should say for the headword: its verified kana reading (never a guess from kanji).
  String get spokenWord => lang == 'ja' ? (reading.isNotEmpty ? reading : word) : word;
}

/// The equivalent of an idiom / proverb in the other language. [none] = the pack states that no real equivalent
/// exists. For a Japanese equivalent [reading] is the JMdict reading (never guessed).
class SlangEquiv {
  const SlangEquiv({this.none = false, this.text = '', this.reading = '', this.src = '', this.glossEn = const [], this.via = ''});
  final bool none;
  final String text, reading, src;

  /// For src 'enwikt-tr': the English Wiktionary page whose translation table lists both sayings.
  final String via;
  final List<String> glossEn;

  static SlangEquiv? fromJson(Object? j) {
    if (j is! Map) return null;
    if (j['none'] == true) return const SlangEquiv(none: true);
    final t = j['text'];
    if (t is! String || t.trim().isEmpty) return null;
    return SlangEquiv(
      text: t,
      reading: j['reading'] as String? ?? '',
      src: j['src'] as String? ?? '',
      glossEn: [for (final g in (j['gloss_en'] as List? ?? const [])) if (g is String) g],
      via: j['via'] as String? ?? '',
    );
  }
}

/// The search keys of a pack as plain lists (built once while the pack is parsed off the UI thread). Cheap to send to
/// an isolate: only strings.
class SlangIndex {
  SlangIndex(List<SlangEntry> entries)
      : keys = [for (final e in entries) e.keys],
        cats = [for (final e in entries) e.cat],
        ids = [for (final e in entries) e.id];
  final List<List<String>> keys;
  final List<String> cats, ids;
}

class SlangPack {
  SlangPack({
    required this.name,
    required this.version,
    required this.lang,
    required this.titleFa,
    required this.titleJa,
    required this.notice,
    required this.categories,
    required this.entries,
    this.generated = '',
    this.noticeIsJa = false,
    this.section = 'slang',
    this.newSince = '',
  });
  final bool noticeIsJa;

  /// Entries whose [SlangEntry.added] is on or after this date carry the «جدید / 新» badge.
  final String newSince;

  /// The entries a user of this age group may see ([maxAge] = AgeGroup.maxAge: 0, 14 or 18).
  List<SlangEntry> visibleFor(int maxAge) => [for (final e in entries) if (e.age <= maxAge) e];

  /// 'slang' | 'kinaye' | 'proverb' (see [SlangEntry.section]).
  final String section;
  final String name;
  final int version;
  final String lang;
  final String titleFa, titleJa, notice, generated;
  final List<SlangCategory> categories;
  final List<SlangEntry> entries;

  /// Flat search index (built lazily; [SlangPack.parse] builds it in the parsing isolate).
  late final SlangIndex index = SlangIndex(entries);

  SlangCategory? category(String id) {
    for (final c in categories) {
      if (c.id == id) return c;
    }
    return null;
  }

  int count(String cat) => entries.where((e) => e.cat == cat).length;

  /// Entries with a meaning from a source (Japanese or Persian) and entries that only have the AI explanation.
  late final int sourcedCount = entries.where((e) => e.hasSourcedMeaning).length;
  int get aiOnlyCount => entries.length - sourcedCount;

  /// Parses and validates a pack document; throws [FormatException] with the first problem (a server pack that
  /// fails here is never installed).
  static SlangPack parse(String raw) {
    final j = jsonDecode(raw);
    if (j is! Map) throw const FormatException('pack is not an object');
    final problems = validatePack(j.cast<String, dynamic>());
    if (problems.isNotEmpty) throw FormatException('invalid slang pack: ${problems.first} (${problems.length} problems)');
    final p = fromJson(j.cast<String, dynamic>());
    // build the search index here (off the UI thread when parsed through OffMain)
    // ignore: unnecessary_statements
    p.index;
    return p;
  }

  static SlangPack fromJson(Map<String, dynamic> j) {
    final lang = j['lang'] as String;
    List<String> strs(Object? x) => [for (final s in (x as List? ?? const [])) if (s is String) s];
    final entries = <SlangEntry>[];
    for (final raw in j['entries'] as List) {
      final e = (raw as Map).cast<String, dynamic>();
      // schema 2: the example is optional (rows written from a source definition carry none unless JMdict links a
      // Tatoeba sentence, which may come without a translation)
      final ex = (e['ex'] as Map?)?.cast<String, dynamic>() ?? const <String, dynamic>{};
      final srcs = [
        for (final s in e['sources'] as List)
          SlangSource((s as Map)['name'] as String, s['url'] as String?, ref: s['ref'] as String?, license: s['license'] as String?),
      ];
      final isJa = lang == 'ja';
      final word = e['word'] as String;
      final meaning = (isJa ? e['fa'] : e['ja']) as String? ?? '';
      final faMeaning = e['fa_meaning'] as String? ?? '';
      final fms = e['fa_meaning_src'];
      final reading = e['reading'] as String? ?? '';
      final romaji = e['romaji'] as String? ?? '';
      final finglish = e['finglish'] as String? ?? '';
      final alts = strs(e['alts']);
      final literal = e['literal'] as String? ?? '';
      final equiv = SlangEquiv.fromJson(e['equiv']);
      entries.add(SlangEntry(
        section: j['section'] as String? ?? 'slang',
        literal: literal,
        literalRuby: e['literal_ruby'] as String? ?? '',
        equiv: equiv,
        id: e['id'] as String,
        lang: lang,
        cat: e['cat'] as String,
        word: word,
        reading: reading,
        romaji: romaji,
        finglish: finglish,
        finglishBasis: e['finglish_basis'] as String? ?? '',
        meaning: meaning,
        register: strs(e['register']),
        exWord: (isJa ? ex['ja'] : ex['fa']) as String? ?? '',
        exGloss: (isJa ? ex['fa'] : ex['ja']) as String? ?? '',
        exSrc: ex['src'] as String? ?? '',
        meaningSrc: e['meaning_src'] as String? ?? 'editor',
        faMeaning: faMeaning,
        faMeaningSrc: fms is Map ? SlangSource(fms['name'] as String? ?? '', fms['url'] as String?, ref: fms['ref'] as String?, license: fms['license'] as String?) : null,
        voice: e['voice'] as String? ?? 'neutral',
        age: (e['age'] as num?)?.toInt() ?? ((e['cat'] == 'sexual' || e['cat'] == 'adult' || strs(e['register']).contains('sexual')) ? 18 : 0),
        added: e['added'] as String? ?? '',
        sources: srcs,
        alts: alts,
        era: e['era'] as String? ?? 'current',
        eraBasis: e['era_basis'] as String? ?? '',
        dialect: strs(e['dialect']),
        glossEn: strs(e['gloss_en']),
        readingCheck: e['reading_check'] as String? ?? '',
        meaningRuby: isJa ? '' : e['ja_ruby'] as String? ?? '',
        exJaRuby: ex['ja_ruby'] as String? ?? '',
        keys: SlangSearch.keysFor(
          word: word,
          reading: reading,
          romaji: romaji,
          finglish: finglish,
          // the literal meaning and the equivalent are found like the meaning (rank 3), never as the headword
          meaning: [meaning, faMeaning, literal, if (equiv != null) ...[equiv.text, equiv.reading]].where((x) => x.isNotEmpty).join(' '),
          alts: alts,
          glossEn: strs(e['gloss_en']),
        ),
      ));
    }
    return SlangPack(
      name: j['pack'] as String,
      version: (j['version'] as num).toInt(),
      lang: lang,
      titleFa: j['title_fa'] as String? ?? '',
      titleJa: j['title_ja'] as String? ?? '',
      notice: (j['notice_fa'] ?? j['notice_ja'] ?? '') as String,
      noticeIsJa: j['notice_fa'] == null,
      section: j['section'] as String? ?? 'slang',
      newSince: j['new_since'] as String? ?? '',
      generated: j['generated'] as String? ?? '',
      categories: [
        for (final c in j['categories'] as List) SlangCategory((c as Map)['id'] as String, c['fa'] as String, c['ja'] as String),
      ],
      entries: entries,
    );
  }
}

/// Every problem with a pack document (empty = valid): missing reading / romaji / Finglish / source / meaning /
/// example, unknown category, duplicate id, and the age rule (a youth or school entry never uses an adult voice or
/// a sexual register; an adult entry always uses the neutral adult voice).
List<String> validatePack(Map<String, dynamic> j) {
  final out = <String>[];
  final lang = j['lang'];
  if (lang != 'ja' && lang != 'fa') out.add('lang must be ja or fa');
  if (j['pack'] is! String || (j['pack'] as String).isEmpty) out.add('pack name missing');
  if (j['version'] is! num || (j['version'] as num) < 1) out.add('version missing');
  final section = j['section'] ?? 'slang';
  if (!const {'slang', 'kinaye', 'proverb'}.contains(section)) out.add('unknown section $section');
  final cats = <String>{
    for (final c in (j['categories'] as List? ?? const [])) if (c is Map && c['id'] is String && c['fa'] is String && c['ja'] is String) c['id'] as String,
  };
  if (cats.isEmpty) out.add('no categories');
  final entries = j['entries'];
  if (entries is! List || entries.isEmpty) {
    out.add('no entries');
    return out;
  }
  final ids = <String>{};
  bool str(Object? x) => x is String && x.trim().isNotEmpty;
  for (final raw in entries) {
    if (raw is! Map) {
      out.add('entry is not an object');
      continue;
    }
    final e = raw.cast<String, dynamic>();
    final id = e['id'];
    final w = '${e['word']}';
    if (!str(id)) out.add('$w: id missing');
    if (id is String && !ids.add(id)) out.add('$w: duplicate id $id');
    if (!str(e['word'])) out.add('$id: word missing');
    if (!cats.contains(e['cat'])) out.add('$w: unknown category ${e['cat']}');
    if (lang == 'ja') {
      if (!str(e['reading'])) out.add('$w: reading missing');
      if (!str(e['romaji']) || !RegExp(r"^[a-zāīūēō' \-]+$").hasMatch(e['romaji'] as String)) out.add('$w: romaji missing or not Hepburn');
      if (!str(e['fa'])) out.add('$w: Persian meaning missing');
    } else if (lang == 'fa') {
      // Finglish is optional for rows whose source gives no transliteration (schema 2); when present it is plain Latin
      if (e['finglish'] != null && (e['finglish'] as String).isNotEmpty && !RegExp(r"^[a-z' \-]+$").hasMatch(e['finglish'] as String)) out.add('$w: Finglish not plain Latin');
      if (!str(e['finglish']) && (e['meaning_src'] ?? 'editor') == 'editor') out.add('$w: Finglish missing');
      // schema 3: a row may have no Japanese meaning (meaning_src "none") — then it carries no Japanese text at all
      if (e['meaning_src'] == 'none') {
        if (str(e['ja']) || str(e['literal']) || e['ex'] != null) out.add('$w: a row without a Japanese meaning carries Japanese text');
      } else if (!str(e['ja'])) {
        out.add('$w: Japanese explanation missing');
      }
      if (e['fa_meaning'] != null) {
        final fs = e['fa_meaning_src'];
        if (!str(e['fa_meaning'])) out.add('$w: empty Persian meaning');
        if (fs is! Map || !str(fs['name']) || !str(fs['ref'])) out.add('$w: Persian meaning without its source');
      }
    }
    final ex = e['ex'];
    final edited = (e['meaning_src'] ?? 'editor') == 'editor';
    if (ex == null) {
      if (edited) out.add('$w: example (ja + fa + source) missing');
    } else if (ex is! Map || !str(ex['src']) || !str(lang == 'ja' ? ex['ja'] : ex['fa'])) {
      out.add('$w: example without its text or source');
    } else if (ex['src'] != 'tatoeba' && !(ex['src'] as String).startsWith('tatoeba:') && (!str(ex['ja']) || !str(ex['fa']))) {
      out.add('$w: an editor example needs both languages');
    }
    if (ex is Map && ex['ja_ruby'] is String && stripRuby(ex['ja_ruby'] as String) != ex['ja']) out.add('$w: example furigana does not match the text');
    if (e['ja_ruby'] is String && stripRuby(e['ja_ruby'] as String) != e['ja']) out.add('$w: explanation furigana does not match the text');
    if (section != 'slang') {
      if (!str(e['literal']) && (e['meaning_src'] ?? 'editor') == 'editor') out.add('$w: literal meaning missing');
      if (e['literal_ruby'] is String && stripRuby(e['literal_ruby'] as String) != e['literal']) out.add('$w: literal furigana does not match the text');
      final eq = e['equiv'];
      if (eq != null) {
        if (eq is! Map) {
          out.add('$w: equivalent is not an object');
        } else if (eq['none'] != true) {
          if (!str(eq['text'])) out.add('$w: equivalent text missing');
          // a Japanese equivalent carries its verified JMdict reading
          if (lang == 'fa' && !str(eq['reading'])) out.add('$w: Japanese equivalent without a reading');
        }
      }
    }
    final srcs = e['sources'];
    if (srcs is! List || srcs.isEmpty || srcs.any((s) => s is! Map || !str(s['name']))) out.add('$w: source missing');
    if (!const {'editor', 'jmdict-gloss', 'source-def', 'none'}.contains(e['meaning_src'] ?? 'editor')) out.add('$w: unknown meaning source');
    if (e['meaning_src'] == 'none' && lang != 'fa') out.add('$w: only Persian packs may have rows without a meaning');
    final reg = e['register'];
    if (reg is! List || reg.isEmpty) out.add('$w: register missing');
    final regs = reg is List ? reg.whereType<String>().toSet() : <String>{};
    final cat = e['cat'];
    final voice = e['voice'];
    if (cat == 'youth' || cat == 'school') {
      if (regs.contains('sexual') || voice == 'adult_neutral') out.add('$w: youth/school entry with an adult voice or sexual register (age rule)');
    }
    if ((cat == 'sexual' || cat == 'adult' || regs.contains('sexual')) && voice != 'adult_neutral') out.add('$w: adult entry must use the neutral adult voice');
    // age tag (optional; when present): 0 / 14 / 18, and explicit sexual entries are always 18
    final age = e['age'];
    if (age != null) {
      if (age is! num || !const {0, 14, 18}.contains(age.toInt())) out.add('$w: age must be 0, 14 or 18');
      if ((cat == 'sexual' || cat == 'adult' || regs.contains('sexual')) && age != 18) out.add('$w: adult entry must be 18+ (age rule)');
    }
    final added = e['added'];
    if (added != null && (added is! String || !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(added))) out.add('$w: added must be YYYY-MM-DD');
  }
  return out;
}

/// The plain text of furigana markup («口説《くど》く» → «口説く»).
String stripRuby(String s) => s.replaceAll(RegExp('《[^》]*》'), '');

/// Furigana markup → (base, reading?) pieces: a reading belongs to the kanji run right before it.
List<(String, String?)> rubyPieces(String s) {
  final out = <(String, String?)>[];
  final re = RegExp('([\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff々〆ヶ]+)《([^》]+)》');
  var i = 0;
  for (final m in re.allMatches(s)) {
    if (m.start > i) out.add((s.substring(i, m.start), null));
    out.add((m[1]!, m[2]!));
    i = m.end;
  }
  if (i < s.length) out.add((s.substring(i), null));
  return out;
}

/// Search normalisation shared by both packs: Persian (Arabic yeh/kaf, ZWNJ, harakat, tatweel), kana (katakana and
/// hiragana fold together, full-width ASCII to ASCII) and romaji/Finglish (case, macrons, double vowels,
/// apostrophes, spaces and hyphens fold away: "chuuju", "chuju" and "chūju" all find 中受).
class SlangSearch {
  SlangSearch._();

  static String fa(String s) => s
      .replaceAll(RegExp('[\u064A\u0649]'), '\u06CC')
      .replaceAll('\u0643', '\u06A9')
      .replaceAll(RegExp('[\u064B-\u065F\u0670\u0640]'), '')
      .replaceAll(RegExp('[\u200c\u200d\u200f\u200e\\s]+'), '');

  /// Katakana → hiragana, full-width ASCII → ASCII, lower case, no spaces / middle dots.
  static String kana(String s) {
    final b = StringBuffer();
    for (final r in s.runes) {
      var c = r;
      if (c >= 0x30A1 && c <= 0x30F6) c -= 0x60; // katakana → hiragana
      if (c >= 0xFF01 && c <= 0xFF5E) c -= 0xFEE0; // full-width ASCII
      if (c == 0x30FB || c == 0x20 || c == 0x3000) continue; // ・ and spaces
      b.writeCharCode(c);
    }
    return b.toString().toLowerCase();
  }

  /// Romaji / Finglish: lower case ASCII without macrons, apostrophes, spaces or hyphens; long vowels single.
  static String latin(String s) {
    var t = s.toLowerCase();
    const mac = {'ā': 'a', 'ī': 'i', 'ū': 'u', 'ē': 'e', 'ō': 'o', 'â': 'a', 'î': 'i', 'û': 'u', 'ê': 'e', 'ô': 'o'};
    mac.forEach((k, v) => t = t.replaceAll(k, v));
    t = t.replaceAll(RegExp(r"[\s'\-’`]"), '');
    // long vowels typed doubled (chuuju, okaasan, ookii) or with ou/ei (toukyou) fold to one vowel
    t = t.replaceAllMapped(RegExp(r'([aiueo])\1+'), (m) => m[1]!).replaceAll('ou', 'o');
    return t;
  }

  /// Normalised keys of one entry: the headword and its alternatives (kana-folded), reading, romaji/Finglish and
  /// the meaning text (Persian- or kana-folded), plus the English gloss.
  static List<String> keysFor({
    required String word,
    String reading = '',
    String romaji = '',
    String finglish = '',
    String meaning = '',
    List<String> alts = const [],
    List<String> glossEn = const [],
  }) {
    final k = <String>{
      kana(word),
      fa(word),
      if (reading.isNotEmpty) kana(reading),
      if (romaji.isNotEmpty) latin(romaji),
      if (finglish.isNotEmpty) latin(finglish),
      for (final a in alts) kana(a),
    }..removeWhere((x) => x.isEmpty);
    return [
      ...k,
      // meaning keys come after the headword keys (ranking relies on the order: word keys first)
      '\u0000${fa(kana(meaning))}',
      if (glossEn.isNotEmpty) '\u0000${glossEn.join(' ').toLowerCase()}',
    ];
  }

  /// Query → the folded forms to look for.
  static List<String> queryForms(String q) {
    final t = q.trim();
    if (t.isEmpty) return const [];
    return {kana(t), fa(t), fa(kana(t)), latin(t), t.toLowerCase()}.where((x) => x.isNotEmpty).toList();
  }

  /// Rank of [e] for the query forms (lower = better), or null when it does not match.
  /// 0 exact headword/reading/romaji · 1 prefix · 2 contained in the headword keys · 3 found in the meaning.
  static int? rank(SlangEntry e, List<String> forms) {
    int? best;
    for (final key in e.keys) {
      final meaningKey = key.startsWith('\u0000');
      final k = meaningKey ? key.substring(1) : key;
      for (final f in forms) {
        int? r;
        if (meaningKey) {
          if (k.contains(f)) r = 3;
        } else if (k == f) {
          r = 0;
        } else if (k.startsWith(f)) {
          r = 1;
        } else if (k.contains(f)) {
          r = 2;
        }
        if (r != null && (best == null || r < best)) best = r;
        if (best == 0) return 0;
      }
    }
    return best;
  }

  /// Rank of one entry's [keys] for the query forms (same rules as [rank]); isolate-friendly (plain strings only).
  static int? rankKeys(List<String> keys, List<String> forms) {
    int? best;
    for (final key in keys) {
      final meaningKey = key.startsWith('\u0000');
      final k = meaningKey ? key.substring(1) : key;
      for (final f in forms) {
        int? r;
        if (meaningKey) {
          if (k.contains(f)) r = 3;
        } else if (k == f) {
          r = 0;
        } else if (k.startsWith(f)) {
          r = 1;
        } else if (k.contains(f)) {
          r = 2;
        }
        if (r != null && (best == null || r < best)) best = r;
        if (best == 0) return 0;
      }
    }
    return best;
  }

  /// Indices of the matching entries of a [SlangIndex], ranked like [filter]. Pure function of plain data, so a big
  /// pack's search runs on a background isolate (slang_screen.dart) and the list never stutters while typing.
  static List<int> filterIndex(SlangIndex ix, {String query = '', String? cat, Set<String>? onlyIds}) {
    final forms = queryForms(query);
    final hits = <(int, int)>[];
    for (var i = 0; i < ix.keys.length; i++) {
      if (cat != null && ix.cats[i] != cat) continue;
      if (onlyIds != null && !onlyIds.contains(ix.ids[i])) continue;
      if (forms.isEmpty) {
        hits.add((0, i));
        continue;
      }
      final r = rankKeys(ix.keys[i], forms);
      if (r != null) hits.add((r, i));
    }
    hits.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    return [for (final h in hits) h.$2];
  }

  /// Filtered and ranked entries (stable within a rank: pack order).
  static List<SlangEntry> filter(List<SlangEntry> all, {String query = '', String? cat, Set<String>? onlyIds}) {
    final forms = queryForms(query);
    final hits = <(int, int, SlangEntry)>[];
    for (var i = 0; i < all.length; i++) {
      final e = all[i];
      if (cat != null && e.cat != cat) continue;
      if (onlyIds != null && !onlyIds.contains(e.id)) continue;
      if (forms.isEmpty) {
        hits.add((0, i, e));
        continue;
      }
      final r = rank(e, forms);
      if (r != null) hits.add((r, i, e));
    }
    hits.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    return [for (final h in hits) h.$3];
  }
}

/// Persian labels for registers (shown as chips).
const Map<String, String> kRegisterFa = {
  'casual': 'خودمونی',
  'cheerful': 'شاد',
  'playful': 'شوخ',
  'flirty': 'لاس/دلبری',
  'rude': 'بی‌ادبانه',
  'vulgar': 'رکیک',
  'sexual': 'جنسی',
  'insult': 'توهین',
  'offensive': 'بسیار توهین‌آمیز',
  'neutral': 'خنثی',
  'angry': 'عصبانی',
  'sad': 'غمگین',
};

/// Japanese labels for registers (Persian → Japanese direction).
const Map<String, String> kRegisterJa = {
  'casual': 'くだけた',
  'cheerful': '明るい',
  'playful': 'ふざけた',
  'flirty': '色っぽい',
  'rude': '失礼',
  'vulgar': '下品',
  'sexual': '性的',
  'insult': '罵倒',
  'offensive': '差別的・強い侮辱',
  'neutral': '中立',
  'angry': '怒り',
  'sad': '悲しい',
};
