// The Academy's games (rules in games_logic.dart), each in the side's own language and direction. Results are kept
// only to beat your own best (no leagues, no accounts). Animations follow the system's reduced-motion setting.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../../../app/theme.dart';
import '../../../core/mode/app_side.dart';
import '../../../core/widgets/cn_widgets.dart';
import '../../study/srs.dart';
import '../course_exercises.dart';
import '../course_model.dart';
import '../course_practice.dart';
import '../course_store.dart';
import '../course_widgets.dart';
import 'academy_ai.dart';
import 'academy_rules.dart';
import 'academy_store.dart';
import 'games_logic.dart';

int _seed() => DateTime.now().microsecondsSinceEpoch & 0x7fffffff;

Map<String, double> _passed(AppSide side) => CourseStore.instanceOrNull?.lessonsDone(side) ?? const {};

Widget _bestLine(AppSide side, String game, {required bool lowerIsBetter, required String Function(int) fmt}) {
  final g = AcademyStore.instanceOrNull?.game(side, game);
  if (g == null) return const SizedBox.shrink();
  final fa = side == AppSide.fa;
  return Padding(
    padding: const EdgeInsets.only(top: 6),
    child: LText(fa ? 'بهترین رکورد خودت: ${fmt(g.best)} · آخرین بار: ${fmt(g.last)}' : '自分《じぶん》のベスト：${fmt(g.best)}・前回《ぜんかい》：${fmt(g.last)}', size: 12.5, color: CN.textDim),
  );
}

Widget _intro(BuildContext context, {required IconData icon, required String title, required String body, Widget? extra}) => Container(
      padding: const EdgeInsets.all(14),
      decoration: CN.card(glow: CN.primary),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [Icon(icon, color: CN.accent), const SizedBox(width: 8), Expanded(child: LText(title, size: 16, weight: FontWeight.w900)), FeatureNewBadge(ja: courseJa(context))]),
        const SizedBox(height: 6),
        LText(body, size: 13, color: CN.textDim),
        ?extra,
      ]),
    );

// ───────────────────────────────────────────────────────────── escape room

class EscapeRoomScreen extends StatefulWidget {
  const EscapeRoomScreen({super.key, required this.pack, required this.side, required this.maxAge});
  final CoursePack pack;
  final AppSide side;
  final int maxAge;
  @override
  State<EscapeRoomScreen> createState() => _EscapeRoomScreenState();
}

class _EscapeRoomScreenState extends State<EscapeRoomScreen> {
  int _door = 0;
  final _sw = Stopwatch();
  bool _out = false;
  bool get fa => widget.side == AppSide.fa;

  String _doorName(int i) => fa ? ['در واژه‌ها', 'در جمله‌ها', 'در ساختن', 'در نوشتن'][i] : ['言葉《ことば》のドア', '文《ぶん》のドア', '作《つく》るドア', '書《か》くドア'][i];

