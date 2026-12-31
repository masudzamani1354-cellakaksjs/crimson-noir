// The exercise player for every course mode: lesson practice, end-of-lesson quiz, level exam, placement test,
// final exam, review and remedial practice. One question at a time; every answer is logged with its type, skill,
// context and response time (course_store.dart) for the diagnosis; a wrong word becomes a flashcard in the app's
// existing spaced-repetition system.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../audio/speech_input.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../study/srs.dart';
import '../voice/my_sentence_drills.dart' show SpeechScoreView;
import '../voice/pronunciation.dart' show bare;
import '../voice/sentence_grading.dart';
import '../pronounce/pron_lab.dart' show PronLabScreen, PronResult;
import '../assistant/assistant_voice_logic.dart' show SpeechUnit;
import 'academy/academy_hooks.dart';
import 'academy/academy_store.dart';
import 'academy/feedback.dart';
import 'academy/practice_extras.dart';
import 'course_exercises.dart';
import 'course_model.dart';
import 'course_store.dart';
import 'course_widgets.dart';
import '../study/dna_sheet.dart' show DnaChip;

typedef PracticeResult = List<(Exercise, bool)>;

/// An answer: right or wrong, and what the learner chose / typed (for the feedback and the error notebook).
typedef AnswerFn = void Function(bool ok, [String? picked]);

/// Sent as [AnswerFn]'s picked value when a speaking question is skipped ("I can't speak right now"): it does not
/// lower the score, and it earns nothing (no points, no memory change).
const String kSkipAnswer = '\u0000skip';

class PracticeScreen extends StatefulWidget {
  const PracticeScreen({super.key, required this.pack, required this.exercises, required this.mode, required this.title, this.onFinish, this.speech, this.secondsPerQuestion, this.checkpoint, this.resume});
  final CoursePack pack;
  final List<Exercise> exercises;

  /// lesson | quiz | exam | placement | final | review | remedial | retest
  final String mode;
  final String title;

  /// Called with all answers when the last question is done; may return a widget shown under the summary.
  final Widget? Function(BuildContext, PracticeResult)? onFinish;
  final SpeechInput? speech;

  /// Exam clock: answers under a clock are logged as "timed" (speed diagnosis).
  final int? secondsPerQuestion;

  /// Save progress after every answer under (lesson, kind, seed), so the round continues there next time
  /// (the same seed rebuilds the same questions). Cleared when the round is finished.
  final ({String lesson, String kind, int seed})? checkpoint;

  /// Continue a saved round from its next question.
  final Checkpoint? resume;
  @override
  State<PracticeScreen> createState() => _PracticeScreenState();
}

class _PracticeScreenState extends State<PracticeScreen> {
  int _i = 0;
  final PracticeResult _done = [];
  bool? _ok;
  final _sw = Stopwatch()..start();
  final _total = Stopwatch()..start();
  Widget? _extra;
  bool _finished = false;
  Timer? _tick;
  int _left = 0;
  late final Map<String, String> _latin = {for (final it in [for (final l in widget.pack.lessons) ...l.items]) it.text: it.latin};

  AppSide get _side => widget.pack.ja ? AppSide.fa : AppSide.ja;

  int _pts = 0;
  String? _picked;

  @override
  void initState() {
    super.initState();
    final r = widget.resume;
    if (r != null && r.index > 0 && r.index < widget.exercises.length) {
      for (var k = 0; k < r.index; k++) {
        _done.add((widget.exercises[k], k < r.marks.length ? r.marks[k] == '1' : k < r.right));
      }
      _i = r.index;
    }
    _startClock();
  }

