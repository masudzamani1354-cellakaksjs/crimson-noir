// Rule-based Persian conjugation engine (reverse mode «ペルシア語の動詞»; pure Dart).
//
// A verb is its two stems (past = infinitive minus ن; present = taken from the dictionary, because it cannot be
// derived) plus, for spoken Tehrani Persian, its colloquial present stem. Everything else is made by the rules:
// می‌ / ب / ن prefixes, personal endings, the glide ی after a vowel, آ → یا after ب/ن, preverbs (بر، در، …).
// Checked in test/fa_conjugator_test.dart against test/fixtures/fa_conj_reference.json.gz (the Wiktionary
// conjugation tables of 246 verbs, literary Iranian + colloquial Tehrani) and a hand table (negatives, بودن, داشتن).
//
// Transliteration follows Wiktionary's Iranian scheme (â x š ž č ġ q '); [finglish] turns it into everyday
// Finglish (salâm → salam, xâne → khane) for display.

class FaVerb {
  const FaVerb({required this.inf, required this.pst, required this.pstTr, required this.prs, required this.prsTr, this.prsC, this.prsCTr, this.pstC, this.pstCTr, this.en});
  final String inf, pst, pstTr, prs, prsTr;
  final String? prsC, prsCTr, pstC, pstCTr, en;

  factory FaVerb.fromJson(Map j) => FaVerb(
        inf: j['inf'] as String,
        pst: j['pst'] as String,
        pstTr: j['pst_tr'] as String,
        prs: j['prs'] as String,
        prsTr: j['prs_tr'] as String,
        prsC: j['prs_c'] as String?,
        prsCTr: j['prs_c_tr'] as String?,
        pstC: j['pst_c'] as String?,
        pstCTr: j['pst_c_tr'] as String?,
        en: j['en'] as String?,
      );
}

/// A form: Persian script + transliteration. [empty] for cells that do not exist (1st person imperative).
class FaForm {
  const FaForm(this.fa, this.tr);
  final String fa, tr;
  static const empty = FaForm('', '');
  bool get isEmpty => fa.isEmpty;
  @override
  bool operator ==(Object o) => o is FaForm && o.fa == fa && o.tr == tr;
  @override
  int get hashCode => Object.hash(fa, tr);
  @override
  String toString() => '$fa ($tr)';
}

class FaTense {
  const FaTense(this.id, this.fa, this.ja, {this.colloquial = false, this.negative = false});
  final String id, fa, ja;
  final bool colloquial, negative;
}

/// Tenses in table order. Japanese labels are for the reverse mode (UI in Japanese).
const kFaTenses = [
  FaTense('pres', 'مضارع اخباری', '現在形（〜する・している）'),
  FaTense('pres_neg', 'مضارع منفی', '現在形・否定', negative: true),
  FaTense('pres_prog', 'مضارع مستمر', '現在進行形（今〜している）'),
  FaTense('past', 'گذشته‌ی ساده', '過去形（〜した）'),
  FaTense('past_neg', 'گذشته‌ی منفی', '過去形・否定', negative: true),
  FaTense('past_impf', 'گذشته‌ی استمراری', '過去の継続・習慣（〜していた）'),
  FaTense('past_prog', 'گذشته‌ی مستمر', '過去進行形（ちょうど〜していた）'),
  FaTense('pres_perf', 'ماضی نقلی', '現在完了（〜したことがある・〜してある）'),
  FaTense('pluperf', 'ماضی بعید', '過去完了（〜してしまっていた）'),
  FaTense('future', 'آینده', '未来形（〜するだろう）'),
  FaTense('future_neg', 'آینده‌ی منفی', '未来形・否定', negative: true),
  FaTense('subj_pres', 'مضارع التزامی', '接続法（〜すること・〜しよう）'),
  FaTense('subj_neg', 'التزامی منفی', '接続法・否定', negative: true),
  FaTense('subj_past', 'ماضی التزامی', '接続法の過去（〜したかもしれない）'),
  FaTense('imp', 'امر', '命令形（〜しなさい）'),
  FaTense('imp_neg', 'نهی', '禁止形（〜するな）', negative: true),
  // colloquial Tehrani
  FaTense('c_pres', 'مضارع (گفتاری)', '現在形（話し言葉）', colloquial: true),
  FaTense('c_pres_neg', 'مضارع منفی (گفتاری)', '現在形・否定（話し言葉）', colloquial: true, negative: true),
  FaTense('c_past', 'گذشته (گفتاری)', '過去形（話し言葉）', colloquial: true),
  FaTense('c_pres_prog', 'مضارع مستمر (گفتاری)', '現在進行形（話し言葉）', colloquial: true),
  FaTense('c_subj', 'التزامی (گفتاری)', '接続法（話し言葉）', colloquial: true),
  FaTense('c_imp', 'امر (گفتاری)', '命令形（話し言葉）', colloquial: true),
];

