// «فعل‌ها و زمان‌ها»: the conjugation engine (ja_conjugator.dart) on every verb/adjective of the JLPT lists
// (assets/content/conj_words.json, classes from JMdict), tense/aspect lessons (assets/content/verbs.json) and a
// conjugation drill. Each form has exact romaji (from its kana) and audio (the app-wide voice, one engine).
import 'dart:math';

import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../audio/voice_service.dart';
import '../../../audio/widgets/speak.dart';
import '../../../audio/widgets/voice_picker.dart';
import '../../../core/off_main.dart';
import '../../../core/widgets/cn_widgets.dart';
import '../../../core/widgets/ja_text.dart';
import '../../../romaji/kana_hepburn.dart';
import '../../voice/content.dart';
import '../learn_pack.dart';
import '../learn_widgets.dart';
import 'ja_conjugator.dart';

/// Romaji of a conjugated form: from its kana; a final う is read as a verb ending except in volitional and そう.
String formRomaji(String id, String kana) =>
    kanaToHepburn(kana, verbFinalU: kana.endsWith('う') && !kana.endsWith('ょう') && id != 'volitional' && id != 'sou') ?? '';

class WordEntry {
  WordEntry(this.word, this.level, this.en);
  final JaWord word;
  final int level;
  final String? en;
}

/// The bundled word list, decoded off the UI thread once.
class ConjWords {
  static Future<List<WordEntry>>? _f;
  static Future<List<WordEntry>> load() => _f ??= ContentStore.load('conj_words').then((j) => OffMain.run(() => _parse(j)));
  static List<WordEntry> _parse(Map<String, dynamic> j) => [
        for (final w in maps(j['words']))
          if (JaClass.parse(w['c'] as String) case final c?) WordEntry(JaWord(w['w'] as String, w['r'] as String, c), w['n'] as int? ?? 0, w['en'] as String?),
      ];
}

class ConjugationScreen extends StatelessWidget {
  const ConjugationScreen({super.key});
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('فعل‌ها و زمان‌ها'),
            actions: const [VoiceMenuButton()],
            bottom: TabBar(indicatorColor: CN.primary, tabs: const [Tab(text: 'صرف‌کننده'), Tab(text: 'درس‌ها'), Tab(text: 'تمرین')]),
          ),
          body: const TabBarView(children: [_Conjugator(), _Lessons(), ConjDrill()]),
        ),
      );
}

class _Conjugator extends StatefulWidget {
  const _Conjugator();
  @override
  State<_Conjugator> createState() => _ConjugatorState();
}

class _ConjugatorState extends State<_Conjugator> {
  String _q = '';
  List<WordEntry> _hits = const [];
  List<WordEntry> _all = const [];
  JaClass? _manualCls;

  @override
  void initState() {
    super.initState();
    ConjWords.load().then((w) {
      if (mounted) setState(() => _all = w);
      _search(_q);
    });
  }

  void _search(String q) {
    _q = q.trim();
    final kana = romajiToHiragana(_q) ?? _q;
    final hits = _q.isEmpty
        ? _all.where((e) => e.level == 5).take(60).toList()
        : _all.where((e) => e.word.surface.startsWith(_q) || e.word.reading.startsWith(toHiragana(kana)) || (e.en ?? '').toLowerCase().contains(_q.toLowerCase())).take(80).toList();
    setState(() {
      _hits = hits;
      _manualCls = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final typedKana = toHiragana(romajiToHiragana(_q) ?? _q);
    final exact = _hits.any((e) => e.word.surface == _q || e.word.reading == typedKana);
    final canManual = _q.isNotEmpty && !exact && isKana(typedKana);
    return ListView.builder(
      padding: cnPagePadding(context, top: 10),
      itemCount: _hits.length + 3,
      itemBuilder: (context, i) {
        if (i == 0) {
          return const LearnHeader(glyph: '活', title: 'هر فعل یا صفتی را صرف کن', text: 'فعل یا صفت را به ژاپنی یا روماجی بنویسید (مثلاً 食べる یا taberu). گروه فعل از فرهنگ لغت خوانده می‌شود؛ همه‌ی شکل‌ها با روماجی دقیق و صدا.');
        }
        if (i == 1) {
          return Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              LearnSearch(onChanged: _search, hint: '食べる، taberu، to eat…'),
              if (canManual) _manualPicker(typedKana),
            ]),
          );
        }
        if (i == 2) {
          return _all.isEmpty ? const Padding(padding: EdgeInsets.all(20), child: Center(child: CNLoader(size: 22))) : const SizedBox.shrink();
        }
        final e = _hits[i - 3];
        return LearnTile(
          title: e.word.surface,
          jaTitle: true,
          subtitle: '${e.word.reading} · ${e.word.cls.fa} · N${e.level}${e.en == null ? '' : ' · ${e.en}'}',
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ConjTableScreen(word: e.word, en: e.en))),
        );
      },
    );
  }

  Widget _manualPicker(String kana) {
    final classes = possibleClasses(kana);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: CN.card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('«$kana» در فهرست نیست. گروهش را خودتان انتخاب کنید (برنامه حدس نمی‌زند):', style: TextStyle(color: CN.textDim, fontSize: 13)),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final c in classes)
            ChoiceChip(
              label: Text(c.fa, style: const TextStyle(fontSize: 12)),
              selected: _manualCls == c,
              onSelected: (_) {
                setState(() => _manualCls = c);
                Navigator.of(context).push(MaterialPageRoute(builder: (_) => ConjTableScreen(word: JaWord(kana, kana, c))));
              },
            ),
        ]),
      ]),
    );
  }
}