  void _startClock() {
    _tick?.cancel();
    final s = widget.secondsPerQuestion;
    if (s == null) return;
    _left = s;
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _ok != null) return;
      setState(() => _left--);
      if (_left <= 0) _answer(false);
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    // after this frame: the store notifies listeners (course home), which must not rebuild while the tree is locked
    final store = CourseStore.instanceOrNull, side = _side, secs = _total.elapsed.inSeconds;
    if (store != null && secs > 0) scheduleMicrotask(() => store.addTime(side, secs));
    super.dispose();
  }

  Exercise get _e => widget.exercises[_i];

  void _answer(bool ok, [String? picked]) {
    if (_ok != null) return;
    final e = _e;
    final ms = _sw.elapsedMilliseconds;
    final skipped = picked == kSkipAnswer;
    setState(() {
      _ok = ok;
      _picked = skipped ? null : picked;
    });
    _done.add((e, ok));
    final cp = widget.checkpoint;
    if (cp != null) {
      AcademyStore.instanceOrNull?.saveCheckpoint(_side, Checkpoint(lesson: cp.lesson, kind: cp.kind, seed: cp.seed, index: _i + 1, right: _done.where((d) => d.$2).length, total: widget.exercises.length, marks: [for (final d in _done) d.$2 ? '1' : '0'].join()));
    }
    _pts = AcademyHooks.onAnswer(_side, widget.pack, e, ok, ms: ms, mode: widget.mode, picked: picked, skipped: skipped);
    if (skipped) return;
    final timed = widget.secondsPerQuestion != null;
    CourseStore.instanceOrNull?.log(
      _side,
      Attempt(item: e.logKey, type: e.type.name, skill: e.skill, ctx: timed ? AnsCtx.timed : e.ctx, correct: ok, ms: ms, at: DateTime.now(), pattern: e.pattern, lesson: e.lessonId, mode: widget.mode),
    );
    final it = e.item;
    if (!ok && it != null && it.isWord) {
      unawaited(SrsStore.open().then((s) => s.add(lang: widget.pack.target, front: it.text, reading: it.kana, latin: it.latin, meaning: plainRuby(it.meaning), source: 'course')).catchError((_) => 0));
    }
  }

  void _next() {
    if (_i + 1 >= widget.exercises.length) {
      final cp = widget.checkpoint;
      if (cp != null) AcademyStore.instanceOrNull?.clearCheckpoint(_side, cp.lesson, cp.kind);
      setState(() {
        _finished = true;
        _extra = widget.onFinish?.call(context, _done);
      });
      _tick?.cancel();
      return;
    }
    setState(() {
      _i++;
      _ok = null;
      _picked = null;
      _pts = 0;
      _sw.reset();
    });
    _startClock();
  }

  @override
  Widget build(BuildContext context) {
    final ja = courseJa(context);
    if (widget.exercises.isEmpty) {
      return coursePage(context, title: widget.title, body: Center(child: LText(ja ? '問題《もんだい》がありません。' : 'سؤالی نیست.')));
    }
    if (_finished) return coursePage(context, title: widget.title, body: _summary(ja));
    final e = _e;
    return coursePage(
      context,
      title: widget.title,
      actions: [const SlowToggle(), const SizedBox(width: 8)],
      body: Column(children: [
        CNProgress(value: (_i + (_ok == null ? 0 : 1)) / widget.exercises.length, minHeight: 4, color: CN.primary, backgroundColor: CN.line),
        if (widget.secondsPerQuestion != null)
          Padding(padding: const EdgeInsets.only(top: 6), child: LText(ja ? '残《のこ》り $_left 秒《びょう》' : '${faDigitsAlways(_left)} ثانیه مانده', size: 12.5, color: _left <= 5 ? CN.errorText : CN.textDim)),
        Expanded(
          child: ListView(
            key: ValueKey(e.id),
            padding: cnPagePadding(context, top: 14),
            children: [
              LText(_instruction(e.type, ja), size: 13.5, weight: FontWeight.w800, color: CN.accentText),
              const SizedBox(height: 10),
              _ExerciseView(e: e, pack: widget.pack, latin: _latin, locked: _ok != null, onAnswer: _answer, speech: widget.speech ?? defaultSpeechInput),
              if (_ok != null) ...[
                const SizedBox(height: 12),
                _Feedback(e: e, ok: _ok!, latin: _latin, pack: widget.pack, picked: _picked, points: _pts),
              ],
            ],
          ),
        ),
        if (_ok != null)
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(key: const Key('course-next'), onPressed: _next, child: LText(_i + 1 >= widget.exercises.length ? (ja ? '結果《けっか》を見《み》る' : 'دیدن نتیجه') : (ja ? '次《つぎ》へ' : 'بعدی'), color: CN.onPrimary, weight: FontWeight.w800)),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _summary(bool ja) {
    final ok = _done.where((d) => d.$2).length;
    final n = _done.length;
    final pct = n == 0 ? 0 : (100 * ok / n).round();
    final wrong = [for (final d in _done) if (!d.$2) d.$1];
    return ListView(padding: cnPagePadding(context, top: 18), children: [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: CN.card(glow: pct >= 70 ? CN.success : CN.primary),
        child: Column(children: [
          LText(ja ? '結果《けっか》' : 'نتیجه', size: 15, weight: FontWeight.w800),
          const SizedBox(height: 6),
          CNCountUp(key: const Key('course-score'), value: ok, format: (v) => ja ? '$v / $n' : '${faDigitsAlways(v)} از ${faDigitsAlways(n)}', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900, color: pct >= 70 ? CN.success : CN.accentText)),
          CNCountUp(value: pct, format: (v) => ja ? '$v%' : '${faDigitsAlways(v)}٪', style: TextStyle(fontSize: 14, color: CN.textDim)),
          const SizedBox(height: 4),
          CNProgress(value: n == 0 ? 0 : ok / n, minHeight: 6, color: pct >= 70 ? CN.success : CN.primary, backgroundColor: CN.line, borderRadius: BorderRadius.circular(4)),
        ]),
      ),
      if (wrong.isNotEmpty) ...[
        const SizedBox(height: 14),
        LText(ja ? 'まちがえたところ（復習《ふくしゅう》カードに入《い》れました）' : 'اشتباه‌ها (واژه‌ها به کارت‌های مرور اضافه شدند)', size: 14, weight: FontWeight.w800),
        for (final e in wrong.take(12)) Padding(padding: const EdgeInsets.only(top: 8), child: _WrongRow(e: e, latin: _latin)),
      ],
      ?_extra,
      const SizedBox(height: 16),
      OutlinedButton(onPressed: () => Navigator.of(context).maybePop(_done), child: LText(ja ? '終《お》わる' : 'پایان')),
    ]);
  }
}

String _instruction(ExType t, bool ja) => switch (t) {
      ExType.pickMeaning => ja ? '意味《いみ》はどれ？' : 'معنی‌اش کدام است؟',
      ExType.pickWord => ja ? 'ペルシア語《ご》ではどれ？' : 'به ژاپنی کدام است؟',
      ExType.picture => ja ? '絵《え》に合《あ》う言葉《ことば》は？' : 'کدام واژه با تصویر جور است؟',
      ExType.listenWord => ja ? '聞《き》いて、選《えら》んでください' : 'گوش کنید و انتخاب کنید',
      ExType.listenMeaning => ja ? '聞《き》いて、意味《いみ》を選《えら》んでください' : 'گوش کنید و معنی را انتخاب کنید',
      ExType.translateFrom => ja ? 'この文《ぶん》の意味《いみ》は？' : 'معنی این جمله چیست؟',
      ExType.translateTo => ja ? 'ペルシア語《ご》にすると？' : 'به ژاپنی چه می‌شود؟',
      ExType.fillBlank => ja ? '＿＿に入《はい》るのは？' : 'جای خالی را پر کنید',
      ExType.wordOrder => ja ? '正《ただ》しい順番《じゅんばん》にならべてください' : 'واژه‌ها را به ترتیب درست بچینید',
      ExType.buildSentence => ja ? '文《ぶん》を作《つく》ってください（いらないものが1つあります）' : 'جمله را بسازید (یک تکه اضافه است)',
      ExType.spotError => ja ? '正《ただ》しい文《ぶん》はどっち？' : 'کدام جمله درست است؟',
      ExType.typeReading => ja ? 'この言葉《ことば》を書《か》いてください' : 'خوانش این واژه را با کانا بنویسید',
      ExType.speak => ja ? '聞《き》いて、声《こえ》に出《だ》して言《い》ってください' : 'گوش کنید و بلند بگویید',
      ExType.dialogueReply => ja ? '自然《しぜん》な返事《へんじ》は？' : 'جواب طبیعی کدام است؟',
      ExType.match => ja ? '言葉《ことば》と意味《いみ》を組《く》み合《あ》わせてください' : 'هر واژه را به معنی‌اش وصل کنید',
      ExType.register => ja ? 'この言葉《ことば》の強《つよ》さは？（1＝軽《かる》い、5＝とても強《つよ》い）' : 'شدت این عبارت چقدر است؟ (۱ ملایم تا ۵ خیلی تند)',
      ExType.dictation => ja ? '聞《き》いて、そのまま書《か》いてください（ペルシア文字《もじ》かラテン文字《もじ》）' : 'گوش کنید و همان را بنویسید (با کانا/کانجی یا روماجی)',
      ExType.shadowing => ja ? '聞《き》きながら、光《ひか》る言葉《ことば》に合《あ》わせて言《い》ってください' : 'گوش کنید و هم‌زمان با کلمه‌ای که روشن می‌شود بگویید',
      ExType.pronLab => ja ? '発音《はつおん》ラボで言《い》ってみてください' : 'در آزمایشگاه تلفظ بگویید و مقایسه کنید',
      ExType.typeTranslation => ja ? 'ペルシア語《ご》で書《か》いてください' : 'این را به ژاپنی بنویسید',
      ExType.formalCasual => ja ? 'この文《ぶん》は、ていねい（書《か》き言葉《ことば》）？くだけた（話《はな》し言葉《ことば》）？' : 'این جمله مؤدبانه است یا خودمانی؟',
      ExType.idiom => ja ? 'この言《い》い回《まわ》しの意味《いみ》は？' : 'معنی این کنایه یا ضرب‌المثل چیست؟',
      ExType.listenOrder => ja ? '聞《き》いて、正《ただ》しい順番《じゅんばん》にならべてください' : 'گوش کنید و تکه‌ها را به ترتیب بچینید',
      ExType.meaningCheck => ja ? 'この意味《いみ》で合《あ》っていますか？' : 'این معنی درست است؟',
      ExType.spellWord => ja ? '文字《もじ》をならべて、言葉《ことば》を作《つく》ってください' : 'حرف‌ها را بچینید تا واژه ساخته شود',
      ExType.dialogueOrder => ja ? '会話《かいわ》を正《ただ》しい順番《じゅんばん》にならべてください' : 'گفت‌وگو را به ترتیب درست بچینید',
      ExType.findError => ja ? 'まちがっているところをタップしてください' : 'تکه‌ی غلط را لمس کنید',
    };

bool _targetOptions(ExType t) => const {ExType.pickWord, ExType.picture, ExType.listenWord, ExType.translateTo, ExType.fillBlank, ExType.spotError, ExType.dialogueReply}.contains(t);

class _ExerciseView extends StatelessWidget {
  const _ExerciseView({required this.e, required this.pack, required this.latin, required this.locked, required this.onAnswer, required this.speech});
  final Exercise e;
  final CoursePack pack;
  final Map<String, String> latin;
  final bool locked;
  final AnswerFn onAnswer;
  final SpeechInput speech;

  @override
  Widget build(BuildContext context) {
    final it = e.promptItem;
    final prompt = <Widget>[];
    switch (e.type) {
      case ExType.picture:
        prompt.add(Center(child: CourseImage(id: it!.image!, pack: pack, size: 168)));
      case ExType.listenWord:
      case ExType.listenMeaning:
        prompt.add(Center(child: TSpeak(it!.text, size: 64)));
        prompt.add(const Center(child: SynthNote()));
      case ExType.pickMeaning:
      case ExType.translateFrom:
      case ExType.typeReading:
        prompt.add(Row(children: [Expanded(child: TText(text: it!.text, latin: e.type == ExType.typeReading ? null : it.latin, size: 24)), TSpeak(it.text)]));
      case ExType.pickWord:
      case ExType.translateTo:
      case ExType.wordOrder:
      case ExType.buildSentence:
        prompt.add(LText(e.prompt, size: 17, weight: FontWeight.w700));
      case ExType.fillBlank:
        prompt.add(TText(text: e.prompt, size: 22, showLatin: false));
        if ((e.explain ?? '').isNotEmpty) prompt.add(LText(e.explain!, size: 13, color: CN.textDim));
      case ExType.dialogueReply:
        prompt.add(Row(children: [Expanded(child: TText(text: e.prompt, latin: latin[e.prompt], size: 20)), TSpeak(e.prompt)]));
        if ((e.explain ?? '').isNotEmpty) prompt.add(LText(e.explain!, size: 13, color: CN.textDim));
      case ExType.register:
        prompt.add(TText(text: e.prompt, size: 24, showLatin: false));
      case ExType.spotError:
      case ExType.match:
      case ExType.speak:
      case ExType.shadowing:
      case ExType.pronLab:
      case ExType.dialogueOrder:
      case ExType.findError:
        break;
      case ExType.dictation:
      case ExType.listenOrder:
        prompt.add(Center(child: TSpeak(it!.text, size: 64)));
        prompt.add(const Center(child: SynthNote()));
      case ExType.typeTranslation:
        prompt.add(LText(e.prompt, size: 17, weight: FontWeight.w700));
      case ExType.formalCasual:
        prompt.add(Row(children: [Expanded(child: TText(text: it!.text, latin: it.latin, size: 22)), TSpeak(it.text)]));
      case ExType.idiom:
        prompt.add(TText(text: e.idiom!.text, latin: e.idiom!.latin, size: 22));
      case ExType.meaningCheck:
        prompt.add(Row(children: [Expanded(child: TText(text: it!.text, latin: it.latin, size: 22)), TSpeak(it.text)]));
        prompt.add(Padding(padding: const EdgeInsets.only(top: 8), child: Container(
          key: const Key('meaning-shown'),
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), color: CN.surfaceHigh.withValues(alpha: 0.6)),
          child: LText(e.prompt, size: 16, weight: FontWeight.w700),
        )));
      case ExType.spellWord:
        prompt.add(Row(children: [Expanded(child: LText(e.prompt, size: 17, weight: FontWeight.w700)), TSpeak(it!.text)]));
    }
    final body = switch (e.type) {
      ExType.wordOrder || ExType.buildSentence => _OrderBox(key: ValueKey('o${e.id}'), e: e, locked: locked, onAnswer: onAnswer),
      ExType.match => _MatchBox(key: ValueKey('m${e.id}'), e: e, locked: locked, onAnswer: onAnswer),
      ExType.typeReading || ExType.dictation || ExType.typeTranslation => _TypeBox(key: ValueKey('t${e.id}'), e: e, pack: pack, locked: locked, onAnswer: onAnswer),
      ExType.speak => _SpeakBox(key: ValueKey('s${e.id}'), e: e, pack: pack, locked: locked, onAnswer: onAnswer, speech: speech),
      ExType.listenOrder || ExType.spellWord || ExType.dialogueOrder => _OrderBox(key: ValueKey('o${e.id}'), e: e, locked: locked, onAnswer: onAnswer),
      ExType.shadowing => ShadowBox(key: ValueKey('sh${e.id}'), item: e.promptItem!, targetJa: pack.ja, locked: locked, speech: speech, onAnswer: onAnswer, skipValue: kSkipAnswer),
      ExType.pronLab => _PronBox(key: ValueKey('pl${e.id}'), e: e, pack: pack, locked: locked, onAnswer: onAnswer),
      ExType.findError => _FindErrorBox(key: ValueKey('fe${e.id}'), e: e, locked: locked, onAnswer: onAnswer),
      _ => _Options(key: ValueKey('c${e.id}'), e: e, latin: latin, locked: locked, onAnswer: onAnswer),
    };
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [...prompt, const SizedBox(height: 12), body]);
  }
}

