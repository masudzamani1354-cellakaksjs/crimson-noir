// Staged tests and timed mock exams.
//   ExamsScreen   — Persian-speaker side (Persian UI): N5–N1, 10 stages each + a timed mock exam per level.
//   FaTestsScreen — Japanese-speaker side (Japanese UI): Persian tests, 3 levels × 10 stages.
// Both say plainly that the questions are made from this app's content and are NOT official JLPT questions.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../app/theme.dart';
import '../../../core/widgets/ruby_label.dart';
import '../../../audio/voice_service.dart';
import '../../../audio/widgets/speak.dart';
import '../../../audio/widgets/voice_picker.dart';
import '../../../core/widgets/cn_widgets.dart';
import '../../../core/widgets/ja_text.dart';
import '../../voice/content.dart';
import '../fa/fa_conjugator.dart';
import '../learn_pack.dart';
import '../learn_widgets.dart';
import 'exam_builder.dart';
import '../../../audio/widgets/fa_karaoke.dart';
import '../../../core/mode/app_side.dart';

class ExamScores {
  ExamScores._();
  static Future<int?> best(String key) async {
    try {
      return (await SharedPreferences.getInstance()).getInt('exam.best.$key');
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(String key, int score) async {
    try {
      final p = await SharedPreferences.getInstance();
      if ((p.getInt('exam.best.$key') ?? -1) < score) await p.setInt('exam.best.$key', score);
    } catch (_) {}
  }
}

// ───────────────────────────── Persian-speaker side ─────────────────────────────

class ExamsScreen extends StatelessWidget {
  const ExamsScreen({super.key});
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: kJlptLevels.length,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('آزمون‌ها (تمرینیِ JLPT)'),
            actions: const [VoiceMenuButton()],
            bottom: TabBar(indicatorColor: CN.primary, tabs: [for (final l in kJlptLevels) Tab(text: l)]),
          ),
          body: TabBarView(children: [for (final l in kJlptLevels) _LevelPage(level: l)]),
        ),
      );
}

class _LevelPage extends StatelessWidget {
  const _LevelPage({required this.level});
  final String level;
  @override
  Widget build(BuildContext context) => ListView(padding: cnPagePadding(context, top: 10), children: [
        const WarnNote(text: 'این سؤال‌ها از محتوای خودِ برنامه ساخته شده‌اند (درس‌های دستور، حروف اضافه، کیگو). سؤالِ رسمیِ JLPT نیستند؛ فقط برای تمرین‌اند.', icon: Icons.info_outline_rounded),
        const SizedBox(height: 10),
        PressableCard(
          key: Key('mock-$level'),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ExamRunScreen.jlptMock(level: level))),
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            Icon(Icons.timer_rounded, color: CN.primary, size: 34),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('آزمونِ کاملِ $level (زمان‌دار)', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                Text('واژه، دستور، درک مطلب، شنیداری · ${faDigits(kMockSections.values.reduce((a, b) => a + b))} سؤال · ${faDigits(kMockMinutes[level]!)} دقیقه', style: TextStyle(fontSize: 12.5, color: CN.textDim)),
              ]),
            ),
            _Best(keyName: 'mock.$level'),
          ]),
        ),
        Padding(padding: const EdgeInsets.fromLTRB(4, 16, 4, 6), child: Text('مرحله‌ها', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: CN.accentText))),
        for (var s = 0; s < kStagesPerLevel; s++)
          LearnTile(
            key: Key('stage-$level-$s'),
            glyph: faDigits(s + 1),
            title: 'مرحله‌ی ${faDigits(s + 1)}',
            subtitle: '${faDigits(kStageSize)} سؤالِ ترکیبی',
            trailing: _Best(keyName: 'stage.$level.$s'),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ExamRunScreen.jlptStage(level: level, stage: s))),
          ).stagger(s),
      ]);
}

class _Best extends StatelessWidget {
  const _Best({required this.keyName, this.ja = false});
  final String keyName;
  final bool ja;
  @override
  Widget build(BuildContext context) => FutureBuilder<int?>(
        future: ExamScores.best(keyName),
        builder: (context, s) => s.data == null
            ? Icon(forwardChevron, color: CN.textDim)
            : TagChip(ja ? '最高 ${s.data}%' : 'بهترین ${faDigits(s.data!)}٪', color: s.data! >= 80 ? CN.success : CN.accent),
      );
}

/// Runs a list of questions; optional time limit; result screen with the score per kind.
class ExamRunScreen extends StatefulWidget {
  const ExamRunScreen({super.key, required this.title, required this.load, required this.scoreKey, this.minutes, this.ja = false});
  final String title, scoreKey;
  final Future<List<ExamQ>> Function() load;
  final int? minutes;
  final bool ja;

