// «جمله‌ی خودم»: how the sentence is SAID and how it is BUILT, from real data only.
//  • Pitch accent and devoiced vowels: the on-device VOICEVOX AudioQuery (Open JTalk accent phrases + the voice
//    model's per-mora pitch; a devoiced mora has an upper-case vowel). When the engine or a model is missing the UI
//    says so; nothing is estimated.
//  • Particles read wa/e/o, long vowels, small っ and ん: from the app's own romaji engine tokens (never guessed; an
//    uncertain token gives no rule).
//  • Grammar map: the words of /v1/analyze, classed by the engine's part of speech.
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../audio/engines/voicevox_device.dart';
import '../../audio/voice_models.dart';
import '../../audio/voice_service.dart';
import '../../core/models/models.dart';
import '../../romaji/romaji_engine.dart';
import '../../core/mode/app_side.dart';

// ───────────────────────────── pitch accent / devoicing (VOICEVOX AudioQuery) ─────────────────────────────

class PitchMora {
  const PitchMora({required this.text, required this.vowel, required this.pitch, required this.high});
  final String text; // katakana
  final String vowel; // a i u e o N cl, upper-case A I U E O = devoiced
  final double pitch; // the model's log-F0 (0 = unvoiced)
  final bool high; // Tokyo accent pattern (from the accent nucleus)
  bool get devoiced => const {'A', 'I', 'U', 'E', 'O'}.contains(vowel);
}

class PitchPhrase {
  const PitchPhrase({required this.moras, required this.accent, this.pauseAfter = false, this.question = false});
  final List<PitchMora> moras;

  /// 1-based mora after which the pitch falls (VOICEVOX: equals the mora count when there is no fall inside the phrase).
  final int accent;
  final bool pauseAfter;
  final bool question;

  String get kana => moras.map((m) => m.text).join();

  /// Persian name of the accent type.
  String get typeFa {
    if (accent <= 1 && moras.length > 1) return trp('سرافت (atamadaka): بالا روی مورای اول، بعد پایین', '頭高（atamadaka）：最初の拍《はく》が高く、あとは低い');
    if (accent >= moras.length) return trp('بدون افت در این گروه (هیبان یا اوداکا): پایین ← بالا تا آخر', 'このグループでは下がらない（平板か尾高《おだか》）：低 → 高のまま最後まで');
    return trp('میان‌افت (nakadaka): افت بعد از مورای ${_faNum(accent)}', '中高（nakadaka）：${accent} 拍《はく》目のあとで下がる');
  }
}

String _faNum(int n) => '$n'.replaceAllMapped(RegExp(r'\d'), (m) => '۰۱۲۳۴۵۶۷۸۹'[int.parse(m[0]!)]);

/// AudioQuery (snake_case or camelCase keys) → accent phrases.
List<PitchPhrase> parseAudioQuery(Map<String, dynamic> q) {
  final out = <PitchPhrase>[];
  for (final ap in ((q['accent_phrases'] ?? q['accentPhrases']) as List? ?? const [])) {
    if (ap is! Map) continue;
    final ms = [for (final m in (ap['moras'] as List? ?? const [])) if (m is Map) m];
    if (ms.isEmpty) continue;
    final accent = (ap['accent'] as num?)?.toInt() ?? ms.length;
    out.add(PitchPhrase(
      accent: accent,
      pauseAfter: (ap['pause_mora'] ?? ap['pauseMora']) != null,
      question: (ap['is_interrogative'] ?? ap['isInterrogative']) == true,
      moras: [
        for (var i = 0; i < ms.length; i++)
          PitchMora(
            text: ms[i]['text'] as String? ?? '',
            vowel: ms[i]['vowel'] as String? ?? '',
            pitch: (ms[i]['pitch'] as num?)?.toDouble() ?? 0,
            // Tokyo pattern: accent 1 → H L L…; otherwise L H…H (through the nucleus) L…
            high: accent == 1 ? i == 0 : (i > 0 && i < accent),
          ),
      ],
    ));
  }
  return out;
}

