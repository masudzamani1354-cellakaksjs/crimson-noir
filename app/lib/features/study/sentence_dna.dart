// 6. Sentence DNA («دی‌ان‌ای جمله» / 文のDNA): every token of one sentence (particles included) with what it does,
// the verb built up piece by piece (stem + each ending and what it adds), the hidden parts (who does it, irony /
// کنایه, emotion, what is meant), and an interactive tree: tap any branch and its words light up in the sentence.
// Both directions: a Japanese sentence for Persian speakers, a Persian sentence for Japanese speakers (ezafe, the
// می / ن prefixes, pronoun endings, colloquial forms with their written form). Japanese readings are computed on
// the device; Persian Finglish is consonant-checked. Every span was checked against the sentence on the server.
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../../audio/voice_service.dart';
import '../../audio/widgets/speak.dart';
import '../../core/widgets/cn_widgets.dart';
import 'ja_readings.dart';
import 'learn_core.dart';
import 'learn_widgets.dart';
import 'srs.dart';
import '../../core/mode/app_side.dart';

class SentenceDnaScreen extends StatefulWidget {
  const SentenceDnaScreen({super.key, this.initialText = '', this.contextText});
  final String initialText;
  final String? contextText;
  @override
  State<SentenceDnaScreen> createState() => _SentenceDnaScreenState();
}

class _SentenceDnaScreenState extends State<SentenceDnaScreen> {
  String? _text;
  @override
  void initState() {
    super.initState();
    if (widget.initialText.trim().isNotEmpty) _text = widget.initialText.trim();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(L.t('دی‌ان‌ای جمله', '文のDNA'))),
        body: ListView(
          padding: cnPagePadding(context, top: 8),
          children: [
            LearnInputCard(initial: widget.initialText, maxChars: 300, onSubmit: (s) => setState(() => _text = s)),
            const SizedBox(height: 12),
            if (_text == null)
              GoldNote(text: L.t('یک جمله بدهید: همه‌ی تکه‌هایش، ساخت فعل، معنای پنهان و درخت جمله را با زبان ساده می‌بینید.', '一文を入力：すべての部品、動詞の組み立て、隠れた意味、文の木をやさしく分解します。'))
            else
              SentenceDnaView(sentence: _text!, contextText: widget.contextText),
          ],
        ),
      );
}

class DnaNode {
  DnaNode(this.id, this.parent, this.label, this.span, this.range);
  final String id, parent, label, span;
  final (int, int)? range;
  final List<DnaNode> children = [];
}

/// Builds the tree from the server's flat node list; children keep sentence order. Null when there is no single root.
DnaNode? buildDnaTree(String sentence, List<Map<String, dynamic>> raw) {
  final nodes = <String, DnaNode>{};
  for (final n in raw) {
    final span = js(n['span']);
    final at = sentence.indexOf(span);
    nodes[js(n['id'])] = DnaNode(js(n['id']), js(n['parent']), js(n['label']), span, at < 0 ? null : (at, at + span.length));
  }
  DnaNode? root;
  for (final n in nodes.values) {
    final p = nodes[n.parent];
    if (n.parent.isEmpty || p == null) {
      if (root != null) return null;
      root = n;
    } else {
      p.children.add(n);
    }
  }
  for (final n in nodes.values) {
    n.children.sort((a, b) => (a.range?.$1 ?? 0).compareTo(b.range?.$1 ?? 0));
  }
  return root;
}

/// The part of [sentence] being heard while the app's voice reads it (its own play button, the mini-player, any other
/// play button with the same text): the token whose span holds the voice's character position, else the spoken
/// Persian word (Edge word boundaries). Null when this sentence is not playing; (-1, -1) while it loads / between words.
@visibleForTesting
(int, int)? dnaSpokenRange(String sentence, List<(int, int)> spans, Playback pb, SpeakRequest? last) {
  final want = sentence.trim();
  if (last == null || want.isEmpty || pb.key != last.key || !(pb.playing || pb.loading)) return null;
  final off = last.text.indexOf(want);
  if (off < 0 || last.text.trim() != want) return null;
  final base = sentence.indexOf(want);
  final c = pb.charPos - off;
  if (pb.charPos < 0 || c < 0 || c >= want.length) return (-1, -1);
  final at = base + c;
  for (final sp in spans) {
    if (at >= sp.$1 && at < sp.$2) return sp;
  }
  if (pb.charEnd > pb.charPos) return (at, (base + pb.charEnd - off).clamp(at, sentence.length));
  return (-1, -1);
}