const kFaPersonsFa = ['من', 'تو', 'او', 'ما', 'شما', 'آن‌ها'];
const kFaPersonsJa = ['私', 'きみ', '彼・彼女', '私たち', 'あなた（敬）・君たち', '彼ら'];

const _zwnj = '\u200c';
const _vowels = 'âaeiouôāēīōû';

class FaConjugationError implements Exception {
  FaConjugationError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Strips Wiktionary's stress marks (á é í ó ú ấ…) so translits compare by sound.
String faTrPlain(String s) {
  const map = {'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u', 'ấ': 'â', 'ā́': 'ā'};
  var out = s;
  map.forEach((k, v) => out = out.replaceAll(k, v));
  return out.replaceAll('\u0301', '');
}

/// Everyday Finglish from the transliteration: â→a, x→kh, š→sh, č→ch, ž→zh, ġ/q→gh.
String finglish(String tr) {
  var s = faTrPlain(tr);
  const m = {'â': 'a', 'ā': 'a', 'x': 'kh', 'š': 'sh', 'č': 'ch', 'ž': 'zh', 'ġ': 'gh', 'q': 'gh', 'ô': 'o', 'ē': 'e', 'ī': 'i', 'ō': 'o', 'û': 'u'};
  m.forEach((k, v) => s = s.replaceAll(k, v));
  return s;
}

class _S {
  const _S(this.fa, this.tr);
  final String fa, tr;
}

class FaConjugator {
  FaConjugator(this.v) {
    if (!v.inf.endsWith('ن')) throw FaConjugationError('an infinitive ends in ن: ${v.inf}');
    final p = _plain(v.prs).split(' '), pt = faTrPlain(v.prsTr).split(' ');
    if (p.length == 2 && pt.length == 2) {
      _pre = _S(p[0], pt[0]);
      _prs = _S(p[1], pt[1]);
    } else {
      _prs = _S(p.first, pt.first);
    }
    final q = _plain(v.pst).split(' '), qt = faTrPlain(v.pstTr).split(' ');
    if (q.length == 2 && qt.length == 2) {
      _pre ??= _S(q[0], qt[0]);
      _pst = _S(q[1], qt[1]);
    } else {
      _pst = _S(q.first, qt.first);
    }
    if (v.prsC != null && v.prsCTr != null) {
      final c = _plain(v.prsC!).split(' / ').last.split(' '), ct = faTrPlain(v.prsCTr!).split(' / ').last.split(' ');
      _prsC = c.length == 2 && ct.length == 2 ? _S(c[1], ct[1]) : _S(c.first, ct.first);
    }
    if (v.pstC != null && v.pstCTr != null) {
      final c = _plain(v.pstC!).split(' '), ct = faTrPlain(v.pstCTr!).split(' ');
      _pstC = c.length == 2 && ct.length == 2 ? _S(c[1], ct[1]) : _S(c.first, ct.first);
    }
  }

  /// Persian script without harakat (the tables write stems unvocalised: اُفت → افت).
  static String _plain(String s) => s.replaceAll(RegExp('[\u064B-\u0652]'), '');
  _S? _pstC;
  final FaVerb v;
  _S? _pre;
  late final _S _prs;
  late final _S _pst;
  _S? _prsC;

