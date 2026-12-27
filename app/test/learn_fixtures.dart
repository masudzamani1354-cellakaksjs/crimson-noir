// Canned /v1/learn answers (both directions) and a fixture romaji engine for the learning-tool tests and screenshots.
// Shapes are exactly what backend/src/learn.ts returns after its span checks.
import 'package:crimson_noir/core/api/api_client.dart';
import 'package:crimson_noir/core/api/api_errors.dart';
import 'package:crimson_noir/core/widgets/ja_text.dart';
import 'package:crimson_noir/romaji/romaji_engine.dart';
import 'package:dio/dio.dart';

const kSplitJa = '猫が好きです。でも犬は嫌い！';
const kSplitFa = 'دیروز رفتم خونه. خیلی خسته بودم.';
const kDeepJa = 'それはちょっと難しいですね。';
const kDeepFa = 'تعارف نکن، بفرما!';
const kToneJa = 'やめて';
const kToneFa = 'ありがとう';
const kDnaJa = '先生に食べさせられなかった。';
const kDnaFa = 'کتاب‌های قشنگمو نمی‌خوندی؟';
const kFuriJa = '今日は生物の授業で先生に会った。';
const kFinFa = 'سلام، چطوری عزیزم؟';

(int, int) _at(String s, String w, [int from = 0]) {
  final i = s.indexOf(w, from);
  return (i, i + w.length);
}

List<int> _l((int, int) r) => [r.$1, r.$2];

Map<String, dynamic> _al(String src, String srcSentence, String tgt, String tr, String meaning, [String? fin]) => {
      'src': src,
      's': _l(_at(srcSentence, src)),
      'tgt': tgt,
      't': tgt.isEmpty ? null : _l(_at(tr, tgt)),
      'meaning': meaning,
      'finglish': fin,
    };

Map<String, dynamic> splitJaFa() {
  const s1 = '猫が好きです。', t1 = 'گربه دوست دارم.';
  const s2 = 'でも犬は嫌い！', t2 = 'ولی از سگ بدم میاد!';
  return {
    'feature': 'split',
    'lang': 'ja',
    'learner': 'fa',
    'sentences': [
      {
        'source': s1, 'start': 0, 'end': 7, 'translation': t1,
        'align': [_al('猫', s1, 'گربه', t1, 'گربه', 'gorbe'), _al('が', s1, '', t1, 'نشان می‌دهد چه چیزی دوست داشته می‌شود'), _al('好きです', s1, 'دوست دارم', t1, 'دوست داشتن (مؤدبانه)', 'dust daram')],
      },
      {
        'source': s2, 'start': 7, 'end': 14, 'translation': t2,
        'align': [_al('でも', s2, 'ولی', t2, 'ولی', 'vali'), _al('犬', s2, 'سگ', t2, 'سگ', 'sag'), _al('は', s2, 'از', t2, 'موضوع جمله را نشان می‌دهد', 'az'), _al('嫌い', s2, 'بدم میاد', t2, 'بیزار بودن', 'badam miad')],
      },
    ],
    'dropped_alignments': 1,
    'coverage_complete': true,
  };
}

Map<String, dynamic> splitFaJa() {
  const s1 = 'دیروز رفتم خونه.', t1 = '昨日家に帰った。';
  const s2 = 'خیلی خسته بودم.', t2 = 'すごく疲れていた。';
  return {
    'feature': 'split',
    'lang': 'fa',
    'learner': 'ja',
    'sentences': [
      {'source': s1, 'start': 0, 'end': s1.length, 'translation': t1, 'align': [_al('دیروز', s1, '昨日', t1, '昨日', 'diruz'), _al('رفتم خونه', s1, '家に帰った', t1, '家に帰った（口語）', 'raftam khune')]},
      {'source': s2, 'start': s1.length + 1, 'end': s1.length + 1 + s2.length, 'translation': t2, 'align': [_al('خیلی', s2, 'すごく', t2, 'とても', 'kheyli'), _al('خسته بودم', s2, '疲れていた', t2, '疲れていた', 'khaste budam')]},
    ],
    'dropped_alignments': 0,
    'coverage_complete': true,
  };
}