  factory ExamRunScreen.jlptStage({required String level, required int stage}) => ExamRunScreen(
        title: '$level · مرحله‌ی ${faDigits(stage + 1)}',
        scoreKey: 'stage.$level.$stage',
        load: () async => buildJlptStage(
          grammar: await ContentStore.load('grammar'),
          particles: await LearnPacks.load('particles'),
          keigo: await LearnPacks.load('keigo'),
          level: level,
          stage: stage,
        ),
      );

  factory ExamRunScreen.jlptMock({required String level}) => ExamRunScreen(
        title: 'آزمونِ کاملِ $level',
        scoreKey: 'mock.$level',
        minutes: kMockMinutes[level],
        load: () async => buildJlptMock(grammar: await ContentStore.load('grammar'), level: level, seed: DateTime.now().millisecondsSinceEpoch),
      );

  factory ExamRunScreen.faStage({required int level, required int stage}) => ExamRunScreen(
        title: '${kFaLevels[level]}・ステージ${stage + 1}',
        scoreKey: 'fa.$level.$stage',
        ja: true,
        load: () async {
          final vs = await ContentStore.load('fa_verbs');
          return buildFaStage(
            verbs: [for (final v in maps(vs['verbs'])) FaVerb.fromJson(v)],
            culture: await LearnPacks.load('culture'),
            ency: await LearnPacks.load('ency'),
            course: await LearnPacks.load('fa_course'),
            phrases: await LearnPacks.load('fa_phrases'),
            level: level,
            stage: stage,
          );
        },
      );

  @override
  State<ExamRunScreen> createState() => _ExamRunScreenState();
}

class _ExamRunScreenState extends State<ExamRunScreen> {
  late final Future<List<ExamQ>> _qs = widget.load();
  int _i = 0;
  final _answers = <int, bool>{};
  Timer? _timer;
  int _left = 0;
  bool _done = false;

  bool get ja => widget.ja;

  @override
  void initState() {
    super.initState();
    if (widget.minutes != null) {
      _left = widget.minutes! * 60;
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {
          _left--;
          if (_left <= 0) _finish();
        });
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _finish() {
    _timer?.cancel();
    _done = true;
  }

  String _kindLabel(ExamKind k) => ja
      ? switch (k) {
          ExamKind.faConj => '動詞',
          ExamKind.faPhrase => 'フレーズ',
          ExamKind.faWord => 'ことば',
          ExamKind.faLetter => '文字',
          ExamKind.faWriting => 'つづり',
          ExamKind.faListen => '聞き取り',
          ExamKind.faGrammar => '文法',
          _ => k.name,
        }
      : switch (k) {
          ExamKind.vocab => 'واژه و خوانش',
          ExamKind.grammar => 'دستور',
          ExamKind.particle => 'حروف اضافه',
          ExamKind.keigo => 'کیگو',
          ExamKind.reading => 'درک مطلب',
          ExamKind.listening => 'شنیداری',
          _ => k.name,
        };

  String _question(ExamQ q) => ja
      ? switch (q.kind) {
          ExamKind.faConj => '正しい形はどれ？',
          ExamKind.faPhrase => '意味はどれ？',
          ExamKind.faWord => 'ペルシア語ではどれ？',
          ExamKind.faListen => '聞いて、意味をえらびましょう。',
          _ => '',
        }
      : switch (q.kind) {
          ExamKind.vocab => 'کلمه‌ی پررنگ چطور خوانده می‌شود؟',
          ExamKind.grammar => 'این جمله از کدام ساختار استفاده می‌کند؟',
          ExamKind.particle => 'کدام حرف جای خالی را پر می‌کند؟',
          ExamKind.keigo => 'شکلِ درست کدام است؟',
          ExamKind.reading => 'معنیِ درستِ جمله کدام است؟',
          ExamKind.listening => 'گوش کن: معنیِ جمله‌ای که شنیدی کدام است؟',
          _ => '',
        };

  Widget _stem(ExamQ q, bool answered) {
    switch (q.kind) {
      case ExamKind.vocab:
        final s = q.stem, f = q.focus!;
        final at = s.indexOf(f);
        final base = JaText.style(size: 21, weight: FontWeight.w600);
        return Directionality(
          textDirection: TextDirection.ltr,
          child: Text.rich(TextSpan(style: base, children: [
            TextSpan(text: s.substring(0, at)),
            TextSpan(text: f, style: base.copyWith(fontWeight: FontWeight.w900, color: CN.primaryText, decoration: TextDecoration.underline)),
            TextSpan(text: s.substring(at + f.length)),
          ])),
        );
      case ExamKind.listening:
        return Row(children: [
          SpeakButton(size: 52, request: () => SpeakRequest(q.speak ?? q.stem, clipId: q.clipId)),
          const SizedBox(width: 12),
          Expanded(child: answered ? Text(q.stem, style: JaText.style(size: 18)) : Text('▶ برای شنیدن بزن (چند بار هم می‌شود)', style: TextStyle(color: CN.textDim))),
        ]);
      case ExamKind.faListen:
        // only heard until answered; then the Persian text (and, below, the Latin reading) appear
        return Row(children: [
          SpeakButton(key: const Key('exam-listen'), size: 56, tooltip: '再生', request: () => SpeakRequest(q.speak ?? q.stem, lang: 'fa')),
          const SizedBox(width: 12),
          Expanded(
            child: answered
                ? FaKaraokeText(q.stem, style: TextStyle(fontFamily: CN.faFont, fontSize: 21, fontWeight: FontWeight.w800, color: CN.primaryText))
                : RubyLabel('▶をおして聞《き》いてください（何度《なんど》でも）。', style: JaText.style(size: 14, color: CN.textDim).copyWith(height: 1.5)),
          ),
        ]);
      case ExamKind.faConj:
      case ExamKind.faPhrase:
        return Row(children: [
          Expanded(
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Text(q.stem, style: TextStyle(fontFamily: CN.faFont, fontSize: 24, fontWeight: FontWeight.w800, color: CN.primaryText)),
            ),
          ),
          if (q.kind == ExamKind.faPhrase) SpeakButton(size: 40, tooltip: '再生', request: () => SpeakRequest(q.speak ?? q.stem, lang: 'fa')),
        ]);
      case ExamKind.faWord:
        return RubyLabel(q.stem, style: JaText.style(size: 21, weight: FontWeight.w800).copyWith(height: 1.5));
      case ExamKind.faLetter:
      case ExamKind.faWriting:
      case ExamKind.faGrammar:
        return RubyLabel(q.question ?? q.stem, style: JaText.style(size: 18, weight: FontWeight.w800).copyWith(height: 1.5));
      default:
        return Directionality(textDirection: TextDirection.ltr, child: Text(q.stem, style: JaText.style(size: 21, weight: FontWeight.w600)));
    }
  }

