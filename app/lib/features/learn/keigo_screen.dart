// «کِیگو (敬語)»: the five kinds of polite Japanese (文化庁「敬語の指針」), the special verbs table, office/phone
// phrases, how polite to be with whom, the usual mistakes of Persian speakers, and a drill made from the table
// (assets/content/keigo.json, tools/academy/src/keigo.py; server-updatable). Persian-speaker side.
import 'dart:math';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../audio/widgets/speak.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/voice_picker.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import 'learn_pack.dart';
import 'learn_widgets.dart';

class KeigoScreen extends StatelessWidget {
  const KeigoScreen({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 6,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('کِیگو (敬語)'),
            actions: const [VoiceMenuButton()],
            bottom: TabBar(isScrollable: true, indicatorColor: CN.primary, tabs: const [
              Tab(text: 'پنج نوع'),
              Tab(text: 'فعل‌های ویژه'),
              Tab(text: 'جمله‌های آماده'),
              Tab(text: 'با چه کسی چطور'),
              Tab(text: 'اشتباه‌های رایج'),
              Tab(text: 'تمرین'),
            ]),
          ),
          body: PackBuilder(
            revision: LearnPacks.revision,
            load: () => LearnPacks.load('keigo'),
            builder: (context, pack) => TabBarView(children: [
              _Types(pack: pack),
              _Verbs(pack: pack),
              _Phrases(pack: pack),
              _Levels(pack: pack),
              _Mistakes(pack: pack),
              KeigoDrill(pack: pack),
            ]),
          ),
        ),
      );
}

class _Types extends StatelessWidget {
  const _Types({required this.pack});
  final Map<String, dynamic> pack;
  @override
  Widget build(BuildContext context) {
    final ts = maps(pack['types']);
    return ListView(padding: cnPagePadding(context, top: 10), children: [
      const LearnHeader(
        glyph: '敬',
        title: 'ژاپنی مؤدب، قدم به قدم',
        text: 'کیگو یعنی حرف زدنِ مؤدبانه. یک قانون ساده دارد: کارِ آدمِ محترم را «بالا» ببر، کارِ خودت را «پایین» بیاور. دولت ژاپن آن را پنج نوع می‌داند.',
      ).stagger(0),
      for (final (i, t) in ts.indexed)
        Container(
          margin: const EdgeInsets.only(top: 12),
          padding: const EdgeInsets.all(14),
          decoration: CN.card(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Text(t['ja'] as String, style: JaText.style(size: 22, weight: FontWeight.w700, color: CN.primaryText)),
              const SizedBox(width: 8),
              Directionality(textDirection: TextDirection.ltr, child: Text(t['r'] as String, style: TextStyle(color: CN.textDim, fontWeight: FontWeight.w700))),
              NewBadge(item: t),
            ]),
            const SizedBox(height: 4),
            Text(t['title'] as String, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: CN.accentText)),
            const SizedBox(height: 6),
            Text(t['text'] as String, style: TextStyle(fontSize: 14, height: 1.7, color: CN.text)),
            for (final e in maps(t['ex'])) LearnExample(e),
          ]),
        ).stagger(i + 1),
      SourcesCard(sources: maps(pack['sources'])),
    ]);
  }
}

class _Verbs extends StatefulWidget {
  const _Verbs({required this.pack});
  final Map<String, dynamic> pack;
  @override
  State<_Verbs> createState() => _VerbsState();
}

class _VerbsState extends State<_Verbs> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final items = maps(widget.pack['items'])
        .where((v) => _q.isEmpty || v.values.whereType<String>().join(' ').toLowerCase().contains(_q.toLowerCase()))
        .toList();
    return ListView.builder(
      padding: cnPagePadding(context, top: 10),
      itemCount: items.length + 2,
      itemBuilder: (context, i) {
        if (i == 0) return const GoldNote(text: 'این فعل‌ها شکل مؤدبِ ویژه دارند و باید حفظشان کرد. ستون «بالا بردن» برای کار دیگران است؛ ستون «فروتنی» برای کار خودت.');
        if (i == 1) return Padding(padding: const EdgeInsets.only(top: 10), child: LearnSearch(onChanged: (v) => setState(() => _q = v), hint: 'جستجو: 行く، iku، رفتن…'));
        final v = items[i - 2];
        return _VerbCard(v: v).stagger((i - 2) % 12);
      },
    );
  }
}

