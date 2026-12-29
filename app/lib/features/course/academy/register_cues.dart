// «رسمی یا محاوره؟ / ていねい？くだけた？» — whether a lesson line is polite/written or casual/spoken, decided ONLY
// when the line itself shows it for certain (otherwise the line is not used for this exercise, never guessed):
//   Japanese (Persian side): the sentence ends in the polite です／ます family → polite («مؤدبانه»); it ends in plain
//     だ, a plain ない-form or a plain verb/adjective the pack itself marks, or the pack's meaning says «دوستانه»
//     (friendly) → casual. Sentence-final particles (か・ね・よ・な) are looked through. Greetings and である
//     (written style, neither) are left out. Source of the rule: 敬語の指針（文化審議会答申 2007）— the です・ます
//     forms are 丁寧語 by definition.
//   Persian (Japanese side): the written/spoken pairs the Persian course teaches (fa_course «書き言葉と話し言葉»):
//     است／آن／را／می‌روم／می‌گویم／نان／خانه are the written forms, ـه／اون／رو／می‌رم／می‌گم／نون／خونه the Tehrani
//     spoken ones; or the pack's meaning says ていねい／書き言葉 vs くだけた／口語／話し言葉.
import '../course_model.dart';

enum Register { polite, casual }

class RegisterCue {
  const RegisterCue(this.register, this.basisFa, this.basisJa);
  final Register register;

  /// Why (shown after the answer), in Persian (Persian side) and Japanese (Japanese side).
  final String basisFa, basisJa;
}

final RegExp _jaPolite = RegExp(r'(です|ます|ました|ません|ませんでした|ましょう|でした|ください|ございます|いたします)$');
const _jaParticles = {'か', 'ね', 'よ', 'な', 'わ', 'の', 'よね', 'かな'};
final RegExp _punct = RegExp(r'^[。、！？「」…〜.,!?،؟!]+$');

const faWritten = {'است', 'آن', 'را', 'می‌روم', 'می‌گویم', 'نان', 'خانه'};
const faSpoken = {'اون', 'رو', 'می‌رم', 'می‌گم', 'نون', 'خونه'};

String _faWord(String w) => w.replaceAll(RegExp(r'[.،,!?؟«»:؛]'), '').replaceAll('\u064A', '\u06CC').replaceAll('\u0643', '\u06A9').trim();

/// The register a line shows for certain, or null.
RegisterCue? registerOf(CItem it) {
  final m = it.meaning;
  final targetJa = it.kana != null || (it.tokens.isNotEmpty && it.tokens.first is List);
  if (targetJa) {
    if (m.contains('(دوستانه)') || m.contains('(خودمانی)')) return const RegisterCue(Register.casual, 'در خود درس «دوستانه» علامت خورده است.', '');
    if (m.contains('(مؤدبانه)') || m.contains('(رسمی)')) return const RegisterCue(Register.polite, 'در خود درس «مؤدبانه/رسمی» علامت خورده است.', '');
    if (it.isWord) return null;
    final toks = <String>[for (final t in it.tokens) if (t is List && !_punct.hasMatch('${t[0]}')) '${t[0]}'];
    while (toks.isNotEmpty && _jaParticles.contains(toks.last)) {
      toks.removeLast();
    }
    if (toks.length < 2) return null; // greetings / one word: no clear sign
    final last = toks.last;
    if (last == 'である' || last.endsWith('である')) return null;
    if (_jaPolite.hasMatch(last)) return RegisterCue(Register.polite, 'جمله با «$last» تمام می‌شود؛ خانواده‌ی です／ます یعنی مؤدبانه (丁寧語).', '');
    if (last == 'だ' || (last.endsWith('ない') && last.length >= 3)) return RegisterCue(Register.casual, 'جمله با «$last» تمام می‌شود، بدون です／ます؛ یعنی حالت ساده و دوستانه.', '');
    return null;
  }
  // Persian target (Japanese side)
  if (m.contains('ていねい') || m.contains('書き言葉')) return const RegisterCue(Register.polite, '', 'レッスンの説明《せつめい》に「ていねい／書《か》き言葉《ことば》」とあります。');
  if (m.contains('くだけた') || m.contains('口語') || m.contains('話し言葉')) return const RegisterCue(Register.casual, '', 'レッスンの説明《せつめい》に「くだけた／話《はな》し言葉《ことば》」とあります。');
  final words = [for (final w in it.text.split(RegExp(r'\s+'))) _faWord(w)];
  final w = words.where(faWritten.contains).toList();
  final s = words.where(faSpoken.contains).toList();
  if (w.isNotEmpty && s.isEmpty) return RegisterCue(Register.polite, '', '「${w.first}」は書《か》き言葉《ことば》の形《かたち》です（話《はな》し言葉《ことば》では別《べつ》の形《かたち》）。');
  if (s.isNotEmpty && w.isEmpty) return RegisterCue(Register.casual, '', '「${s.first}」はテヘランの話《はな》し言葉《ことば》の形《かたち》です。');
  return null;
}