  void _play() {
    _sw.start();
    final lessons = learnedLessons(widget.pack, _passed(widget.side), maxAge: widget.maxAge);
    final ex = escapeDoor(widget.pack, lessons, _door, seed: _seed(), maxAge: widget.maxAge);
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => PracticeScreen(
        pack: widget.pack,
        exercises: ex,
        mode: 'game',
        title: _doorName(_door),
        onFinish: (c, r) {
          final all = r.every((x) => x.$2);
          if (all) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              setState(() {
                _door++;
                if (_door >= kEscapeDoors.length) {
                  _out = true;
                  _sw.stop();
                  final secs = _sw.elapsed.inSeconds;
                  final st = AcademyStore.instanceOrNull;
                  st?.saveGame(widget.side, 'escape', secs, higherIsBetter: false);
                  st?.addXp(widget.side, Xp.gameWin, 'game:escape:${AcademyStore.dayKey(DateTime.now())}');
                }
              });
            });
          }
          return Padding(
            padding: const EdgeInsets.only(top: 12),
            child: GoldNote(
              text: plainRuby(all
                  ? (fa ? '🔓 در باز شد!' : '🔓 ドアが開《ひら》きました！')
                  : (fa ? 'در هنوز قفل است — دوباره امتحان کنید؛ سؤال‌های تازه می‌آید (باختی در کار نیست).' : 'まだ開《あ》きません。もう一度《いちど》どうぞ。新《あたら》しい問題《もんだい》が出《で》ます（負《ま》けはありません）。')),
            ),
          );
        },
      ),
    )).then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    String fmt(int s) => fa ? '${faDigitsAlways(s ~/ 60)}:${faDigitsAlways((s % 60).toString().padLeft(2, '0'))}' : '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
    return coursePage(
      context,
      title: fa ? 'اتاق فرار زبان' : 'ことばの脱出《だっしゅつ》ゲーム',
      body: ListView(padding: cnPagePadding(context, top: 12), children: [
        _intro(context,
            icon: Icons.meeting_room_rounded,
            title: fa ? 'چهار در قفل؛ کلید هر در، جواب درست است' : '4つのドア。カギは正《ただ》しい答《こた》え',
            body: fa ? 'با واژه‌ها و جمله‌هایی که یاد گرفته‌اید درها را باز کنید. اشتباه یعنی سؤال تازه، نه باخت. رقیب شما فقط رکورد خودتان است.' : '習《なら》った言葉《ことば》と文《ぶん》でドアを開《あ》けます。まちがえても新《あたら》しい問題《もんだい》が出《で》るだけ。ライバルは自分《じぶん》の記録《きろく》だけです。',
            extra: _bestLine(widget.side, 'escape', lowerIsBetter: true, fmt: fmt)),
        const SizedBox(height: 14),
        for (var i = 0; i < kEscapeDoors.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Container(
              key: Key('door-$i'),
              padding: const EdgeInsets.all(12),
              decoration: CN.card(radius: 14, glow: i == _door && !_out ? CN.accent : null),
              child: Row(children: [
                Icon(i < _door ? Icons.lock_open_rounded : Icons.lock_rounded, color: i < _door ? CN.success : (i == _door ? CN.accent : CN.textFaint)),
                const SizedBox(width: 10),
                Expanded(child: LText(_doorName(i), size: 15, weight: FontWeight.w800)),
                if (i == _door && !_out) FilledButton(key: const Key('escape-play'), onPressed: _play, child: LText(fa ? 'باز کن' : '開《あ》ける', color: CN.onPrimary, weight: FontWeight.w800, size: 13)),
              ]),
            ),
          ),
        if (_out)
          GoldNote(key: const Key('escape-out'), text: plainRuby(fa ? 'بیرون آمدید! زمان: ${fmt(_sw.elapsed.inSeconds)}' : '脱出《だっしゅつ》成功《せいこう》！タイム：${fmt(_sw.elapsed.inSeconds)}')),
      ]),
    );
  }
}

// ───────────────────────────────────────────────────────────── grammar detective

class DetectiveScreen extends StatefulWidget {
  const DetectiveScreen({super.key, required this.pack, required this.side, required this.maxAge});
  final CoursePack pack;
  final AppSide side;
  final int maxAge;
  @override
  State<DetectiveScreen> createState() => _DetectiveScreenState();
}

class _DetectiveScreenState extends State<DetectiveScreen> {
  late List<DetectiveCase> _cases;
  int _i = 0, _solved = 0;
  int? _pick;
  bool _clue = false, _firstTry = true;
  bool get fa => widget.side == AppSide.fa;

  @override
  void initState() {
    super.initState();
    _cases = detectiveCases(learnedLessons(widget.pack, _passed(widget.side), maxAge: widget.maxAge), seed: _seed());
  }

  void _tap(int k) {
    if (_pick == _cases[_i].culprit) return;
    setState(() {
      _pick = k;
      if (k == _cases[_i].culprit) {
        if (_firstTry) _solved++;
      } else {
        _firstTry = false;
      }
    });
  }