class _VerbCard extends StatelessWidget {
  const _VerbCard({required this.v});
  final Map<String, dynamic> v;
  @override
  Widget build(BuildContext context) {
    Widget row(String label, Color c, String ja, String kana, String r) => ja.isEmpty || ja == '—'
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 92, child: Text(label, style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: c))),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(ja, style: JaText.style(size: 17, weight: FontWeight.w700)),
                  if (kana != ja) Text(kana, style: JaText.style(size: 12.5, color: CN.textDim)),
                  if (r.isNotEmpty) Directionality(textDirection: TextDirection.ltr, child: Text(r, style: TextStyle(fontSize: 12.5, color: CN.accentText, fontWeight: FontWeight.w700))),
                ]),
              ),
              SpeakButton(size: 34, request: () => SpeakRequest(kana.split('/').first.trim())),
            ]),
          );
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: CN.card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text(v['plain'] as String, style: JaText.style(size: 22, weight: FontWeight.w800, color: CN.primaryText)),
          const SizedBox(width: 8),
          Expanded(child: Text('${v['fa']}  ·  ${v['plain_r']}', style: TextStyle(color: CN.textDim, fontWeight: FontWeight.w700))),
          NewBadge(item: v),
        ]),
        row('مؤدبِ ساده', CN.textDim, v['tei'] as String? ?? '', v['tei'] as String? ?? '', ''),
        row('بالا بردن (او)', CN.success, v['son'] as String, v['son_kana'] as String, v['son_r'] as String),
        row('فروتنی (من)', CN.accent, v['ken'] as String, v['ken_kana'] as String, v['ken_r'] as String),
      ]),
    );
  }
}

class _Phrases extends StatelessWidget {
  const _Phrases({required this.pack});
  final Map<String, dynamic> pack;
  @override
  Widget build(BuildContext context) {
    final ps = maps(pack['phrases']);
    final cats = <String>{for (final p in ps) p['cat'] as String};
    final rows = <Widget>[];
    for (final c in cats) {
      rows.add(Padding(padding: const EdgeInsets.fromLTRB(4, 12, 4, 0), child: Text(c, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: CN.accentText))));
      for (final p in ps.where((p) => p['cat'] == c)) {
        rows.add(Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(children: [
            Icon(Icons.schedule_rounded, size: 14, color: CN.textFaint),
            const SizedBox(width: 4),
            Expanded(child: Text(p['when'] as String, style: TextStyle(fontSize: 12.5, color: CN.textDim))),
            NewBadge(item: p),
          ]),
        ));
        rows.add(LearnExample(p));
      }
    }
    return ListView.builder(padding: cnPagePadding(context, top: 10), itemCount: rows.length, itemBuilder: (_, i) => rows[i]);
  }
}

class _Levels extends StatelessWidget {
  const _Levels({required this.pack});
  final Map<String, dynamic> pack;
  @override
  Widget build(BuildContext context) {
    final ls = maps(pack['levels']);
    return ListView.builder(
      padding: cnPagePadding(context, top: 10),
      itemCount: ls.length,
      itemBuilder: (context, i) {
        final l = ls[i];
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: CN.card(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: CN.primary.withValues(alpha: 0.15 + i * 0.12), shape: BoxShape.circle),
                child: Text(faDigits(i + 1), style: TextStyle(fontWeight: FontWeight.w900, color: CN.primaryText)),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(l['title'] as String, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800))),
              NewBadge(item: l),
            ]),
            const SizedBox(height: 6),
            Text(l['text'] as String, style: TextStyle(fontSize: 14, height: 1.7, color: CN.text)),
            if (l['ex'] is Map) LearnExample((l['ex'] as Map).cast<String, dynamic>()),
          ]),
        ).stagger(i);
      },
    );
  }
}