class _Options extends StatefulWidget {
  const _Options({super.key, required this.e, required this.latin, required this.locked, required this.onAnswer});
  final Exercise e;
  final Map<String, String> latin;
  final bool locked;
  final AnswerFn onAnswer;
  @override
  State<_Options> createState() => _OptionsState();
}

class _OptionsState extends State<_Options> {
  int? _picked;
  @override
  Widget build(BuildContext context) {
    final e = widget.e;
    final target = _targetOptions(e.type);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < e.options.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: widget.locked && i == e.answer
                ? CN.success.withValues(alpha: 0.16)
                : (widget.locked && i == _picked ? CN.error.withValues(alpha: 0.14) : CN.surface),
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              key: Key('opt-$i'),
              borderRadius: BorderRadius.circular(14),
              onTap: widget.locked
                  ? null
                  : () {
                      setState(() => _picked = i);
                      widget.onAnswer(i == e.answer, e.options[i]);
                    },
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: CN.line)),
                child: e.type == ExType.register
                    ? LText(_regLabel(i, courseJa(context)), size: 15, weight: FontWeight.w700)
                    : e.type == ExType.formalCasual || e.type == ExType.meaningCheck
                    ? LText(choiceLabel(e.options[i], fa: !courseJa(context)), size: 15, weight: FontWeight.w700)
                    : target
                        ? TText(text: e.options[i], latin: e.type == ExType.listenWord || e.type == ExType.fillBlank ? null : widget.latin[e.options[i]], size: 18)
                        : LText(e.options[i], size: 15),
              ),
            ),
          ),
        ),
    ]);
  }
}

