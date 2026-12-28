// Which feature belongs to which side (see app_side.dart). Home, the Academy hub and the router read this list.
// A feature that only teaches Japanese (kana writing, Japanese grammar, the Japanese slang pack…) is on the
// Persian-speaker side; one that teaches Persian is on the Japanese-speaker side; tools that work for both
// (translator, conversation, dictionary, flashcards…) are on both, and their screens follow the side.
import 'package:flutter/material.dart';

import '../../features/learn/learn_sides.dart' show learnSideFeatures;
import 'app_side.dart';

const _fa = {AppSide.fa};
const _both = {AppSide.fa, AppSide.ja};
const _homeAcademy = {SidePlace.home, SidePlace.academy};

/// Built-in features, in Home order.
const List<SideFeature> builtInSideFeatures = [
  SideFeature(
    id: 'conversation',
    sides: _both,
    route: '/conversation',
    titleFa: 'مکالمه',
    subtitleFa: 'حرف زدن با ژاپنی‌ها، تایپ یا صدا',
    titleJa: '会話《かいわ》',
    subtitleJa: 'ペルシア語《ご》を話《はな》す人《ひと》と話《はな》す・文字《もじ》でも声《こえ》でも',
    icon: Icons.record_voice_over_rounded,
  ),
  SideFeature(
    id: 'phrasebook',
    sides: _fa,
    route: '/phrasebook',
    titleFa: 'کتابچه‌ی سفر',
    subtitleFa: '۲۵۶ جمله‌ی آماده، آفلاین',
    titleJa: '旅行《りょこう》フレーズ',
    icon: Icons.luggage_rounded,
    places: _homeAcademy,
  ),
  SideFeature(
    id: 'dialogues',
    sides: _fa,
    route: '/dialogues',
    titleFa: 'دیالوگ و داستان',
    subtitleFa: 'چند شخصیت، تخیلی با افکت',
    titleJa: '会話劇',
    icon: Icons.theater_comedy_rounded,
    places: _homeAcademy,
  ),
  SideFeature(
    id: 'grammar',
    sides: _fa,
    route: '/grammar',
    titleFa: 'گرامر ژاپنی',
    subtitleFa: 'JLPT N5 تا N1',
    titleJa: '日本語《にほんご》の文法《ぶんぽう》',
    glyphFa: '文',
    places: _homeAcademy,
  ),
  SideFeature(
    id: 'my-sentence',
    sides: _fa,
    route: '/my-sentence',
    titleFa: 'جمله‌ی خودم',
    subtitleFa: 'دستور زبان، تلفظ و تمرین',
    titleJa: 'じぶんの文《ぶん》',
    icon: Icons.school_rounded,
    places: _homeAcademy,
  ),
  SideFeature(
    id: 'slang',
    sides: _both,
    route: '/slang',
    titleFa: 'اصطلاحات',
    subtitleFa: 'عامیانه، جوونانه و فحش ژاپنی، بدون سانسور',
    titleJa: 'ペルシア語《ご》のスラング',
    subtitleJa: '若者《わかもの》ことば・くだけた言葉《ことば》・悪口《わるくち》（そのまま）',
    glyphFa: '俗',
    glyphJa: 'خ',
    places: _homeAcademy,
  ),
  SideFeature(
    id: 'kinaye',
    sides: _both,
    route: '/kinaye',
    titleFa: 'کنایه',
    subtitleFa: 'معنی کلمه‌به‌کلمه و معنی واقعی، ژاپنی',
    titleJa: 'ペルシア語《ご》の慣用句《かんようく》',
    subtitleJa: '言葉《ことば》どおりの意味《いみ》と本当《ほんとう》の意味《いみ》',
    glyphFa: '慣',
    glyphJa: 'ک',
    places: {SidePlace.academy},
  ),
  SideFeature(
    id: 'proverbs',
    sides: _both,
    route: '/proverbs',
    titleFa: 'ضرب‌المثل',
    subtitleFa: 'ضرب‌المثل و چهارکانجی ژاپنی، با مثل همسان فارسی',
    titleJa: 'ペルシア語《ご》のことわざ',
    subtitleJa: '意味《いみ》・例文《れいぶん》・近《ちか》い日本語《にほんご》のことわざ',
    glyphFa: '諺',
    glyphJa: 'م',
    places: {SidePlace.academy},
  ),
  // Everyday laws for residents and visitors: the Persian side reads Japan's laws (in Persian, with Iran's rule as a
  // comparison); the Japanese side reads Iran's laws (in Japanese with furigana, with Japan's rule as a comparison).
  SideFeature(
    id: 'laws',
    sides: _fa,
    route: '/laws',
    titleFa: 'قوانین ژاپن',
    subtitleFa: 'ویزا، کار، رانندگی، الکل، پلیس… به زبان ساده، با مقایسه با ایران',
    titleJa: '日本《にほん》の法律《ほうりつ》',
    icon: Icons.gavel_rounded,
    places: _homeAcademy,
  ),
  SideFeature(
    id: 'laws-ja',
    sides: {AppSide.ja},
    route: '/ja/laws',
    titleFa: 'قوانین ایران',
    titleJa: 'イランの法律《ほうりつ》',
    subtitleJa: 'ビザ・お酒《さけ》・服装《ふくそう》・警察《けいさつ》… 日本《にほん》とのちがいも',
    icon: Icons.gavel_rounded,
    places: _homeAcademy,
  ),
  SideFeature(
    id: 'manga',
    sides: _fa,
    route: '/manga',
    titleFa: 'مانگا و داستان',
    subtitleFa: 'دیالوگ، لحن، القاب',
    titleJa: 'マンガ',
    icon: Icons.auto_stories_rounded,
  ),
  SideFeature(
    id: 'dictionary',
    sides: _both,
    route: '/dictionary',
    titleFa: 'واژه‌نامه',
    subtitleFa: 'کانجی، کانا، روماجی',
    titleJa: '辞書《じしょ》',
    subtitleJa: 'ペルシア語《ご》で引《ひ》ける・意味《いみ》は日本語《にほんご》',
    icon: Icons.menu_book_rounded,
    push: false,
  ),
  SideFeature(
    id: 'hiragana',
    sides: _fa,
    route: '/academy/hiragana',
    titleFa: 'هیراگانا',
    subtitleFa: 'ترتیب خطوط و تمرین',
    titleJa: 'ひらがな',
    glyphFa: 'あ',
    push: false,
  ),
  SideFeature(
    id: 'katakana',
    sides: _fa,
    route: '/academy/katakana',
    titleFa: 'کاتاکانا',
    subtitleFa: 'ترتیب خطوط و تمرین',
    titleJa: 'カタカナ',
    glyphFa: 'ア',
    push: false,
  ),
  SideFeature(
    id: 'kanji',
    sides: _fa,
    route: '/academy/kanji',
    titleFa: 'کانجی',
    subtitleFa: 'معنی، خوانش، JLPT',
    titleJa: '漢字《かんじ》',
    glyphFa: '漢',
    push: false,
  ),
  SideFeature(
    id: 'writing',
    sides: _fa,
    route: '/academy/practice',
    titleFa: 'تمرین نگارش',
    subtitleFa: 'با انگشت بنویسید',
    titleJa: '書《か》く練習《れんしゅう》',
    glyphFa: '筆',
    push: false,
  ),
  SideFeature(
    id: 'study',
    sides: _both,
    route: '/study',
    titleFa: 'ابزارهای یادگیری',
    subtitleFa: 'ترجمه‌ی دوتکه، فوریگانا، معنای عمیق، کارت مرور، لحن، دی‌ان‌ای جمله',
    titleJa: '学習《がくしゅう》ツール',
    subtitleJa: '対訳《たいやく》・母音記号・深《ふか》い意味《いみ》・単語《たんご》カード・トーン・文《ぶん》のしくみ',
    icon: Icons.auto_awesome_rounded,
    glyphJa: '学',
    places: _homeAcademy,
  ),
  SideFeature(
    id: 'vocabulary',
    sides: _both,
    route: '/vocabulary',
    titleFa: 'واژگان من',
    subtitleFa: 'واژه‌های ذخیره‌شده',
    titleJa: 'わたしの単語《たんご》',
    subtitleJa: '保存《ほぞん》した言葉《ことば》',
    icon: Icons.bookmarks_rounded,
  ),
  SideFeature(
    id: 'favorites',
    sides: _both,
    route: '/favorites',
    titleFa: 'علاقه‌مندی‌ها',
    subtitleFa: 'ترجمه‌های نشان‌شده',
    titleJa: 'お気《き》に入《い》り',
    subtitleJa: '印《しるし》をつけた翻訳《ほんやく》',
    icon: Icons.favorite_rounded,
  ),
  SideFeature(
    id: 'reports',
    sides: _both,
    route: '/reports',
    titleFa: 'گزارش‌ها',
    subtitleFa: 'وضعیت هوش مصنوعی',
    titleJa: 'レポート',
    subtitleJa: 'AIの調子《ちょうし》',
    icon: Icons.monitor_heart_rounded,
  ),
  SideFeature(
    id: 'voice',
    sides: _both,
    route: '/voice',
    titleFa: 'صدا',
    subtitleFa: 'صداها، حالت‌ها، افکت‌ها',
    titleJa: '声《こえ》',
    subtitleJa: '声《こえ》の種類《しゅるい》と話《はな》し方《かた》',
    icon: Icons.graphic_eq_rounded,
  ),
  SideFeature(
    id: 'settings',
    sides: _both,
    route: '/settings',
    titleFa: 'تنظیمات',
    subtitleFa: 'زبان من، سرور، حافظه',
    titleJa: '設定《せってい》',
    subtitleJa: 'わたしの言葉《ことば》・サーバー・保存《ほぞん》',
    icon: Icons.tune_rounded,
  ),
];

bool _registered = false;

/// Registers [builtInSideFeatures] once (main() and tests call it; feature branches add their own after it).
void registerBuiltInSideFeatures() {
  if (_registered) return;
  _registered = true;
  SideFeatures.registerAll(builtInSideFeatures);
  // Academy lessons and tests (features/learn): route ownership per side; listed by LearnHubSection(Ja).
  SideFeatures.registerAll(learnSideFeatures());
}
