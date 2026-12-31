// Japanese-speaker side (Japanese UI, LTR; Persian shown RTL with audio and a hand-written Latin reading):
//   FaAlphabetScreen  — the 32 letters: forms (alone / start / middle / end), sound, a word, writing animation,
//                       finger-tracing practice; look-alike letters; same-sound letters
//   FaWritingScreen   — writing rules: short-vowel marks, long vowels, initial vowels, sokun, tashdid, tanvin,
//                       hamza, silent و, final ه, ezafe, ZWNJ, numerals, punctuation, Arabic spellings
//   FaTaarofScreen    — polite formulas (タアーロフ) with when to use them
//   FaConjScreen      — the Persian conjugation engine as a table (literary + colloquial)
// Data: assets/content/fa_course.json (tools/academy/src/fa_alphabet.py, fa_writing.py, fa_glyphs.py),
// fa_verbs.json. The writing animation traces the outlines of the app's Persian font (body, then dots, right to
// left); the screen says it is a guide made from the font, not an official stroke order.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/widgets/bidi_text.dart';
import '../../../core/widgets/ruby_label.dart';
import '../../../audio/voice_service.dart';
import '../../../audio/widgets/speak.dart';
import '../../../audio/widgets/voice_picker.dart';
import '../../../core/widgets/cn_widgets.dart';
import '../../../core/widgets/ja_text.dart';
import '../../voice/content.dart';
import '../learn_pack.dart';
import '../learn_widgets.dart';
import '../../study/dna_sheet.dart' show DnaButton;
import 'fa_conjugator.dart';
import 'fa_grammar_screen.dart';
import '../../../audio/widgets/fa_karaoke.dart';

TextStyle faStyle(double size, {FontWeight weight = FontWeight.w700, Color? color}) =>
    TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontSize: size, fontWeight: weight, color: color ?? CN.text, height: 1.4);

/// Persian text (RTL) + Latin + Japanese meaning + speaker.
class FaLine extends StatelessWidget {
  const FaLine({super.key, required this.fa, this.latin, this.ja, this.size = 20});
  final String fa;
  final String? latin, ja;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: CN.line)),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              FaKaraokeText(fa, style: faStyle(size)),
              if (latin != null) RomanText(latin!, style: TextStyle(fontSize: 13, color: CN.accentText, fontWeight: FontWeight.w700)),
              if (ja != null) RubyLabel(ja!, style: JaText.style(size: 13.5, color: CN.textDim).copyWith(height: 1.5)),
            ]),
          ),
          SpeakButton(size: 36, tooltip: '再生', request: () => SpeakRequest(fa, lang: 'fa')),
          DnaButton(fa, key: const Key('faline-dna')),
        ]),
      );
}

Widget jaPage({required String title, required Widget body, PreferredSizeWidget? bottom}) => Directionality(
      textDirection: TextDirection.ltr,
      child: Scaffold(
        appBar: AppBar(title: Text(title, style: JaText.style(size: 18, weight: FontWeight.w700)), actions: const [VoiceMenuButton()], bottom: bottom),
        body: body,
      ),
    );

// ───────────────────────────── Alphabet ─────────────────────────────

class FaAlphabetScreen extends StatelessWidget {
  const FaAlphabetScreen({super.key});
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: jaPage(
          title: 'ペルシア文字',
          bottom: TabBar(indicatorColor: CN.primary, tabs: const [Tab(text: '32文字'), Tab(text: 'にている文字'), Tab(text: '同じ音の文字')]),
          body: PackBuilder(
            revision: LearnPacks.revision,
            load: () => LearnPacks.load('fa_course'),
            builder: (context, pack) => TabBarView(children: [_LetterGrid(pack: pack), _Similar(pack: pack), _SameSound(pack: pack)]),
          ),
        ),
      );
}