String _regLabel(int i, bool ja) => ja
    ? ['1 軽《かる》い', '2 少《すこ》し失礼《しつれい》', '3 失礼《しつれい》・下品《げひん》', '4 強《つよ》い', '5 とても強《つよ》い'][i]
    : ['۱ ملایم', '۲ کمی بی‌ادبانه', '۳ بی‌ادبانه / رکیک', '۴ تند', '۵ خیلی تند'][i];

class _OrderBox extends StatefulWidget {
  const _OrderBox({super.key, required this.e, required this.locked, required this.onAnswer});
  final Exercise e;
  final bool locked;
  final AnswerFn onAnswer;
  @override
  State<_OrderBox> createState() => _OrderBoxState();
}

class _OrderBoxState extends State<_OrderBox> {
  final List<int> _picked = [];
  @override
  Widget build(BuildContext context) {
    final e = widget.e;
    final ja = courseJa(context);
    final need = e.answerOrder.length;
    Widget chip(int i, {required bool inAnswer}) => ActionChip(
          key: Key('${inAnswer ? 'ans' : 'piece'}-$i'),
          label: TText(text: e.pieces[i], size: 17, showLatin: false),
          onPressed: widget.locked ? null : () => setState(() => inAnswer ? _picked.remove(i) : _picked.add(i)),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: CN.accent.withValues(alpha: 0.6))),
        child: Directionality(
          textDirection: ja ? TextDirection.rtl : TextDirection.ltr, // the target language's direction
          child: Wrap(spacing: 6, runSpacing: 6, children: [for (final i in _picked) chip(i, inAnswer: true)]),
        ),
      ),
      const SizedBox(height: 10),
      Directionality(
        textDirection: ja ? TextDirection.rtl : TextDirection.ltr,
        child: Wrap(spacing: 6, runSpacing: 6, children: [for (var i = 0; i < e.pieces.length; i++) if (!_picked.contains(i)) chip(i, inAnswer: false)]),
      ),
      const SizedBox(height: 10),
      FilledButton.tonal(
        key: const Key('order-check'),
        onPressed: widget.locked || _picked.length != need
            ? null
            : () => widget.onAnswer([for (final i in _picked) e.pieces[i]].join('\u0000') == [for (final i in e.answerOrder) e.pieces[i]].join('\u0000'), [for (final i in _picked) e.pieces[i]].join(e.type == ExType.spellWord ? '' : ' ')),
        child: LText(ja ? 'たしかめる' : 'بررسی'),
      ),
    ]);
  }
}