class SentenceDnaView extends StatefulWidget {
  const SentenceDnaView({super.key, required this.sentence, this.contextText});
  final String sentence;
  final String? contextText;
  @override
  State<SentenceDnaView> createState() => _SentenceDnaViewState();
}

class _SentenceDnaViewState extends State<SentenceDnaView> {
  (int, int)? _hl;
  int? _tok;
  Future<List<JaWord>>? _ja;

  String get _lang => detectLang(widget.sentence) ?? 'ja';

  @override
  void initState() {
    super.initState();
    if (_lang == 'ja') _ja = jaWords(widget.sentence);
  }

  @override
  Widget build(BuildContext context) => LearnLoader(
        key: ValueKey('dna:${widget.sentence}'),
        feature: 'dna',
        text: widget.sentence,
        lang: _lang,
        context: widget.contextText,
        builder: (context, r) {
          final j = r.json;
          final l1 = js(j['learner']).isEmpty ? LearnPrefs.side.value.l1 : js(j['learner']);
          final toks = jl(j['tokens']);
          final verbs = jl(j['verbs']);
          final tree = buildDnaTree(widget.sentence, jl(j['tree']));
          final fa = j['persian'] is Map ? (j['persian'] as Map).cast<String, dynamic>() : null;
          var i = 0;
          final hidden = [
            (Icons.person_search_rounded, L.t('فاعل پنهان', '省略された主語'), js(j['implied_subject'])),
            (Icons.inventory_2_outlined, L.t('مفعول پنهان', '省略された目的語'), js(j['implied_object'])),
            (Icons.theater_comedy_outlined, L.t('طعنه / کنایه', '皮肉・ほのめかし'), js(j['irony'])),
            (Icons.mood_rounded, L.t('حس گوینده', '話し手の気持ち'), js(j['emotion'])),
            (Icons.visibility_off_outlined, L.t('معنای پنهان', '隠れた意味'), js(j['hidden_meaning'])),
            (Icons.record_voice_over_outlined, L.t('لحن', '文体'), js(j['register'])),
          ].where((h) => h.$3.trim().isNotEmpty).toList();
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _sentenceCard(js(j['translation']), [for (final t in toks) ?jspan(t['s'])]),
            const SizedBox(height: 12),
            LearnHeader(icon: Icons.view_week_rounded, title: L.t('تکه‌ها', '部品'), subtitle: L.t('روی هر تکه بزنید', 'タップで詳細')),
            _spoken(
              [for (final t in toks) ?jspan(t['s'])],
              (spoken) => Wrap(spacing: 8, runSpacing: 8, children: [for (final (k, t) in toks.indexed) enter(_tokenChip(k, t, speaking: spoken != null && spoken == jspan(t['s'])), k)]),
            ),
            AnimatedSize(
              duration: CN.medium,
              curve: Curves.easeOutCubic,
              child: _tok == null || _tok! >= toks.length ? const SizedBox(width: double.infinity) : _tokenDetail(toks[_tok!], l1),
            ),
            if (j['tokens_complete'] == false)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: WarnNote(text: L.t('تکه‌ها کل جمله را نمی‌پوشانند؛ بخشی که با جمله جور نبود کنار گذاشته شد.', '部品が文全体を覆っていません。一致しなかった部分は除外しました。')),
              ),
            if (verbs.isNotEmpty) ...[
              const SizedBox(height: 14),
              LearnHeader(icon: Icons.build_circle_outlined, title: L.t('ساخت فعل', '動詞の組み立て')),
              for (final v in verbs) enter(Padding(padding: const EdgeInsets.only(bottom: 10), child: _verbCard(v, l1)), i++),
            ],
            if (fa != null) ..._persian(fa, l1),
            if (hidden.isNotEmpty) ...[
              const SizedBox(height: 6),
              LearnHeader(icon: Icons.psychology_rounded, title: L.t('آنچه گفته نشده', '言葉の裏側')),
              for (final h in hidden)
                enter(
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: CN.card(radius: 16),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Icon(h.$1, size: 18, color: CN.accentText),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            Text(h.$2, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
                            Directionality(textDirection: dirOf(l1), child: Text(h.$3, style: langStyle(l1, size: 14))),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                  i++,
                ),
            ],
            if (tree != null) ...[
              const SizedBox(height: 6),
              LearnHeader(icon: Icons.account_tree_rounded, title: L.t('درخت جمله', '文の木'), subtitle: L.t('روی هر شاخه بزنید تا واژه‌هایش روشن شوند', '枝をタップすると該当部分が光ります')),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: CN.card(radius: 18),
                child: DnaTreeView(root: tree, selected: _hl, onPick: (r) => setState(() => _hl = _hl == r ? null : r)),
              ),
            ],
            if (((j['dropped_spans'] as num?)?.toInt() ?? 0) > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(L.t('${faDigits((j['dropped_spans'] as num).toInt())} مورد که با متن جمله جور نبود نشان داده نمی‌شود.', '文と一致しなかった ${(j['dropped_spans'] as num).toInt()} 件は非表示です。'),
                    style: TextStyle(fontSize: 11, color: CN.textFaint)),
              ),
          ]);
        },
      );

  /// Rebuilds [child] with the span being heard while this sentence plays (null when it is not playing).
  Widget _spoken(List<(int, int)> spans, Widget Function((int, int)? spoken) child) {
    final vs = VoiceService.maybe;
    if (vs == null) return child(null);
    return PlaybackSelector<(int, int)?>(
      select: (pb) {
        final r = dnaSpokenRange(widget.sentence, spans, pb, vs.lastRequest);
        return r == null || r.$1 < 0 ? null : r;
      },
      builder: (context, r) => child(r),
    );
  }

  Widget _sentenceCard(String translation, List<(int, int)> spans) {
    final s = widget.sentence;
    final base = langStyle(_lang, size: 22, weight: FontWeight.w700);
    final other = _lang == 'ja' ? 'fa' : 'ja';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: CN.card(radius: 20, glow: CN.accent),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Directionality(
              textDirection: dirOf(_lang),
              child: _spoken(spans, (spoken) {
                // while it plays, the part being heard is lit (karaoke); otherwise the part picked in the tree / chips
                final hl = spoken ?? _hl;
                final on = spoken != null
                    ? base.copyWith(color: CN.onAudio, backgroundColor: CN.audio)
                    : base.copyWith(color: CN.onAccent, backgroundColor: CN.accent);
                final span = hl == null || hl.$1 < 0 || hl.$2 > s.length || hl.$1 > hl.$2
                    ? TextSpan(text: s, style: base)
                    : TextSpan(children: [
                        TextSpan(text: s.substring(0, hl.$1), style: base.copyWith(color: spoken != null ? CN.text : CN.textDim)),
                        TextSpan(text: s.substring(hl.$1, hl.$2), style: on),
                        TextSpan(text: s.substring(hl.$2), style: base.copyWith(color: spoken != null ? CN.text : CN.textDim)),
                      ]);
                final t = Text.rich(span, key: ValueKey(spoken != null ? 'dna-spoken-$hl' : 'dna-hl-$hl'));
                return spoken != null ? t : AnimatedSwitcher(duration: CN.fast, child: t);
              }),
            ),
          ),
          LangSpeakButton(s, _lang),
          // the whole sentence as a flashcard (only in the language being learned)
          if (LearnPrefs.side.value.target == _lang && translation.isNotEmpty)
            FlashcardToggle(key: const Key('dna-sentence-card'), lang: _lang, front: s, meaning: translation, source: 'dna'),
        ]),
        if (translation.isNotEmpty) Directionality(textDirection: dirOf(other), child: Text(translation, style: langStyle(other, size: 14, color: CN.textDim))),
      ]),
    );
  }

  Widget _tokenChip(int k, Map<String, dynamic> t, {bool speaking = false}) {
    final on = _tok == k;
    final sp = jspan(t['s']);
    return GestureDetector(
      onTap: () => _pickToken(k, t),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hl = sp),
        child: AnimatedContainer(
          duration: CN.fast,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          key: speaking ? Key('dna-chip-speaking-$k') : null,
          decoration: BoxDecoration(
            color: on ? CN.accent : CN.surfaceHigh,
            borderRadius: BorderRadius.circular(14),
            // the chip of the word being heard gets the voice colour while the sentence plays
            border: Border.all(color: speaking ? CN.audio : (on ? CN.accent : CN.border), width: speaking ? 2.5 : 1),
            boxShadow: speaking ? [BoxShadow(color: CN.audio.withValues(alpha: 0.45), blurRadius: 12)] : null,
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(mainAxisSize: MainAxisSize.min, children: [
                // the word exactly as written in the user's sentence (kanji kept)
                Flexible(child: Text(js(t['surface']), style: langStyle(_lang, size: 18, weight: FontWeight.w700, color: on ? CN.onAccent : CN.text).copyWith(height: 1.3))),
                const SizedBox(width: 4),
                LangSpeakButton(js(t['surface']), _lang, size: 24),
              ]),
              if (_lang == 'ja' && sp != null)
                FutureBuilder<List<JaWord>>(
                  future: _ja,
                  builder: (c, s) {
                    final rd = s.data == null ? null : spanReading(widget.sentence, s.data!, sp.$1, sp.$2);
                    if (rd == null) return const SizedBox.shrink();
                    final kana = rd.ambiguous ? rd.candidates.join(' / ') : (rd.kana ?? '');
                    if (kana.isEmpty || kana == js(t['surface'])) return const SizedBox.shrink();
                    return Text(kana, style: TextStyle(fontSize: 11.5, color: on ? CN.onAccent : (rd.ambiguous ? CN.candidate : CN.accentText), fontFamily: CN.jaFont));
                  },
                )
              else if (t['finglish'] is String)
                Text(t['finglish'] as String, textDirection: TextDirection.ltr, style: TextStyle(fontSize: 11.5, color: on ? CN.onAccent : CN.accentText)),
              // its meaning (dictionary sense in this sentence, from the analysis; labelled AI on the screen)
              if (js(t['gloss']).isNotEmpty)
                Directionality(
                  textDirection: dirOf(LearnPrefs.side.value.l1),
                  child: Text(js(t['gloss']), textAlign: TextAlign.center, style: langStyle(LearnPrefs.side.value.l1, size: 12.5, weight: FontWeight.w700, color: on ? CN.onAccent : CN.text)),
                ),
              Text(js(t['role']).isEmpty ? js(t['pos']) : js(t['role']),
                  maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: TextStyle(fontSize: 10.5, color: on ? CN.onAccent : CN.textDim)),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _pickToken(int k, Map<String, dynamic> t) async {
    setState(() {
      _tok = _tok == k ? null : k;
      _hl = _tok == null ? null : jspan(t['s']);
    });
    if (_tok == null) return;
    // the word of the language being learned becomes a flashcard (auto-add; removable with its bookmark)
    if (LearnPrefs.side.value.target != _lang) return;
    String? reading;
    final sp = jspan(t['s']);
    if (_lang == 'ja' && sp != null) reading = spanReading(widget.sentence, await _ja!, sp.$1, sp.$2)?.kana;
    final lemma = js(t['lemma']);
    await srsAutoAdd(
      lang: _lang,
      front: lemma.isNotEmpty && _lang == 'ja' ? js(t['surface']) : js(t['surface']),
      reading: reading,
      latin: t['finglish'] as String?,
      meaning: js(t['gloss']),
      context: widget.sentence,
      source: 'dna',
    );
  }

  Widget _tokenDetail(Map<String, dynamic> t, String l1) {
    final sp = jspan(t['s']);
    return rise(Container(
      key: ValueKey(_tok),
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 8),
      decoration: BoxDecoration(color: CN.accent.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(14), border: Border.all(color: CN.accent.withValues(alpha: 0.35))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(js(t['surface']), style: langStyle(_lang, size: 22, weight: FontWeight.w800))),
          LangSpeakButton(js(t['surface']), _lang, size: 30),
          if (LearnPrefs.side.value.target == _lang) FlashcardToggle(lang: _lang, front: js(t['surface']), latin: t['finglish'] as String?, meaning: js(t['gloss']), context: widget.sentence, source: 'dna'),
        ]),
        if (_lang == 'ja' && sp != null)
          FutureBuilder<List<JaWord>>(
            future: _ja,
            builder: (c, s) {
              final w = s.data;
              final rd = w == null ? null : spanReading(widget.sentence, w, sp.$1, sp.$2);
              if (rd == null) return const SizedBox.shrink();
              return Column(children: [
                InfoRow(L.t('خوانش', '読み'), rd.ambiguous ? rd.candidates.join(' / ') : (rd.kana ?? '—'), lang: 'ja', color: rd.ambiguous ? CN.candidate : null),
                InfoRow(L.t('روماجی', 'ローマ字'), rd.romaji, mono: true),
              ]);
            },
          ),
        if (t['finglish'] is String) InfoRow(L.t('فینگلیش', 'フィングリッシュ'), t['finglish'] as String, mono: true),
        InfoRow(L.t('شکل پایه', '基本形'), js(t['lemma']), lang: _lang),
        InfoRow(L.t('نوع واژه', '品詞'), js(t['pos']), lang: l1),
        InfoRow(L.t('کارش در جمله', '文での役割'), js(t['role']), lang: l1),
        InfoRow(L.t('معنی', '意味'), js(t['gloss']), lang: l1),
        if (jss(t['features']).isNotEmpty)
          Wrap(spacing: 6, runSpacing: 6, children: [for (final f in jss(t['features'])) TagChip(f, color: CN.accentText)]),
      ]),
    ));
  }

  Widget _verbCard(Map<String, dynamic> v, String l1) {
    final chain = jl(v['chain']);
    final sp = jspan(v['s']);
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => setState(() => _hl = _hl == sp ? null : sp),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: CN.card(radius: 18, border: CN.secondary.withValues(alpha: 0.4)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Text(js(v['span']), style: langStyle(_lang, size: 19, weight: FontWeight.w800)),
            const SizedBox(width: 8),
            if (js(v['lemma']).isNotEmpty) TagChip('← ${js(v['lemma'])}', color: CN.textDim),
          ]),
          const SizedBox(height: 8),
          Directionality(
            textDirection: dirOf(_lang),
            child: Wrap(spacing: 4, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (js(v['stem']).isNotEmpty) _piece(js(v['stem']), L.t('ریشه', '語幹'), CN.primary, l1, 0),
              for (final (k, c) in chain.indexed) ...[
                Icon(Icons.add_rounded, size: 14, color: CN.textFaint),
                _piece(js(c['form']), js(c['function']), CN.secondary, l1, k + 1),
              ],
            ]),
          ),
          if (jss(v['auxiliaries']).isNotEmpty) ...[
            const SizedBox(height: 6),
            InfoRow(L.t('کمکی‌ها', '補助'), jss(v['auxiliaries']).join(tr('، ', '、')), lang: _lang),
          ],
          if (js(v['summary']).isNotEmpty) Directionality(textDirection: dirOf(l1), child: Text(js(v['summary']), style: langStyle(l1, size: 13.5, color: CN.textDim))),
        ]),
      ),
    );
  }

  Widget _piece(String form, String fn, Color c, String l1, int k) => pop(Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10), border: Border.all(color: c.withValues(alpha: 0.45))),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(form, style: langStyle(_lang, size: 16, weight: FontWeight.w800).copyWith(height: 1.3)),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 130),
            child: Text(fn, textAlign: TextAlign.center, textDirection: dirOf(l1), style: langStyle(l1, size: 10.5, color: CN.textDim).copyWith(height: 1.4)),
          ),
        ]),
      ));

  List<Widget> _persian(Map<String, dynamic> fa, String l1) {
    final groups = [
      (L.t('کسره‌ی اضافه', 'エザーフェ（「〜の」をつなぐ音）'), jl(fa['ezafe']), 'note'),
      (L.t('ضمیرهای چسبیده', '代名詞の語尾'), jl(fa['clitics']), 'note'),
      (L.t('محاوره ← نوشتاری', '口語 → 書き言葉'), jl(fa['colloquial']), 'standard'),
    ].where((g) => g.$2.isNotEmpty).toList();
    if (groups.isEmpty) return const [];
    return [
      const SizedBox(height: 6),
      LearnHeader(icon: Icons.spellcheck_rounded, title: L.t('ویژگی‌های فارسی', 'ペルシア語の特徴')),
      for (final g in groups)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: CN.card(radius: 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(g.$1, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13)),
              for (final e in g.$2)
                InkWell(
                  onTap: () {
                    final at = widget.sentence.indexOf(js(e['span']));
                    setState(() => _hl = at < 0 ? null : (at, at + js(e['span']).length));
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(js(e['span']), style: langStyle('fa', size: 16, weight: FontWeight.w700, color: CN.accentText)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Directionality(
                          textDirection: dirOf(g.$3 == 'standard' ? 'fa' : l1),
                          child: Text(js(e[g.$3]), style: langStyle(g.$3 == 'standard' ? 'fa' : l1, size: 14)),
                        ),
                      ),
                    ]),
                  ),
                ),
            ]),
          ),
        ),
    ];
  }
}