class _LetterGrid extends StatelessWidget {
  const _LetterGrid({required this.pack});
  final Map<String, dynamic> pack;
  @override
  Widget build(BuildContext context) {
    final ls = maps(pack['letters']);
    return CustomScrollView(slivers: [
      SliverPadding(
        padding: cnPagePadding(context, top: 10, extra: 0),
        sliver: SliverToBoxAdapter(
          child: RubyLabel('ペルシア語は右《みぎ》から左《ひだり》へ書《か》きます。文字は前後《ぜんご》の文字とつながり、位置《いち》によって形《かたち》が変《か》わります。7つの文字（ا د ذ ر ز ژ و）は次《つぎ》の文字とつながりません。', style: JaText.style(size: 13.5, color: CN.textDim).copyWith(height: 1.5)),
        ),
      ),
      SliverPadding(
        padding: cnPagePadding(context, top: 10),
        sliver: SliverGrid.builder(
          gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 96, mainAxisSpacing: 8, crossAxisSpacing: 8, childAspectRatio: 0.9),
          itemCount: ls.length,
          itemBuilder: (context, i) {
            final l = ls[i];
            return PressableCard(
              key: Key('faletter-$i'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FaLetterScreen(letters: ls, index: i))),
              padding: const EdgeInsets.all(4),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Text(l['ch'] as String, style: faStyle(34, color: l['joins'] == true ? CN.primaryText : CN.accentText)),
                RomanText(l['name_latin'] as String, style: TextStyle(fontSize: 11.5, color: CN.textDim)),
              ]),
            ).stagger(i, stepMs: 30);
          },
        ),
      ),
    ]);
  }
}

class FaLetterScreen extends StatefulWidget {
  const FaLetterScreen({super.key, required this.letters, required this.index});
  final List<Map<String, dynamic>> letters;
  final int index;
  @override
  State<FaLetterScreen> createState() => _FaLetterScreenState();
}

class _FaLetterScreenState extends State<FaLetterScreen> {
  late int _i = widget.index;
  @override
  Widget build(BuildContext context) {
    final l = widget.letters[_i];
    final forms = (l['forms'] as Map).cast<String, String>();
    const formJa = {'isolated': '単独', 'initial': '語頭', 'medial': '語中', 'final': '語末'};
    final word = (l['word'] as Map).cast<String, dynamic>();
    return jaPage(
      title: '${l['ch']}（${l['name_latin']}）',
      body: ListView(padding: cnPagePadding(context, top: 10), children: [
        Row(children: [
          IconButton(onPressed: _i > 0 ? () => setState(() => _i--) : null, icon: const Icon(Icons.chevron_left_rounded)),
          Expanded(
            child: Column(children: [
              Directionality(textDirection: TextDirection.rtl, child: Text(l['ch'] as String, style: faStyle(80, color: CN.primaryText))),
              Directionality(textDirection: TextDirection.rtl, child: Text('${l['name']}', style: faStyle(18, color: CN.textDim))),
            ]),
          ),
          IconButton(onPressed: _i < widget.letters.length - 1 ? () => setState(() => _i++) : null, icon: const Icon(Icons.chevron_right_rounded)),
        ]),
        Center(child: SpeakButton(size: 44, tooltip: '再生', request: () => SpeakRequest(word['fa'] as String, lang: 'fa'))),
        const SizedBox(height: 8),
        RubyLabel(l['sound'] as String, style: JaText.style(size: 14.5).copyWith(height: 1.5)),
        const SizedBox(height: 10),
        Text('形', style: JaText.style(size: 15, weight: FontWeight.w800, color: CN.accentText)),
        const SizedBox(height: 6),
        Row(children: [
          for (final k in ['isolated', 'initial', 'medial', 'final'])
            Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 3),
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: CN.line)),
                child: Column(children: [
                  Directionality(
                    textDirection: TextDirection.rtl,
                    child: Text(forms[k] ?? '—', style: faStyle(34, color: forms[k] == null ? CN.textFaint : CN.text)),
                  ),
                  Text(formJa[k]!, style: JaText.style(size: 11.5, color: CN.textDim)),
                ]),
              ),
            ),
        ]),
        if (l['joins'] != true)
          Padding(padding: const EdgeInsets.only(top: 6), child: RubyLabel('この文字は次《つぎ》の文字とつながらないので、語頭《ごとう》・語中《ごちゅう》の形はありません。', style: JaText.style(size: 12.5, color: CN.textDim).copyWith(height: 1.5))),
        FaLine(fa: word['fa'] as String, latin: word['latin'] as String, ja: word['ja'] as String, size: 24),
        const SizedBox(height: 14),
        Text('書き方', style: JaText.style(size: 15, weight: FontWeight.w800, color: CN.accentText)),
        RubyLabel('フォントの形からつくった「書き方のめやす」です（本体《ほんたい》→点《てん》、右から左）。正式《せいしき》な書《か》き順《じゅん》ではありません。', style: JaText.style(size: 12, color: CN.textDim).copyWith(height: 1.5)),
        const SizedBox(height: 8),
        FaStrokeAnimation(key: ValueKey('anim$_i'), parts: maps(l['strokes'])),
        const SizedBox(height: 14),
        Text('なぞって練習', style: JaText.style(size: 15, weight: FontWeight.w800, color: CN.accentText)),
        const SizedBox(height: 8),
        FaTracePad(key: ValueKey('pad$_i'), ch: l['ch'] as String),
      ]),
    );
  }
}

