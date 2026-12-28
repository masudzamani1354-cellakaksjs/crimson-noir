// «حروف اضافه‌ی ژاپنی (助詞)»: every common particle with its uses and audio examples, the confusing pairs
// (は/が, に/で …), the usual mistakes of Persian speakers, and a fill-the-particle drill made from the lesson's own
// examples (assets/content/particles.json, tools/academy/src/particles.py; server-updatable).
import 'dart:math';

import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../audio/widgets/voice_picker.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import 'learn_pack.dart';
import 'learn_widgets.dart';

const kParticleKindsFa = {
  'topic': 'موضوع و تأکید',
  'case': 'نقش کلمه در جمله',
  'adverbial': 'مقدار و محدودیت',
  'conjunctive': 'وصل کردن جمله‌ها',
  'final': 'آخر جمله (حس و لحن)',
  'compound': 'حروف اضافه‌ی ترکیبی',
};

class ParticlesScreen extends StatelessWidget {
  const ParticlesScreen({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 4,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('حروف اضافه (助詞)'),
            actions: const [VoiceMenuButton()],
            bottom: TabBar(isScrollable: true, indicatorColor: CN.primary, tabs: const [
              Tab(text: 'همه‌ی حروف'),
              Tab(text: 'مقایسه‌ها'),
              Tab(text: 'اشتباه‌های رایج'),
              Tab(text: 'تمرین'),
            ]),
          ),
          body: PackBuilder(
            revision: LearnPacks.revision,
            load: () => LearnPacks.load('particles'),
            builder: (context, pack) => TabBarView(children: [
              _ParticleList(pack: pack),
              _Contrasts(pack: pack),
              _Mistakes(pack: pack),
              ParticleDrill(pack: pack),
            ]),
          ),
        ),
      );
}

class _ParticleList extends StatefulWidget {
  const _ParticleList({required this.pack});
  final Map<String, dynamic> pack;
  @override
  State<_ParticleList> createState() => _ParticleListState();
}

class _ParticleListState extends State<_ParticleList> {
  String _q = '';
  @override
  Widget build(BuildContext context) {
    final items = maps(widget.pack['items'])
        .where((p) => _q.isEmpty || '${p['p']} ${p['r']} ${p['title']} ${p['summary']}'.toLowerCase().contains(_q.toLowerCase()))
        .toList();
    final rows = <Widget>[
      const LearnHeader(glyph: 'は', title: 'کلمه‌های کوچکِ مهم', text: 'در ژاپنی، نقش هر کلمه را یک حرف کوچک بعد از آن نشان می‌دهد؛ مثل «را» در فارسی. روی هر حرف بزنید تا کاربردها و مثال‌های صوتی را ببینید.').stagger(0),
      const SizedBox(height: 10),
      LearnSearch(onChanged: (v) => setState(() => _q = v), hint: 'جستجو: は، wa، مفعول…'),
    ];
    for (final k in kParticleKindsFa.keys) {
      final inKind = items.where((p) => p['kind'] == k).toList();
      if (inKind.isEmpty) continue;
      rows.add(Padding(padding: const EdgeInsets.fromLTRB(4, 8, 4, 6), child: Text(kParticleKindsFa[k]!, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900, color: CN.accentText))));
      for (final p in inKind) {
        rows.add(LearnTile(
          glyph: p['p'] as String,
          title: '${p['p']}  ·  ${p['r']}  ·  ${p['title']}',
          subtitle: p['summary'] as String,
          badge: Row(mainAxisSize: MainAxisSize.min, children: [TagChip(p['level'] as String), NewBadge(item: p)]),
          onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ParticleDetailScreen(item: p))),
        ));
      }
    }
    return ListView.builder(padding: cnPagePadding(context, top: 10), itemCount: rows.length, itemBuilder: (_, i) => rows[i]);
  }
}

class ParticleDetailScreen extends StatelessWidget {
  const ParticleDetailScreen({super.key, required this.item});
  final Map<String, dynamic> item;
  @override
  Widget build(BuildContext context) {
    final uses = maps(item['uses']);
    return Scaffold(
      appBar: AppBar(title: Text('${item['p']} (${item['r']})'), actions: const [VoiceMenuButton()]),
      body: ListView(
        padding: cnPagePadding(context, top: 10),
        children: [
          LearnHeader(glyph: item['p'] as String, title: item['title'] as String, text: item['summary'] as String),
          for (final (i, u) in uses.indexed) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 16, 4, 2),
              child: Text('${faDigits(i + 1)}. ${u['fa']}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: CN.accentText)),
            ),
            for (final e in maps(u['ex'])) LearnExample(e),
          ],
          for (final t in (item['tips'] as List? ?? const []).cast<String>()) GoldNote(text: t),
        ],
      ),
    );
  }
}