/// Loads the AudioQuery for a sentence: (query, null) or (null, a Persian reason it is not available).
typedef AudioQueryLoader = Future<(Map<String, dynamic>?, String?)> Function(String japanese);

Future<(Map<String, dynamic>?, String?)> deviceAudioQuery(String ja) async {
  final need = trp('الگوی زیروبمی و واکه‌های بی‌واک را موتور صدای روی گوشی (VOICEVOX) می‌دهد.', '音の高さと無声化した母音は、端末《たんまつ》の音声エンジン（VOICEVOX）が出します。');
  try {
    final dev = VoicevoxDevice.instance;
    if (!await dev.shipped()) return (null, trp('$need این نسخه‌ی برنامه موتور روی گوشی را ندارد.', '$need このアプリには端末《たんまつ》のエンジンがありません。'));
    final inst = await dev.installedModels();
    if (!await dev.dictInstalled() || inst.isEmpty) {
      return (null, tr('$need بسته‌ی «صدای آفلاین ژاپنی» را از «تنظیمات ← صدا ← بسته‌های دانلودی» دانلود کنید.', '$need「設定 → 声 → ダウンロード」から「日本語のオフライン音声」のパックを入れてください。'));
    }
    String? vvm;
    int? style;
    final vs = VoiceService.maybe;
    final pack = vs?.prefs.packVoice;
    if (pack != null && inst.contains(pack.vvm)) {
      (vvm, style) = (pack.vvm, pack.style);
    } else if (vs != null) {
      final slot = vs.catalog.slot(vs.prefs.selection.slot);
      final e = slot.emotions['neutral'];
      if (e != null && inst.contains(e.vvm)) (vvm, style) = (e.vvm, e.style);
    }
    if (vvm == null) {
      final voices = await VoiceModels.voices(inst, modelsDir: await dev.modelsDir());
      if (voices.isEmpty) return (null, trp('$need هیچ مدل صدایی روی گوشی پیدا نشد.', '$need 端末《たんまつ》に音声モデルが見つかりません。'));
      (vvm, style) = (voices.first.vvm, voices.first.style);
    }
    return (await dev.audioQuery(ja, style!, vvm), null);
  } catch (e) {
    return (null, trp('موتور صدای روی گوشی برای الگوی زیروبمی خطا داد: $e', '端末《たんまつ》の音声エンジンが音の高さでエラーになりました：$e'));
  }
}

/// One accent phrase: katakana moras with the H/L accent line and, faintly, the voice model's own pitch curve;
/// devoiced moras are dimmed and ringed.
class PitchPhraseView extends StatelessWidget {
  const PitchPhraseView({super.key, required this.phrase});
  final PitchPhrase phrase;
  static const double cell = 34;
  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: cell * phrase.moras.length,
          height: 40,
          child: CustomPaint(painter: _PitchPainter(phrase, CN.primary, CN.audio.withValues(alpha: 0.55))),
        ),
        Row(mainAxisSize: MainAxisSize.min, children: [
          for (final m in phrase.moras)
            SizedBox(
              width: cell,
              child: Column(children: [
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  decoration: m.devoiced ? BoxDecoration(shape: BoxShape.circle, border: Border.all(color: CN.textFaint, width: 1)) : null,
                  child: Text(
                    m.text,
                    textAlign: TextAlign.center,
                    style: TextStyle(fontFamily: CN.jaFont, fontSize: 16, fontWeight: FontWeight.w700, color: m.devoiced ? CN.textFaint : CN.text),
                  ),
                ),
                Text(m.high ? 'H' : 'L', style: TextStyle(fontSize: 10, color: m.high ? CN.primaryText : CN.textFaint, fontWeight: FontWeight.w800)),
              ]),
            ),
        ]),
      ]),
    );
  }
}

