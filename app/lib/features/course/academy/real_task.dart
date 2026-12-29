// «کار واقعی» / 「本番《ほんばん》」 — the step after a passed lesson exam: use the lesson's own lines in a small real
// situation with the app's AI as the other person (e.g. order tea), 2–3 turns. AI replies are always labelled as AI.
// No internet / no quota left / server error: the step still works — the "other person" answers with the closest
// line of the lesson itself and the app shows which lesson words were used (labelled «بدون اینترنت — از جمله‌های
// خود درس» / 「オフライン：レッスンの文《ぶん》から」, never presented as AI).
// Done = two of the learner's own messages each use at least one word of the lesson.
import 'dart:async';

import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../audio/speech_input.dart';
import '../../../core/mode/app_side.dart';
import '../../../core/widgets/cn_widgets.dart';
import '../../learn/fa/fa_course_screen.dart' show faStyle;
import '../../../core/widgets/ja_text.dart';
import '../course_model.dart';
import '../course_widgets.dart';
import 'academy_ai.dart';
import 'academy_rules.dart';
import 'academy_store.dart';

String _normFa(String s) => s.replaceAll('\u064A', '\u06CC').replaceAll('\u0643', '\u06A9').replaceAll(RegExp('[\u064B-\u0652\u0670\u0640\u200c]'), '').replaceAll(RegExp(r'[.,!?؟،«»:؛]'), ' ');
String _normJa(String s) => s.replaceAll(RegExp(r'[\s。、！？「」…〜.,!?]'), '');

/// Lesson words found in [msg] (a word counts when its text — or, for Japanese, its recorded kana — is in the message).
List<CItem> lessonWordsIn(String msg, CLesson l, {required bool targetJa}) {
  final out = <CItem>[];
  if (targetJa) {
    final m = _normJa(msg);
    for (final w in l.words) {
      final t = _normJa(w.text.replaceAll('〜', ''));
      final k = _normJa((w.kana ?? '').replaceAll('〜', ''));
      if ((t.isNotEmpty && m.contains(t)) || (k.length >= 2 && m.contains(k))) out.add(w);
    }
  } else {
    final words = _normFa(msg).split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toSet();
    final whole = ' ${words.join(' ')} ';
    for (final w in l.words) {
      final t = _normFa(w.text).trim();
      if (t.isEmpty) continue;
      if (t.contains(' ') ? whole.contains(' $t ') : words.contains(t)) out.add(w);
    }
  }
  return out;
}

/// The lesson line (sentence or dialogue line) sharing the most pieces with [msg], for the offline partner.
String? closestLine(String msg, CLesson l, {required bool targetJa}) {
  final cands = <String>[for (final s in l.sentences) s.text, for (final d in l.dialogue) d['t'] as String];
  if (cands.isEmpty) return null;
  Set<String> grams(String s) {
    if (targetJa) {
      final t = _normJa(s);
      return {for (var i = 0; i + 1 < t.length; i++) t.substring(i, i + 2)};
    }
    return _normFa(s).split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toSet();
  }

  final g = grams(msg);
  String? best;
  var score = -1.0;
  for (final c in cands) {
    final h = grams(c);
    if (h.isEmpty) continue;
    final s = g.intersection(h).length / h.length;
    if (s > score && _normJa(c) != _normJa(msg)) {
      score = s;
      best = c;
    }
  }
  return best;
}

class RealTaskTurn {
  const RealTaskTurn({required this.user, required this.text, this.ai = false, this.offline = false, this.used = const []});
  final bool user;
  final String text;

  /// The reply came from the AI (labelled).
  final bool ai;

  /// The reply is a lesson line chosen on the device (no AI).
  final bool offline;
  final List<String> used;
}

/// Done when ≥ 2 learner messages each used a lesson word.
bool realTaskComplete(List<RealTaskTurn> turns) => turns.where((t) => t.user && t.used.isNotEmpty).length >= 2;

class RealTaskScreen extends StatefulWidget {
  const RealTaskScreen({super.key, required this.pack, required this.lesson, required this.side, this.speech});
  final CoursePack pack;
  final CLesson lesson;
  final AppSide side;
  final SpeechInput? speech;
  @override
  State<RealTaskScreen> createState() => _RealTaskScreenState();
}

class _RealTaskScreenState extends State<RealTaskScreen> {
  final _c = TextEditingController();
  final List<RealTaskTurn> _turns = [];
  bool _busy = false, _done = false, _listening = false;
  String? _notice;

  bool get fa => widget.side == AppSide.fa;
  bool get targetJa => widget.pack.ja;

