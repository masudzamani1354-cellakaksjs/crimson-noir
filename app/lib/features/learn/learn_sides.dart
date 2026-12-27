// «کشوهای جدا»: which side each Academy feature belongs to. Two fully separate sides:
//   fa — a Persian speaker learning Japanese (Persian UI, RTL), routes /learn/...
//   ja — a Japanese speaker learning Persian (Japanese UI with furigana, LTR), routes /ja/learn/...
// No Academy screen serves both sides and none has a direction switch. When the app-wide side API
// (core/mode/app_side.dart: SideFeatures.register / SideFeature) lands on main, map every entry below to a
// SideFeature with places {SidePlace.academy} — one line per entry, nothing else changes:
//   for (final f in kLearnSideFeatures) SideFeatures.register(SideFeature(id: f.id, sides: {f.side == 'ja' ? AppSide.ja : AppSide.fa},
//       route: f.route, titleFa: f.title, titleJa: f.title, subtitleFa: f.subtitle, subtitleJa: f.subtitle,
//       places: {SidePlace.academy}, glyphFa: f.glyph));
// The twin of each feature on the other side is named in [twin] (parity checklist: docs/ACADEMY_PARITY.md).
class LearnSideFeature {
  const LearnSideFeature(this.id, this.side, this.route, this.glyph, this.title, this.subtitle, {this.twin, this.ready = true});
  final String id;

  /// 'fa' (Persian speaker learning Japanese) or 'ja' (Japanese speaker learning Persian).
  final String side;
  final String route, glyph;

  /// In the side's own language only (Persian for fa, Japanese with 《》 ruby for ja).
  final String title, subtitle;

  /// id of the matching feature on the other side.
  final String? twin;

  /// false = planned; the hub hides it until its route exists in kLearnScreens.
  final bool ready;
}

const kLearnSideFeatures = <LearnSideFeature>[
  // ── Persian-speaker side (learns Japanese)
  LearnSideFeature('fa.kana', 'fa', '/academy/hiragana', 'あ', 'هیراگانا، کاتاکانا و کانجی', 'شکل حروف، ترتیب خط، تمرین نوشتن (بخش قدیمی آکادمی)', twin: 'ja.alphabet'),
  LearnSideFeature('fa.particles', 'fa', '/learn/particles', 'は', 'حروف اضافه (助詞)', 'کاربرد، مقایسه، اشتباه‌های رایج، تمرین', twin: 'ja.preps'),
  LearnSideFeature('fa.verbs', 'fa', '/learn/verbs', '活', 'فعل‌ها و زمان‌ها', 'صرف‌کننده، درس زمان و نمود، تمرین', twin: 'ja.faverbs'),
  LearnSideFeature('fa.keigo', 'fa', '/learn/keigo', '敬', 'کِیگو (زبان احترام)', 'پنج نوع، فعل‌های ویژه، جمله‌های اداری، تمرین', twin: 'ja.politeness'),
  LearnSideFeature('fa.culture', 'fa', '/learn/culture', '橋', 'پل فرهنگی ایران ⇄ ژاپن', 'تعارف، صدا زدن، رسمی/خودمانی، آداب', twin: 'ja.culture'),
  LearnSideFeature('fa.ency', 'fa', '/learn/ency', '百', 'دانشنامه', 'غذا، نوشیدنی، طب سنتی، دخانیات؛ باورها جدا', twin: 'ja.ency'),
  LearnSideFeature('fa.exams', 'fa', '/learn/exams', '試', 'آزمون‌های مرحله‌ای و تمرینیِ JLPT', 'N5 تا N1 از محتوای برنامه', twin: 'ja.exams'),
  // ── Japanese-speaker side (learns Persian)
  LearnSideFeature('ja.culture', 'ja', '/ja/learn/culture', '橋', 'イランと日本《にほん》の文化《ぶんか》', 'タアーロフ、よび方、ていねいさ、マナー', twin: 'fa.culture'),
  LearnSideFeature('ja.ency', 'ja', '/ja/learn/ency', '百', 'イラン百科《ひゃっか》', '料理《りょうり》、お茶、伝統《でんとう》の薬《くすり》、たばこ', twin: 'fa.ency'),
  LearnSideFeature('ja.alphabet', 'ja', '/ja/learn/alphabet', 'ا', 'ペルシア文字《もじ》', '文字の形、書き順アニメ、練習', twin: 'fa.kana'),
  LearnSideFeature('ja.writing', 'ja', '/ja/learn/writing', 'ـِ', '書《か》き方《かた》のきまり', '母音記号、タシュディード、エザーフェ、ZWNJ…', twin: 'fa.kana'),
  LearnSideFeature('ja.preps', 'ja', '/ja/learn/preps', 'را', '前置詞《ぜんちし》と「را」「که」', 'به، از، با、目的語の را、関係詞の که', twin: 'fa.particles', ready: false),
  LearnSideFeature('ja.faverbs', 'ja', '/ja/learn/verbs', 'فعل', 'ペルシア語の動詞《どうし》', '活用表《かつようひょう》（書き言葉・話し言葉）', twin: 'fa.verbs'),
  LearnSideFeature('ja.politeness', 'ja', '/ja/learn/taarof', 'تعارف', 'ていねいな言《い》い方《かた》とタアーロフ', 'ショマー／トー、決まり文句', twin: 'fa.keigo'),
  LearnSideFeature('ja.exams', 'ja', '/ja/learn/exams', '試', 'ペルシア語テスト', 'レベル別《べつ》の練習テスト', twin: 'fa.exams'),
];

List<LearnSideFeature> learnFeaturesFor(String side) => [for (final f in kLearnSideFeatures) if (f.side == side) f];
