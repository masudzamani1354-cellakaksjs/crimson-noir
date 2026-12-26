// PRODUCT RULE (2026-12-26, firm): no voice, style or preset may combine a minor / school-age character with a
// seductive style. A seductive style (VOICEVOX's native 「セクシー」, the app's «اغواگر» preset `sultry`) is offered
// ONLY on a speaker that is officially an adult on its official VOICEVOX character profile
// (https://voicevox.hiroshiba.jp/dormitory/<id>/, read 2026-12-26). A speaker with no stated age, an age under 18,
// a student (高校 / 高等部 / 学生), or a voice the official page describes as a child's (少年 / 少女) is NOT an adult
// here, and a speaker missing from [kOfficialProfiles] is never an adult. Mirror for the bundled data:
// data/voice/voices_src.py (OFFICIAL_ADULT); the generated voices.json carries `official_adult` per slot.

/// One character's official profile line (as printed on its VOICEVOX dormitory page) and the rule's verdict.
class OfficialProfile {
  const OfficialProfile(this.age, {this.adult = false, this.student = false, this.under18 = false});

  /// The official age text, verbatim ('' when the page gives none).
  final String age;

  /// True only for an officially adult speaker (see the rule above).
  final bool adult;

  /// The official profile calls the character a student.
  final bool student;

  /// The official age is under 18 (or its stated looks are).
  final bool under18;
}

/// Every VOICEVOX character the app can offer, with its official age. Adults: 18+ stated, not a student, not a
/// child's voice.
const Map<String, OfficialProfile> kOfficialProfiles = {
  '四国めたん': OfficialProfile('17 歳 (高等部二年生)', student: true, under18: true),
  'ずんだもん': OfficialProfile(''), // ずんだ餅の精, no age
  '春日部つむぎ': OfficialProfile('18 歳 (埼玉県内の高校に通う)', student: true),
  '雨晴はう': OfficialProfile(''),
  '波音リツ': OfficialProfile('6 歳', under18: true),
  '玄野武宏': OfficialProfile('20代前後'), // "around twenty": not stated as 18+
  '白上虎太郎': OfficialProfile('18 歳'), // voice: 声変わり直後の少年の声 (a boy's voice)
  '青山龍星': OfficialProfile('24 歳', adult: true),
  '冥鳴ひまり': OfficialProfile('18 歳', adult: true),
  '九州そら': OfficialProfile('0 歳 (外見年齢は17歳)', under18: true),
  '剣崎雌雄': OfficialProfile('3600 歳', adult: true),
  'WhiteCUL': OfficialProfile('20 歳', adult: true),
  '後鬼': OfficialProfile('少なくとも1300歳以上', adult: true),
  'ちび式じい': OfficialProfile(''), // 妖精, no age
  '櫻歌ミコ': OfficialProfile('3.5 歳', under18: true),
  '小夜/SAYO': OfficialProfile(''),
  'ナースロボ＿タイプＴ': OfficialProfile('五ヶ月 (人格は少女)', under18: true),
  '†聖騎士 紅桜†': OfficialProfile('永遠ノLv.14', under18: true),
  '雀松朱司': OfficialProfile('26 歳', adult: true),
  '麒ヶ島宗麟': OfficialProfile('50 歳（見た目年齢）', adult: true),
  '春歌ナナ': OfficialProfile('10 歳', under18: true),
  '猫使アル': OfficialProfile('外見年齢10代前半', under18: true),
  '猫使ビィ': OfficialProfile('外見年齢10代前半', under18: true),
  '中国うさぎ': OfficialProfile('14 歳', under18: true),
  '栗田まろん': OfficialProfile('(男子高生)', student: true),
  'あいえるたん': OfficialProfile('16 歳 (女子高生)', student: true, under18: true),
  '満別花丸': OfficialProfile(''),
  '琴詠ニア': OfficialProfile(''),
  'Voidoll': OfficialProfile('？？？'),
  'ぞん子': OfficialProfile(''),
  '中部つるぎ': OfficialProfile(''),
  '離途': OfficialProfile('不明'),
  '黒沢冴白': OfficialProfile('18 歳', adult: true),
  'ユーレイちゃん': OfficialProfile('かなり生きてます'),
  '東北ずん子': OfficialProfile('17歳', under18: true),
  '東北きりたん': OfficialProfile('11歳', under18: true),
  '東北イタコ': OfficialProfile('19歳', adult: true),
  'あんこもん': OfficialProfile(''),
  '夜語トバリ': OfficialProfile('16歳 (高校2年生)', student: true, under18: true),
  '暁記ミタマ': OfficialProfile('不詳'),
  '里石ユカ': OfficialProfile('17歳', under18: true),
  'ブイブイ・コバコ': OfficialProfile(''),
};

/// VOICEVOX style names that are seductive.
const Set<String> kSeductiveStyleNames = {'セクシー'};

/// App emotion presets that are seductive.
const Set<String> kSeductiveEmotions = {'sultry'};

bool isOfficialAdult(String speaker) => kOfficialProfiles[speaker]?.adult ?? false;

/// A native style of [speaker] may be offered (seductive styles only on official adults).
bool styleAllowed(String speaker, String styleName) => !kSeductiveStyleNames.contains(styleName) || isOfficialAdult(speaker);

/// An emotion preset may be applied to [speaker] (seductive presets only on official adults).
bool emotionAllowed(String speaker, String emotion) => !kSeductiveEmotions.contains(emotion) || isOfficialAdult(speaker);