Map<String, dynamic> deepFa() => {
      'feature': 'deep',
      'deep_meaning_fa': {
        'translation': 'راستش این یه کم سخته…',
        'literal': 'آن (موضوع) کمی سخت است، نه؟',
        'why': 'ژاپنی‌ها «نه» را مستقیم نمی‌گویند. با «ちょっと» حرف را نیمه‌کاره می‌گذارند.',
        'feel': 'مؤدب و نرم است، ولی جوابش منفی است.',
        'implicature': 'یعنی: «نه، نمی‌شود.»',
        'register': 'مؤدبانه (です)',
        'misreadings': [
          {'span': 'ちょっと', 'wrong': 'فکر می‌کنید یعنی «کمی سخت ولی شدنی».', 'right': 'اینجا یعنی «نه» به زبان نرم.'},
        ],
        'culture': ['در ژاپن ردِ مستقیم بی‌ادبی حساب می‌شود.'],
        'dropped_spans': 0,
      },
    };

Map<String, dynamic> deepJa() => {
      'feature': 'deep',
      'deep_meaning_ja': {
        'translation': '遠慮しないで、どうぞ！',
        'literal': '遠慮（タアーロフ）するな、どうぞ！',
        'why': 'イランでは客にすすめるのが礼儀です。何度もすすめ合います。',
        'feel': '温かく、少し強めのすすめ方です。',
        'implicature': '本当に食べてほしい、という気持ち。',
        'register': '口語・親しい',
        'misreadings': [
          {'span': 'تعارف', 'wrong': 'ただの「遠慮」だと思う。', 'right': '断ってはすすめ合う、イラン特有の礼儀のやりとり。'},
        ],
        'culture': ['一度目の「いりません」は本気でないことが多いです。'],
        'dropped_spans': 0,
      },
    };

Map<String, dynamic> _tv(String reg, String fa, String ja, String text, String exp, String shift, String emotion, String freq, [String? fin]) =>
    {'register': reg, 'label_fa': fa, 'label_ja': ja, 'emotion': emotion, 'text': text, 'finglish': fin, 'explanation': exp, 'meaning_shift': shift, 'frequency': freq};

Map<String, dynamic> toneJa() => {
      'feature': 'tone',
      'lang': 'ja',
      'learner': 'fa',
      'base': 'やめて',
      'variants': [
        _tv('teineigo', 'مؤدبانه (丁寧語)', '丁寧語', 'やめてください。', 'با غریبه یا همکار.', 'محترمانه‌تر، فاصله بیشتر.', 'neutral', 'very_common'),
        _tv('sonkeigo', 'احترام به دیگری (尊敬語)', '尊敬語', 'おやめになってください。', 'به رئیس یا مشتری.', 'طرف مقابل را بالا می‌برد.', 'neutral', 'rare'),
        _tv('kenjougo', 'فروتنانه (謙譲語)', '謙譲語', 'やめていただけますでしょうか。', 'خیلی رسمی، درخواست با فروتنی.', 'خواهش است، نه دستور.', 'neutral', 'common'),
        _tv('casual', 'خودمانی (タメ口)', 'タメ口', 'やめてよ。', 'بین دوست‌ها.', 'نزدیک و راحت.', 'happy', 'very_common'),
        _tv('romantic', 'عاشقانه', 'ロマンチック', 'もう、やめてってば…♡', 'به عشقت، با ناز.', 'شوخی و محبت دارد.', 'shy', 'common'),
        _tv('cold', 'سرد', '冷たい', 'やめて。', 'کوتاه و بی‌حس.', 'فاصله و دلخوری.', 'cold', 'common'),
        _tv('angry', 'عصبانی', '怒り', 'いい加減にして！', 'وقتی کفرت درآمده.', 'صبرت تمام شده.', 'angry', 'very_common'),
        _tv('rude', 'بی‌ادبانه', '乱暴', 'やめろ、てめえ。', 'دعوای خیابانی.', 'تحقیرآمیز.', 'angry', 'common'),
        _tv('vulgar', 'خیلی بی‌ادب / فحش‌دار', '下品・罵倒', 'やめろっつってんだろ、クソが！', 'فحش کامل.', 'توهین مستقیم.', 'angry', 'common'),
        _tv('literary', 'ادبی / نوشتاری', '文語・書き言葉', '止めたまえ。', 'در رمان یا نوشته‌ی قدیمی.', 'کتابی و از بالا.', 'neutral', 'rare'),
      ],
      'missing': ['friendly'],
    };

