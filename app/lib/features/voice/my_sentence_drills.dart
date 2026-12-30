// «جمله‌ی خودم» drills (user feedback 2026-12-26):
//  • write it yourself — typed, or copied by hand character by character on the stroke canvas (the app has no
//    handwriting RECOGNIZER, so each character is checked strictly against its own KanjiVG strokes; a character
//    without stroke data says so and gets no score). Graded strictly, character by character, wrong ones shown.
//  • exercises built from the sentence's /v1/analyze words: particle fill-in, conjugation (type the form used),
//    translation (Persian → type the Japanese), dictation (listen → type). Word order lives in the practice section.
// Nothing is invented: particles, forms and readings are the backend's; the sentence is the one the learner made.
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/speak.dart';
import '../../core/mode/app_side.dart';
import '../../core/models/models.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../romaji/romaji_engine.dart';
import '../academy/stroke_engine.dart';
import '../academy/stroke_widgets.dart';
import 'pronunciation.dart';
import '../../audio/widgets/fa_speak.dart';
import 'sentence_grading.dart';

String _faN(num n) => '$n'.replaceAllMapped(RegExp(r'\d'), (m) => '۰۱۲۳۴۵۶۷۸۹'[int.parse(m[0]!)]);

/// The answer, character by character: green = right, red = wrong (with the expected one), grey strike = missing,
/// orange = extra.
class CharDiffView extends StatelessWidget {
  const CharDiffView({super.key, required this.grade});
  final CharGrade grade;

  @override
  Widget build(BuildContext context) {
    Widget cell(int i, CharCell c) {
      final (Color col, String top, String? under) = switch (c.op) {
        CharOp.match => (CN.success, c.got!, null),
        CharOp.wrong => (CN.error, c.got!, c.expected),
        CharOp.missing => (CN.textDim, c.expected!, 'جا افتاده'),
        CharOp.extra => (CN.warning, c.got!, 'اضافه'),
      };
      return Container(
        key: Key('cd-${c.op.name}-$i'),
        margin: const EdgeInsets.all(2),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        decoration: BoxDecoration(color: col.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8), border: Border.all(color: col.withValues(alpha: 0.6))),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(top, style: JaText.style(size: 20, weight: FontWeight.w700, color: col).copyWith(decoration: c.op == CharOp.missing ? TextDecoration.lineThrough : null)),
          if (under != null) Text(under, textDirection: TextDirection.rtl, style: JaText.style(size: 11, color: CN.textDim)),
        ]),
      );
    }

    final pct = (grade.score * 100).round();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Directionality(textDirection: TextDirection.ltr, child: Wrap(children: [for (var i = 0; i < grade.cells.length; i++) cell(i, grade.cells[i])])),
      const SizedBox(height: 6),
      Text(
        grade.perfect ? 'کاملاً درست! (${_faN(100)}٪)' : '${_faN(pct)}٪ — ${_faN(grade.errors)} نویسه‌ی نادرست: ${grade.wrongTargetChars.join('، ')}',
        key: const Key('cd-summary'),
        style: TextStyle(fontWeight: FontWeight.w800, color: grade.perfect ? CN.success : CN.errorText),
      ),
    ]);
  }
}

/// A typed answer graded strictly against [target].
class TypedAnswer extends StatefulWidget {
  const TypedAnswer({super.key, required this.target, required this.fieldKey, this.hint = 'ژاپنی بنویسید…', this.extraCheck});
  final String target;
  final Key fieldKey;
  final String hint;

  /// Optional extra line under the result (e.g. «خوانش درست است، ولی …»).
  final String? Function(String answer)? extraCheck;

  @override
  State<TypedAnswer> createState() => _TypedAnswerState();
}

class _TypedAnswerState extends State<TypedAnswer> {
  final _c = TextEditingController();
  CharGrade? _g;
  String? _extra;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    TextField(
      key: widget.fieldKey,
      controller: _c,
      textDirection: TextDirection.ltr,
      style: JaText.style(size: 18),
      decoration: InputDecoration(hintText: widget.hint),
    ),
    const SizedBox(height: 6),
    Align(
      alignment: AlignmentDirectional.centerStart,
      child: FilledButton(
        key: Key('${(widget.fieldKey as ValueKey).value}-check'),
        onPressed: () => setState(() {
          _g = gradeChars(widget.target, _c.text);
          _extra = widget.extraCheck?.call(_c.text);
        }),
        child: const Text('بررسی'),
      ),
    ),
    if (_g != null) ...[const SizedBox(height: 6), CharDiffView(grade: _g!)],
    if (_extra != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(_extra!, style: TextStyle(fontSize: 12.5, color: CN.accentText))),
  ]);
}