class ConjTableScreen extends StatelessWidget {
  const ConjTableScreen({super.key, required this.word, this.en});
  final JaWord word;
  final String? en;
  @override
  Widget build(BuildContext context) {
    List<(FormSpec, JaForm)> rows;
    String? error;
    try {
      rows = conjugateAll(word);
    } on ConjugationError catch (e) {
      rows = const [];
      error = 'این کلمه با این گروه جور نیست: $e';
    }
    final items = <Widget>[
      LearnHeader(glyph: word.surface, title: '${word.reading} · ${word.cls.fa}', text: en == null ? 'همه‌ی شکل‌ها از قاعده ساخته می‌شوند.' : 'معنی (انگلیسی، JMdict): $en'),
      if (error != null) Padding(padding: const EdgeInsets.only(top: 12), child: WarnNote(text: error)),
    ];
    String? group;
    for (final (f, r) in rows) {
      if (f.group != group) {
        group = f.group;
        items.add(Padding(padding: const EdgeInsets.fromLTRB(4, 16, 4, 6), child: Text(kFormGroupsFa[group]!, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: CN.accentText))));
      }
      items.add(_FormRow(spec: f, form: r));
    }
    return Scaffold(
      appBar: AppBar(title: Text('صرف ${word.surface}'), actions: const [VoiceMenuButton()]),
      body: ListView.builder(padding: cnPagePadding(context, top: 10), itemCount: items.length, itemBuilder: (_, i) => items[i]),
    );
  }
}

class _FormRow extends StatelessWidget {
  const _FormRow({required this.spec, required this.form});
  final FormSpec spec;
  final JaForm form;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
        decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: CN.line)),
        child: Row(children: [
          Expanded(
            flex: 5,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(spec.fa, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
              Text(spec.ja + (spec.colloquial ? ' · گفتاری' : ''), style: JaText.style(size: 11.5, color: CN.textFaint)),
            ]),
          ),
          Expanded(
            flex: 6,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(form.surface, style: JaText.style(size: 18, weight: FontWeight.w700)),
                if (form.surface != form.kana) Text(form.kana, style: JaText.style(size: 12.5, color: CN.textDim)),
                Text(formRomaji(spec.id, form.kana), style: TextStyle(fontSize: 13, color: CN.secondaryText, fontStyle: FontStyle.italic)),
              ]),
            ),
          ),
          if (VoiceService.maybe != null) SpeakButton(request: () => SpeakRequest(form.surface, key: 'conj:${form.surface}'), size: 34),
        ]),
      );
}

class _Lessons extends StatelessWidget {
  const _Lessons();
  @override
  Widget build(BuildContext context) => PackBuilder(
        revision: LearnPacks.revision,
        load: () => LearnPacks.load('verbs'),
        builder: (context, pack) {
          final ls = maps(pack['items']);
          return ListView.builder(
            padding: cnPagePadding(context, top: 10),
            itemCount: ls.length,
            itemBuilder: (context, i) => LearnTile(
              glyph: ls[i]['glyph'] as String,
              title: ls[i]['title'] as String,
              subtitle: ls[i]['text'] as String,
              badge: NewBadge(item: ls[i]),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _LessonScreen(l: ls[i]))),
            ).stagger(i % 12),
          );
        },
      );
}

class _LessonScreen extends StatelessWidget {
  const _LessonScreen({required this.l});
  final Map<String, dynamic> l;
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(l['title'] as String), actions: const [VoiceMenuButton()]),
        body: ListView(padding: cnPagePadding(context, top: 10), children: [
          LearnHeader(glyph: l['glyph'] as String, title: l['title'] as String, text: l['text'] as String),
          for (final e in maps(l['ex'])) LearnExample(e),
        ]),
      );
}