  @override
  void initState() {
    super.initState();
    _done = AcademyStore.instanceOrNull?.realTasksDone(widget.side).contains(widget.lesson.id) ?? false;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  List<String> get _lines => [for (final s in widget.lesson.sentences) s.text, for (final d in widget.lesson.dialogue) d['t'] as String];

  Future<void> _send() async {
    final msg = _c.text.trim();
    if (msg.isEmpty || _busy) return;
    final used = lessonWordsIn(msg, widget.lesson, targetJa: targetJa);
    setState(() {
      _turns.add(RealTaskTurn(user: true, text: msg, used: [for (final w in used) w.text]));
      _c.clear();
      _busy = true;
      _notice = null;
    });
    final st = AcademyStore.instanceOrNull;
    for (final w in used) {
      st?.remember(widget.side, w.id, lesson: widget.lesson.id, correct: true, speaking: true);
    }
    String reply;
    var ai = false;
    try {
      reply = await AcademyAi.ask(
        widget.side,
        role: 'partner',
        message: msg,
        history: [for (final t in _turns.take(_turns.length - 1)) AiTurn(t.user, t.text)],
        title: rubyBase(widget.lesson.title),
        lines: _lines,
        goal: plainRuby(widget.lesson.goal),
      );
      ai = true;
    } on AcademyAiError catch (e) {
      reply = closestLine(msg, widget.lesson, targetJa: targetJa) ?? (_lines.isNotEmpty ? _lines.first : '');
      _notice = switch (e.kind) {
        'quota' => fa
            ? 'سهمیه‌ی امروز هوش مصنوعی تمام شد${e.resetAt == null ? '' : ' (دوباره از ${faTimeOf(e.resetAt!)})'}؛ طرف مقابل فعلاً با جمله‌های خود درس جواب می‌دهد.'
            : '今日《きょう》のAIの上限《じょうげん》に達《たっ》しました${e.resetAt == null ? '' : '（${jaTimeOf(e.resetAt!)}から再開《さいかい》）'}。いまはレッスンの文《ぶん》で返事《へんじ》します。',
        'offline' => fa ? 'اینترنت وصل نیست؛ طرف مقابل با جمله‌های خود درس جواب می‌دهد (هوش مصنوعی نیست).' : 'オフラインです。相手《あいて》はレッスンの文《ぶん》で返事《へんじ》します（AIではありません）。',
        _ => fa ? 'هوش مصنوعی الان جواب نداد؛ با جمله‌های خود درس ادامه می‌دهیم.' : 'AIが今《いま》は答《こた》えられません。レッスンの文《ぶん》で続《つづ》けます。',
      };
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _turns.add(RealTaskTurn(user: false, text: reply, ai: ai, offline: !ai));
    });
    if (!_done && realTaskComplete(_turns)) {
      st?.markRealTask(widget.side, widget.lesson.id, turns: _turns.where((t) => t.user).length, ai: _turns.any((t) => t.ai));
      st?.addXp(widget.side, Xp.realTask, 'task:${widget.lesson.id}');
      setState(() => _done = true);
    }
  }

  Future<void> _mic() async {
    final sp = widget.speech ?? DeviceSpeechInput.I;
    final lang = widget.pack.target;
    if (_listening) {
      await sp.stop();
      return;
    }
    if (!await sp.supports(lang)) {
      setState(() => _notice = fa ? sttInstallHintFa('ja') : 'このスマホにはペルシア語《ご》の音声認識《おんせいにんしき》がありません。書《か》いて送《おく》ってください。');
      return;
    }
    setState(() => _listening = true);
    final r = await sp.listen(lang, onPartial: (t) {
      if (mounted) _c.text = t;
    });
    if (!mounted) return;
    setState(() {
      _listening = false;
      if (r.outcome == SttOutcome.text) _c.text = r.text;
    });
  }

