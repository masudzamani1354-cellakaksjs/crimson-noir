// Pronunciation for the writing Academy (user feedback 2026-12-25): every kana shows its romaji and a
// Persian-letter spelling and can be heard; every kanji reading and example word can be heard.
// Audio always goes through VoiceService (app-wide voice: a downloaded VOICEVOX model when chosen, otherwise the
// bundled kana clip, otherwise on-device synthesis / the phone's Japanese TTS). A button is never silent: when
// nothing can play, a Persian hint says how to get a voice.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/theme.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/voice_picker.dart';
import '../../romaji/kana_hepburn.dart';

// ---------------------------------------------------------------------------------------------
// Persian letters

const Map<String, String> _consFa = {
  '': '',
  'k': 'ک',
  'g': 'گ',
  's': 'س',
  'sh': 'ش',
  'z': 'ز',
  'j': 'ج',
  't': 'ت',
  'ch': 'چ',
  'ts': 'تس',
  'd': 'د',
  'n': 'ن',
  'h': 'ه',
  'f': 'ف',
  'b': 'ب',
  'p': 'پ',
  'm': 'م',
  'y': 'ی',
  'r': 'ر',
  'w': 'و',
  'v': 'و',
};

/// Vowel spelled after a consonant, and alone at the start of a word.
const Map<String, (String, String)> _vowFa = {
  'a': ('ا', 'آ'),
  'i': ('ی', 'ای'),
  'u': ('و', 'او'),
  'e': ('ِ', 'اِ'),
  'o': ('ُ', 'اُ'),
};

const _longMark = {'ā': 'a', 'ī': 'i', 'ū': 'u', 'ē': 'e', 'ō': 'o'};

/// Hepburn romaji (as written by the app's romaji engine) → a Persian-letter guide to the sound.
/// a = ا، i = ی، u = و، e = ـِ (کسره)، o = ـُ (ضمه). Long vowels (ā ō …) are written twice; a doubled consonant
/// (っ: kitte) keeps the consonant twice. Returns '' for text it cannot spell (never a guess).
String romajiToPersian(String romaji) {
  final s = romaji.toLowerCase().replaceAll('-', ' ');
  final out = StringBuffer();
  var i = 0;
  const consOrder = ['sh', 'ch', 'ts', 'k', 'g', 's', 'z', 'j', 't', 'd', 'n', 'h', 'f', 'b', 'p', 'm', 'y', 'r', 'w', 'v'];
  while (i < s.length) {
    final c = s[i];
    if (c == ' ') {
      out.write(' ');
      i++;
      continue;
    }
    if (c == "'") {
      // n' (kon'ya): ん stays separate from the next syllable
      out.write('\u200c');
      i++;
      continue;
    }
    // vowel (possibly long)
    final long = _longMark[c];
    if (_vowFa.containsKey(c) || long != null) {
      final v = long ?? c;
      final (mid, start) = _vowFa[v]!;
      // a vowel at the start of a word (or after ん) carries its own alef; i / u right after another vowel are
      // written ی / و (sensei → سِنسِی, kawaii → کاوایی)
      final afterVowel = i > 0 && 'aiueoāīūēō'.contains(s[i - 1]);
      out.write(afterVowel && v == 'i' ? 'ی' : (afterVowel && v == 'u' ? 'و' : start));
      if (long != null) out.write(v == 'e' ? 'ی' : (v == 'o' ? 'و' : mid));
      i++;
      continue;
    }
    // n before a consonant / at the end = ん
    if (c == 'n' && (i + 1 >= s.length || !'aiueoāīūēōy'.contains(s[i + 1]))) {
      out.write('ن');
      i++;
      continue;
    }
    String? cons;
    for (final k in consOrder) {
      if (s.startsWith(k, i)) {
        cons = k;
        break;
      }
    }
    if (cons == null) return '';
    // a doubled consonant (っ)
    if (i + cons.length < s.length && s[i + cons.length] == cons[0] && cons.length == 1 && cons != 'n') {
      out.write(_consFa[cons]);
      i += 1;
      continue;
    }
    if (cons == 't' && s.startsWith('tch', i)) {
      out.write('ت');
      i += 1;
      continue;
    }
    out.write(_consFa[cons]);
    i += cons.length;
    // consonant + y + vowel (kya, nyu…)
    if (i < s.length && s[i] == 'y' && cons != 'y' && i + 1 < s.length && 'aueoāūēō'.contains(s[i + 1])) {
      out.write('ی');
      i++;
      final v0 = s[i];
      final v = _longMark[v0] ?? v0;
      out.write(v == 'a' ? 'ا' : (v == 'u' ? 'و' : (v == 'o' ? 'ُ' : 'ِ')));
      if (_longMark.containsKey(v0)) out.write(v == 'a' ? 'ا' : (v == 'u' ? 'و' : (v == 'o' ? 'و' : 'ی')));
      i++;
    } else if (i >= s.length || !(_vowFa.containsKey(s[i]) || _longMark.containsKey(s[i]))) {
      // consonant without vowel (not expected in Hepburn except n): leave as is
    } else {
      final v0 = s[i];
      final v = _longMark[v0] ?? v0;
      final (mid, _) = _vowFa[v]!;
      out.write(v == 'e' && _atEnd(s, i + 1) && !_longMark.containsKey(v0) ? 'ه' : mid);
      if (_longMark.containsKey(v0)) out.write(v == 'e' ? 'ی' : (v == 'o' ? 'و' : mid));
      i++;
    }
  }
  return out.toString();
}