Map<String, dynamic> toneFa() => {
      'feature': 'tone',
      'lang': 'fa',
      'learner': 'ja',
      'base': 'ممنون',
      'base_finglish': 'mamnun',
      'variants': [
        _tv('rasmi', 'رسمی', 'フォーマル', 'سپاسگزارم', '目上の人に。', 'とても丁寧。', 'neutral', 'common', 'sepasgozaram'),
        _tv('mohavere', 'محاوره', '口語（話し言葉）', 'مرسی', '友だちに。', '軽い感じ。', 'neutral', 'very_common', 'mersi'),
        _tv('ketabi', 'کتابی', '書き言葉', 'متشکرم', '手紙や放送で。', '書き言葉らしい。', 'neutral', 'common', 'moteshakkeram'),
        _tv('adabi', 'ادبی', '文学的', 'سپاس', '詩や本で。', '古風で美しい。', 'neutral', 'rare', 'sepas'),
        _tv('lati', 'لاتی', 'ラーティー（ごろつき言葉）', 'دمت گرم داش', '下町の若者同士。', '男っぽくて荒い。', 'neutral', 'common', 'damet garm dash'),
        _tv('friendly', 'گرم و دوستانه', '親しみ', 'قربونت برم', '親しい人に。', 'とても温かい。', 'neutral', 'very_common', 'ghorbunet beram'),
        _tv('rude', 'بی‌ادبانه', '乱暴', 'باشه بابا، گمشو', 'けんか腰で。', '感謝より追い払う感じ。', 'neutral', 'common', 'bashe baba, gomsho'),
      ],
      'missing': [],
    };

Map<String, dynamic> _tok(String sent, String surface, String lemma, String pos, String role, String gloss, {String? fin, List<String> features = const [], int from = 0}) =>
    {'surface': surface, 's': _l(_at(sent, surface, from)), 'lemma': lemma, 'pos': pos, 'role': role, 'gloss': gloss, 'finglish': fin, 'features': features};

Map<String, dynamic> dnaJa() {
  const s = kDnaJa;
  return {
    'feature': 'dna',
    'lang': 'ja',
    'learner': 'fa',
    'translation': 'معلم نگذاشت بخورم (مجبورم کردند و نشد).',
    'tokens': [
      _tok(s, '先生', '先生', 'اسم', 'کسی که کار را انجام داد', 'معلم'),
      _tok(s, 'に', 'に', 'حرف کوچک', 'می‌گوید «توسط چه کسی»', 'توسط'),
      _tok(s, '食べ', '食べる', 'فعل', 'کار اصلی', 'خوردن'),
      _tok(s, 'させ', 'させる', 'پسوند', 'یعنی «وادار کردن»', 'وادار کردن', features: ['سببی (وادار کردن)']),
      _tok(s, 'られ', 'られる', 'پسوند', 'یعنی «سرِ من آمد»', 'مجهول'),
      _tok(s, 'なかっ', 'ない', 'پسوند', 'منفی می‌کند', 'نه'),
      _tok(s, 'た', 'た', 'پسوند', 'یعنی گذشته', 'گذشته'),
    ],
    'tokens_complete': true,
    'verbs': [
      {
        'span': '食べさせられなかった', 's': _l(_at(s, '食べさせられなかった')), 'lemma': '食べる', 'stem': '食べ',
        'chain': [{'form': 'させ', 'function': 'وادار کردن'}, {'form': 'られ', 'function': 'سرِ من آمد'}, {'form': 'なかっ', 'function': 'منفی می‌کند'}, {'form': 'た', 'function': 'یعنی گذشته'}],
        'auxiliaries': ['させる', 'られる'],
        'summary': 'معلم مرا وادار به خوردن نکرد (گذشته).',
      },
    ],
    'persian': null,
    'implied_subject': 'من (گوینده)',
    'implied_object': '',
    'irony': '',
    'emotion': 'کمی گلایه',
    'hidden_meaning': 'شاید گوینده دلش می‌خواست بخورد.',
    'register': 'خودمانی',
    'tree': [
      {'id': 'n1', 'parent': '', 'label': 'جمله', 'span': '先生に食べさせられなかった'},
      {'id': 'n2', 'parent': 'n1', 'label': 'چه کسی (先生 + に)', 'span': '先生に'},
      {'id': 'n3', 'parent': 'n1', 'label': 'گروه فعل', 'span': '食べさせられなかった'},
      {'id': 'n4', 'parent': 'n3', 'label': 'ریشه', 'span': '食べ'},
      {'id': 'n5', 'parent': 'n3', 'label': 'پسوندها', 'span': 'させられなかった'},
    ],
    'dropped_spans': 0,
  };
}