class _Mistakes extends StatelessWidget {
  const _Mistakes({required this.pack});
  final Map<String, dynamic> pack;
  @override
  Widget build(BuildContext context) {
    final ms = maps(pack['mistakes']);
    return ListView.builder(
      padding: cnPagePadding(context, top: 10),
      itemCount: ms.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) return const Padding(padding: EdgeInsets.only(bottom: 10), child: WarnNote(text: 'فارسی هم «تشریف آوردن» و «خدمت رسیدن» دارد؛ ولی در ژاپنی قاعده سخت‌تر است. این‌ها اشتباه‌های پرتکرارند.'));
        final m = ms[i - 1];
        return LearnTile(title: m['title'] as String, subtitle: m['text'] as String, trailing: Icon(Icons.lightbulb_outline_rounded, color: CN.accent)).stagger(i % 12);
      },
    );
  }
}

/// One drill question: a plain verb and the kind asked for (سونکیگو = for others / کنجوگو = for yourself).
class KeigoQ {
  KeigoQ(this.verb, this.honorific, this.options, this.answer);
  final Map<String, dynamic> verb;
  final bool honorific;
  final List<String> options;
  final int answer;
}

/// Builds keigo questions from the special-verbs table (pure; tested). The wrong choices are the other column of
/// the same verb (the classic mix-up) plus forms of other verbs.
List<KeigoQ> buildKeigoDrill(Map<String, dynamic> pack, int seed) {
  final rnd = Random(seed);
  final vs = maps(pack['items']).where((v) => (v['son'] as String? ?? '').isNotEmpty && (v['ken'] as String? ?? '').isNotEmpty && v['ken'] != '—').toList();
  String first(Object? s) => (s as String).split('/').first.trim();
  final out = <KeigoQ>[];
  for (final v in vs) {
    for (final hon in [true, false]) {
      final right = first(hon ? v['son'] : v['ken']);
      final opts = <String>{right, first(hon ? v['ken'] : v['son'])};
      final others = [...vs]..shuffle(rnd);
      for (final o in others) {
        if (opts.length >= 4) break;
        opts.add(first(rnd.nextBool() ? o['son'] : o['ken']));
      }
      if (opts.length < 3) continue;
      final list = opts.toList()..shuffle(rnd);
      out.add(KeigoQ(v, hon, list, list.indexOf(right)));
    }
  }
  out.shuffle(rnd);
  return out;
}

class KeigoDrill extends StatefulWidget {
  const KeigoDrill({super.key, required this.pack, this.seed});
  final Map<String, dynamic> pack;
  final int? seed;
  @override
  State<KeigoDrill> createState() => _KeigoDrillState();
}

class _KeigoDrillState extends State<KeigoDrill> {
  late final List<KeigoQ> _qs = buildKeigoDrill(widget.pack, widget.seed ?? DateTime.now().millisecondsSinceEpoch);
  int _i = 0, _right = 0, _done = 0;
  bool _answered = false;

  @override
  Widget build(BuildContext context) {
    if (_qs.isEmpty) return const Center(child: Text('تمرینی نیست.'));
    final q = _qs[_i % _qs.length];
    final who = q.honorific ? 'کارِ «استاد» (بالا بردن، سونکیگو)' : 'کارِ «خودم» (فروتنی، کنجوگو)';
    return ListView(padding: cnPagePadding(context, top: 10), children: [
      Text('${faDigits(_right)} درست از ${faDigits(_done)}', style: TextStyle(color: CN.textDim, fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
      McqCard(
        key: ValueKey(_i),
        header: Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            Text(q.verb['plain'] as String, style: JaText.style(size: 26, weight: FontWeight.w800, color: CN.primaryText)),
            const SizedBox(width: 10),
            Expanded(child: Text('${q.verb['fa']}', style: TextStyle(color: CN.textDim, fontWeight: FontWeight.w700))),
          ]),
        ),
        question: 'شکل درست برای $who کدام است؟',
        options: q.options,
        answer: q.answer,
        explain: 'بالا بردن: ${q.verb['son']}\nفروتنی: ${q.verb['ken']}',
        onAnswer: (ok) => setState(() {
          _answered = true;
          _done++;
          if (ok) _right++;
        }),
      ),
      if (_answered)
        FilledButton.icon(
          onPressed: () => setState(() {
            _i++;
            _answered = false;
          }),
          icon: const Icon(Icons.arrow_back_rounded),
          label: const Text('بعدی'),
        ),
    ]);
  }
}
