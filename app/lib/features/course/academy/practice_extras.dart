// Pieces of the exercise player for the Academy's new exercise types:
//   ShadowBox   — «سایه‌خوانی» / 「シャドーイング」: the line plays with the app's synthesized voice while each word lights
//                 up in time with the audio (karaoke, from the player position; VOICEVOX mora timings when the engine
//                 has them, else spread over the audio), then the learner says it; the phone's recognizer checks the
//                 words (Japanese mora by mora against the recorded reading, Persian letter by letter). Honest: words,
//                 not accent; no recognizer → not scored.
//   gradeSpoken — the same check, shared.
//   choiceLabel — labels of the two-choice questions.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../audio/fa/fa_voices.dart' show FaEngine;
import '../../../audio/karaoke.dart';
import '../../../audio/speech_input.dart';
import '../../../audio/voice_service.dart';
import '../../../core/mode/app_side.dart';
import '../../../core/widgets/cn_widgets.dart';
import '../../../core/widgets/ja_text.dart';
import '../../learn/fa/fa_course_screen.dart' show faStyle;
import '../../voice/pronunciation.dart' show bare;
import '../../voice/sentence_grading.dart';
import '../course_model.dart';
import '../course_widgets.dart';

/// Labels for 'polite' / 'casual' / 'yes' / 'no' options ([fa] = Persian side).
String choiceLabel(String v, {required bool fa}) => switch (v) {
      'polite' => fa ? 'مؤدبانه / رسمی' : 'ていねい・書《か》き言葉《ことば》',
      'casual' => fa ? 'خودمانی / محاوره' : 'くだけた・話《はな》し言葉《ことば》',
      'yes' => fa ? 'بله، درست است' : 'はい、合《あ》っている',
      'no' => fa ? 'نه، درست نیست' : 'いいえ、ちがう',
      _ => v,
    };

/// Result of a spoken check: null score = not scored (no certain reading of what was heard).
class SpokenGrade {
  const SpokenGrade({this.passed, this.percent, this.note});
  final bool? passed;
  final int? percent;
  final String? note;
}

/// Checks what the recognizer heard against the item. [targetJa] = the item is Japanese.
Future<SpokenGrade> gradeSpoken(CItem it, String said, {required bool targetJa}) async {
  if (targetJa) {
    final target = toHiraganaAll(it.kana ?? it.text);
    final heard = bare(said) == bare(it.text) ? [target] : readingsFromRomaji(await RomajiMemo.of(said));
    final sc = heard.isEmpty ? null : bestSpeechScore(target, heard);
    if (sc == null) return const SpokenGrade(note: 'خوانش مطمئنِ آنچه گفتید در دست نیست؛ نمره داده نمی‌شود (حدس زده نمی‌شود).');
    return SpokenGrade(passed: sc.passed, percent: (sc.score * 100).round());
  }
  final g = gradeChars(_normFa(it.text), _normFa(said));
  return SpokenGrade(passed: g.score >= 0.8, percent: (g.score * 100).round());
}

String _normFa(String s) => s
    .replaceAll(RegExp('[\u064B-\u0652\u0670\u0640]'), '')
    .replaceAll('ي', 'ی')
    .replaceAll('ك', 'ک')
    .replaceAll(RegExp(r'[\s\u200c\u200d.,!?؟،«»]'), '');

/// Words of the line for highlighting: Japanese = the pack's tokens (surface, romaji, kana); Persian = its words.
List<KToken> lineTokens(CItem it) {
  if (it.tokens.isNotEmpty && it.tokens.first is List) {
    return [for (final t in it.tokens) KToken('${(t as List)[0]}', t.length > 1 ? '${t[1]}' : '', t.length > 2 ? '${t[2]}' : '')];
  }
  final words = it.text.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  return [for (final w in words) KToken(w, '', '')];
}