// ============================================================================================ write it yourself

/// «خودتان بنویسید»: type the sentence, or copy it by hand character by character (strict stroke check).
class WriteItYourself extends StatefulWidget {
  const WriteItYourself({super.key, required this.japanese});
  final String japanese;
  @override
  State<WriteItYourself> createState() => _WriteItYourselfState();
}

class _WriteItYourselfState extends State<WriteItYourself> {
  bool _hand = false;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    Text('جمله را خودتان بنویسید؛ نویسه‌به‌نویسه و سخت‌گیرانه نمره می‌گیرد.', style: TextStyle(fontWeight: FontWeight.w800, color: CN.text)),
    const SizedBox(height: 6),
    SegmentedButton<bool>(
      key: const Key('write-mode'),
      segments: const [
        ButtonSegment(value: false, label: Text('تایپ'), icon: Icon(Icons.keyboard_rounded)),
        ButtonSegment(value: true, label: Text('دست‌نویس'), icon: Icon(Icons.draw_rounded)),
      ],
      selected: {_hand},
      onSelectionChanged: (s) => setState(() => _hand = s.first),
    ),
    const SizedBox(height: 8),
    if (!_hand)
      TypedAnswer(key: ValueKey('typed-${widget.japanese}'), target: widget.japanese, fieldKey: const ValueKey('write-typed'), hint: 'جمله‌ی ژاپنی را بدون نگاه کردن بنویسید…')
    else
      HandCopy(key: ValueKey('hand-${widget.japanese}'), japanese: widget.japanese),
  ]);
}

/// Copy the sentence by hand: one canvas per character, each checked strictly (WritingLevel.hard) against its
/// KanjiVG strokes. There is no handwriting recognizer: what is checked is the SHAPE of the expected character.
class HandCopy extends StatefulWidget {
  const HandCopy({super.key, required this.japanese});
  final String japanese;
  @override
  State<HandCopy> createState() => _HandCopyState();
}

class _HandCopyState extends State<HandCopy> {
  late final List<String> _chars = widget.japanese.replaceAll(RegExp(r'\s+'), '').runes.map(String.fromCharCode).toList();
  int _i = 0;
  List<List<Offset>> _strokes = [];
  final Map<int, StrokeReport> _done = {};
  Size _canvas = Size.zero;

  StrokeTemplate? get _t => StrokeTemplate.of(_chars[_i]);

  void _check() {
    final t = _t;
    if (t == null || _strokes.isEmpty || _canvas.width == 0) return;
    final k = _canvas.width / kvgSize;
    final user = [for (final s in _strokes) s.map((p) => p / k).toList()];
    setState(() => _done[_i] = compareStrokes(t.polylines, user, level: WritingLevel.hard));
  }

  void _go(int d) => setState(() {
    _i = (_i + d).clamp(0, _chars.length - 1);
    _strokes = [];
  });