Map<String, dynamic> dnaFa() {
  const s = kDnaFa;
  return {
    'feature': 'dna',
    'lang': 'fa',
    'learner': 'ja',
    'translation': '僕のきれいな本、読んでなかったの？',
    'tokens': [
      _tok(s, 'کتاب‌های', 'کتاب', '名詞', '目的語', '本（複数）', fin: 'ketab-haye', features: ['エザーフェ（「〜の」をつなぐ音）']),
      _tok(s, 'قشنگمو', 'قشنگ', '形容詞', '本を説明', 'きれいな＋私の＋を', fin: 'ghashangamo'),
      _tok(s, 'نمی‌خوندی', 'خواندن', '動詞', '述語', '読んでいなかった', fin: 'nemikhundi'),
    ],
    'tokens_complete': true,
    'verbs': [
      {
        'span': 'نمی‌خوندی', 's': _l(_at(s, 'نمی‌خوندی')), 'lemma': 'خواندن', 'stem': 'خوند',
        'chain': [{'form': 'ن', 'function': '否定にする'}, {'form': 'می', 'function': '続いていたことを表す'}, {'form': 'ی', 'function': '「あなた」が主語'}],
        'auxiliaries': [],
        'summary': '「読んでいなかった」の口語形。',
      },
    ],
    'persian': {
      'ezafe': [{'span': 'کتاب‌های', 'note': '「本」と「きれいな」をつなぐ -e の音'}],
      'clitics': [{'span': 'قشنگمو', 'note': 'ـم＝「私の」、ـو＝「を」（口語）'}],
      'colloquial': [{'span': 'نمی‌خوندی', 'standard': 'نمی‌خواندی'}, {'span': 'قشنگمو', 'standard': 'قشنگم را'}],
    },
    'implied_subject': 'あなた',
    'implied_object': '',
    'irony': '',
    'emotion': '少し責めている',
    'hidden_meaning': '「読むべきだったのに」という気持ち。',
    'register': '口語',
    'tree': [
      {'id': 'a', 'parent': '', 'label': '文', 'span': 'کتاب‌های قشنگمو نمی‌خوندی'},
      {'id': 'b', 'parent': 'a', 'label': '目的語のまとまり', 'span': 'کتاب‌های قشنگمو'},
      {'id': 'c', 'parent': 'a', 'label': '動詞', 'span': 'نمی‌خوندی'},
    ],
    'dropped_spans': 0,
  };
}

Map<String, dynamic> finFa() {
  const s = kFinFa;
  Map<String, dynamic> w(String fa, String? fin, String? voc) => {'fa': fa, 's': _l(_at(s, fa)), 'finglish': fin, 'vocalized': voc, 'uncertain': voc == null};
  return {'feature': 'finglish', 'words': [w('سلام', 'salam', 'سَلام'), w('چطوری', 'chetori', 'چِطوری'), w('عزیزم', 'azizam', null)], 'rejected': 0, 'uncertain': 1};
}

/// Answers /v1/learn from the fixtures above (by feature + text); counts calls.
class FakeLearnApi implements LearnApi {
  int calls = 0;
  bool offline = false;
  final List<Map<String, dynamic>> bodies = [];