class _PitchPainter extends CustomPainter {
  _PitchPainter(this.p, this.line, this.curve);
  final PitchPhrase p;
  final Color line, curve;
  @override
  void paint(Canvas canvas, Size size) {
    final w = PitchPhraseView.cell;
    double x(int i) => w * i + w / 2;
    // H/L accent line
    final path = Path();
    for (var i = 0; i < p.moras.length; i++) {
      final y = p.moras[i].high ? 8.0 : size.height - 8;
      if (i == 0) {
        path.moveTo(x(i), y);
      } else {
        path.lineTo(x(i), y);
      }
    }
    canvas.drawPath(path, Paint()..color = line..strokeWidth = 2..style = PaintingStyle.stroke);
    for (var i = 0; i < p.moras.length; i++) {
      final y = p.moras[i].high ? 8.0 : size.height - 8;
      canvas.drawCircle(Offset(x(i), y), 4, Paint()..color = p.moras[i].devoiced ? curve : line);
    }
    // the model's own pitch (voiced moras only), scaled into the same box
    final voiced = [for (var i = 0; i < p.moras.length; i++) if (p.moras[i].pitch > 0) i];
    if (voiced.length >= 2) {
      final ps = [for (final i in voiced) p.moras[i].pitch];
      final lo = ps.reduce(math.min), hi = ps.reduce(math.max);
      final span = math.max(hi - lo, 1e-6);
      final c = Path();
      for (var k = 0; k < voiced.length; k++) {
        final y = size.height - 6 - (p.moras[voiced[k]].pitch - lo) / span * (size.height - 12);
        if (k == 0) {
          c.moveTo(x(voiced[k]), y);
        } else {
          c.lineTo(x(voiced[k]), y);
        }
      }
      canvas.drawPath(c, Paint()..color = curve..strokeWidth = 1.4..style = PaintingStyle.stroke);
    }
  }

  @override
  bool shouldRepaint(_PitchPainter old) => old.p != p || old.line != line || old.curve != curve;
}

// ───────────────────────────── rules from the romaji engine ─────────────────────────────

class SpeechRule {
  const SpeechRule(this.kind, this.surface, this.romaji, this.fa);
  final String kind; // particle | long | sokuon | n
  final String surface, romaji, fa;
}

const _macron = {'ā': 'a', 'ī': 'i', 'ū': 'u', 'ē': 'e', 'ō': 'o'};

/// Reading rules visible in THIS sentence, one per word and kind, from the engine's own tokens.
List<SpeechRule> speechRules(RomajiResult r) {
  final out = <SpeechRule>[];
  final seen = <String>{};
  void add(SpeechRule s) {
    if (seen.add('${s.kind}|${s.surface}')) out.add(s);
  }

  for (final t in r.tokens) {
    if (t.uncertain || t.surface.trim().isEmpty || t.reading == null) continue;
    final ro = t.romaji;
    if (t.pos == '助詞') {
      if (t.surface == 'は' && ro == 'wa') add(SpeechRule('particle', 'は', 'wa', tr('«は» این‌جا حرف اضافه (نشانه‌ی موضوع) است و «wa» خوانده می‌شود، نه «ha».', 'ここの「は」は助詞（話題の印）なので「wa」と読みます。「ha」ではありません。')));
      if (t.surface == 'へ' && ro == 'e') add(SpeechRule('particle', 'へ', 'e', tr('«へ» این‌جا حرف اضافه (جهت) است و «e» خوانده می‌شود، نه «he».', 'ここの「へ」は助詞（方向）なので「e」と読みます。「he」ではありません。')));
      if (t.surface == 'を' && ro == 'o') add(SpeechRule('particle', 'を', 'o', tr('«を» (نشانه‌ی مفعول) «o» خوانده می‌شود.', '「を」（目的語の印）は「o」と読みます。')));
    }
    final longs = ro.split('').where(_macron.containsKey).toSet();
    if (longs.isNotEmpty) {
      add(SpeechRule('long', t.surface, ro, trp('واکه‌ی کشیده: ${longs.map((v) => '«$v» = ${_macron[v]}${_macron[v]}').join('، ')} — دو مورا کشیده بگویید؛ کوتاه گفتنش معنی را عوض می‌کند.', 'のばす音：${longs.map((v) => '「$v」= ${_macron[v]}${_macron[v]}').join('、')} — 2拍《はく》分のばして言います。短く言うと意味が変わります。')));
    }
    if (t.surface.contains('っ') || t.surface.contains('ッ')) {
      add(SpeechRule('sokuon', t.surface, ro, trp('«っ» کوچک: یک مکث کوتاه به اندازه‌ی یک مورا؛ همخوان بعدی دوتایی نوشته می‌شود.', '小さい「っ」：1拍《はく》分の短い間です。次の子音を二つ重ねて書きます。')));
    }
    if (t.surface.contains('ん') || t.surface.contains('ン')) {
      add(SpeechRule('n', t.surface, ro, trp('«ん» یک مورای کامل است (به اندازه‌ی یک هجا کشیده می‌شود)، نه فقط یک «n» گذرا.', '「ん」はまるごと1拍《はく》です（1音分のばします）。さっと言う「n」ではありません。')));
    }
  }
  return out;
}