/// Index of the word being heard: phone-TTS character progress when known, else the player position spread over
/// the words (morae for Japanese, letters for Persian), corrected by the user's karaoke offset.
int activeWord(List<KToken> toks, Playback p, {required bool persian}) {
  if (!p.playing || toks.isEmpty) return -1;
  if (p.charPos >= 0) {
    var off = 0;
    for (var i = 0; i < toks.length; i++) {
      final len = toks[i].surface.length + (persian ? 1 : 0);
      if (p.charPos < off + len) return i;
      off += len;
    }
    return toks.length - 1;
  }
  if (p.durMs <= 0) return -1;
  final pos = p.posMs + KaraokeSync.offsetMs;
  if (persian) {
    final total = toks.fold<int>(0, (a, t) => a + t.surface.length);
    final c = pieceCharAt(posMs: pos, durMs: p.durMs, charLen: total);
    if (c < 0) return -1;
    var off = 0;
    for (var i = 0; i < toks.length; i++) {
      off += toks[i].surface.length;
      if (c < off) return i;
    }
    return toks.length - 1;
  }
  final spans = p.moras.isNotEmpty ? tokenSpans(toks, p.moras) : estimateSpans(toks, p.durMs);
  return activeToken(spans, pos);
}

class ShadowBox extends StatefulWidget {
  const ShadowBox({super.key, required this.item, required this.targetJa, required this.locked, required this.speech, required this.onAnswer, required this.skipValue});
  final CItem item;
  final bool targetJa;
  final bool locked;
  final SpeechInput speech;
  final void Function(bool ok, [String? picked]) onAnswer;
  final String skipValue;
  @override
  State<ShadowBox> createState() => _ShadowBoxState();
}

class _ShadowBoxState extends State<ShadowBox> {
  bool _listening = false;
  String? _heard, _note;
  int? _pct;
  late final List<KToken> _toks = lineTokens(widget.item);
  String get _key => 'shadow:${widget.item.id}';

  Future<void> _play() async {
    final vs = VoiceService.maybe;
    if (vs == null) return;
    await vs.speak(SpeakRequest(widget.item.text, lang: widget.targetJa ? 'ja' : 'fa', key: _key, fa: widget.targetJa ? null : const FaSpec(FaEngine.auto)));
  }

  Future<void> _say() async {
    final ja = courseJa(context);
    final lang = widget.targetJa ? 'ja' : 'fa';
    if (_listening) {
      await widget.speech.stop();
      return;
    }
    if (!await widget.speech.supports(lang)) {
      if (mounted) setState(() => _note = ja ? 'このスマホにはペルシア語《ご》の音声認識《おんせいにんしき》がありません。この問題《もんだい》はとばせます。' : sttInstallHintFa('ja'));
      return;
    }
    setState(() {
      _listening = true;
      _note = null;
    });
    final r = await widget.speech.listen(lang, onPartial: (t) {
      if (mounted) setState(() => _heard = t);
    });
    if (!mounted) return;
    setState(() => _listening = false);
    if (r.outcome != SttOutcome.text || r.text.trim().isEmpty) {
      setState(() => _note = ja ? '聞《き》き取《と》れませんでした。もう一度《いちど》どうぞ。' : 'چیزی شنیده نشد؛ دوباره بگویید.');
      return;
    }
    final g = await gradeSpoken(widget.item, r.text.trim(), targetJa: widget.targetJa);
    if (!mounted) return;
    setState(() {
      _heard = r.text.trim();
      _pct = g.percent;
      _note = g.note;
    });
    if (g.passed != null) widget.onAnswer(g.passed!, r.text.trim());
  }

