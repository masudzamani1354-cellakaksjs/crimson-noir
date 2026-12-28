// Japanese-speaker side (Japanese UI, LTR): Persian grammar.
//   FaPrepsScreen   — prepositions (به، از، با، در، برای، تا، بی، position words), the object marker را and the
//                     linking word که (relative + "that"), each with examples and a short quiz
//   FaGrammarScreen — grammar points by level (初級 / 中級 / 上級), each with examples and a quiz
//   TaarofDrill     — situations: pick the natural taarof answer (used as the 2nd tab of FaTaarofScreen)
// Data: assets/content/fa_course.json v2 (tools/academy/src/fa_grammar.py). Options are stored with the right
// answer first; the screen shuffles them with a fixed seed per question so the order is stable between visits.
import 'dart:math';

import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/widgets/ruby_label.dart';
import '../../../core/mode/app_side.dart';
import '../../../core/widgets/cn_widgets.dart';
import '../../../core/widgets/ja_text.dart';
import '../learn_pack.dart';
import '../learn_widgets.dart';
import 'fa_course_screen.dart';

const kFaGrammarLevels = ['初級', '中級', '上級'];

/// [options] shuffled with a seed from [key]; returns the new list and where the right answer ([answer]) went.
(List<String>, int) shuffledOptions(List<String> options, int answer, String key) {
  var h = 17;
  for (final c in key.codeUnits) {
    h = (h * 31 + c) & 0x7fffffff; // own hash: the same order on every platform and run
  }
  final idx = List<int>.generate(options.length, (i) => i)..shuffle(Random(h));
  return ([for (final i in idx) options[i]], idx.indexOf(answer));
}

/// One quiz question of a grammar point: Japanese question (ruby), Persian or Japanese options, explanation.
class FaQuizCard extends StatelessWidget {
  const FaQuizCard({super.key, required this.q, required this.id});
  final Map<String, dynamic> q;
  final String id;
  @override
  Widget build(BuildContext context) {
    final faOpts = q['opt_fa'] == true;
    final (opts, ans) = shuffledOptions([for (final o in (q['options'] as List)) rubyBase(o as String)], q['answer'] as int, id);
    return McqCard(
      key: Key('faquiz-$id'),
      question: '',
      header: Padding(padding: const EdgeInsets.only(bottom: 6), child: RubyLabel(q['q'] as String, style: JaText.style(size: 15.5, weight: FontWeight.w800).copyWith(height: 1.5))),
      options: opts,
      answer: ans,
      rtlOptions: faOpts,
      jaOptions: !faOpts,
      explain: plainRuby(q['explain'] as String? ?? ''),
    );
  }
}

/// A grammar point: big mark, title, text, points, examples (audio), quiz.
class FaPointCard extends StatelessWidget {
  const FaPointCard({super.key, required this.p});
  final Map<String, dynamic> p;
  @override
  Widget build(BuildContext context) => Container(
        key: Key('fapoint-${p['id']}'),
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(14),
        decoration: CN.card(),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              constraints: const BoxConstraints(minWidth: 56),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: CN.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
              child: Directionality(textDirection: TextDirection.rtl, child: Text('${p['mark']}', style: faStyle(22, color: CN.primaryText))),
            ),
            const SizedBox(width: 10),
            Expanded(child: RubyLabel(p['title'] as String, style: JaText.style(size: 15.5, weight: FontWeight.w800).copyWith(height: 1.5))),
            NewBadge(item: p, ja: true),
          ]),
          const SizedBox(height: 8),
          RubyLabel(p['text'] as String, style: JaText.style(size: 14).copyWith(height: 1.5)),
          for (final s in (p['points'] as List? ?? const []).cast<String>())
            Padding(padding: const EdgeInsets.only(top: 6), child: RubyLabel('・$s', style: JaText.style(size: 13, color: CN.textDim).copyWith(height: 1.5))),
          for (final e in maps(p['ex'])) FaLine(fa: e['fa'] as String, latin: e['latin'] as String, ja: e['ja'] as String),
          if (maps(p['quiz']).isNotEmpty) ...[
            const SizedBox(height: 12),
            Row(children: [
              Icon(Icons.quiz_rounded, size: 18, color: CN.accent),
              const SizedBox(width: 6),
              Text('練習問題', style: JaText.style(size: 14, weight: FontWeight.w800, color: CN.accentText)),
            ]),
            const SizedBox(height: 6),
            for (final (k, q) in maps(p['quiz']).indexed) FaQuizCard(q: q, id: '${p['id']}-$k'),
          ],
        ]),
      );
}