  void _next() {
    if (_i + 1 >= _cases.length) {
      AcademyStore.instanceOrNull?.saveGame(widget.side, 'detective', _solved);
      if (_solved >= (_cases.length * 0.6).ceil()) AcademyStore.instanceOrNull?.addXp(widget.side, Xp.gameWin, 'game:detective:${AcademyStore.dayKey(DateTime.now())}');
    }
    setState(() {
      _i++;
      _pick = null;
      _clue = false;
      _firstTry = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final body = <Widget>[
      _intro(context,
          icon: Icons.search_rounded,
          title: fa ? 'کارآگاه گرامر' : '文法《ぶんぽう》たんてい',
          body: fa ? 'در هر پرونده یکی از جمله‌ها غلط است. پیدایش کنید؛ بعد قاعده‌اش را می‌بینید. پرونده‌ها از اشتباه‌های رایجِ درس‌هایی است که خوانده‌اید.' : '1つの文《ぶん》がまちがっています。見《み》つけたら、きまりが出《で》てきます。習《なら》ったレッスンのよくあるまちがいから作《つく》っています。',
          extra: _bestLine(widget.side, 'detective', lowerIsBetter: false, fmt: (v) => fa ? '${faDigitsAlways(v)} پرونده' : '$v件《けん》')),
      const SizedBox(height: 12),
    ];
    if (_cases.isEmpty) {
      body.add(LText(fa ? 'هنوز پرونده‌ای نیست؛ اول یک درس را تمام کنید.' : 'まだ事件《じけん》がありません。まずレッスンを1つおわらせましょう。', color: CN.textDim));
    } else if (_i >= _cases.length) {
      body.add(GoldNote(key: const Key('detective-done'), text: plainRuby(fa ? 'پرونده‌ها بسته شد: ${faDigitsAlways(_solved)} از ${faDigitsAlways(_cases.length)} با اولین حدس.' : '全部《ぜんぶ》解決《かいけつ》！1回目《かいめ》で当《あ》てたのは $_solved / ${_cases.length}')));
    } else {
      final c = _cases[_i];
      final solved = _pick == c.culprit;
      body.addAll([
        LText(fa ? 'پرونده‌ی ${faDigitsAlways(_i + 1)} از ${faDigitsAlways(_cases.length)} — مظنون‌ها:' : '事件《じけん》 ${_i + 1} / ${_cases.length}：あやしい文《ぶん》', size: 13.5, weight: FontWeight.w800, color: CN.accentText),
        const SizedBox(height: 8),
        for (var k = 0; k < c.suspects.length; k++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: _pick == k ? (k == c.culprit ? CN.error.withValues(alpha: 0.18) : CN.surfaceHigh) : CN.surface,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                key: Key('suspect-$k'),
                borderRadius: BorderRadius.circular(14),
                onTap: solved ? null : () => _tap(k),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: CN.line)),
                  child: Row(children: [
                    Expanded(child: TText(text: c.suspects[k], size: 18, showLatin: false)),
                    TSpeak(c.suspects[k], size: 28),
                  ]),
                ),
              ),
            ),
          ),
        if (_pick != null && !solved) LText(fa ? 'این یکی درست است؛ دوباره بگردید.' : 'その文《ぶん》は正《ただ》しいです。もう一度《いちど》さがして。', size: 13, color: CN.errorText),
        if (!solved && c.clue.isNotEmpty)
          TextButton.icon(key: const Key('detective-clue'), onPressed: () => setState(() => _clue = true), icon: const Icon(Icons.lightbulb_rounded), label: LText(fa ? 'سرنخ' : 'ヒント', size: 13)),
        if (_clue && !solved) LText('${fa ? 'سرنخ: ' : 'ヒント：'}${c.clue}', size: 13),
        if (solved) ...[
          Container(
            key: const Key('detective-reveal'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: CN.success.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              LText(fa ? 'پیدا شد! حالت درست:' : '見《み》つけた！正《ただ》しくは：', size: 14, weight: FontWeight.w900, color: CN.success),
              TText(text: c.right, size: 18, showLatin: false),
              if (c.why.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: LText(c.why, size: 13)),
            ]),
          ),
          const SizedBox(height: 10),
          FilledButton(key: const Key('detective-next'), onPressed: _next, child: LText(fa ? 'پرونده‌ی بعد' : '次《つぎ》の事件《じけん》', color: CN.onPrimary, weight: FontWeight.w800)),
        ],
      ]);
    }
    return coursePage(context, title: fa ? 'کارآگاه گرامر' : '文法《ぶんぽう》たんてい', body: ListView(padding: cnPagePadding(context, top: 12), children: [...body, const SizedBox(height: 60)]));
  }
}

// ───────────────────────────────────────────────────────────── memory battle

class MemoryBattleScreen extends StatefulWidget {
  const MemoryBattleScreen({super.key, required this.pack, required this.side, required this.maxAge});
  final CoursePack pack;
  final AppSide side;
  final int maxAge;
  @override
  State<MemoryBattleScreen> createState() => _MemoryBattleScreenState();
}

class _MemoryBattleScreenState extends State<MemoryBattleScreen> {
  late List<MemoryCard> _deck;
  final Set<int> _open = {}, _matched = {};
  int _moves = 0;
  Timer? _hide;
  bool get fa => widget.side == AppSide.fa;