  @override
  Widget build(BuildContext context) {
    final t = _t;
    final r = _done[_i];
    final graded = [for (var i = 0; i < _chars.length; i++) if (StrokeTemplate.of(_chars[i]) != null) i];
    final wrong = [for (final i in graded) if (_done[i] != null && !_done[i]!.passed) _chars[i]];
    final allDone = graded.every(_done.containsKey);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // progress strip: every character, coloured by its result
      Directionality(
        textDirection: TextDirection.ltr,
        child: Wrap(children: [
          for (var i = 0; i < _chars.length; i++)
            GestureDetector(
              onTap: () => setState(() {
                _i = i;
                _strokes = [];
              }),
              child: Container(
                key: Key('hc-$i'),
                margin: const EdgeInsets.all(2),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: i == _i ? CN.primary : CN.border, width: i == _i ? 2 : 1),
                  color: switch (_done[i]?.passed) { true => CN.success.withValues(alpha: 0.14), false => CN.error.withValues(alpha: 0.14), null => null },
                ),
                child: Text(_chars[i], style: JaText.style(size: 18, color: StrokeTemplate.of(_chars[i]) == null ? CN.textDisabled : null)),
              ),
            ),
        ]),
      ),
      const SizedBox(height: 8),
      if (t == null)
        WarnNote(key: const Key('hc-nodata'), text: 'برای «${_chars[_i]}» داده‌ی خطوط (KanjiVG) نیست؛ این نویسه نمره نمی‌گیرد.')
      else
        LayoutBuilder(builder: (context, box) {
          final side = box.maxWidth.clamp(160.0, 300.0);
          _canvas = Size(side, side);
          return Center(
            child: SizedBox(
              width: side,
              height: side,
              child: PracticeCanvas(
                key: Key('hc-canvas-$_i'),
                template: t,
                strokes: _strokes,
                showGhost: false,
                report: r,
                onChanged: (s) => setState(() => _strokes = s),
              ),
            ),
          );
        }),
      const SizedBox(height: 6),
      // a Wrap, not a Row: on a narrow phone the four controls wrap instead of overflowing
      Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 4, runSpacing: 4, children: [
        IconButton(tooltip: 'قبلی', onPressed: _i > 0 ? () => _go(-1) : null, icon: Icon(backChevron)), // mirrors to › in RTL
        FilledButton(key: const Key('hc-check'), onPressed: t != null && _strokes.isNotEmpty ? _check : null, child: const Text('بررسی این نویسه')),
        TextButton(onPressed: () => setState(() => _strokes = []), child: const Text('پاک کردن')),
        IconButton(tooltip: 'بعدی', onPressed: _i < _chars.length - 1 ? () => _go(1) : null, icon: Icon(forwardChevron)), // mirrors to ‹ in RTL
      ]),
      if (r != null)
        Text(r.passed ? 'درست: ${_faN(r.score)}٪' : 'نادرست (${_faN(r.score)}٪) — شکل «${_chars[_i]}» درست کشیده نشده است.',
            key: const Key('hc-result'), style: TextStyle(fontWeight: FontWeight.w800, color: r.passed ? CN.success : CN.errorText)),
      if (allDone && graded.isNotEmpty)
        Text(wrong.isEmpty ? 'همه‌ی نویسه‌ها درست نوشته شد!' : 'نویسه‌های نادرست: ${wrong.join('، ')}',
            key: const Key('hc-summary'), style: TextStyle(fontWeight: FontWeight.w800, color: wrong.isEmpty ? CN.success : CN.errorText)),
    ]);
  }
}

// ============================================================================================ exercises

const _particleChoices = ['は', 'が', 'を', 'に', 'で', 'へ', 'と', 'も', 'の', 'から', 'まで', 'より', 'や', 'か', 'ね', 'よ'];

/// Exercises from the sentence's own words (/v1/analyze): particles, conjugation, translation, dictation.
class SentenceExercises extends StatelessWidget {
  const SentenceExercises({super.key, required this.japanese, required this.analysis, this.persian});
  final String japanese;
  final AnalysisResult analysis;
  final String? persian;

  @override
  Widget build(BuildContext context) {
    final words = analysis.words;
    return FutureBuilder<RomajiResult>(
      future: RomajiMemo.of(japanese),
      builder: (context, snap) {
        final cls = snap.data == null ? null : classifyWords(japanese, words, snap.data!);
        final particles = cls == null ? <int>[] : [for (var i = 0; i < words.length; i++) if (cls[i] == WordClass.particle && _particleChoices.contains(words[i].surface)) i];
        final conj = [
          for (var i = 0; i < words.length; i++)
            if ((words[i].lemma ?? '').isNotEmpty && words[i].lemma != words[i].surface && (cls == null || cls[i] == WordClass.verbAdj || cls[i] == WordClass.ending)) i,
        ];
        final reading = readingFromAnalysis(analysis);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (particles.isNotEmpty) ...[
            _title('حرف اضافه‌ی درست را بگذارید'),
            for (final i in particles) _ParticleBlank(key: ValueKey('pb-$i'), words: words, index: i),
            const SizedBox(height: 12),
          ],
          if (conj.isNotEmpty) ...[
            _title('صرف فعل/صفت: شکلی را که در جمله آمده بنویسید'),
            for (final i in conj)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('شکل واژه‌نامه‌ای: ${words[i].lemma}${words[i].formationFa != null ? ' — ${words[i].formationFa}' : ''}', style: JaText.style(size: 14)),
                  Text(_blankSentence(words, i), textDirection: TextDirection.ltr, style: JaText.style(size: 17, weight: FontWeight.w700)),
                  TypedAnswer(key: ValueKey('cj-$i'), target: words[i].surface, fieldKey: ValueKey('conj-$i')),
                ]),
              ),
            const SizedBox(height: 12),
          ],
          if ((persian ?? '').trim().isNotEmpty) ...[
            _title('ترجمه: این را به ژاپنی بنویسید'),
            Row(children: [Expanded(child: Text(persian!, style: const TextStyle(fontWeight: FontWeight.w700))), FaSpeakButton(persian!, size: 28)]),
            TypedAnswer(
              key: ValueKey('tr-$japanese'),
              target: japanese,
              fieldKey: const ValueKey('translate'),
              extraCheck: (a) => reading != null && a.trim().isNotEmpty && toHiraganaAll(a.replaceAll(RegExp(r'[\s。、！？!?]'), '')) == reading.replaceAll(RegExp(r'[\s。、！？!?]'), '') && a.trim() != japanese
                  ? 'خوانش (کانا) درست است؛ نوشتار جمله‌ی هدف با کانجی است.'
                  : null,
            ),
            const SizedBox(height: 12),
          ],
          _title('دیکته: گوش کنید و بنویسید'),
          Row(children: [
            SpeakButton(key: const Key('dictation-play'), request: () => SpeakRequest(japanese, key: 'dictation:$japanese'), size: 44, tooltip: 'پخش جمله'),
            const SizedBox(width: 8),
            Expanded(child: Text('متن جمله پنهان است؛ هر چند بار خواستید گوش کنید.', style: TextStyle(fontSize: 12.5, color: CN.textDim))),
          ]),
          TypedAnswer(key: ValueKey('dc-$japanese'), target: japanese, fieldKey: const ValueKey('dictation')),
        ]);
      },
    );
  }

  static Widget _title(String s) => Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(s, style: TextStyle(fontWeight: FontWeight.w800, color: CN.text)));
}