class _Contrasts extends StatelessWidget {
  const _Contrasts({required this.pack});
  final Map<String, dynamic> pack;
  @override
  Widget build(BuildContext context) {
    final cs = maps(pack['contrasts']);
    return ListView.builder(
      padding: cnPagePadding(context, top: 10),
      itemCount: cs.length,
      itemBuilder: (context, i) {
        final c = cs[i];
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: CN.card(),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Text('${c['a']}', style: JaText.style(size: 26, weight: FontWeight.w700, color: CN.primaryText)),
              Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Icon(Icons.compare_arrows_rounded, color: CN.textDim)),
              Text('${c['b']}', style: JaText.style(size: 26, weight: FontWeight.w700, color: CN.accentText)),
              const SizedBox(width: 10),
              Expanded(child: Text(c['title'] as String, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800))),
              NewBadge(item: c),
            ]),
            const SizedBox(height: 6),
            Text(c['text'] as String, style: TextStyle(fontSize: 14, color: CN.text, height: 1.6)),
            for (final e in maps(c['ex'])) LearnExample(e, jaSize: 17),
          ]),
        ).stagger(i % 12);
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
        if (i == 0) {
          return const Padding(padding: EdgeInsets.only(bottom: 10), child: WarnNote(text: 'این‌ها اشتباه‌هایی است که فارسی‌زبان‌ها زیاد می‌کنند، چون فارسی کار را جور دیگری انجام می‌دهد.'));
        }
        final m = ms[i - 1];
        return LearnTile(title: m['title'] as String, subtitle: m['text'] as String, trailing: Icon(Icons.lightbulb_outline_rounded, color: CN.accent)).stagger(i % 12);
      },
    );
  }
}

/// Fill-the-particle drill: one example of the lesson with its marked particle blanked; the choices are that
/// particle and three others from the lesson. Deterministic for a given seed (tests), shuffled per session.
class ParticleDrill extends StatefulWidget {
  const ParticleDrill({super.key, required this.pack, this.seed});
  final Map<String, dynamic> pack;
  final int? seed;
  @override
  State<ParticleDrill> createState() => _ParticleDrillState();
}

/// Builds drill questions from a particles pack (pure; tested).
List<DrillQ> buildParticleDrill(Map<String, dynamic> pack, int seed) {
  final rnd = Random(seed);
  final pool = <String>{for (final p in maps(pack['items'])) if (p['kind'] != 'compound' && p['kind'] != 'final') p['p'] as String}.toList();
  final out = <DrillQ>[];
  for (final p in maps(pack['items'])) {
    for (final u in maps(p['uses'])) {
      for (final e in maps(u['ex'])) {
        final tok = (e['tok'] as List).cast<List>();
        final idx = tok.indexWhere((t) => t.length > 3 && t[3] == 1 && t[0] == p['p']);
        if (idx < 0) continue;
        final opts = <String>{p['p'] as String};
        final others = [...pool]..shuffle(rnd);
        for (final o in others) {
          if (opts.length >= 4) break;
          opts.add(o);
        }
        final list = opts.toList()..shuffle(rnd);
        final shown = [for (final (i, t) in tok.indexed) i == idx ? '＿＿' : t[0] as String].join();
        out.add(DrillQ(shown, e['fa'] as String? ?? '', list, list.indexOf(p['p'] as String), '${p['p']} (${p['r']}): ${u['fa']}', e));
      }
    }
  }
  out.shuffle(rnd);
  return out;
}

class DrillQ {
  DrillQ(this.prompt, this.fa, this.options, this.answer, this.explain, this.example);
  final String prompt, fa, explain;
  final List<String> options;
  final int answer;
  final Map<String, dynamic> example;
}

class _ParticleDrillState extends State<ParticleDrill> {
  late List<DrillQ> _qs = buildParticleDrill(widget.pack, widget.seed ?? DateTime.now().millisecondsSinceEpoch);
  int _i = 0, _right = 0, _done = 0;
  bool _answered = false;

  @override
  Widget build(BuildContext context) {
    if (_qs.isEmpty) return const Center(child: Text('تمرینی نیست.'));
    final q = _qs[_i % _qs.length];
    return ListView(
      padding: cnPagePadding(context, top: 10),
      children: [
        Text('جای خالی را با حرف درست پر کنید · ${faDigits(_right)} درست از ${faDigits(_done)}', style: TextStyle(color: CN.textDim, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        McqCard(
          key: ValueKey(_i),
          header: Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Directionality(textDirection: TextDirection.ltr, child: Text(q.prompt, style: JaText.style(size: 21, weight: FontWeight.w700))),
              const SizedBox(height: 4),
              Text(q.fa, style: TextStyle(color: CN.textDim)),
            ]),
          ),
          question: 'کدام حرف؟',
          options: q.options,
          answer: q.answer,
          explain: q.explain,
          onAnswer: (ok) => setState(() {
            _answered = true;
            _done++;
            if (ok) _right++;
          }),
        ),
        if (_answered) ...[
          LearnExample(q.example),
          const SizedBox(height: 10),
          FilledButton.icon(
            onPressed: () => setState(() {
              _i++;
              _answered = false;
              if (_i >= _qs.length) {
                _i = 0;
                _qs = [..._qs]..shuffle();
              }
            }),
            icon: const Icon(Icons.arrow_back_rounded),
            label: const Text('بعدی'),
          ),
        ],
      ],
    );
  }
}