bool _atEnd(String s, int i) => i >= s.length || s[i] == ' ';

/// How a kana item is pronounced and what is spoken for it.
class KanaSound {
  const KanaSound({required this.kana, required this.romaji, required this.persian, required this.speak, this.clipId, this.noteFa});
  final String kana;
  final String romaji;
  final String persian;

  /// The text spoken (the kana itself, or an example word for っ / ー, which have no sound alone).
  final String speak;

  /// Bundled clip id (hiragana basic, dakuten and yōon have one; katakana uses the same sound).
  final String? clipId;
  final String? noteFa;
}

/// Bundled kana clips ('kana.か' …): the ids in assets/audio/index_kana.json.
KanaSound kanaSound(String kana) {
  final h = toHiragana(kana);
  if (h == 'っ') {
    final kata = kana != h;
    return KanaSound(
      kana: kana,
      romaji: '(kk, tt, pp…)',
      persian: 'مکث کوتاه؛ همخوانِ بعدی دوبار',
      speak: kata ? 'カップ' : 'きって',
      noteFa: kata ? 'صدای تنها ندارد؛ نمونه: カップ (kappu، فنجان)' : 'صدای تنها ندارد؛ نمونه: きって (kitte، تمبر)',
    );
  }
  if (kana == 'ー') {
    return const KanaSound(
      kana: 'ー',
      romaji: '(ā ī ū ē ō)',
      persian: 'صدادارِ قبلی کشیده می‌شود',
      speak: 'コーヒー',
      noteFa: 'صدای تنها ندارد؛ نمونه: コーヒー (kōhī، قهوه)',
    );
  }
  final ro = kanaToHepburn(kana) ?? '';
  return KanaSound(kana: kana, romaji: ro, persian: romajiToPersian(ro), speak: kana, clipId: 'kana.$h');
}

/// The text spoken for a KANJIDIC reading: okurigana dots and affix dashes removed (た.べる → たべる).
String speakableReading(String r) => r.replaceAll('.', '').replaceAll('-', '').trim();

/// What is spoken for a kanji on its own: its first KANJIDIC2 kun reading, else its first on reading (both
/// from the bundled dictionary, never guessed). null when KANJIDIC2 lists no reading.
String? kanjiSpeakText(List<String> kunyomi, List<String> onyomi) =>
    [...kunyomi, ...onyomi].map(speakableReading).where((r) => r.isNotEmpty).firstOrNull;

/// How an Academy item is heard: a bundled clip, TTS of a known reading, or the Persian no-voice hint.
enum PlayPathKind { clip, tts, hint }

class PlayPath {
  const PlayPath(this.kind, {this.text, this.clipId});
  final PlayPathKind kind;
  final String? text;
  final String? clipId;
}

/// The play path of a kana (clip id when [clipExists] says the bundled clip is there, otherwise TTS of the kana
/// or of its example word). Every kana has one.
PlayPath kanaPlayPath(String kana, {bool Function(String id)? clipExists}) {
  final s = kanaSound(kana);
  if (s.clipId != null && (clipExists?.call(s.clipId!) ?? false)) return PlayPath(PlayPathKind.clip, text: s.speak, clipId: s.clipId);
  if (s.speak.isNotEmpty) return PlayPath(PlayPathKind.tts, text: s.speak);
  return const PlayPath(PlayPathKind.hint);
}

/// The play path of a kanji: TTS of its KANJIDIC2 reading, or (no reading in KANJIDIC2) the Persian hint.
PlayPath kanjiPlayPath(List<String> kunyomi, List<String> onyomi) {
  final t = kanjiSpeakText(kunyomi, onyomi);
  return t == null ? const PlayPath(PlayPathKind.hint) : PlayPath(PlayPathKind.tts, text: t);
}

const noReadingHintFa = 'برای این کانجی در KANJIDIC2 خوانشی نیست؛ چیزی حدس زده نمی‌شود.';

// ---------------------------------------------------------------------------------------------
// Settings

/// «پخش خودکار تلفظ»: speak a kana / kanji when its page opens and after a correct trace (default on).
class AcademyAudioPrefs extends ValueNotifier<bool> {
  AcademyAudioPrefs._() : super(true) {
    unawaited(SharedPreferences.getInstance().then((p) {
      final v = p.getBool(key);
      if (v != null) value = v;
    }).catchError((_) {}));
  }
  static const key = 'academy_autoplay';
  static final AcademyAudioPrefs I = AcademyAudioPrefs._();
  bool get autoplay => value;
  Future<void> setAutoplay(bool v) async {
    value = v;
    try {
      await (await SharedPreferences.getInstance()).setBool(key, v);
    } catch (_) {}
  }
}

// ---------------------------------------------------------------------------------------------
// Playing