/// Parses the outline paths of fa_glyphs.py (M/L/Q/C/Z in a 0..1000 box).
Path parseGlyphPath(String d) {
  final p = Path();
  final t = d.split(' ');
  var i = 0;
  double n() => double.parse(t[i++]);
  while (i < t.length) {
    final tok = t[i];
    final cmd = tok[0];
    t[i] = tok.substring(1);
    if (cmd == 'Z') {
      p.close();
      i++;
      continue;
    }
    switch (cmd) {
      case 'M':
        p.moveTo(n(), n());
      case 'L':
        p.lineTo(n(), n());
      case 'Q':
        final a = n(), b = n(), c = n(), e = n();
        p.quadraticBezierTo(a, b, c, e);
      case 'C':
        final a = n(), b = n(), c = n(), e = n(), f = n(), g = n();
        p.cubicTo(a, b, c, e, f, g);
      default:
        i++;
    }
  }
  return p;
}

class FaStrokeAnimation extends StatefulWidget {
  const FaStrokeAnimation({super.key, required this.parts});
  final List<Map<String, dynamic>> parts;
  @override
  State<FaStrokeAnimation> createState() => _FaStrokeAnimationState();
}

class _FaStrokeAnimationState extends State<FaStrokeAnimation> with SingleTickerProviderStateMixin {
  late final List<Path> _paths = [for (final p in widget.parts) parseGlyphPath(p['d'] as String)];
  late final AnimationController _c = AnimationController(vsync: this, duration: Duration(milliseconds: 1400 + 500 * _paths.length));

  @override
  void initState() {
    super.initState();
    if (!(WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.disableAnimations)) _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        AspectRatio(
          aspectRatio: 1.6,
          child: Container(
            decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: CN.line)),
            child: AnimatedBuilder(
              animation: _c,
              builder: (context, _) => CustomPaint(painter: _StrokePainter(_paths, _c.isAnimating || _c.value > 0 ? _c.value : 1, CN.primary, CN.line)),
            ),
          ),
        ),
        TextButton.icon(onPressed: () => _c.forward(from: 0), icon: const Icon(Icons.replay_rounded), label: const Text('もう一度')),
      ]);
}

class _StrokePainter extends CustomPainter {
  _StrokePainter(this.paths, this.t, this.ink, this.guide);
  final List<Path> paths;
  final double t;
  final Color ink, guide;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.height / 1000;
    canvas.translate((size.width - 1000 * s) / 2, 0);
    canvas.scale(s);
    final g = Paint()..color = guide.withValues(alpha: 0.5);
    for (final p in paths) {
      canvas.drawPath(p, g);
    }
    final n = paths.length;
    for (var k = 0; k < n; k++) {
      final local = ((t * n) - k).clamp(0.0, 1.0);
      if (local <= 0) continue;
      final p = paths[k];
      if (local >= 1) {
        canvas.drawPath(p, Paint()..color = ink);
        continue;
      }
      final stroke = Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 18
        ..strokeCap = StrokeCap.round;
      for (final m in p.computeMetrics()) {
        canvas.drawPath(m.extractPath(0, m.length * local), stroke);
      }
    }
  }

  @override
  bool shouldRepaint(_StrokePainter o) => o.t != t || o.ink != ink;
}

/// Finger/mouse tracing over a faint letter; nothing is graded (honest practice pad).
class FaTracePad extends StatefulWidget {
  const FaTracePad({super.key, required this.ch});
  final String ch;
  @override
  State<FaTracePad> createState() => _FaTracePadState();
}

class _FaTracePadState extends State<FaTracePad> {
  final _strokes = <List<Offset>>[];
  @override
  Widget build(BuildContext context) => Column(children: [
        AspectRatio(
          aspectRatio: 1.6,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Container(
              decoration: BoxDecoration(color: CN.surface, border: Border.all(color: CN.line), borderRadius: BorderRadius.circular(16)),
              child: GestureDetector(
                onPanStart: (d) => setState(() => _strokes.add([d.localPosition])),
                onPanUpdate: (d) => setState(() => _strokes.last.add(d.localPosition)),
                child: Stack(fit: StackFit.expand, children: [
                  Center(child: Directionality(textDirection: TextDirection.rtl, child: Text(widget.ch, style: faStyle(150, weight: FontWeight.w400, color: CN.textFaint.withValues(alpha: 0.35))))),
                  CustomPaint(painter: _InkPainter(_strokes, CN.primary)),
                ]),
              ),
            ),
          ),
        ),
        TextButton.icon(onPressed: () => setState(_strokes.clear), icon: const Icon(Icons.delete_sweep_rounded), label: const Text('けす')),
      ]);
}

