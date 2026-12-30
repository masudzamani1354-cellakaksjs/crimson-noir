// «کشوهای جدا»: which side each Academy feature belongs to. Two fully separate sides:
//   fa — a Persian speaker learning Japanese (Persian UI, RTL), routes /learn/...
//   ja — a Japanese speaker learning Persian (Japanese UI with furigana, LTR), routes /ja/learn/...
// No Academy screen serves both sides and none has a direction switch. Every entry is registered with the app-wide
// side API (core/mode/app_side.dart) by [learnSideFeatures] (called from registerBuiltInSideFeatures), so the
// router sends a route of the other side back to '/'. They carry no SidePlace: the Persian side's Academy shows
// them in LearnHubSection, the Japanese side's Academy in LearnHubSectionJa — each list exactly once.
// The twin of each feature on the other side is named in [twin] (parity checklist: docs/ACADEMY_PARITY.md).
import 'package:flutter/material.dart' show Icons;

import '../../core/mode/app_side.dart';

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
  LearnSideFeature('fa.culture', 'fa', '/learn/culture', '橋', 'پل فرهنگی ایران و ژاپن', 'تعارف، صدا زدن، رسمی/خودمانی، آداب', twin: 'ja.culture'),
  LearnSideFeature('fa.ency', 'fa', '/learn/ency', '百', 'دانشنامه', 'غذا، نوشیدنی، طب سنتی، دخانیات؛ باورها جدا', twin: 'ja.ency'),
  LearnSideFeature('fa.exams', 'fa', '/learn/exams', '試', 'آزمون‌های مرحله‌ای و تمرینیِ JLPT', 'N5 تا N1 از محتوای برنامه', twin: 'ja.exams'),
  // ── Japanese-speaker side (learns Persian)
  LearnSideFeature('ja.culture', 'ja', '/ja/learn/culture', '橋', 'イランと日本《にほん》の文化《ぶんか》', 'タアーロフ、よび方、ていねいさ、マナー', twin: 'fa.culture'),
  LearnSideFeature('ja.ency', 'ja', '/ja/learn/ency', '百', 'イラン百科《ひゃっか》', '料理《りょうり》、お茶、伝統《でんとう》の薬《くすり》、たばこ', twin: 'fa.ency'),
  LearnSideFeature('ja.alphabet', 'ja', '/ja/learn/alphabet', 'ا', 'ペルシア文字《もじ》', '文字の形、書き順アニメ、練習', twin: 'fa.kana'),
  LearnSideFeature('ja.writing', 'ja', '/ja/learn/writing', 'ـِ', '書《か》き方《かた》のきまり', '母音記号、タシュディード、エザーフェ、ZWNJ…', twin: 'fa.kana'),
  LearnSideFeature('ja.preps', 'ja', '/ja/learn/preps', 'را', '前置詞《ぜんちし》と「ラー」「ケ」', 'ベ・アズ・バーなど、目的語《もくてきご》のしるしのラー、文《ぶん》をつなぐケ（練習《れんしゅう》つき）', twin: 'fa.particles'),
  LearnSideFeature('ja.grammar', 'ja', '/ja/learn/grammar', 'دستور', 'ペルシア語の文法《ぶんぽう》', '初級《しょきゅう》・中級《ちゅうきゅう》・上級《じょうきゅう》の文法と練習問題《れんしゅうもんだい》', twin: 'fa.verbs'),
  LearnSideFeature('ja.faverbs', 'ja', '/ja/learn/verbs', 'فعل', 'ペルシア語の動詞《どうし》', '活用表《かつようひょう》（書き言葉・話し言葉）', twin: 'fa.verbs'),
  LearnSideFeature('ja.politeness', 'ja', '/ja/learn/taarof', 'تعارف', 'ていねいな言《い》い方《かた》とタアーロフ', 'ショマー／トー、決まり文句、場面《ばめん》の練習', twin: 'fa.keigo'),
  LearnSideFeature('ja.exams', 'ja', '/ja/learn/exams', '試', 'ペルシア語テスト', 'レベル別《べつ》の練習テスト', twin: 'fa.exams'),
  LearnSideFeature('ja.phrases', 'ja', '/ja/learn/phrases', 'سفر', '旅行《りょこう》のペルシア語', '空港《くうこう》・タクシー・バザール・家にまねかれて…（音声《おんせい》つき）', twin: 'phrasebook'),
  LearnSideFeature('ja.dialogues', 'ja', '/ja/learn/dialogues', 'گفتگو', 'ペルシア語の会話《かいわ》', 'イランでよくある場面《ばめん》の短い会話（男女《だんじょ》の声）', twin: 'dialogues'),
  LearnSideFeature('ja.writequiz', 'ja', '/ja/learn/write-quiz', 'ب', '文字《もじ》を書《か》くテスト', '音《おと》を聞いて文字を書く・なぞりの点数《てんすう》', twin: 'fa.kana'),
];

List<LearnSideFeature> learnFeaturesFor(String side) => [for (final f in kLearnSideFeatures) if (f.side == side) f];

/// The registry as SideFeatures (route ownership per side; no SidePlace, see the note at the top). The Persian
/// side's kana entry is skipped: its route belongs to the built-in 'hiragana' feature.
List<SideFeature> learnSideFeatures() => [
      for (final f in kLearnSideFeatures)
        if (f.ready && f.id != 'fa.kana')
          SideFeature(
            id: 'learn.${f.id}',
            sides: {f.side == 'ja' ? AppSide.ja : AppSide.fa},
            route: f.route,
            titleFa: f.side == 'fa' ? f.title : '',
            subtitleFa: f.side == 'fa' ? f.subtitle : '',
            titleJa: f.side == 'ja' ? f.title : '',
            subtitleJa: f.side == 'ja' ? f.subtitle : '',
            places: const {},
            icon: Icons.school_rounded,
            glyphFa: f.glyph,
          ),
      // Cooking «آشپزی ژاپنی» / 「イラン料理」: opened from the Academy top tile and the culture bridge, not listed in
      // the hub; registered so each side's route belongs to that side only (the router sends the other side home).
      const SideFeature(id: 'learn.fa.cooking', sides: {AppSide.fa}, route: '/learn/cooking', titleFa: 'آشپزی ژاپنی', titleJa: '', places: {}, icon: Icons.ramen_dining_rounded),
      const SideFeature(id: 'learn.ja.cooking', sides: {AppSide.ja}, route: '/ja/learn/cooking', titleFa: '', titleJa: 'イラン料理《りょうり》', places: {}, icon: Icons.ramen_dining_rounded),
    ];