// ───────────────────────────── grammar map ─────────────────────────────

enum WordClass { particle, ending, verbAdj, noun, other }

extension WordClassFa on WordClass {
  String get fa => switch (this) {
    WordClass.particle => tr('حرف اضافه', '助詞'),
    WordClass.ending => trp('پایانه / فعل کمکی', '語尾《ごび》・助動詞'),
    WordClass.verbAdj => tr('فعل / صفت', '動詞・形容詞'),
    WordClass.noun => tr('اسم', '名詞'),
    WordClass.other => tr('دیگر', 'その他'),
  };
  Color get color => switch (this) {
    WordClass.particle => CN.accent,
    WordClass.ending => CN.audio,
    WordClass.verbAdj => CN.primary,
    WordClass.noun => CN.text,
    WordClass.other => CN.textFaint,
  };
}

final _punct = RegExp(r'[\s、。！？!?「」『』（）()・…,.〜~]');

/// Classes each /v1/analyze word with the engine's part of speech: the engine token that STARTS where the word starts
/// gives its class; a word inside a longer engine token (食べ|ました) is an ending / auxiliary.
List<WordClass> classifyWords(String sentence, List<WordAnalysis> words, RomajiResult r) {
  final tokStarts = <int, RomajiToken>{};
  var pos = 0;
  for (final t in r.tokens) {
    final i = sentence.indexOf(t.surface, pos);
    if (t.surface.isEmpty || i < 0) continue;
    tokStarts[i] = t;
    pos = i + t.surface.length;
  }
  final out = <WordClass>[];
  pos = 0;
  for (final w in words) {
    final i = w.surface.isEmpty ? -1 : sentence.indexOf(w.surface, pos);
    if (i < 0) {
      out.add(WordClass.other);
      continue;
    }
    pos = i + w.surface.length;
    final t = tokStarts[i];
    if (t == null) {
      out.add(WordClass.ending);
      continue;
    }
    out.add(switch (t.pos) {
      '助詞' => WordClass.particle,
      '助動詞' => WordClass.ending,
      '動詞' || '形容詞' => WordClass.verbAdj,
      '名詞' || '代名詞' => WordClass.noun,
      _ => WordClass.other,
    });
  }
  return out;
}

/// Normalised romaji (letters only) for comparing what the learner said with the sentence.
String romajiKey(RomajiResult r) => r.tokens.where((t) => !t.uncertain).map((t) => t.romaji).join().toLowerCase().replaceAll(RegExp(r'[^a-zāīūēō]'), '');

/// 0..1 similarity (1 − edit distance / longer length).
double similarity(String a, String b) {
  if (a.isEmpty && b.isEmpty) return 1;
  final m = a.length, n = b.length;
  var prev = List<int>.generate(n + 1, (j) => j);
  for (var i = 1; i <= m; i++) {
    final cur = List<int>.filled(n + 1, 0)..[0] = i;
    for (var j = 1; j <= n; j++) {
      cur[j] = math.min(math.min(cur[j - 1] + 1, prev[j] + 1), prev[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1));
    }
    prev = cur;
  }
  return 1 - prev[n] / math.max(m, n);
}

/// Strips punctuation (for matching sentences / word order answers).
String bare(String s) => s.replaceAll(_punct, '');