  @override
  void initState() {
    super.initState();
    _deck = memoryDeck(learnedLessons(widget.pack, _passed(widget.side), maxAge: widget.maxAge), seed: _seed());
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  void _flip(int i) {
    if (_matched.contains(i) || _open.contains(i) || _open.length >= 2) return;
    setState(() => _open.add(i));
    if (_open.length == 2) {
      _moves++;
      final [a, b] = _open.toList();
      if (_deck[a].pair == _deck[b].pair && _deck[a].isMeaning != _deck[b].isMeaning) {
        setState(() {
          _matched.addAll([a, b]);
          _open.clear();
        });
        if (_matched.length == _deck.length) {
          AcademyStore.instanceOrNull?.saveGame(widget.side, 'memory', _moves, higherIsBetter: false);
          AcademyStore.instanceOrNull?.addXp(widget.side, Xp.gameWin, 'game:memory:${AcademyStore.dayKey(DateTime.now())}');
        }
      } else {
        _hide = Timer(const Duration(milliseconds: 900), () {
          if (mounted) setState(_open.clear);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final reduce = CN.reduceMotion(context);
    final done = _deck.isNotEmpty && _matched.length == _deck.length;
    return coursePage(
      context,
      title: fa ? 'نبرد حافظه' : '記憶《きおく》バトル',
      body: ListView(padding: cnPagePadding(context, top: 12), children: [
        _intro(context,
            icon: Icons.grid_view_rounded,
            title: fa ? 'هر واژه را با معنی‌اش جفت کنید' : '言葉《ことば》と意味《いみ》のペアを見《み》つけよう',
            body: fa ? 'با کمترین حرکت. رقیب: رکورد خودتان.' : 'できるだけ少《すく》ない回数《かいすう》で。ライバルは自分《じぶん》の記録《きろく》。',
            extra: _bestLine(widget.side, 'memory', lowerIsBetter: true, fmt: (v) => fa ? '${faDigitsAlways(v)} حرکت' : '$v回《かい》')),
        const SizedBox(height: 10),
        LText(fa ? 'حرکت‌ها: ${faDigitsAlways(_moves)}' : '回数《かいすう》：$_moves', size: 13.5, weight: FontWeight.w800, key: const Key('memory-moves')),
        const SizedBox(height: 8),
        GridView.count(
          crossAxisCount: 3,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 8,
          crossAxisSpacing: 8,
          childAspectRatio: 1.1,
          children: [
            for (var i = 0; i < _deck.length; i++)
              InkWell(
                key: Key('mem-$i'),
                onTap: () => _flip(i),
                borderRadius: BorderRadius.circular(14),
                child: AnimatedContainer(
                  duration: reduce ? Duration.zero : const Duration(milliseconds: 220),
                  padding: const EdgeInsets.all(6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    color: _matched.contains(i) ? CN.success.withValues(alpha: 0.18) : (_open.contains(i) ? CN.surfaceHigh : CN.primary.withValues(alpha: 0.25)),
                    border: Border.all(color: CN.line),
                  ),
                  child: _open.contains(i) || _matched.contains(i)
                      ? (_deck[i].isMeaning ? LText(_deck[i].text, size: 12.5, align: TextAlign.center, maxLines: 3) : TText(text: _deck[i].text, size: 17, showLatin: false, center: true))
                      : Icon(Icons.help_outline_rounded, color: CN.textDim),
                ),
              ),
          ],
        ),
        if (done)
          Padding(padding: const EdgeInsets.only(top: 12), child: GoldNote(key: const Key('memory-done'), text: plainRuby(fa ? 'تمام! با ${faDigitsAlways(_moves)} حرکت.' : 'クリア！$_moves回《かい》でした。'))),
        if (_deck.isEmpty) LText(fa ? 'هنوز واژه‌ی کافی نیست.' : 'まだ言葉《ことば》が足《た》りません。', color: CN.textDim),
      ]),
    );
  }
}

// ───────────────────────────────────────────────────────────── branching story

class StoryScreen extends StatefulWidget {
  const StoryScreen({super.key, required this.side, required this.maxAge, this.stories});
  final AppSide side;
  final int maxAge;

  /// Tests: stories given directly (else loaded from the side's dialogues pack).
  final List<Story>? stories;
  @override
  State<StoryScreen> createState() => _StoryScreenState();
}

class _StoryScreenState extends State<StoryScreen> {
  List<Story> _all = const [];
  Story? _s;
  int _i = 0, _misunderstandings = 0;
  StoryLine? _wrong;
  final int _seedV = _seed();
  bool get fa => widget.side == AppSide.fa;

  @override
  void initState() {
    super.initState();
    if (widget.stories != null) {
      _all = widget.stories!;
    } else {
      rootBundle.loadString(fa ? 'assets/content/dialogues.json' : 'assets/content/fa_phrases.json').then((raw) {
        final j = jsonDecode(raw) as Map<String, dynamic>;
        if (mounted) setState(() => _all = fa ? storiesFromJa(j, maxAge: widget.maxAge) : storiesFromFa(j));
      }).catchError((Object _) {});
    }
  }

  /// The learner speaks for the second person (lines with speaker 1).
  bool _mine(int i) => _s!.lines[i].speaker == 1;

  void _advance() {
    setState(() {
      _wrong = null;
      _i++;
      while (_s != null && _i < _s!.lines.length && !_mine(_i)) {
        _i++;
      }
    });
    if (_i >= _s!.lines.length) {
      AcademyStore.instanceOrNull?.saveGame(widget.side, 'story', _misunderstandings, higherIsBetter: false);
    }
  }

  Widget _line(StoryLine l, {bool mine = false}) => Align(
        alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
        child: Container(
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(10),
          constraints: const BoxConstraints(maxWidth: 520),
          decoration: BoxDecoration(color: mine ? CN.primary.withValues(alpha: 0.14) : CN.surfaceHigh.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [TText(text: l.text, latin: l.latin, size: 17), LText(l.meaning, size: 12.5, color: CN.textDim)])),
            TSpeak(l.text, size: 30),
            TDna(l.text, size: 30),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final rows = <Widget>[];
    if (s == null) {
      rows.add(_intro(context,
          icon: Icons.alt_route_rounded,
          title: fa ? 'داستان شاخه‌دار' : '分《わ》かれ道《みち》ストーリー',
          body: fa ? 'شما جای یکی از دو نفر حرف می‌زنید. جمله‌ی نامربوط ماجرا را به سوءتفاهم می‌کشاند؛ معنی‌اش را می‌بینید و ادامه می‌دهید.' : 'あなたは2人《ふたり》のうち1人《ひとり》として話《はな》します。合《あ》わない文《ぶん》をえらぶと話《はなし》がすれちがいます。意味《いみ》を見《み》て、続《つづ》けましょう。',
          extra: _bestLine(widget.side, 'story', lowerIsBetter: true, fmt: (v) => fa ? '${faDigitsAlways(v)} سوءتفاهم' : 'すれちがい$v回《かい》')));
      rows.add(const SizedBox(height: 10));
      for (final st in _all) {
        rows.add(ListTile(
          key: Key('story-${st.id}'),
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.chat_rounded, color: CN.accent),
          title: LText(st.title, size: 14.5, weight: FontWeight.w800),
          subtitle: LText(fa ? '${faDigitsAlways(st.lines.length)} خط' : '${st.lines.length}行《ぎょう》', size: 12, color: CN.textDim),
          onTap: () => setState(() {
            _s = st;
            _i = 0;
            _misunderstandings = 0;
            // the other person starts; the learner's first turn is the first speaker-1 line
            while (_i < st.lines.length && !(st.lines[_i].speaker == 1)) {
              _i++;
            }
          }),
        ));
      }
    } else {
      rows.add(LText(s.title, size: 16, weight: FontWeight.w900));
      if (s.roles.any((r) => r.isNotEmpty)) rows.add(LText(fa ? 'نقش شما: ${s.roles[1]}' : 'あなたの役《やく》：${s.roles[1]}', size: 12.5, color: CN.textDim));
      rows.add(const SizedBox(height: 8));
      for (var k = 0; k < _i && k < s.lines.length; k++) {
        rows.add(_line(s.lines[k], mine: s.lines[k].speaker == 1));
      }
      if (_i >= s.lines.length) {
        rows.add(GoldNote(key: const Key('story-end'), text: plainRuby(fa ? 'پایان داستان. سوءتفاهم‌ها: ${faDigitsAlways(_misunderstandings)}' : 'おしまい。すれちがい：$_misunderstandings回《かい》')));
        rows.add(TextButton(onPressed: () => setState(() => _s = null), child: LText(fa ? 'داستان دیگر' : 'ほかの話《はなし》', size: 13)));
      } else {
        final (opts, right) = storyChoices(s, _i, _all, seed: _seedV);
        if (_wrong != null) {
          rows.add(Container(
            key: const Key('story-branch'),
            padding: const EdgeInsets.all(12),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(color: CN.error.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              LText(fa ? '🤨 طرف مقابل گیج شد! آنچه گفتید یعنی:' : '🤨 相手《あいて》はとまどっています。あなたが言《い》ったのは：', size: 13.5, weight: FontWeight.w800),
              TText(text: _wrong!.text, size: 16, showLatin: false),
              LText(_wrong!.meaning, size: 12.5, color: CN.textDim),
              const SizedBox(height: 4),
              LText(fa ? 'جمله‌ای را انتخاب کنید که به حرف قبلی بخورد.' : '前《まえ》の言葉《ことば》に合《あ》う文《ぶん》をえらびましょう。', size: 12.5),
            ]),
          ));
        }
        rows.add(LText(fa ? 'نوبت شماست — چه می‌گویید؟' : 'あなたの番《ばん》：何《なん》と言《い》う？', size: 13.5, weight: FontWeight.w800, color: CN.accentText));
        rows.add(const SizedBox(height: 6));
        for (var k = 0; k < opts.length; k++) {
          rows.add(Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: OutlinedButton(
              key: Key('story-opt-$k'),
              style: OutlinedButton.styleFrom(padding: const EdgeInsets.all(12), alignment: AlignmentDirectional.centerStart),
              onPressed: () {
                if (k == right) {
                  _advance();
                } else {
                  setState(() {
                    _wrong = opts[k];
                    _misunderstandings++;
                  });
                }
              },
              child: TText(text: opts[k].text, latin: opts[k].latin, size: 16),
            ),
          ));
        }
      }
    }
    return coursePage(context, title: fa ? 'داستان شاخه‌دار' : '分《わ》かれ道《みち》ストーリー', body: ListView(padding: cnPagePadding(context, top: 12), children: [...rows, const SizedBox(height: 60)]));
  }
}

// ───────────────────────────────────────────────────────────── teach the AI

class TeachAiScreen extends StatefulWidget {
  const TeachAiScreen({super.key, required this.pack, required this.side, required this.maxAge});
  final CoursePack pack;
  final AppSide side;
  final int maxAge;
  @override
  State<TeachAiScreen> createState() => _TeachAiScreenState();
}

class _TeachAiScreenState extends State<TeachAiScreen> {
  CLesson? _lesson;
  final _c = TextEditingController();
  final List<AiTurn> _turns = [];
  bool _busy = false;
  String? _offline;
  bool get fa => widget.side == AppSide.fa;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  String _topic(CLesson l) => l.grammar.isNotEmpty ? (l.grammar.first['title'] as String? ?? l.title) : l.title;

  Future<void> _send() async {
    final l = _lesson;
    final msg = _c.text.trim();
    if (l == null || msg.isEmpty || _busy) return;
    setState(() {
      _turns.add(AiTurn(true, msg));
      _c.clear();
      _busy = true;
      _offline = null;
    });
    try {
      final reply = await AcademyAi.ask(widget.side,
          role: 'student',
          message: msg,
          history: _turns.take(_turns.length - 1).toList(),
          title: rubyBase(_topic(l)),
          lines: [for (final g in l.grammar) plainRuby('${g['title']}: ${g['text']}'), for (final s in l.sentences.take(4)) s.text]);
      if (!mounted) return;
      setState(() {
        _turns.add(AiTurn(false, reply));
        _busy = false;
      });
      if (_turns.where((t) => t.user).length >= 2) AcademyStore.instanceOrNull?.addXp(widget.side, Xp.gameWin, 'game:teach:${l.id}');
    } on AcademyAiError catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _offline = e.kind;
      });
    }
  }

  /// Offline: which of the lesson's key words the explanation mentions (a self-check, not AI).
  List<String> _keywords(CLesson l) => [for (final w in l.words.take(8)) w.text];

  @override
  Widget build(BuildContext context) {
    final lessons = learnedLessons(widget.pack, _passed(widget.side), maxAge: widget.maxAge);
    final l = _lesson;
    final rows = <Widget>[
      _intro(context,
          icon: Icons.school_rounded,
          title: fa ? 'به هوش مصنوعی یاد بده' : 'AIに教《おし》えよう',
          body: fa
              ? 'شما معلمید: یک نکته از درس‌ها را به زبان خودتان توضیح دهید. هوش مصنوعیِ برنامه نقش شاگرد را بازی می‌کند و سؤال می‌پرسد. (بدون اینترنت: توضیح خودتان را با متن درس مقایسه می‌کنید.)'
              : 'あなたが先生《せんせい》です。習《なら》ったことを自分《じぶん》の言葉《ことば》で説明《せつめい》してください。アプリのAIが生徒《せいと》になって質問《しつもん》します（オフラインでは、レッスンの説明《せつめい》とくらべます）。'),
      const SizedBox(height: 10),
    ];
    if (l == null) {
      for (final x in lessons.reversed.take(8)) {
        rows.add(ListTile(
          key: Key('teach-${x.id}'),
          contentPadding: EdgeInsets.zero,
          leading: Icon(Icons.lightbulb_outline_rounded, color: CN.accent),
          title: LText(_topic(x), size: 14.5, weight: FontWeight.w800),
          subtitle: LText(x.title, size: 12, color: CN.textDim),
          onTap: () => setState(() => _lesson = x),
        ));
      }
    } else {
      rows.add(LText('${fa ? 'موضوع: ' : 'テーマ：'}${_topic(l)}', size: 15, weight: FontWeight.w900));
      rows.add(LText(fa ? 'توضیح دهید که این قاعده چه می‌گوید و یک مثال بزنید.' : 'このきまりを説明《せつめい》して、例《れい》を1つあげてください。', size: 12.5, color: CN.textDim));
      rows.add(const SizedBox(height: 8));
      for (final t in _turns) {
        rows.add(Align(
          alignment: t.user ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
          child: Container(
            key: Key(t.user ? 'teach-user' : 'teach-ai'),
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(10),
            constraints: const BoxConstraints(maxWidth: 520),
            decoration: BoxDecoration(color: t.user ? CN.primary.withValues(alpha: 0.14) : CN.surfaceHigh.withValues(alpha: 0.7), borderRadius: BorderRadius.circular(14)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (!t.user) LText(key: const Key('ai-label'), fa ? 'پاسخ هوش مصنوعی — ممکن است اشتباه باشد' : 'AIの回答《かいとう》（まちがいの可能性《かのうせい》あり）', size: 11, weight: FontWeight.w800, color: CN.accentText),
              LText(t.text, size: 14),
            ]),
          ),
        ));
      }
      if (_busy) rows.add(const Center(child: CNLoader(size: 20)));
      if (_offline != null) {
        final said = _turns.where((t) => t.user).map((t) => t.text).join(' ');
        final kw = _keywords(l);
        final used = kw.where(said.contains).toList();
        rows.add(Container(
          key: const Key('teach-offline'),
          padding: const EdgeInsets.all(12),
          decoration: CN.card(radius: 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            LText(
              _offline == 'quota'
                  ? (fa ? 'سهمیه‌ی امروز هوش مصنوعی تمام شد. توضیح خودتان را با متن درس مقایسه کنید (بدون هوش مصنوعی):' : '今日《きょう》のAIの上限《じょうげん》です。レッスンの説明《せつめい》とくらべてみましょう（AIなし）：')
                  : (fa ? 'اینترنت وصل نیست. توضیح خودتان را با متن درس مقایسه کنید (بدون هوش مصنوعی):' : 'オフラインです。レッスンの説明《せつめい》とくらべてみましょう（AIなし）：'),
              size: 13,
              weight: FontWeight.w800,
            ),
            for (final g in l.grammar) Padding(padding: const EdgeInsets.only(top: 4), child: LText('${g['title']}: ${g['text']}', size: 13)),
            const SizedBox(height: 6),
            LText(fa ? 'واژه‌های درس که در توضیح شما بود: ${used.isEmpty ? '—' : used.join('، ')}' : 'あなたの説明《せつめい》にあったレッスンの言葉《ことば》：${used.isEmpty ? '—' : used.join('、')}', size: 12.5, color: CN.textDim),
          ]),
        ));
      }
    }
    return coursePage(
      context,
      title: fa ? 'به هوش مصنوعی یاد بده' : 'AIに教《おし》える',
      body: ListView(padding: cnPagePadding(context, top: 12), children: [...rows, const SizedBox(height: 90)]),
      bottom: l == null
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                child: Row(children: [
                  Expanded(
                    child: TextField(
                      key: const Key('teach-field'),
                      controller: _c,
                      textDirection: fa ? TextDirection.rtl : TextDirection.ltr,
                      minLines: 1,
                      maxLines: 4,
                      decoration: InputDecoration(hintText: fa ? 'توضیح شما…' : 'あなたの説明…', border: const OutlineInputBorder(), isDense: true),
                    ),
                  ),
                  IconButton(key: const Key('teach-send'), onPressed: _busy ? null : _send, icon: Icon(Icons.send_rounded, color: CN.primary)),
                ]),
              ),
            ),
    );
  }
}