  Widget _line(int active) {
    final persian = !widget.targetJa;
    final cells = <Widget>[
      for (var i = 0; i < _toks.length; i++)
        Container(
          key: i == active ? const Key('shadow-active') : null,
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), color: i == active ? CN.accent.withValues(alpha: 0.35) : null),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(_toks[i].surface, style: persian ? faStyle(22) : JaText.style(size: 22, weight: FontWeight.w700)),
            if (!persian && _toks[i].romaji.isNotEmpty && _toks[i].romaji != '.' && _toks[i].romaji != ',')
              Text(_toks[i].romaji, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 11.5, color: CN.textDim, fontStyle: FontStyle.italic)),
          ]),
        ),
    ];
    return Directionality(textDirection: persian ? TextDirection.rtl : TextDirection.ltr, child: Wrap(spacing: 2, runSpacing: 4, children: cells));
  }

  @override
  Widget build(BuildContext context) {
    final ja = courseJa(context);
    final vs = VoiceService.maybe;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        key: const Key('shadow-line'),
        padding: const EdgeInsets.all(12),
        decoration: CN.card(radius: 14),
        child: vs == null
            ? _line(-1)
            : ValueListenableBuilder<Playback>(
                valueListenable: vs.state,
                builder: (_, p, _) => _line(p.key == _key ? activeWord(_toks, p, persian: !widget.targetJa) : -1),
              ),
      ),
      if (widget.item.latin.isNotEmpty && !widget.targetJa) Padding(padding: const EdgeInsets.only(top: 4), child: Text(widget.item.latin, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 13, color: CN.textDim, fontStyle: FontStyle.italic))),
      Padding(padding: const EdgeInsets.only(top: 4), child: LText(widget.item.meaning, size: 13, color: CN.textDim)),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          child: OutlinedButton.icon(
            key: const Key('shadow-play'),
            onPressed: vs == null ? null : _play,
            icon: const Icon(Icons.play_arrow_rounded),
            label: LText(ja ? '聞《き》く' : 'پخش', size: 13.5, weight: FontWeight.w800),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: FilledButton.icon(
            key: const Key('shadow-mic'),
            style: FilledButton.styleFrom(backgroundColor: _listening ? CN.primary : CN.audio, foregroundColor: _listening ? CN.onPrimary : CN.onAudio),
            onPressed: widget.locked ? null : _say,
            icon: Icon(_listening ? Icons.stop_rounded : Icons.mic_rounded),
            label: LText(_listening ? (ja ? '終《お》わる' : 'پایان') : (ja ? '言《い》う' : 'بگویید'), size: 13.5, color: _listening ? CN.onPrimary : CN.onAudio, weight: FontWeight.w800),
          ),
        ),
      ]),
      const SizedBox(height: 4),
      const SynthNote(),
      if (_heard != null) Padding(padding: const EdgeInsets.only(top: 6), child: LText((ja ? '聞《き》こえた言葉《ことば》：' : 'شنیده شد: ') + _heard!, size: 13, color: CN.textDim)),
      if (_pct != null) Padding(padding: const EdgeInsets.only(top: 4), child: LText(ja ? '一致《いっち》 $_pct%' : 'تطابق ${faDigitsAlways(_pct!)}٪', size: 14, weight: FontWeight.w800)),
      if (_note != null) Padding(padding: const EdgeInsets.only(top: 6), child: WarnNote(text: plainRuby(_note!))),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: LText(
          ja ? 'スマホの音声認識《おんせいにんしき》で、聞《き》き取《と》れた言葉《ことば》だけをくらべます。アクセントまでは判定《はんてい》できません。' : 'سنجش با تشخیص گفتار گوشی است: فقط واژه‌ها مقایسه می‌شوند، نه لهجه و آهنگ.',
          size: 11.5,
          color: CN.textFaint,
        ),
      ),
      if (!widget.locked)
        TextButton(key: const Key('shadow-skip'), onPressed: () => widget.onAnswer(true, widget.skipValue), child: LText(ja ? 'とばす（話《はな》せない場所《ばしょ》にいる）' : 'رد کردن (الان نمی‌توانم حرف بزنم)', size: 12.5, color: CN.textDim)),
    ]);
  }
}