  static const _endPrs = [('م', 'am'), ('ی', 'i'), ('د', 'ad'), ('یم', 'im'), ('ید', 'id'), ('ند', 'and')];
  static const _endPst = [('م', 'am'), ('ی', 'i'), ('', ''), ('یم', 'im'), ('ید', 'id'), ('ند', 'and')];
  static const _endCol = [('م', 'am'), ('ی', 'i'), ('ه', 'e'), ('یم', 'im'), ('ین', 'in'), ('ن', 'an')];
  static const _endPstCol = [('م', 'am'), ('ی', 'i'), ('', ''), ('یم', 'im'), ('ین', 'in'), ('ن', 'an')];

  static bool _vowelFinal(String tr) => tr.isNotEmpty && _vowels.contains(faTrPlain(tr)[faTrPlain(tr).length - 1]);

  /// stem + ending, with the glide ی/y after a vowel-final stem (گو + م → گویم, آ + م → آیم).
  static _S _join(_S stem, (String, String) e) {
    if (e.$2.isEmpty) return stem;
    if (_vowelFinal(stem.tr)) {
      final fa = e.$1.startsWith('ی') ? '${stem.fa}ی${e.$1}' : '${stem.fa}ی${e.$1}';
      return _S(fa, '${stem.tr}y${e.$2}');
    }
    return _S(stem.fa + e.$1, stem.tr + e.$2);
  }

  /// Prefix ب / ن before a stem: آ → یا (بیا، نیا), initial ا → ی (بیفتم، نیفتاد), else ب/ن + stem.
  static _S _prefixed(String fa, String tr, _S stem) {
    final s = stem.fa;
    // before the glide y, the subjunctive ب is pronounced bi (biyâ), the negative ن na (nayâmad)
    final ty = tr == 'be' ? 'biy' : '${tr}y';
    if (s.startsWith('آ')) return _S('${fa}یا${s.substring(1)}', ty + stem.tr);
    if (s.startsWith('ا')) return _S('${fa}ی${s.substring(1)}', ty + stem.tr);
    return _S(fa + s, tr + stem.tr);
  }


  /// Six persons of [id]; [FaForm.empty] where the cell does not exist.
  List<FaForm> table(String id) => [for (var i = 0; i < 6; i++) form(id, i)];

  FaForm form(String id, int p) {
    final s = _form(id, p);
    return s == null ? FaForm.empty : FaForm(s.fa, s.tr);
  }

  _S _mi(_S x) => _S('می${_zwnj}${x.fa}', 'mi-${x.tr}');
  _S _nemi(_S x) => _S('نمی${_zwnj}${x.fa}', 'nemi-${x.tr}');
  _S get _part => _S('${_pst.fa}ه', '${_pst.tr}e');

  static const _hastPerf = [('${_zwnj}ام', '-am'), ('${_zwnj}ای', '-i'), (' است', ' ast'), ('${_zwnj}ایم', '-im'), ('${_zwnj}اید', '-id'), ('${_zwnj}اند', '-and')];
  static const _dar = [('دارم', 'dâram'), ('داری', 'dâri'), ('دارد', 'dârad'), ('داریم', 'dârim'), ('دارید', 'dârid'), ('دارند', 'dârand')];
  static const _dashtam = [('داشتم', 'dâštam'), ('داشتی', 'dâšti'), ('داشت', 'dâšt'), ('داشتیم', 'dâštim'), ('داشتید', 'dâštid'), ('داشتند', 'dâštand')];
  static const _budam = [('بودم', 'budam'), ('بودی', 'budi'), ('بود', 'bud'), ('بودیم', 'budim'), ('بودید', 'budid'), ('بودند', 'budand')];
  static const _basham = [('باشم', 'bâšam'), ('باشی', 'bâši'), ('باشد', 'bâšad'), ('باشیم', 'bâšim'), ('باشید', 'bâšid'), ('باشند', 'bâšand')];
  static const _khaham = [('خواهم', 'xâham'), ('خواهی', 'xâhi'), ('خواهد', 'xâhad'), ('خواهیم', 'xâhim'), ('خواهید', 'xâhid'), ('خواهند', 'xâhand')];
  static const _darC = [('دارم', 'dâram'), ('داری', 'dâri'), ('داره', 'dâre'), ('داریم', 'dârim'), ('دارین', 'dârin'), ('دارن', 'dâran')];