// ───────────────────────────────────────────────────────────── daily quest

class DailyQuestScreen extends StatefulWidget {
  const DailyQuestScreen({super.key, required this.pack, required this.side, required this.maxAge});
  final CoursePack pack;
  final AppSide side;
  final int maxAge;
  @override
  State<DailyQuestScreen> createState() => _DailyQuestScreenState();
}

class _DailyQuestScreenState extends State<DailyQuestScreen> {
  List<QuestQ>? _qs;
  int _savedCount = 0, _i = 0, _right = 0;
  int? _pick;
  final _sw = Stopwatch()..start();
  bool get fa => widget.side == AppSide.fa;

  @override
  void initState() {
    super.initState();
    _build();
  }

  Future<void> _build() async {
    var saved = <QuestWord>[];
    try {
      final s = await SrsStore.open();
      saved = [
        for (final c in s.all(lang: widget.pack.target))
          if (c.source != 'course') QuestWord(front: c.front, reading: c.reading, latin: c.latin, meaning: c.meaning, cardId: c.id),
      ];
    } catch (_) {}
    final lessons = learnedLessons(widget.pack, _passed(widget.side), maxAge: widget.maxAge);
    final fill = [for (final l in lessons) for (final w in l.words) QuestWord(front: w.text, reading: w.kana, latin: w.latin, meaning: w.meaning, saved: false)];
    if (!mounted) return;
    setState(() {
      _savedCount = saved.length;
      _qs = buildQuest(saved.take(40).toList(), fill, seed: _seed());
    });
  }