class _InkPainter extends CustomPainter {
  _InkPainter(this.strokes, this.c);
  final List<List<Offset>> strokes;
  final Color c;
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = c
      ..strokeWidth = 9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    for (final s in strokes) {
      if (s.length == 1) {
        canvas.drawPoints(ui.PointMode.points, s, p);
      } else {
        canvas.drawPath(Path()..addPolygon(s, false), p);
      }
    }
  }

  @override
  bool shouldRepaint(_InkPainter o) => true;
}

class _Similar extends StatelessWidget {
  const _Similar({required this.pack});
  final Map<String, dynamic> pack;
  @override
  Widget build(BuildContext context) => ListView(padding: cnPagePadding(context, top: 10), children: [
        for (final (i, s) in maps(pack['similar']).indexed)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: CN.card(),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Directionality(textDirection: TextDirection.rtl, child: Text(s['letters'] as String, style: faStyle(36, color: CN.primaryText))),
              RubyLabel(s['ja'] as String, style: JaText.style(size: 14).copyWith(height: 1.5)),
            ]),
          ).stagger(i),
      ]);
}

class _SameSound extends StatelessWidget {
  const _SameSound({required this.pack});
  final Map<String, dynamic> pack;
  @override
  Widget build(BuildContext context) => ListView(padding: cnPagePadding(context, top: 10), children: [
        for (final (i, s) in maps(pack['same_sound']).indexed)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: CN.card(),
            child: Row(children: [
              SizedBox(width: 44, child: Text(s['sound'] as String, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: CN.accentText))),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Directionality(textDirection: TextDirection.rtl, child: Text(s['letters'] as String, style: faStyle(30, color: CN.primaryText))),
                  RubyLabel(s['ja'] as String, style: JaText.style(size: 13.5).copyWith(height: 1.5)),
                ]),
              ),
            ]),
          ).stagger(i),
      ]);
}

// ───────────────────────────── Writing rules ─────────────────────────────

class FaWritingScreen extends StatelessWidget {
  const FaWritingScreen({super.key});
  @override
  Widget build(BuildContext context) => jaPage(
        title: '書き方のきまり',
        body: PackBuilder(
          revision: LearnPacks.revision,
          load: () => LearnPacks.load('fa_course'),
          builder: (context, pack) {
            final ls = maps(pack['lessons']);
            return ListView.builder(
              padding: cnPagePadding(context, top: 10),
              itemCount: ls.length + 1,
              itemBuilder: (context, i) {
                if (i == ls.length) return SourcesCard(sources: maps(pack['sources']), ja: true);
                final l = ls[i];
                return Container(
                  key: Key('fawrite-${l['id']}'),
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: CN.card(),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Container(
                        constraints: const BoxConstraints(minWidth: 56),
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(color: CN.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                        child: Directionality(textDirection: TextDirection.rtl, child: Text('${l['mark']}', style: faStyle(24, color: CN.primaryText))),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: RubyLabel(l['title'] as String, style: JaText.style(size: 15.5, weight: FontWeight.w800).copyWith(height: 1.5))),
                      NewBadge(item: l, ja: true),
                    ]),
                    const SizedBox(height: 8),
                    RubyLabel(l['text'] as String, style: JaText.style(size: 14).copyWith(height: 1.5)),
                    for (final p in (l['points'] as List? ?? const []).cast<String>())
                      Padding(padding: const EdgeInsets.only(top: 6), child: RubyLabel('・$p', style: JaText.style(size: 13, color: CN.textDim).copyWith(height: 1.5))),
                    for (final e in maps(l['ex'])) FaLine(fa: e['fa'] as String, latin: e['latin'] as String, ja: e['ja'] as String),
                  ]),
                ).stagger(i);
              },
            );
          },
        ),
      );
}