  Widget _bubble(RealTaskTurn t) {
    final targetStyle = targetJa ? JaText.style(size: 17, weight: FontWeight.w600) : faStyle(17);
    return Align(
      alignment: t.user ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
      child: Container(
        key: Key(t.user ? 'task-user' : (t.ai ? 'task-ai' : 'task-offline')),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.all(10),
        constraints: const BoxConstraints(maxWidth: 520),
        decoration: BoxDecoration(color: t.user ? CN.primary.withValues(alpha: 0.14) : CN.surfaceHigh.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(14)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (!t.user)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: LText(
                key: Key(t.ai ? 'ai-label' : 'offline-label'),
                t.ai ? (fa ? 'پاسخ هوش مصنوعی — ممکن است اشتباه باشد' : 'AIの回答《かいとう》（まちがいの可能性《かのうせい》あり）') : (fa ? 'بدون هوش مصنوعی — جمله‌ای از خود درس' : 'AIなし：レッスンの文《ぶん》から'),
                size: 11,
                weight: FontWeight.w800,
                color: t.ai ? CN.accentText : CN.textDim,
              ),
            ),
          // the AI reply mixes the target language and a note in the learner's language: shown as written
          t.user || !t.ai
              ? Directionality(textDirection: targetJa ? TextDirection.ltr : TextDirection.rtl, child: Text(t.text, style: targetStyle))
              : LText(t.text, size: 15),
          if (t.user)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: LText(
                t.used.isEmpty
                    ? (fa ? 'واژه‌ای از این درس در جمله نبود — یکی از واژه‌های درس را به کار ببرید.' : 'このレッスンの言葉《ことば》が入《はい》っていません。レッスンの言葉《ことば》を使《つか》ってみましょう。')
                    : (fa ? 'واژه‌های درس: ${t.used.join('، ')}' : 'レッスンの言葉《ことば》：${t.used.join('、')}'),
                size: 11.5,
                color: t.used.isEmpty ? CN.errorText : CN.success,
              ),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lesson;
    return coursePage(
      context,
      title: fa ? 'کار واقعی: ${l.title}' : '本番《ほんばん》：${l.title}',
      body: ListView(padding: cnPagePadding(context, top: 12), children: [
        Container(
          key: const Key('task-brief'),
          padding: const EdgeInsets.all(14),
          decoration: CN.card(glow: CN.primary),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(Icons.storefront_rounded, color: CN.accent),
              const SizedBox(width: 8),
              Expanded(child: LText(fa ? 'با جمله‌های همین درس این کار را انجام بده' : 'このレッスンの文《ぶん》で、やってみよう', size: 15, weight: FontWeight.w900)),
              FeatureNewBadge(ja: !fa),
            ]),
            const SizedBox(height: 6),
            LText(l.goal, size: 14),
            const SizedBox(height: 6),
            LText(
              fa ? 'دو پیام بفرستید که در هر کدام دست‌کم یک واژه‌ی درس باشد. طرف مقابل هوش مصنوعیِ خود برنامه است (برچسب دارد)؛ بدون اینترنت هم با جمله‌های درس ادامه می‌دهیم.' : 'レッスンの言葉《ことば》を1つ以上《いじょう》使《つか》って、2回《かい》送《おく》ってください。相手《あいて》はアプリのAI（表示《ひょうじ》あり）。オフラインでもレッスンの文《ぶん》で続《つづ》けられます。',
              size: 12.5,
              color: CN.textDim,
            ),
          ]),
        ),
        const SizedBox(height: 10),
        LText(fa ? 'جمله‌های درس (لمس کنید تا در کادر بیاید):' : 'レッスンの文《ぶん》（タップすると入力欄《にゅうりょくらん》に入《はい》ります）：', size: 12.5, weight: FontWeight.w800, color: CN.textDim),
        const SizedBox(height: 6),
        Directionality(
          textDirection: targetJa ? TextDirection.ltr : TextDirection.rtl,
          child: Wrap(spacing: 6, runSpacing: 6, children: [
            for (final (i, s) in l.sentences.take(8).indexed)
              ActionChip(
                key: Key('task-line-$i'),
                label: TText(text: s.text, size: 14, showLatin: false),
                onPressed: () => setState(() => _c.text = _c.text.isEmpty ? s.text : '${_c.text}${targetJa ? '' : ' '}${s.text}'),
              ),
          ]),
        ),
        const SizedBox(height: 12),
        for (final t in _turns) _bubble(t),
        if (_busy) const Padding(padding: EdgeInsets.all(8), child: Center(child: CNLoader(size: 20))),
        if (_notice != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: WarnNote(text: plainRuby(_notice!))),
        if (_done)
          Padding(
            key: const Key('task-done'),
            padding: const EdgeInsets.only(bottom: 8),
            child: GoldNote(text: plainRuby(fa ? 'آفرین! کار واقعی این درس انجام شد. واژه‌هایی که به کار بردید در «تو حرف زدن بلدم» ثبت شدند.' : 'よくできました！このレッスンの本番《ほんばん》ができました。使《つか》った言葉《ことば》は「話《はな》すときに使《つか》える」に記録《きろく》しました。')),
          ),
        const SizedBox(height: 90),
      ]),
      bottom: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: Row(children: [
            IconButton(key: const Key('task-mic'), onPressed: _mic, icon: Icon(_listening ? Icons.stop_rounded : Icons.mic_rounded, color: CN.audio)),
            Expanded(
              child: TextField(
                key: const Key('task-field'),
                controller: _c,
                textDirection: targetJa ? TextDirection.ltr : TextDirection.rtl,
                minLines: 1,
                maxLines: 3,
                decoration: InputDecoration(hintText: fa ? 'به ژاپنی بنویسید…' : 'ペルシア語で書いてください…', border: const OutlineInputBorder(), isDense: true),
                onSubmitted: (_) => _send(),
              ),
            ),
            IconButton(key: const Key('task-send'), onPressed: _busy ? null : _send, icon: Icon(Icons.send_rounded, color: CN.primary)),
          ]),
        ),
      ),
    );
  }
}

String faTimeOf(DateTime t) => faDigitsAlways('${t.toLocal().hour.toString().padLeft(2, '0')}:${t.toLocal().minute.toString().padLeft(2, '0')}');
String jaTimeOf(DateTime t) => '${t.toLocal().hour}:${t.toLocal().minute.toString().padLeft(2, '0')}';