class FaPrepsScreen extends StatelessWidget {
  const FaPrepsScreen({super.key});
  @override
  Widget build(BuildContext context) => jaPage(
        title: '前置詞と「را」「که」',
        body: PackBuilder(
          revision: LearnPacks.revision,
          load: () => LearnPacks.load('fa_course'),
          builder: (context, pack) {
            final ps = maps(pack['preps']);
            return ListView.builder(
              padding: cnPagePadding(context, top: 10),
              itemCount: ps.length + 2,
              itemBuilder: (context, i) {
                if (i == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: RubyLabel('日本語《にほんご》の助詞《じょし》は名詞《めいし》のあと（学校《がっこう》に）。ペルシア語の前置詞《ぜんちし》は名詞の前《まえ》（به مدرسه）。را だけは名詞のあとにつきます。', style: JaText.style(size: 13.5, color: CN.textDim).copyWith(height: 1.5)),
                  );
                }
                if (i == ps.length + 1) return SourcesCard(sources: maps(pack['sources']), ja: true);
                return FaPointCard(p: ps[i - 1]).stagger((i - 1) % 12);
              },
            );
          },
        ),
      );
}

class FaGrammarScreen extends StatelessWidget {
  const FaGrammarScreen({super.key});
  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: kFaGrammarLevels.length,
        child: jaPage(
          title: 'ペルシア語の文法',
          bottom: TabBar(tabs: [
            for (final (i, l) in kFaGrammarLevels.indexed) Tab(key: Key('fagrammar-tab-$i'), child: Text(l, style: JaText.style(size: 14, weight: FontWeight.w700))),
          ]),
          body: PackBuilder(
            revision: LearnPacks.revision,
            load: () => LearnPacks.load('fa_course'),
            builder: (context, pack) => TabBarView(children: [
              for (var lv = 0; lv < kFaGrammarLevels.length; lv++)
                () {
                  final ps = [for (final p in maps(pack['grammar'])) if (p['level'] == lv) p];
                  return ListView.builder(
                    padding: cnPagePadding(context, top: 10),
                    itemCount: ps.length + (lv == 0 ? 1 : 0),
                    itemBuilder: (context, i) {
                      if (i == ps.length) return SourcesCard(sources: maps(pack['sources']), ja: true);
                      return FaPointCard(p: ps[i]).stagger(i % 12);
                    },
                  );
                }(),
            ]),
          ),
        ),
      );
}

/// Taarof situations: read the scene, pick what an Iranian would naturally say, see why.
class TaarofDrill extends StatefulWidget {
  const TaarofDrill({super.key, required this.items});
  final List<Map<String, dynamic>> items;
  @override
  State<TaarofDrill> createState() => _TaarofDrillState();
}

class _TaarofDrillState extends State<TaarofDrill> {
  final _right = <int>{};
  final _done = <int>{};
  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    return ListView.builder(
      padding: cnPagePadding(context, top: 10),
      itemCount: items.length + 1,
      itemBuilder: (context, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(children: [
              Expanded(child: RubyLabel('イランの人《ひと》なら、なんと答《こた》える？ いちばん自然《しぜん》な答えをえらびましょう。', style: JaText.style(size: 13.5, color: CN.textDim).copyWith(height: 1.5))),
              const SizedBox(width: 8),
              TagChip('${_right.length} / ${items.length}', icon: Icons.check_circle_rounded, color: CN.success),
            ]),
          );
        }
        final k = i - 1;
        final d = items[k];
        final raw = [for (final o in maps(d['options'])) '${o['fa']}\n${o['latin']}'];
        final (opts, ans) = shuffledOptions(raw, d['answer'] as int, 'taarof-${d['id']}');
        return McqCard(
          key: Key('taarofdrill-${d['id']}'),
          question: '',
          header: Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${k + 1}.', style: JaText.style(size: 15, weight: FontWeight.w800, color: CN.primaryText)),
              const SizedBox(width: 6),
              Expanded(child: RubyLabel(d['situation'] as String, style: JaText.style(size: 15, weight: FontWeight.w700).copyWith(height: 1.5))),
            ]),
          ),
          options: opts,
          answer: ans,
          rtlOptions: true,
          jaOptions: false,
          explain: plainRuby(d['explain'] as String? ?? ''),
          onAnswer: (ok) => setState(() {
            _done.add(k);
            if (ok) _right.add(k);
          }),
        ).stagger(k % 12);
      },
    );
  }
}