class FaTaarofScreen extends StatelessWidget {
  const FaTaarofScreen({super.key});
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 2,
        child: jaPage(
          title: 'ていねいな言い方とタアーロフ',
          bottom: TabBar(tabs: [
            Tab(key: const Key('taarof-tab-list'), child: Text('決まり文句', style: JaText.style(size: 14, weight: FontWeight.w700))),
            Tab(key: const Key('taarof-tab-drill'), child: Text('場面の練習', style: JaText.style(size: 14, weight: FontWeight.w700))),
          ]),
          body: PackBuilder(
            revision: LearnPacks.revision,
            load: () => LearnPacks.load('fa_course'),
            builder: (context, pack) => TabBarView(children: [
              ListView(padding: cnPagePadding(context, top: 10), children: [
                RubyLabel('目上《めうえ》の人やはじめての人には「شما（ショマー）」と、動詞《どうし》の複数形《ふくすうけい》を使《つか》います。友達《ともだち》には「تو（トー）」。そして、よく使う決《き》まり文句《もんく》があります。', style: JaText.style(size: 13.5, color: CN.textDim).copyWith(height: 1.5)),
                for (final (i, t) in maps(pack['taarof']).indexed)
                  Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    FaLine(fa: t['fa'] as String, latin: t['latin'] as String, ja: t['ja'] as String),
                    Padding(padding: const EdgeInsets.fromLTRB(12, 2, 12, 0), child: RubyLabel('いつ：${t['when']}', style: JaText.style(size: 12.5, color: CN.textFaint).copyWith(height: 1.5))),
                  ]).stagger(i),
                const RelatedSideLinks(ids: ['proverbs', 'kinaye']),
              ]),
              TaarofDrill(items: maps(pack['taarof_drill'])),
            ]),
          ),
        ),
      );
}

// ───────────────────────────── Conjugation ─────────────────────────────

class FaConjScreen extends StatefulWidget {
  const FaConjScreen({super.key});
  @override
  State<FaConjScreen> createState() => _FaConjScreenState();
}

class _FaConjScreenState extends State<FaConjScreen> {
  String _q = '';
  @override
  Widget build(BuildContext context) => jaPage(
        title: 'ペルシア語の動詞',
        body: FutureBuilder<Map<String, dynamic>>(
          future: ContentStore.load('fa_verbs'),
          builder: (context, snap) {
            if (!snap.hasData) return const Center(child: CNLoader(size: 22));
            final q = _q.toLowerCase();
            final vs = [
              for (final v in maps(snap.data!['verbs']))
                if (q.isEmpty || '${v['inf']} ${finglish(v['pst_tr'] as String)} ${v['pst_tr']}'.toLowerCase().contains(q)) FaVerb.fromJson(v),
            ];
            return ListView.builder(
              padding: cnPagePadding(context, top: 10),
              itemCount: vs.length + 1,
              itemBuilder: (context, i) {
                if (i == 0) return LearnSearch(onChanged: (v) => setState(() => _q = v), hint: '検索：رفتن、raft…');
                final v = vs[i - 1];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: PressableCard(
                    key: Key('faverb-${i - 1}'),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FaConjTableScreen(verb: v))),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Row(children: [
                      Directionality(textDirection: TextDirection.rtl, child: Text(v.inf, style: faStyle(21))),
                      const SizedBox(width: 12),
                      Expanded(child: RomanText(finglish('${v.pstTr}an'), style: TextStyle(color: CN.textDim))),
                      Icon(Icons.chevron_right_rounded, color: CN.textDim),
                    ]),
                  ),
                );
              },
            );
          },
        ),
      );
}

class FaConjTableScreen extends StatelessWidget {
  const FaConjTableScreen({super.key, required this.verb});
  final FaVerb verb;
  @override
  Widget build(BuildContext context) {
    final c = FaConjugator(verb);
    return jaPage(
      title: verb.inf,
      body: ListView(padding: cnPagePadding(context, top: 10), children: [
        for (final t in kFaTenses)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(12),
            decoration: CN.card(),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text(t.ja, style: JaText.style(size: 14.5, weight: FontWeight.w800, color: t.colloquial ? CN.accentText : CN.primaryText))),
                Directionality(textDirection: TextDirection.rtl, child: Text(t.fa, style: faStyle(13, color: CN.textDim))),
              ]),
              for (var p = 0; p < 6; p++)
                if (c.form(t.id, p).fa.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Row(children: [
                      SizedBox(width: 120, child: Text(kFaPersonsJa[p], style: JaText.style(size: 12.5, color: CN.textDim))),
                      Expanded(
                        child: FaKaraokeText(c.form(t.id, p).fa, style: faStyle(18)),
                      ),
                      SizedBox(width: 110, child: RomanText(finglish(c.form(t.id, p).tr), style: TextStyle(fontSize: 12, color: CN.accentText))),
                      SpeakButton(size: 30, tooltip: '再生', request: () => SpeakRequest(c.form(t.id, p).fa, lang: 'fa')),
                    ]),
                  ),
            ]),
          ),
      ]),
    );
  }
}