/// The constituency tree: indented branches with connector lines, each branch expandable; tapping a branch
/// highlights its words in the sentence.
class DnaTreeView extends StatelessWidget {
  const DnaTreeView({super.key, required this.root, required this.onPick, this.selected});
  final DnaNode root;
  final void Function((int, int)? range) onPick;
  final (int, int)? selected;

  @override
  Widget build(BuildContext context) => _Branch(node: root, depth: 0, onPick: onPick, selected: selected);
}

class _Branch extends StatefulWidget {
  const _Branch({required this.node, required this.depth, required this.onPick, this.selected});
  final DnaNode node;
  final int depth;
  final void Function((int, int)? range) onPick;
  final (int, int)? selected;
  @override
  State<_Branch> createState() => _BranchState();
}

class _BranchState extends State<_Branch> {
  late bool _open = widget.depth < 2;

  @override
  Widget build(BuildContext context) {
    final n = widget.node;
    final on = widget.selected != null && widget.selected == n.range;
    final lang = detectLang(n.span) ?? 'ja';
    final head = InkWell(
      key: Key('dna-node-${n.id}'),
      borderRadius: BorderRadius.circular(12),
      onTap: () {
        widget.onPick(n.range);
        if (n.children.isNotEmpty) setState(() => _open = !_open);
      },
      child: AnimatedContainer(
        duration: CN.fast,
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: on ? CN.accent : (widget.depth == 0 ? CN.primary.withValues(alpha: 0.12) : CN.surfaceHigh),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: on ? CN.accent : CN.border),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (n.children.isNotEmpty)
            AnimatedRotation(turns: _open ? 0.25 : 0, duration: CN.fast, child: Icon(Icons.chevron_right_rounded, size: 16, color: on ? CN.onAccent : CN.textDim)),
          Flexible(child: Text(n.label, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: on ? CN.onAccent : CN.text))),
          const SizedBox(width: 8),
          Flexible(child: Text(n.span, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: dirOf(lang), style: langStyle(lang, size: 14, color: on ? CN.onAccent : CN.accentText).copyWith(height: 1.3))),
        ]),
      ),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      head,
      AnimatedSize(
        duration: CN.medium,
        curve: Curves.easeOutCubic,
        alignment: AlignmentDirectional.topStart,
        child: !_open || n.children.isEmpty
            ? const SizedBox(width: double.infinity)
            : Container(
                margin: const EdgeInsetsDirectional.only(start: 12),
                padding: const EdgeInsetsDirectional.only(start: 10),
                decoration: BoxDecoration(border: BorderDirectional(start: BorderSide(color: CN.line, width: 2))),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final (k, c) in n.children.indexed) enter(_Branch(node: c, depth: widget.depth + 1, onPick: widget.onPick, selected: widget.selected), k),
                ]),
              ),
      ),
    ]);
  }
}