  @override
  Future<Map<String, dynamic>> learn(Map<String, dynamic> body, {CancelToken? cancelToken}) async {
    calls++;
    bodies.add(body);
    if (offline) throw ApiException(ApiErrorKind.offline, endpoint: '/v1/learn');
    final f = body['feature'], t = body['text'];
    final j = switch ((f, t)) {
      ('split', kSplitJa) => splitJaFa(),
      ('split', kSplitFa) => splitFaJa(),
      ('deep', kDeepJa) => deepFa(),
      ('deep', kDeepFa) => deepJa(),
      ('tone', kToneJa) => toneJa(),
      ('tone', kToneFa) => toneFa(),
      ('dna', kDnaJa) => dnaJa(),
      ('dna', kDnaFa) => dnaFa(),
      ('finglish', kFinFa) => finFa(),
      _ => throw ApiException(ApiErrorKind.badRequest, endpoint: '/v1/learn', messageFa: 'no fixture'),
    };
    return {...j, 'cached': false, 'request_id': 'x'};
  }
}

RomajiToken _t(String surface, String? reading, String romaji, {List<ReadingCand> cands = const [], bool uncertain = false}) =>
    RomajiToken(surface: surface, reading: reading, romaji: romaji, candidates: cands, uncertain: uncertain, lemma: surface, pos: '名詞');

final Map<String, List<RomajiToken>> _engine = {
  '猫が好きです。': [_t('猫', 'ネコ', 'neko'), _t('が', 'ガ', 'ga'), _t('好き', 'スキ', 'suki'), _t('です', 'デス', 'desu'), _t('。', null, '.')],
  'でも犬は嫌い！': [_t('でも', 'デモ', 'demo'), _t('犬', 'イヌ', 'inu'), _t('は', 'ハ', 'wa'), _t('嫌い', 'キライ', 'kirai'), _t('！', null, '!')],
  '昨日家に帰った。': [_t('昨日', 'キノウ', 'kinō'), _t('家', 'イエ', 'ie'), _t('に', 'ニ', 'ni'), _t('帰っ', 'カエッ', 'kae'), _t('た', 'タ', 'tta'), _t('。', null, '.')],
  'すごく疲れていた。': [_t('すごく', 'スゴク', 'sugoku'), _t('疲れ', 'ツカレ', 'tsukare'), _t('て', 'テ', 'te'), _t('い', 'イ', 'i'), _t('た', 'タ', 'ta'), _t('。', null, '.')],
  kDnaJa: [_t('先生', 'センセイ', 'sensei'), _t('に', 'ニ', 'ni'), _t('食べ', 'タベ', 'tabe'), _t('させ', 'サセ', 'sase'), _t('られ', 'ラレ', 'rare'), _t('なかっ', 'ナカッ', 'nakat'), _t('た', 'タ', 'ta'), _t('。', null, '.')],
  kFuriJa: [
    _t('今日', 'キョウ', 'kyō/konnichi', cands: [ReadingCand('キョウ', 'kyō', '今日', 'きょう'), ReadingCand('コンニチ', 'konnichi', '今日', 'こんにち')]),
    _t('は', 'ハ', 'wa'),
    _t('生物', 'セイブツ', 'seibutsu/namamono', cands: [ReadingCand('セイブツ', 'seibutsu', '生物', 'せいぶつ'), ReadingCand('ナマモノ', 'namamono', '生物', 'なまもの')]),
    _t('の', 'ノ', 'no'),
    _t('授業', 'ジュギョウ', 'jugyō'),
    _t('で', 'デ', 'de'),
    _t('先生', 'センセイ', 'sensei'),
    _t('に', 'ニ', 'ni'),
    _t('会っ', 'アッ', 'at'),
    _t('た', 'タ', 'ta'),
    _t('。', null, '.'),
  ],
};

/// Romaji engine stand-in: the fixtures above, else the whole text as one word without a reading.
void useFixtureEngine() {
  RomajiMemo.clear();
  RomajiMemo.converter = (ja) async {
    final toks = _engine[ja] ?? [RomajiToken(surface: ja, reading: null, romaji: ja, uncertain: true)];
    return RomajiResult(romaji: toks.map((t) => t.romaji).join(' '), tokens: toks, hasUncertain: toks.any((t) => t.uncertain));
  };
}