String _blankSentence(List<WordAnalysis> words, int i) => [for (var j = 0; j < words.length; j++) j == i ? '＿＿' : words[j].surface].join();

class _ParticleBlank extends StatefulWidget {
  const _ParticleBlank({super.key, required this.words, required this.index});
  final List<WordAnalysis> words;
  final int index;
  @override
  State<_ParticleBlank> createState() => _ParticleBlankState();
}

class _ParticleBlankState extends State<_ParticleBlank> {
  String? _picked;
  @override
  Widget build(BuildContext context) {
    final right = widget.words[widget.index].surface;
    final ok = _picked == null ? null : _picked == right;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(_blankSentence(widget.words, widget.index), textDirection: TextDirection.ltr, style: JaText.style(size: 18, weight: FontWeight.w700)),
        const SizedBox(height: 4),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final p in _particleChoices)
              ChoiceChip(
                key: Key('pc-${widget.index}-$p'),
                label: Text(p, style: JaText.style(size: 16)),
                selected: _picked == p,
                selectedColor: (p == right ? CN.success : CN.error).withValues(alpha: 0.25),
                onSelected: (_) => setState(() => _picked = p),
              ),
          ]),
        ),
        if (ok != null)
          Text(ok ? 'درست است!' : 'نادرست — جواب: $right${widget.words[widget.index].grammarRoleFa != null ? ' (${widget.words[widget.index].grammarRoleFa})' : ''}',
              key: Key('pb-result-${widget.index}'), style: TextStyle(fontWeight: FontWeight.w800, color: ok ? CN.success : CN.errorText)),
      ]),
    );
  }
}

/// "Say it" result: the score (or «نامرتبط»), and the target morae with the wrong ones highlighted.
class SpeechScoreView extends StatelessWidget {
  const SpeechScoreView({super.key, required this.score});
  final SpeechScore score;
  @override
  Widget build(BuildContext context) {
    final s = score;
    final pct = (s.score * 100).round();
    final verdict = s.unrelated
        ? 'نامرتبط — آنچه گفتید به این جمله ربطی ندارد.'
        : s.passed
            ? 'قبول! (حد قبولی ${_faN(85)}٪)'
            : 'هنوز نه؛ هجاهای قرمز را دوباره گوش کنید و بگویید (حد قبولی ${_faN(85)}٪).';
    final col = s.passed ? CN.success : (s.unrelated ? CN.errorText : CN.accentText);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Text(s.unrelated ? 'نامرتبط' : '${_faN(pct)}٪', key: const Key('say-score'), style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: col)),
        if (s.unrelated) Text('  (${_faN(pct)}٪)', style: TextStyle(color: CN.textDim)),
        const SizedBox(width: 10),
        Expanded(child: Text(verdict, key: const Key('say-verdict'), style: TextStyle(fontSize: 13, color: CN.textDim))),
      ]),
      const SizedBox(height: 4),
      Directionality(
        textDirection: TextDirection.ltr,
        child: Wrap(children: [
          for (var i = 0; i < s.target.length; i++)
            Container(
              key: Key('mora-$i-${s.wrong.contains(i) ? 'bad' : 'ok'}'),
              margin: const EdgeInsets.all(1.5),
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                color: (s.wrong.contains(i) ? CN.error : CN.success).withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(s.target[i], style: JaText.style(size: 16, color: s.wrong.contains(i) ? CN.errorText : CN.success)),
            ),
        ]),
      ),
    ]);
  }
}