const noVoiceHintFa = 'صدایی برای پخش نیست. از دکمهٔ «صدا» بالای صفحه یک صدای ژاپنی دانلود کنید '
    '(یا صدای ژاپنی گوشی را در تنظیمات اندروید ← تبدیل متن به گفتار نصب کنید).';

/// Speaks [text] in the app-wide voice; when nothing can play, shows [noVoiceHintFa] (never silent).
Future<void> playJapanese(BuildContext context, String text, {String? clipId, String? key, bool quiet = false}) async {
  final vs = VoiceService.maybe;
  final messenger = ScaffoldMessenger.maybeOf(context);
  void hint(String msg) {
    if (quiet || messenger == null) return;
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text(msg),
      action: SnackBarAction(label: 'انتخاب صدا', onPressed: () => showVoicePicker(context)),
      duration: const Duration(seconds: 5),
    ));
  }

  if (text.trim().isEmpty) {
    hint(noReadingHintFa);
    return;
  }
  if (vs == null) {
    hint(noVoiceHintFa);
    return;
  }
  final clip = clipId != null && vs.clips[clipId] != null ? clipId : null;
  final req = SpeakRequest(text, clipId: clip, key: key ?? 'academy:$text');
  if (vs.isPlaying(req.key)) {
    await vs.stop();
    return;
  }
  await vs.speak(req);
  final st = vs.state.value;
  if (st.key == req.key && st.error != null) hint('${st.error}\n$noVoiceHintFa');
}

/// The turquoise play button used in the Academy. Always visible and always responds.
class PronounceButton extends StatelessWidget {
  const PronounceButton({super.key, required this.text, this.clipId, this.size = 40, this.tooltip = 'شنیدن تلفظ'});
  final String text;
  final String? clipId;
  final double size;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final vs = VoiceService.maybe;
    final k = 'academy:$text';
    Widget body(bool active, bool loading) => Tooltip(
          message: tooltip,
          child: InkResponse(
            radius: size * 0.7,
            onTap: () => playJapanese(context, text, clipId: clipId),
            onLongPress: () => showVoicePicker(context),
            child: SizedBox(
              width: size < 48 ? 48 : size,
              height: size < 48 ? 48 : size,
              child: Center(
                child: AnimatedContainer(
                  duration: CN.fast,
                  width: size * 0.86,
                  height: size * 0.86,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: CN.audio,
                    boxShadow: [BoxShadow(color: CN.audio.withValues(alpha: active ? 0.55 : 0.22), blurRadius: active ? 12 : 5)],
                  ),
                  child: loading
                      ? Padding(padding: EdgeInsets.all(size * 0.24), child: CircularProgressIndicator(strokeWidth: 2, color: CN.onAudio))
                      : Icon(active ? Icons.graphic_eq_rounded : Icons.volume_up_rounded, color: CN.onAudio, size: size * 0.46),
                ),
              ),
            ),
          ),
        );
    if (vs == null) return body(false, false);
    return ValueListenableBuilder<Playback>(
      valueListenable: vs.state,
      builder: (context, pb, _) => body(pb.key == k && pb.playing, pb.key == k && pb.loading),
    );
  }
}

/// A kana's sound card: romaji, Persian letters and a play button (+ a note for っ / ー).
class KanaSoundRow extends StatelessWidget {
  const KanaSoundRow({super.key, required this.kana, this.big = false});
  final String kana;
  final bool big;

  @override
  Widget build(BuildContext context) {
    final s = kanaSound(kana);
    return Row(
      key: Key('kana-sound-$kana'),
      children: [
        PronounceButton(key: Key('kana-play-$kana'), text: s.speak, clipId: s.clipId, size: big ? 46 : 38),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(s.romaji,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(fontSize: big ? 28 : 18, fontWeight: FontWeight.w800, letterSpacing: 0.5)),
              Text('تلفظ: ${s.persian}', style: TextStyle(fontSize: big ? 15 : 13, color: CN.accentText, fontWeight: FontWeight.w700)),
              if (s.noteFa != null) Text(s.noteFa!, style: TextStyle(fontSize: 12, color: CN.textDim)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Switch for [AcademyAudioPrefs] (shown on the kana grid and kanji pages).
class AutoplaySwitch extends StatelessWidget {
  const AutoplaySwitch({super.key});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
        valueListenable: AcademyAudioPrefs.I,
        builder: (context, on, _) => SwitchListTile(
          key: const Key('academy-autoplay'),
          dense: true,
          contentPadding: EdgeInsets.zero,
          value: on,
          onChanged: AcademyAudioPrefs.I.setAutoplay,
          title: const Text('پخش خودکار تلفظ', style: TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('هنگام باز شدن هر حرف و بعد از نوشتن درست', style: TextStyle(fontSize: 12, color: CN.textDim)),
        ),
      );
}

/// Plays [text] once if auto-play is on (no hint: an automatic sound never interrupts with a snackbar).
void autoplayJapanese(BuildContext context, String text, {String? clipId}) {
  if (!AcademyAudioPrefs.I.autoplay || VoiceService.maybe == null) return;
  unawaited(playJapanese(context, text, clipId: clipId, quiet: true));
}
