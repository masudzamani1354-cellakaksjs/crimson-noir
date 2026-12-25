import '../../romaji/kana_hepburn.dart';

/// Gojūon tables. Each row lists hiragana cells (null = empty slot); katakana is derived.
class KanaSection {
  const KanaSection(this.titleFa, this.subtitleFa, this.rows, {this.columns = 5});
  final String titleFa;
  final String subtitleFa;
  final List<List<String?>> rows;
  final int columns;
}

const List<KanaSection> kanaSections = [
  KanaSection('حروف پایه (گوجوئون)', 'پنج صدای اصلی و ردیف‌های همخوان', [
    ['あ', 'い', 'う', 'え', 'お'],
    ['か', 'き', 'く', 'け', 'こ'],
    ['さ', 'し', 'す', 'せ', 'そ'],
    ['た', 'ち', 'つ', 'て', 'と'],
    ['な', 'に', 'ぬ', 'ね', 'の'],
    ['は', 'ひ', 'ふ', 'へ', 'ほ'],
    ['ま', 'み', 'む', 'め', 'も'],
    ['や', null, 'ゆ', null, 'よ'],
    ['ら', 'り', 'る', 'れ', 'ろ'],
    ['わ', null, null, null, 'を'],
    ['ん', null, null, null, null],
  ]),
  KanaSection('دکوتن و هاندکوتن', 'با دو خط کوچک (゛) صدا «واک‌دار» می‌شود و با دایرهٔ کوچک (゜) صدای «پ» می‌دهد', [
    ['が', 'ぎ', 'ぐ', 'げ', 'ご'],
    ['ざ', 'じ', 'ず', 'ぜ', 'ぞ'],
    ['だ', 'ぢ', 'づ', 'で', 'ど'],
    ['ば', 'び', 'ぶ', 'べ', 'ぼ'],
    ['ぱ', 'ぴ', 'ぷ', 'ぺ', 'ぽ'],
  ]),
  KanaSection('یوئون (ترکیبی)', 'یک حرف «ـی» + ゃ/ゅ/ょ کوچک = یک هجا', [
    ['きゃ', 'きゅ', 'きょ'],
    ['しゃ', 'しゅ', 'しょ'],
    ['ちゃ', 'ちゅ', 'ちょ'],
    ['にゃ', 'にゅ', 'にょ'],
    ['ひゃ', 'ひゅ', 'ひょ'],
    ['みゃ', 'みゅ', 'みょ'],
    ['りゃ', 'りゅ', 'りょ'],
    ['ぎゃ', 'ぎゅ', 'ぎょ'],
    ['じゃ', 'じゅ', 'じょ'],
    ['びゃ', 'びゅ', 'びょ'],
    ['ぴゃ', 'ぴゅ', 'ぴょ'],
  ], columns: 3),
];

/// Small っ (doubles the next consonant) and, for katakana, the long-vowel mark ー.
const List<String> kanaSpecialsHiragana = ['っ'];
const List<String> kanaSpecialsKatakana = ['ッ', 'ー'];

/// Extra katakana-only combinations used for foreign words.
const List<List<String?>> katakanaExtended = [
  ['ファ', 'フィ', null, 'フェ', 'フォ'],
  ['ヴァ', 'ヴィ', 'ヴ', 'ヴェ', 'ヴォ'],
  [null, 'ティ', 'トゥ', null, null],
  [null, 'ディ', 'ドゥ', null, null],
  [null, 'ウィ', null, 'ウェ', 'ウォ'],
  ['シェ', 'ジェ', 'チェ', null, null],
];

String kanaForScript(String hira, String script) => script == 'katakana' ? toKatakana(hira) : hira;

String kanaRomaji(String kana) => kanaToHepburn(kana) ?? '';

/// Persian tips shown on a kana's detail page (only facts, no invented mnemonics).
String? kanaTipFa(String kana) {
  final h = toHiragana(kana);
  const tips = {
    'し': 'در هپبورن «shi» نوشته می‌شود (نه si).',
    'ち': 'در هپبورن «chi» نوشته می‌شود (نه ti).',
    'つ': 'در هپبورن «tsu» نوشته می‌شود؛ صدایی بین «ت» و «س».',
    'ふ': 'در هپبورن «fu»؛ صدایی بین «ف» و «ه» با لب‌های نیمه‌باز.',
    'を': 'تلفظ «o» است و تقریباً فقط به‌عنوان حرف اضافهٔ مفعولی به کار می‌رود.',
    'は': 'وقتی حرف اضافهٔ موضوع (topic) باشد «wa» خوانده می‌شود.',
    'へ': 'وقتی حرف اضافهٔ جهت باشد «e» خوانده می‌شود.',
    'ん': 'تنها حرفی که فقط همخوان است؛ پیش از صدادار یا y در روماجی با آپاستروف می‌آید: n\'.',
    'ぢ': 'هم‌صدای じ (ji) است و کمتر به کار می‌رود.',
    'づ': 'هم‌صدای ず (zu) است و کمتر به کار می‌رود.',
  };
  return tips[h];
}
