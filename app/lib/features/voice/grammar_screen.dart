// «گرامر ژاپنی» — JLPT N5→N1 (checklist of 848 points). Each finished point: Persian explanation, structure,
// examples with exact romaji and audio, the three speech registers (polite / casual / rude, playable with any
// voice), a writing exercise and a quiz. Points not generated yet are listed as «به‌زودی» (never half-filled).
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/mode/app_side.dart';
import '../../audio/widgets/speak.dart';
import '../../audio/widgets/voice_picker.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import 'content.dart';
import '../readings/mecari/mecari_widgets.dart';
import '../study/dna_sheet.dart' show DnaButton;

const kRegistersFa = {'polite': 'مؤدبانه (丁寧・敬語)', 'casual': 'خودمانی (タメ口)', 'rude': 'بی‌ادبانه (乱暴)'};

class GrammarScreen extends StatelessWidget {
  const GrammarScreen({super.key});
  static const levels = ['N5', 'N4', 'N3', 'N2', 'N1'];

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Map<String, dynamic>>(
      future: ContentStore.load('grammar'),
      builder: (context, snap) {
        final pts = (snap.data?['points'] as List?)?.cast<Map>() ?? const [];
        // grouped once per build (848 points): the tab titles and the lazy lists below read these
        final byLevel = {for (final l in levels) l: <Map>[]};
        for (final p in pts) {
          byLevel[p['level']]?.add(p);
        }
        return DefaultTabController(
          length: levels.length,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('گرامر ژاپنی (JLPT)'),
              actions: const [VoiceMenuButton()],
              bottom: TabBar(indicatorColor: CN.primary, tabs: [
                for (final l in levels)
                  // level on top, ready/total under it: «N5  84/84» on one line did not fit five tabs on a phone (cut off)
                  Tab(
                    height: 54,
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text(l, style: const TextStyle(fontWeight: FontWeight.w800)),
                      Text('${byLevel[l]!.where((p) => p['ready'] == true).length}/${byLevel[l]!.length}',
                          textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 11)),
                    ]),
                  ),
              ]),
            ),
            body: pts.isEmpty
                ? const Center(child: CNLoader(size: 22))
                : TabBarView(children: [
                    for (final l in levels)
                      // lazy: only the rows on screen are built (N1 alone has hundreds of points)
                      ListView.builder(
                        padding: cnPagePadding(context, top: 8),
                        itemCount: byLevel[l]!.length,
                        itemBuilder: (context, i) => Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: i < 15
                              ? _PointTile(pt: byLevel[l]![i].cast<String, dynamic>()).stagger(i)
                              : _PointTile(pt: byLevel[l]![i].cast<String, dynamic>()),
                        ),
                      ),
                  ]),
          ),
        );
      },
    );
  }
}

class _PointTile extends StatelessWidget {
  const _PointTile({required this.pt});
  final Map<String, dynamic> pt;
  @override
  Widget build(BuildContext context) {
    final ready = pt['ready'] == true;
    return Opacity(
      opacity: ready ? 1 : 0.55,
      child: PressableCard(
        onTap: ready ? () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => GrammarPointScreen(pt: pt))) : null,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Directionality(textDirection: TextDirection.ltr, child: Text(pt['pattern'] as String, style: JaText.style(size: 17, weight: FontWeight.w700))),
              Text(ready ? pt['meaning_fa'] as String : pt['meaning_en'] as String? ?? '', style: TextStyle(fontSize: 12.5, color: CN.text.withValues(alpha: 0.7))),
            ]),
          ),
          if (!ready)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: CN.accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
              child: Text('به‌زودی', style: TextStyle(color: CN.accent, fontSize: 12, fontWeight: FontWeight.w700)),
            )
          else
            Icon(forwardChevron, color: CN.text.withValues(alpha: 0.5)),
        ]),
      ),
    );
  }
}

class GrammarPointScreen extends StatefulWidget {
  const GrammarPointScreen({super.key, required this.pt});
  final Map<String, dynamic> pt;
  @override
  State<GrammarPointScreen> createState() => _GrammarPointScreenState();
}

class _GrammarPointScreenState extends State<GrammarPointScreen> {
  String _reg = 'polite';
  final _answer = TextEditingController();
  bool? _answerOk;
  final Map<int, int> _picked = {};

  Map<String, dynamic> get pt => widget.pt;

  @override
  void dispose() {
    _answer.dispose();
    super.dispose();
  }

  static String _norm(String s) => s.replaceAll(RegExp(r'[\s、。！？!?.,「」『』・〜～]'), '');

  void _check() {
    final ex = (pt['exercise'] as Map).cast<String, dynamic>();
    final a = _norm(_answer.text);
    final ok = a.isNotEmpty &&
        (a == _norm(ex['answer_ja'] as String) ||
            a == _norm(ex['answer_kana'] as String? ?? '') ||
            ((ex['accept'] as List?) ?? const []).any((x) => _norm(x as String) == a));
    setState(() => _answerOk = ok);
  }