class _MatchBox extends StatefulWidget {
  const _MatchBox({super.key, required this.e, required this.locked, required this.onAnswer});
  final Exercise e;
  final bool locked;
  final AnswerFn onAnswer;
  @override
  State<_MatchBox> createState() => _MatchBoxState();
}

class _MatchBoxState extends State<_MatchBox> {
  late final List<int> _right = List.generate(widget.e.pairs.length, (i) => i)..shuffle();
  int? _left;
  final Set<int> _done = {};
  int _mistakes = 0;

  void _tapRight(int k) {
    final l = _left;
    if (l == null || widget.locked) return;
    setState(() {
      if (l == k) {
        _done.add(l);
      } else {
        _mistakes++;
      }
      _left = null;
    });
    if (_done.length == widget.e.pairs.length) widget.onAnswer(_mistakes == 0);
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.e.pairs;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        child: Column(children: [
          for (var i = 0; i < p.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ChoiceChip(
                key: Key('ml-$i'),
                selected: _left == i,
                label: TText(text: p[i].$1, size: 16, showLatin: false),
                onSelected: _done.contains(i) || widget.locked ? null : (_) => setState(() => _left = i),
              ),
            ),
        ]),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Column(children: [
          for (final k in _right)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ActionChip(
                key: Key('mr-$k'),
                backgroundColor: _done.contains(k) ? CN.success.withValues(alpha: 0.18) : null,
                label: LText(p[k].$2, size: 13),
                onPressed: _done.contains(k) ? null : () => _tapRight(k),
              ),
            ),
        ]),
      ),
    ]);
  }
}

/// Typing: Japanese side writes Persian (Persian letters or the Latin reading); Persian side writes the kana reading
/// (romaji is accepted too).
class _TypeBox extends StatefulWidget {
  const _TypeBox({super.key, required this.e, required this.pack, required this.locked, required this.onAnswer});
  final Exercise e;
  final CoursePack pack;
  final bool locked;
  final AnswerFn onAnswer;
  @override
  State<_TypeBox> createState() => _TypeBoxState();
}