  bool _jaOptions(ExamQ q) => switch (q.kind) {
        ExamKind.vocab || ExamKind.grammar || ExamKind.particle || ExamKind.keigo => true,
        ExamKind.faPhrase || ExamKind.faListen => true,
        ExamKind.faGrammar => !q.faOptions,
        _ => false,
      };

  @override
  Widget build(BuildContext context) {
    final page = Scaffold(
      appBar: AppBar(
        title: Text(widget.title, style: ja ? JaText.style(size: 17, weight: FontWeight.w700) : null),
        actions: [
          if (widget.minutes != null && !_done)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: TagChip(
                  '${(_left ~/ 60).toString().padLeft(2, '0')}:${(_left % 60).toString().padLeft(2, '0')}',
                  icon: Icons.timer_rounded,
                  color: _left < 120 ? CN.error : CN.accent,
                ),
              ),
            ),
          const VoiceMenuButton(),
        ],
      ),
      body: FutureBuilder<List<ExamQ>>(
        future: _qs,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Text('${snap.error}'));
          if (!snap.hasData) return const Center(child: CNLoader(size: 22));
          final qs = snap.data!;
          if (qs.isEmpty) return Center(child: Text(ja ? '問題がありません。' : 'سؤالی نیست.'));
          if (_done || _i >= qs.length) return _result(qs);
          final q = qs[_i];
          final answered = _answers.containsKey(_i);
          return ListView(padding: cnPagePadding(context, top: 10), children: [
            CNProgress(value: (_i + (answered ? 1 : 0)) / qs.length, color: CN.primary, backgroundColor: CN.line),
            const SizedBox(height: 8),
            Text(ja ? '${_i + 1} / ${qs.length}・${_kindLabel(q.kind)}' : '${faDigits(_i + 1)} از ${faDigits(qs.length)} · ${_kindLabel(q.kind)}', style: TextStyle(color: CN.textDim, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            McqCard(
              key: ValueKey('q$_i'),
              header: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _stem(q, answered),
                  if (q.sub != null && (q.kind == ExamKind.faConj || q.kind == ExamKind.faPhrase || q.kind == ExamKind.keigo || (answered && q.kind != ExamKind.reading)))
                    Padding(padding: const EdgeInsets.only(top: 4), child: ja ? RubyLabel(q.sub!, style: JaText.style(size: 13.5, color: CN.textDim).copyWith(height: 1.5)) : Text(q.sub!, style: TextStyle(color: CN.textDim))),
                ]),
              ),
              question: _question(q),
              options: q.options,
              answer: q.answer,
              explain: q.explain, // ruby markup: GoldNote draws readings above the kanji (RubyLabel)
              jaOptions: _jaOptions(q),
              rtlOptions: q.faOptions,
              onAnswer: (ok) => setState(() => _answers[_i] = ok),
            ),
            if (answered)
              FilledButton.icon(
                key: const Key('exam-next'),
                onPressed: () => setState(() {
                  _i++;
                  if (_i >= qs.length) _finish();
                }),
                icon: const Icon(Icons.arrow_forward_rounded), // mirrors itself on the RTL side
                iconAlignment: IconAlignment.end,
                label: Text(ja ? (_i + 1 >= qs.length ? '結果を見る' : '次へ') : (_i + 1 >= qs.length ? 'دیدنِ نتیجه' : 'بعدی')),
              ),
          ]);
        },
      ),
    );
    return ja ? Directionality(textDirection: TextDirection.ltr, child: page) : page;
  }

  Widget _result(List<ExamQ> qs) {
    final right = _answers.values.where((v) => v).length;
    final pct = (right * 100 / qs.length).round();
    unawaited(ExamScores.save(widget.scoreKey, pct));
    final byKind = <ExamKind, (int, int)>{};
    for (final (i, q) in qs.indexed) {
      final (r, n) = byKind[q.kind] ?? (0, 0);
      byKind[q.kind] = (r + (_answers[i] == true ? 1 : 0), n + 1);
    }
    return ListView(padding: cnPagePadding(context, top: 16), children: [
      Center(child: CNCountUp(value: pct, format: (v) => ja ? '$v%' : '${faDigits(v)}٪', style: TextStyle(fontSize: 54, fontWeight: FontWeight.w900, color: pct >= 80 ? CN.success : (pct >= 50 ? CN.accent : CN.error)))),
      Center(child: Text(ja ? '$right / ${qs.length} 正解' : '${faDigits(right)} درست از ${faDigits(qs.length)}', style: TextStyle(color: CN.textDim, fontWeight: FontWeight.w700))),
      const SizedBox(height: 16),
      for (final e in byKind.entries)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            SizedBox(width: 110, child: Text(_kindLabel(e.key), style: const TextStyle(fontWeight: FontWeight.w800))),
            Expanded(child: CNProgress(value: e.value.$1 / e.value.$2, minHeight: 10, color: CN.primary, backgroundColor: CN.line, borderRadius: BorderRadius.circular(6))),
            const SizedBox(width: 8),
            Text(ja ? '${e.value.$1}/${e.value.$2}' : '${faDigits(e.value.$1)}/${faDigits(e.value.$2)}'),
          ]),
        ),
      const SizedBox(height: 8),
      if (!ja) const WarnNote(text: 'این نمره فقط برای تمرین است و نمره‌ی رسمیِ JLPT را پیش‌بینی نمی‌کند.', icon: Icons.info_outline_rounded),
      const SizedBox(height: 12),
      FilledButton(key: const Key('exam-done'), onPressed: () => Navigator.of(context).maybePop(), child: Text(ja ? 'もどる' : 'بازگشت')),
    ]);
  }
}