/// One drill question: «make form X of word Y».
class ConjQ {
  ConjQ(this.word, this.spec, this.options, this.answer);
  final JaWord word;
  final FormSpec spec;
  final List<String> options;
  final int answer;
}

const kDrillForms = ['nai', 'ta', 'masu', 'te', 'masen', 'mashita', 'potential', 'passive', 'causative', 'volitional', 'ba', 'tara', 'te_iru', 'imperative'];

/// Builds a question; wrong options are real forms of the same word (other forms) or the form made with the wrong
/// verb group (the classic mistake), never random strings. Pure; tested.
ConjQ? buildConjQ(List<WordEntry> words, Random rnd, {int maxLevel = 5}) {
  final pool = words.where((w) => w.word.cls.isVerb && w.level >= maxLevel).toList();
  if (pool.isEmpty) return null;
  final w = pool[rnd.nextInt(pool.length)].word;
  final id = kDrillForms[rnd.nextInt(kDrillForms.length)];
  final right = conjugate(w, id);
  if (right == null) return null;
  final opts = <String>{right.surface};
  for (final wrongCls in [JaClass.ichidan, JaClass.godan]) {
    if (wrongCls == w.cls) continue;
    try {
      final f = conjugate(JaWord(w.surface, w.reading, wrongCls), id);
      if (f != null) opts.add(f.surface);
    } on ConjugationError {
      /* that class cannot have this ending */
    }
  }
  final others = [...kDrillForms]..shuffle(rnd);
  for (final o in others) {
    if (opts.length >= 4) break;
    final f = conjugate(w, o);
    if (f != null) opts.add(f.surface);
  }
  final list = opts.take(4).toList()..shuffle(rnd);
  return ConjQ(w, formSpec(id)!, list, list.indexOf(right.surface));
}

class ConjDrill extends StatefulWidget {
  const ConjDrill({super.key, this.seed});
  final int? seed;
  @override
  State<ConjDrill> createState() => _ConjDrillState();
}

class _ConjDrillState extends State<ConjDrill> {
  late final Random _rnd = Random(widget.seed ?? DateTime.now().millisecondsSinceEpoch);
  List<WordEntry> _words = const [];
  ConjQ? _q;
  int _level = 5, _right = 0, _done = 0;
  bool _answered = false;

  @override
  void initState() {
    super.initState();
    ConjWords.load().then((w) {
      if (!mounted) return;
      _words = w;
      _next();
    });
  }

  void _next() => setState(() {
        _answered = false;
        for (var i = 0; i < 20; i++) {
          _q = buildConjQ(_words, _rnd, maxLevel: _level);
          if (_q != null) break;
        }
      });

  @override
  Widget build(BuildContext context) {
    final q = _q;
    return ListView(padding: cnPagePadding(context, top: 10), children: [
      Row(children: [
        Expanded(child: Text('${faDigits(_right)} درست از ${faDigits(_done)}', style: TextStyle(color: CN.textDim, fontWeight: FontWeight.w700))),
        DropdownButton<int>(
          value: _level,
          items: [for (final l in [5, 4, 3, 2, 1]) DropdownMenuItem(value: l, child: Text(l == 5 ? 'فقط N5' : 'N5 تا N$l'))],
          onChanged: (v) {
            _level = v ?? 5;
            _next();
          },
        ),
      ]),
      const SizedBox(height: 8),
      if (q == null)
        const Center(child: CNLoader(size: 22))
      else ...[
        McqCard(
          key: ValueKey('${q.word.surface}-${q.spec.id}-$_done'),
          header: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(children: [
              Text(q.word.surface, style: JaText.style(size: 28, weight: FontWeight.w700, color: CN.primaryText)),
              const SizedBox(width: 10),
              Expanded(child: Text('${q.word.reading} · ${q.word.cls.fa}', style: TextStyle(color: CN.textDim, fontSize: 12.5))),
            ]),
          ),
          question: 'شکل «${q.spec.fa}» (${q.spec.ja}) کدام است؟',
          options: q.options,
          answer: q.answer,
          explain: '${q.options[q.answer]} — ${formRomaji(q.spec.id, conjugate(q.word, q.spec.id)!.kana)}',
          onAnswer: (ok) => setState(() {
            _answered = true;
            _done++;
            if (ok) _right++;
          }),
        ),
        if (_answered) FilledButton.icon(onPressed: _next, icon: const Icon(Icons.arrow_back_rounded), label: const Text('بعدی')),
      ],
    ]);
  }
}