String normFa(String s) => s
    .replaceAll(RegExp('[\u064B-\u0652\u0670\u0640]'), '')
    .replaceAll('ي', 'ی')
    .replaceAll('ك', 'ک')
    .replaceAll(RegExp(r'[\s\u200c\u200d.,!?؟،«»]'), '');
String normLatin(String s) => s.toLowerCase().replaceAll('ā', 'a').replaceAll(RegExp(r"[\s'\-.,!?]"), '');
String normKana(String s) => toHiraganaAll(s).replaceAll(RegExp(r'[\s。、！？]'), '');

/// A typed answer against every accepted form (dictation / write the translation).
bool typedOkAny(String typed, List<String> accepted, {required bool targetJa}) {
  if (typed.trim().isEmpty) return false;
  for (final a in accepted) {
    if (targetJa ? (normKana(typed) == normKana(a) || normLatin(typed) == normLatin(a)) : (normFa(typed) == normFa(a) || normLatin(typed) == normLatin(a))) return true;
  }
  return false;
}

bool typedOk(String typed, CItem it, {required bool targetJa}) {
  if (typed.trim().isEmpty) return false;
  if (targetJa) {
    return normKana(typed) == normKana(it.kana ?? it.text) || normKana(typed) == normKana(it.text) || normLatin(typed) == normLatin(it.latin);
  }
  return normFa(typed) == normFa(it.text) || normLatin(typed) == normLatin(it.latin);
}

class _TypeBoxState extends State<_TypeBox> {
  final _c = TextEditingController();

  void _check() {
    final e = widget.e;
    final ok = e.type == ExType.typeReading ? typedOk(_c.text, e.promptItem!, targetJa: widget.pack.ja) : typedOkAny(_c.text, e.accepted.isNotEmpty ? e.accepted : acceptedForms(e.promptItem!), targetJa: widget.pack.ja);
    widget.onAnswer(ok, _c.text.trim());
  }
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ja = courseJa(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        key: const Key('type-field'),
        controller: _c,
        enabled: !widget.locked,
        textDirection: ja ? TextDirection.rtl : TextDirection.ltr,
        decoration: InputDecoration(
            hintText: plainRuby(ja ? 'ペルシア文字《もじ》かラテン文字《もじ》で' : (widget.e.type == ExType.typeReading ? 'با کانا (یا روماجی)' : 'به ژاپنی (یا روماجی)')), border: const OutlineInputBorder()),
        onSubmitted: (_) => _check(),
      ),
      const SizedBox(height: 8),
      FilledButton.tonal(
        key: const Key('type-check'),
        onPressed: widget.locked ? null : _check,
        child: LText(ja ? 'たしかめる' : 'بررسی'),
      ),
    ]);
  }
}

/// Say it: the phone's speech recognizer hears the learner; Japanese is compared mora by mora with the verified
/// reading, Persian letter by letter with the spelling. Honest: this checks the words that were recognized, not the
/// accent; when the phone has no recognizer or no certain reading, nothing is scored (no guess).
class _SpeakBox extends StatefulWidget {
  const _SpeakBox({super.key, required this.e, required this.pack, required this.locked, required this.onAnswer, required this.speech});
  final Exercise e;
  final CoursePack pack;
  final bool locked;
  final AnswerFn onAnswer;
  final SpeechInput speech;
  @override
  State<_SpeakBox> createState() => _SpeakBoxState();
}

class _SpeakBoxState extends State<_SpeakBox> {
  bool _listening = false;
  String? _heard, _note;
  SpeechScore? _score;
  double? _faScore;

  Future<void> _go() async {
    final ja = courseJa(context);
    final lang = widget.pack.target;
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
    final said = r.text.trim();
    final it = widget.e.promptItem!;
    if (widget.pack.ja) {
      final target = toHiraganaAll(it.kana ?? it.text);
      final heard = bare(said) == bare(it.text) ? [target] : readingsFromRomaji(await RomajiMemo.of(said));
      final sc = heard.isEmpty ? null : bestSpeechScore(target, heard);
      if (!mounted) return;
      setState(() {
        _heard = said;
        _score = sc;
        if (sc == null) _note = 'خوانش مطمئنِ آنچه گفتید در دست نیست؛ نمره داده نمی‌شود (حدس زده نمی‌شود).';
      });
      if (sc != null) widget.onAnswer(sc.passed);
    } else {
      final g = gradeChars(normFa(it.text), normFa(said));
      setState(() {
        _heard = said;
        _faScore = g.score;
      });
      widget.onAnswer(g.score >= 0.8);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ja = courseJa(context);
    final it = widget.e.promptItem!;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [Expanded(child: TText(text: it.text, latin: it.latin, size: 22)), TSpeak(it.text, size: 44)]),
      const SizedBox(height: 10),
      FilledButton.icon(
        key: const Key('course-mic'),
        style: FilledButton.styleFrom(backgroundColor: _listening ? CN.primary : CN.audio, foregroundColor: _listening ? CN.onPrimary : CN.onAudio),
        onPressed: widget.locked ? null : _go,
        icon: Icon(_listening ? Icons.stop_rounded : Icons.mic_rounded),
        label: LText(_listening ? (ja ? '終《お》わる' : 'پایان') : (ja ? '話《はな》す' : 'حالا شما بگویید'), color: _listening ? CN.onPrimary : CN.onAudio),
      ),
      if (_heard != null) Padding(padding: const EdgeInsets.only(top: 8), child: LText((ja ? '聞《き》こえた言葉《ことば》：' : 'شنیده شد: ') + _heard!, size: 13.5, color: CN.textDim)),
      if (_score != null) Padding(padding: const EdgeInsets.only(top: 6), child: SpeechScoreView(score: _score!)),
      if (_faScore != null)
        Padding(padding: const EdgeInsets.only(top: 6), child: LText(ja ? '一致《いっち》 ${(_faScore! * 100).round()}%（80%以上《いじょう》で合格《ごうかく》）' : 'تطابق ${faDigitsAlways((_faScore! * 100).round())}٪', size: 14, weight: FontWeight.w800)),
      Padding(
        padding: const EdgeInsets.only(top: 6),
        child: LText(
          ja ? 'スマホの音声認識《おんせいにんしき》で、聞《き》き取《と》れた言葉《ことば》だけをくらべます。アクセントやイントネーションまでは判定《はんてい》できません。' : 'سنجش با تشخیص گفتار گوشی است: فقط واژه‌هایی که شنیده شده مقایسه می‌شوند؛ آهنگ و لهجه را دقیق نمی‌سنجد.',
          size: 11.5,
          color: CN.textFaint,
        ),
      ),
      if (_note != null) Padding(padding: const EdgeInsets.only(top: 8), child: WarnNote(text: _note!)),
      if (!widget.locked)
        TextButton(key: const Key('speak-skip'), onPressed: () => widget.onAnswer(true, kSkipAnswer), child: LText(ja ? 'とばす（話《はな》せない場所《ばしょ》にいる）' : 'رد کردن (الان نمی‌توانم حرف بزنم)', size: 12.5, color: CN.textDim)),
    ]);
  }
}