  void _answer(int k) {
    if (_pick != null) return;
    final q = _qs![_i];
    final ok = k == q.answer;
    setState(() {
      _pick = k;
      if (ok) _right++;
    });
    final id = q.word.cardId;
    if (id != null) SrsStore.instanceOrNull?.answer(id, ok ? SrsGrade.good : SrsGrade.again);
  }

  void _next() {
    setState(() {
      _i++;
      _pick = null;
    });
    if (_i >= _qs!.length) {
      AcademyStore.instanceOrNull?.markQuest(widget.side, words: _savedCount);
      AcademyStore.instanceOrNull?.addXp(widget.side, Xp.quest, 'quest:${AcademyStore.dayKey(DateTime.now())}');
      _sw.stop();
    }
  }

  String _ask(QuestQ q) => switch (q.kind) {
        QuestKind.meaning => fa ? 'معنی‌اش کدام است؟' : '意味《いみ》はどれ？',
        QuestKind.word => fa ? 'کدام واژه این معنی را دارد؟' : 'この意味《いみ》の言葉《ことば》は？',
        QuestKind.listen => fa ? 'گوش کنید و انتخاب کنید' : '聞《き》いてえらんでください',
        QuestKind.reading => fa ? 'خوانشش کدام است؟' : '読《よ》み方《かた》は？',
      };