  _S _pre2(_S x) => _pre == null ? x : _S('${_pre!.fa} ${x.fa}', '${_pre!.tr} ${x.tr}');

  _S? _form(String id, int p) {
    final aor = _join(_prs, _endPrs[p]);
    final pst = _join(_pst, _endPst[p]);
    switch (id) {
      case 'aorist':
        return _pre2(aor);
      case 'pres':
        return _pre2(_mi(aor));
      case 'pres_neg':
        return _pre2(_nemi(aor));
      case 'pres_prog':
        final x = _pre2(_mi(aor));
        return _S('${_dar[p].$1} ${x.fa}', '${_dar[p].$2} ${x.tr}');
      case 'past':
        return _pre2(pst);
      case 'past_neg':
        return _pre2(_prefixed('ن', 'na', pst));
      case 'past_impf':
        return _pre2(_mi(pst));
      case 'past_prog':
        final x = _pre2(_mi(pst));
        return _S('${_dashtam[p].$1} ${x.fa}', '${_dashtam[p].$2} ${x.tr}');
      case 'pres_perf':
        final x = _pre2(_part);
        return _S(x.fa + _hastPerf[p].$1, x.tr + _hastPerf[p].$2);
      case 'pluperf':
        final x = _pre2(_part);
        return _S('${x.fa} ${_budam[p].$1}', '${x.tr} ${_budam[p].$2}');
      case 'future':
        return _pre == null
            ? _S('${_khaham[p].$1} ${_pst.fa}', '${_khaham[p].$2} ${_pst.tr}')
            : _S('${_pre!.fa} ${_khaham[p].$1} ${_pst.fa}', '${_pre!.tr} ${_khaham[p].$2} ${_pst.tr}');
      case 'future_neg':
        final f = _S('ن${_khaham[p].$1}', 'na${_khaham[p].$2}');
        return _pre == null ? _S('${f.fa} ${_pst.fa}', '${f.tr} ${_pst.tr}') : _S('${_pre!.fa} ${f.fa} ${_pst.fa}', '${_pre!.tr} ${f.tr} ${_pst.tr}');
      case 'subj_pres':
        return _pre2(_prefixed('ب', 'be', aor));
      case 'subj_neg':
        return _pre2(_prefixed('ن', 'na', aor));
      case 'subj_past':
        final x = _pre2(_part);
        return _S('${x.fa} ${_basham[p].$1}', '${x.tr} ${_basham[p].$2}');
      case 'imp':
        if (p == 1) return _pre2(_prefixed('ب', 'be', _prs));
        if (p == 4) return _pre2(_prefixed('ب', 'be', _join(_prs, _endPrs[4])));
        return null;
      case 'imp_neg':
        if (p == 1) return _pre2(_prefixed('ن', 'na', _prs));
        if (p == 4) return _pre2(_prefixed('ن', 'na', _join(_prs, _endPrs[4])));
        return null;
      // ---- colloquial Tehrani
      case 'c_aorist' || 'c_pres' || 'c_pres_neg' || 'c_subj' || 'c_pres_prog':
        final c = _colAorist(p);
        if (c == null) return null;
        return switch (id) {
          'c_aorist' => _pre2(c),
          'c_pres' => _pre2(_mi(c)),
          'c_pres_neg' => _pre2(_nemi(c)),
          'c_subj' => _pre2(_prefixed('ب', 'be', c)),
          _ => () {
              final x = _pre2(_mi(c));
              return _S('${_darC[p].$1} ${x.fa}', '${_darC[p].$2} ${x.tr}');
            }(),
        };
      case 'c_past':
        return _pre2(_join(_pstC ?? _pst, _endPstCol[p]));
      case 'c_imp':
        // a colloquial stem written with final ه (ره، گه، شه) is only used before endings: برو، بگو، بشو
        if (p == 1) return _pre2(_prefixed('ب', 'be', _prsC == null || _prsC!.fa.endsWith('ه') ? _prs : _colStem));
        if (p == 4) {
          final c = _colAorist(4);
          return c == null ? null : _pre2(_prefixed('ب', 'be', c));
        }
        return null;
    }
    return null;
  }