class _Feedback extends StatelessWidget {
  const _Feedback({required this.e, required this.ok, required this.latin, required this.pack, this.picked, this.points = 0});
  final Exercise e;
  final bool ok;
  final Map<String, String> latin;
  final CoursePack pack;
  final String? picked;
  final int points;
  @override
  Widget build(BuildContext context) {
    final ja = courseJa(context);
    final it = e.item;
    String? right;
    if (e.type == ExType.wordOrder || e.type == ExType.buildSentence || e.type == ExType.listenOrder) right = it?.text;
    if (e.type == ExType.typeReading) right = '${it?.text}  ${it?.kana ?? ''}  ${it?.latin ?? ''}';
    if (e.type == ExType.dictation || e.type == ExType.typeTranslation) right = it?.text;
    final f = feedbackFor(e, ok: ok, picked: picked, pack: pack);
    final showMeaning = it != null && e.type != ExType.typeReading && !f.why.any((w) => w.contains(it.meaning));
    return Container(
      key: Key(ok ? 'fb-ok' : 'fb-bad'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: (ok ? CN.success : CN.error).withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: LText(ok ? (ja ? '正解《せいかい》！' : 'درست!') : (ja ? 'ざんねん' : 'نه هنوز'), size: 15, weight: FontWeight.w900, color: ok ? CN.success : CN.errorText)),
          if (points > 0)
            Container(
              key: const Key('fb-xp'),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(color: CN.accent.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(10)),
              child: LText(ja ? '+$points ポイント' : '+${faDigitsAlways(points)} امتیاز', size: 12, weight: FontWeight.w800, color: CN.accentText),
            ),
        ]),
        if (right != null && !ok) Padding(padding: const EdgeInsets.only(top: 4), child: TText(text: right, latin: e.type == ExType.typeReading ? null : it?.latin, size: 17)),
        // the sentence of this exercise, piece by piece (after answering, so it never gives the answer away)
        if (it != null && !it.isWord)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Padding(
              padding: const EdgeInsets.only(top: 6),
              child: DnaChip(rubyBase(it.text), key: const Key('fb-dna')),
            ),
          ),
        if (showMeaning) Padding(padding: const EdgeInsets.only(top: 4), child: LText(it.meaning, size: 13, color: CN.textDim)),
        if (f.why.isNotEmpty) ...[
          Padding(padding: const EdgeInsets.only(top: 8), child: LText(ja ? 'なぜ？' : 'چرا؟', size: 12.5, weight: FontWeight.w900, color: CN.accentText)),
          Column(key: const Key('fb-why'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (final w in f.why) Padding(padding: const EdgeInsets.only(top: 2), child: LText(w, size: 13))]),
        ],
        if (f.natural != null && f.natural != right) ...[
          Padding(padding: const EdgeInsets.only(top: 8), child: LText(ja ? 'もっと自然《しぜん》な形《かたち》' : 'حالت طبیعی‌تر', size: 12.5, weight: FontWeight.w900, color: CN.accentText)),
          Padding(
            key: const Key('fb-natural'),
            padding: const EdgeInsets.only(top: 2),
            child: Row(children: [Expanded(child: TText(text: f.natural!, latin: latin[f.natural!], size: 16)), TDna(f.natural!, size: 28)]),
          ),
        ],
        if (f.accepted.isNotEmpty) ...[
          Padding(padding: const EdgeInsets.only(top: 8), child: LText(ja ? 'ほかの正《ただ》しい答《こた》え' : 'جواب‌های درست دیگر', size: 12.5, weight: FontWeight.w900, color: CN.accentText)),
          Padding(
            key: const Key('fb-accepted'),
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(spacing: 6, runSpacing: 6, children: [
              for (final a in f.accepted.take(6))
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: CN.line)),
                  child: TText(text: a, size: 14, showLatin: false),
                ),
            ]),
          ),
        ],
      ]),
    );
  }
}