// ───────────────────────────── Japanese-speaker side ─────────────────────────────

class FaTestsScreen extends StatelessWidget {
  const FaTestsScreen({super.key});
  @override
  Widget build(BuildContext context) => Directionality(
        textDirection: TextDirection.ltr,
        child: DefaultTabController(
          length: kFaLevels.length,
          child: Scaffold(
            appBar: AppBar(
              title: Text('ペルシア語テスト', style: JaText.style(size: 18, weight: FontWeight.w700)),
              actions: const [VoiceMenuButton()],
              bottom: TabBar(indicatorColor: CN.primary, tabs: [for (final l in kFaLevels) Tab(text: l)]),
            ),
            body: TabBarView(children: [
              for (var l = 0; l < kFaLevels.length; l++)
                ListView(padding: cnPagePadding(context, top: 10), children: [
                  RubyLabel('このアプリの内容《ないよう》（動詞《どうし》の活用《かつよう》、フレーズ、イラン百科《ひゃっか》）から作《つく》った練習《れんしゅう》問題《もんだい》です。', style: JaText.style(size: 13, color: CN.textDim).copyWith(height: 1.5)),
                  const SizedBox(height: 10),
                  for (var s = 0; s < kStagesPerLevel; s++)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: PressableCard(
                        key: Key('fastage-$l-$s'),
                        onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ExamRunScreen.faStage(level: l, stage: s))),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        child: Row(children: [
                          Text('${s + 1}', style: JaText.style(size: 22, weight: FontWeight.w800, color: CN.primaryText)),
                          const SizedBox(width: 14),
                          Expanded(child: Text('ステージ${s + 1}（10問）', style: JaText.style(size: 15, weight: FontWeight.w700))),
                          _Best(keyName: 'fa.$l.$s', ja: true),
                        ]),
                      ),
                    ).stagger(s),
                ]),
            ]),
          ),
        ),
      );
}