  /// The colloquial stem itself (ره → ر is only before endings; the bare imperative keeps the written stem).
  _S get _colStem => _prsC!;

  /// Colloquial present without prefix: a stem written with final ه (ره re, گه ge, شه še) is the consonant + the
  /// endings (رم، ری، ره …); a stem ending in â takes م ی د یم ین ن (خوام، خوای، خواد …); else the endings.
  _S? _colAorist(int p) {
    final c = _prsC;
    if (c == null) return null;
    final tr = faTrPlain(c.tr);
    if (c.fa.endsWith('ه') && tr.endsWith('e')) {
      final base = _S(c.fa.substring(0, c.fa.length - 1), tr.substring(0, tr.length - 1));
      return _S(base.fa + _endCol[p].$1, base.tr + _endCol[p].$2);
    }
    if (tr.endsWith('â')) {
      const e = [('م', 'm'), ('ی', 'y'), ('د', 'd'), ('یم', 'ym'), ('ین', 'yn'), ('ن', 'n')];
      return _S(c.fa + e[p].$1, tr + e[p].$2);
    }
    // a colloquial stem ending in o takes the endings without a glide (دو + م → دوم doam)
    if (tr.endsWith('o')) return _S(c.fa + _endCol[p].$1, tr + _endCol[p].$2);
    return _join(_S(c.fa, tr), _endCol[p]);
  }
}

/// Hand-made tables of the two verbs whose present is not «می + stem»: بودن (to be) and داشتن (to have).
const kFaSpecial = {
  'بودن': {
    'pres': [('هستم', 'hastam'), ('هستی', 'hasti'), ('هست / است', 'hast / ast'), ('هستیم', 'hastim'), ('هستید', 'hastid'), ('هستند', 'hastand')],
    'pres_short': [('ـَم', '-am'), ('ـی', '-i'), ('ـه / است', '-e / ast'), ('ـیم', '-im'), ('ـید', '-id'), ('ـند', '-and')],
    'pres_neg': [('نیستم', 'nistam'), ('نیستی', 'nisti'), ('نیست', 'nist'), ('نیستیم', 'nistim'), ('نیستید', 'nistid'), ('نیستند', 'nistand')],
    'past': [('بودم', 'budam'), ('بودی', 'budi'), ('بود', 'bud'), ('بودیم', 'budim'), ('بودید', 'budid'), ('بودند', 'budand')],
    'subj_pres': [('باشم', 'bâšam'), ('باشی', 'bâši'), ('باشد', 'bâšad'), ('باشیم', 'bâšim'), ('باشید', 'bâšid'), ('باشند', 'bâšand')],
    'imp': [('', ''), ('باش', 'bâš'), ('', ''), ('', ''), ('باشید', 'bâšid'), ('', '')],
  },
  'داشتن': {
    'pres': [('دارم', 'dâram'), ('داری', 'dâri'), ('دارد', 'dârad'), ('داریم', 'dârim'), ('دارید', 'dârid'), ('دارند', 'dârand')],
    'pres_neg': [('ندارم', 'nadâram'), ('نداری', 'nadâri'), ('ندارد', 'nadârad'), ('نداریم', 'nadârim'), ('ندارید', 'nadârid'), ('ندارند', 'nadârand')],
    'past': [('داشتم', 'dâštam'), ('داشتی', 'dâšti'), ('داشت', 'dâšt'), ('داشتیم', 'dâštim'), ('داشتید', 'dâštid'), ('داشتند', 'dâštand')],
    'subj_pres': [('داشته باشم', 'dâšte bâšam'), ('داشته باشی', 'dâšte bâši'), ('داشته باشد', 'dâšte bâšad'), ('داشته باشیم', 'dâšte bâšim'), ('داشته باشید', 'dâšte bâšid'), ('داشته باشند', 'dâšte bâšand')],
    'imp': [('', ''), ('داشته باش', 'dâšte bâš'), ('', ''), ('', ''), ('داشته باشید', 'dâšte bâšid'), ('', '')],
    'c_pres': [('دارم', 'dâram'), ('داری', 'dâri'), ('داره', 'dâre'), ('داریم', 'dârim'), ('دارین', 'dârin'), ('دارن', 'dâran')],
  },
};