  @override
  Widget build(BuildContext context) {
    final ex = (pt['examples'] as List).cast<Map>();
    final regs = (pt['registers'] as Map).cast<String, dynamic>();
    final exr = (pt['exercise'] as Map).cast<String, dynamic>();
    final quiz = (pt['quiz'] as List).cast<Map>();
    final reg = (regs[_reg] as Map).cast<String, dynamic>();
    final kanjiInAnswer = (exr['answer_ja'] as String).characters.where((c) => RegExp(r'[\u4e00-\u9fff\u3041-\u3096\u30a1-\u30fa]').hasMatch(c)).toSet().toList();
    return Scaffold(
      appBar: AppBar(title: Text('${pt['level']} · ${pt['pattern']}'), actions: const [VoiceMenuButton()]),
      body: ListView(
        padding: cnPagePadding(context, top: 8),
        children: [
          Text(pt['meaning_fa'] as String, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: CN.accent)),
          const SizedBox(height: 6),
          FaText(pt['explanation_fa'] as String, size: 15),
          CollapsibleSection(
            title: 'ساختار',
            initiallyExpanded: true,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final s in (pt['structure'] as List).cast<String>())
                Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('• $s', style: const TextStyle(fontSize: 15, fontFamily: CN.faFont, fontFamilyFallback: [CN.jaFont]))),
            ]),
          ),
          CollapsibleSection(
            title: 'مثال‌ها',
            initiallyExpanded: true,
            child: Column(children: [
              const Align(alignment: AlignmentDirectional.centerStart, child: MecariToggles()),
              for (final e in ex)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: _line(e.cast<String, dynamic>(), clip: true),
                ),
            ]),
          ),
          CollapsibleSection(
            title: 'سه لحن: مؤدبانه · خودمانی · بی‌ادبانه',
            initiallyExpanded: true,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              SegmentedButton<String>(
                segments: [for (final k in kRegistersFa.entries) ButtonSegment(value: k.key, label: Text(k.value, style: const TextStyle(fontSize: 11.5)))],
                selected: {_reg},
                onSelectionChanged: (s) => setState(() => _reg = s.first),
              ),
              const SizedBox(height: 8),
              _line(reg, clip: false),
              Text('با هر صدای دلخواه پخش می‌شود (نگه‌داشتن دکمه‌ی بلندگو = انتخاب صدا). «آهسته» برای مبتدی‌ها.', style: TextStyle(fontSize: 11.5, color: CN.text.withValues(alpha: 0.55))),
            ]),
          ),
          CollapsibleSection(
            title: 'تمرین نوشتن',
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              FaText('این جمله را به ژاپنی بنویسید: «${exr['prompt_fa']}»', size: 15),
              Directionality(
                textDirection: TextDirection.ltr,
                child: TextField(controller: _answer, style: JaText.style(size: 18), decoration: const InputDecoration(hintText: '日本語で…')),
              ),
              const SizedBox(height: 6),
              Row(children: [
                FilledButton(onPressed: _check, child: const Text('بررسی')),
                const SizedBox(width: 10),
                if (_answerOk != null)
                  Text(_answerOk! ? 'درست است! 🎉' : 'نه هنوز؛ جواب نمونه را ببینید.', style: TextStyle(color: _answerOk! ? CN.audio : CN.primary, fontWeight: FontWeight.w700)),
              ]),
              if (_answerOk == false) ...[const SizedBox(height: 6), _line({'ja': exr['answer_ja'], 'tok': exr['tok']}, clip: false)],
              const SizedBox(height: 8),
              const Text('نوشتن با دست (ترتیب خطوط):', style: TextStyle(fontSize: 13)),
              Wrap(spacing: 6, runSpacing: 6, children: [
                for (final c in kanjiInAnswer)
                  ActionChip(
                    label: Text(c, style: JaText.style(size: 18)),
                    onPressed: () => context.push('/academy/practice?char=${Uri.encodeComponent(c)}'),
                  ),
              ]),
            ]),
          ),
          CollapsibleSection(
            title: 'آزمونک',
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (qi, q) in quiz.indexed) ...[
                Padding(
                  padding: const EdgeInsets.only(top: 10, bottom: 4),
                  child: Text('${qi + 1}. ${q['q']}', style: const TextStyle(fontSize: 15, fontFamily: CN.faFont, fontFamilyFallback: [CN.jaFont], fontWeight: FontWeight.w700)),
                ),
                for (final (oi, o) in (q['options'] as List).cast<String>().indexed)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        alignment: AlignmentDirectional.centerStart,
                        side: BorderSide(
                          color: _picked[qi] == null
                              ? CN.text.withValues(alpha: 0.2)
                              : oi == q['answer']
                                  ? CN.audio
                                  : (_picked[qi] == oi ? CN.primary : CN.text.withValues(alpha: 0.2)),
                          width: 1.4,
                        ),
                      ),
                      onPressed: _picked[qi] != null ? null : () => setState(() => _picked[qi] = oi),
                      child: Text(o, style: JaText.style(size: 15)),
                    ),
                  ),
                if (_picked[qi] != null) GoldNote(text: q['explain_fa'] as String),
              ],
            ]),
          ),
          for (final n in ((pt['notes_fa'] as List?) ?? const []).cast<String>()) GoldNote(text: n),
          const SizedBox(height: 10),
          Text('محتوای این درس با هوش مصنوعی (gemini-3.1-flash-lite) تولید شده؛ روماجی از موتور خود برنامه است.', style: TextStyle(fontSize: 11, color: CN.text.withValues(alpha: 0.45))),
        ],
      ),
    );
  }

  Widget _line(Map<String, dynamic> e, {required bool clip}) {
    final reviewed = (e['rv'] ?? 'ok') == 'ok';
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        KaraokeBlock(japanese: e['ja'] as String, persian: e['fa'] as String?, tokens: e['tok'] == null ? null : tokensFromJson(e['tok'] as List), clipId: clip ? e['id'] as String? : null, jaSize: 18, trailing: DnaButton(e['ja'] as String)),
        if (!reviewed) Text('خوانش بعضی واژه‌ها هنوز تأیید نشده است.', style: TextStyle(fontSize: 11, color: CN.accent.withValues(alpha: 0.8))),
      ]),
    );
  }
}