  @override
  Widget build(BuildContext context) {
    final qs = _qs;
    final rows = <Widget>[
      _intro(context,
          icon: Icons.wb_sunny_rounded,
          title: fa ? 'مأموریت ۵ دقیقه‌ای امروز' : '今日《きょう》の5分《ふん》ミッション',
          body: fa
              ? 'از واژه‌هایی که خودتان در مترجم، فیلم و آهنگ یا واژه‌نامه ذخیره کرده‌اید (${faDigitsAlways(_savedCount)} واژه). اگر کمتر از ۴ تا باشد، با واژه‌های درس کامل می‌شود. جواب‌ها مرور کارت‌هایتان هم حساب می‌شود.'
              : '翻訳《ほんやく》・動画《どうが》や歌《うた》・辞書《じしょ》で自分《じぶん》が保存《ほぞん》した言葉《ことば》（$_savedCount語《ご》）から作《つく》ります。4語《ご》より少《すく》なければレッスンの言葉《ことば》でおぎないます。答《こた》えはカードの復習《ふくしゅう》にもなります。'),
      const SizedBox(height: 12),
    ];
    if (qs == null) {
      rows.add(const Center(child: CNLoader(size: 22)));
    } else if (qs.isEmpty) {
      rows.add(LText(fa ? 'هنوز واژه‌ای نیست. در مترجم روی واژه‌ها بزنید تا ذخیره شوند.' : 'まだ言葉《ことば》がありません。翻訳《ほんやく》で言葉《ことば》をタップして保存《ほぞん》しましょう。', color: CN.textDim));
    } else if (_i >= qs.length) {
      rows.add(GoldNote(key: const Key('quest-done'), text: plainRuby(fa ? 'مأموریت امروز انجام شد! ${faDigitsAlways(_right)} از ${faDigitsAlways(qs.length)} درست.' : '今日《きょう》のミッション完了《かんりょう》！ $_right / ${qs.length} 正解《せいかい》')));
    } else {
      final q = qs[_i];
      final targetOpts = q.kind == QuestKind.word || q.kind == QuestKind.listen;
      rows.addAll([
        LinearProgressIndicator(value: _i / qs.length, minHeight: 4, color: CN.primary, backgroundColor: CN.line),
        const SizedBox(height: 10),
        LText(_ask(q), size: 13.5, weight: FontWeight.w800, color: CN.accentText),
        const SizedBox(height: 8),
        if (q.kind == QuestKind.meaning || q.kind == QuestKind.reading) Row(children: [Expanded(child: TText(text: q.word.front, latin: q.kind == QuestKind.reading ? null : q.word.latin, size: 24)), TSpeak(q.word.front)]),
        if (q.kind == QuestKind.word) LText(q.word.meaning, size: 17, weight: FontWeight.w700),
        if (q.kind == QuestKind.listen) Center(child: TSpeak(q.word.front, size: 60)),
        if (!q.word.saved) Padding(padding: const EdgeInsets.only(top: 4), child: LText(fa ? '(واژه‌ی درس)' : '（レッスンの言葉《ことば》）', size: 11.5, color: CN.textFaint)),
        const SizedBox(height: 10),
        for (var k = 0; k < q.options.length; k++)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: _pick != null && k == q.answer ? CN.success.withValues(alpha: 0.16) : (_pick == k ? CN.error.withValues(alpha: 0.14) : CN.surface),
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                key: Key('quest-opt-$k'),
                borderRadius: BorderRadius.circular(14),
                onTap: () => _answer(k),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: CN.line)),
                  child: targetOpts || q.kind == QuestKind.reading ? TText(text: q.options[k], size: 17, showLatin: false) : LText(q.options[k], size: 15),
                ),
              ),
            ),
          ),
        if (_pick != null) ...[
          LText('${q.word.front}${(q.word.reading ?? '').isNotEmpty ? '（${q.word.reading}）' : ''} = ${q.word.meaning}', size: 13, color: CN.textDim),
          const SizedBox(height: 8),
          FilledButton(key: const Key('quest-next'), onPressed: _next, child: LText(fa ? 'بعدی' : '次《つぎ》へ', color: CN.onPrimary, weight: FontWeight.w800)),
        ],
      ]);
    }
    return coursePage(context, title: fa ? 'مأموریت روزانه' : 'デイリーミッション', body: ListView(padding: cnPagePadding(context, top: 12), children: [...rows, const SizedBox(height: 60)]));
  }
}

/// All exercise types (for the catalogue sheet on the tools card).
List<ExType> get allExerciseTypes => ExType.values;