/// «تکه‌ی غلط را لمس کنید» / 「まちがいさがし」: the pieces of a recorded wrong sentence; tap the wrong one.
class _FindErrorBox extends StatefulWidget {
  const _FindErrorBox({super.key, required this.e, required this.locked, required this.onAnswer});
  final Exercise e;
  final bool locked;
  final AnswerFn onAnswer;
  @override
  State<_FindErrorBox> createState() => _FindErrorBoxState();
}

class _FindErrorBoxState extends State<_FindErrorBox> {
  int? _tap;
  @override
  Widget build(BuildContext context) {
    final e = widget.e;
    final ja = courseJa(context);
    return Directionality(
      textDirection: ja ? TextDirection.rtl : TextDirection.ltr, // the target language's direction
      child: Wrap(spacing: 8, runSpacing: 8, children: [
        for (var i = 0; i < e.options.length; i++)
          ActionChip(
            key: Key('err-piece-$i'),
            backgroundColor: widget.locked && i == e.answer ? CN.error.withValues(alpha: 0.2) : (widget.locked && i == _tap ? CN.surfaceHigh : null),
            label: TText(text: e.options[i], size: 18, showLatin: false),
            onPressed: widget.locked
                ? null
                : () {
                    setState(() => _tap = i);
                    widget.onAnswer(i == e.answer, e.options[i]);
                  },
          ),
      ]),
    );
  }
}

/// «تلفظ در آزمایشگاه» / 「発音《はつおん》ラボ」: opens the pronunciation lab with the line; its overall score (sounds,
/// length, pitch against the on-device reference voice) decides the answer (≥ 70 %). When the lab could not score
/// (no recognizer, no reference voice), nothing is counted and the learner may go on.
class _PronBox extends StatefulWidget {
  const _PronBox({super.key, required this.e, required this.pack, required this.locked, required this.onAnswer});
  final Exercise e;
  final CoursePack pack;
  final bool locked;
  final AnswerFn onAnswer;
  @override
  State<_PronBox> createState() => _PronBoxState();
}

class _PronBoxState extends State<_PronBox> {
  PronResult? _last;
  Future<void> _open() async {
    final it = widget.e.promptItem!;
    final lang = widget.pack.target;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PronLabScreen(
        unit: SpeechUnit(lang: lang, display: it.text, speak: lang == 'ja' ? (it.kana ?? it.text) : it.text, line: 0),
        jaSide: !widget.pack.ja,
        onResult: (r) => _last = r,
      ),
    ));
    if (!mounted) return;
    final o = _last?.overall;
    if (o != null) {
      widget.onAnswer(o >= 0.7, '${(o * 100).round()}%');
    } else {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final ja = courseJa(context);
    final it = widget.e.promptItem!;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [Expanded(child: TText(text: it.text, latin: it.latin, size: 22)), TSpeak(it.text, size: 40)]),
      const SizedBox(height: 10),
      FilledButton.icon(
        key: const Key('pron-open'),
        onPressed: widget.locked ? null : _open,
        icon: const Icon(Icons.graphic_eq_rounded),
        label: LText(ja ? '発音《はつおん》ラボをひらく' : 'باز کردن آزمایشگاه تلفظ', color: widget.locked ? CN.textDim : CN.onPrimary, weight: FontWeight.w800),
      ),
      if (_last != null && _last!.overall == null)
        Padding(padding: const EdgeInsets.only(top: 8), child: WarnNote(text: plainRuby(ja ? 'ラボで点数《てんすう》が出《で》なかったので、この問題《もんだい》は数《かぞ》えません。' : 'آزمایشگاه نمره‌ای نداد؛ این سؤال حساب نمی‌شود.'))),
      if (!widget.locked)
        TextButton(key: const Key('pron-skip'), onPressed: () => widget.onAnswer(true, kSkipAnswer), child: LText(ja ? 'とばす（話《はな》せない場所《ばしょ》にいる）' : 'رد کردن (الان نمی‌توانم حرف بزنم)', size: 12.5, color: CN.textDim)),
    ]);
  }
}

class _WrongRow extends StatelessWidget {
  const _WrongRow({required this.e, required this.latin});
  final Exercise e;
  final Map<String, String> latin;
  @override
  Widget build(BuildContext context) {
    final it = e.item;
    if (it == null) {
      final t = e.options.isNotEmpty ? e.options[e.answer] : e.prompt;
      return Container(padding: const EdgeInsets.all(10), decoration: CN.card(radius: 14), child: TText(text: t, latin: latin[t], size: 16));
    }
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: CN.card(radius: 14),
      child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [TText(text: it.text, latin: it.latin, size: 17), LText(it.meaning, size: 12.5, color: CN.textDim)])),
        TSpeak(it.text, size: 30),
        if (!it.isWord) TDna(it.text, size: 30),
      ]),
    );
  }
}

// keep JaText import used (style helper for Japanese option chips on some palettes)
TextStyle courseJaStyle(double s) => JaText.style(size: s);
