// UI for words with several readings: every candidate is shown. The reading chosen from the
// sentence comes first, highlighted; the others follow in smaller gold text separated by " · ".
// Offline (or before an answer) all candidates are shown unresolved. Tapping any reading opens a
// sheet with THAT reading's own meanings (JMdict senses filtered by re_restr / stagk / stagr).
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../app/theme.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import '../../romaji/romaji_engine.dart';
import '../dictionary/user_store.dart';
import 'reading_resolver.dart';
import 'reading_senses.dart';
import '../../core/mode/app_side.dart';
import '../../core/widgets/ruby_label.dart';

/// The candidates of one ambiguous word, inline in the romaji line.
class ReadingChoices extends StatelessWidget {
  const ReadingChoices({super.key, required this.token, required this.size, this.choice, this.pending = false, required this.onTap});
  final RomajiToken token;
  final double size;
  final ReadingChoice? choice;
  final bool pending;
  final void Function(int index) onTap;

  @override
  Widget build(BuildContext context) {
    final cands = token.candidates;
    final chosen = choice == null ? -1 : cands.indexWhere((c) => c.reading == choice!.reading);
    final order = [if (chosen >= 0) chosen, for (var i = 0; i < cands.length; i++) if (i != chosen) i];
    final base = RomajiText.style(size);
    final small = base.copyWith(fontSize: size * 0.74, color: CN.accent, fontWeight: FontWeight.w600, letterSpacing: 0.3);
    final children = <Widget>[];
    for (var k = 0; k < order.length; k++) {
      final i = order[k];
      final isChosen = i == chosen;
      if (k > 0) children.add(Text(' · ', style: small.copyWith(color: CN.accent.withValues(alpha: 0.7))));
      Widget w = InkWell(
        key: ValueKey('reading-${token.surface}-${cands[i].reading}'),
        borderRadius: BorderRadius.circular(6),
        onTap: () => onTap(i),
        child: isChosen
            ? Container(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: CN.accent.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(6),
                  border: Border(bottom: BorderSide(color: CN.accent.withValues(alpha: 0.9), width: 2)),
                ),
                child: Text(cands[i].romaji, style: base.copyWith(color: CN.text)),
              )
            : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1),
                child: Text(cands[i].romaji, style: chosen >= 0 ? small : small.copyWith(fontSize: size * 0.86)),
              ),
      );
      w = isChosen
          ? w.animate(key: ValueKey('chosen-${cands[i].reading}')).fadeIn(duration: 260.ms).scaleXY(begin: 0.85, curve: Curves.easeOutBack).shimmer(delay: 200.ms, duration: 900.ms, color: CN.accent.withValues(alpha: 0.6))
          : w.animate().fadeIn(duration: 320.ms, delay: (60 * k).ms).slideX(begin: 0.25, curve: Curves.easeOut);
      children.add(w);
    }
    return Semantics(
      label: tr('چند خوانش: ${cands.map((c) => c.romaji).join('، ')}', '読みが複数：${cands.map((c) => c.romaji).join('、')}'),
      child: Opacity(
        opacity: pending ? 0.7 : 1,
        child: Container(
          padding: chosen >= 0 ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 4),
          decoration: chosen >= 0
              ? null
              : BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: CN.accent.withValues(alpha: pending ? 0.6 : 0.35)),
                ),
          child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: children),
        ),
      ),
    );
  }
}

String confidenceFa(String c) => switch (c) {
  'high' => tr('اطمینان زیاد', '確かさ：高'),
  'medium' => tr('اطمینان متوسط', '確かさ：中'),
  _ => tr('اطمینان کم', '確かさ：低'),
};

/// Opens the meanings sheet for [token], starting on candidate [index].
Future<void> showReadingSheet(BuildContext context, RomajiToken token, int index, {ReadingChoice? choice}) {
  return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
    backgroundColor: CN.surface,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => ReadingSheet(token: token, initial: index, choice: choice),
  );
}

class ReadingSheet extends StatefulWidget {
  const ReadingSheet({super.key, required this.token, required this.initial, this.choice});
  final RomajiToken token;
  final int initial;
  final ReadingChoice? choice;
  @override
  State<ReadingSheet> createState() => _ReadingSheetState();
}

class _ReadingSheetState extends State<ReadingSheet> {
  late int _sel = widget.initial;
  List<List<ReadingSense>>? _senses;

  List<ReadingCand> get _cands => widget.token.candidates;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    UserStore? user;
    try {
      user = await UserStore.open().timeout(const Duration(seconds: 2));
    } catch (_) {}
    final s = <List<ReadingSense>>[];
    for (final c in _cands) {
      try {
        s.add(sensesForReading(c.lemma, c.dictReading, user: user));
      } catch (_) {
        s.add(const []);
      }
    }
    if (mounted) setState(() => _senses = s);
  }

  @override
  Widget build(BuildContext context) {
    final chosen = widget.choice == null ? -1 : _cands.indexWhere((c) => c.reading == widget.choice!.reading);
    final senses = _senses;
    final same = senses != null && sameMeaning(senses);
    return Directionality(
      textDirection: AppSide.of(context).textDirection,
      child: SafeArea(
        bottom: false, // the bottom inset is in the scroll padding below
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(18, 12, 18, sheetBottomInset(context, extra: 18)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(width: 42, height: 4, decoration: BoxDecoration(color: CN.text.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(2))),
                ),
                const SizedBox(height: 12),
                JaText(widget.token.surface, size: 26, weight: FontWeight.w700, selectable: false)
                    .animate()
                    .fadeIn(duration: 250.ms)
                    .slideY(begin: 0.2),
                const SizedBox(height: 4),
                RubyLabel(tr('این واژه ${_cands.length} خوانش دارد؛ هر خوانش معنی خودش را دارد.', 'この言葉には読みが ${_cands.length} 通りあり、それぞれ意味が違《ちが》います。'), style: TextStyle(fontSize: 12.5, color: CN.text.withValues(alpha: 0.7))),
                const SizedBox(height: 12),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (var i = 0; i < _cands.length; i++)
                        ChoiceChip(
                          key: ValueKey('sheet-chip-${_cands[i].reading}'),
                          selected: i == _sel,
                          onSelected: (_) => setState(() => _sel = i),
                          selectedColor: CN.primary.withValues(alpha: 0.25),
                          backgroundColor: CN.bg,
                          side: BorderSide(color: i == chosen ? CN.accent : CN.text.withValues(alpha: 0.2)),
                          label: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_cands[i].romaji, style: TextStyle(fontWeight: FontWeight.w700, color: i == chosen ? CN.accent : CN.text)),
                              Text(toHiragana(_cands[i].reading), style: JaText.style(size: 11, color: CN.text.withValues(alpha: 0.7))),
                            ],
                          ),
                        ).animate().fadeIn(delay: (70 * i).ms, duration: 260.ms).scaleXY(begin: 0.9),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (widget.choice != null && chosen >= 0)
                  GoldNote(
                    icon: Icons.auto_awesome_rounded,
                    title: tr('انتخاب از روی متن (هوش مصنوعی) · ${confidenceFa(widget.choice!.confidence)}', '文から選んだ読み（AI）・${confidenceFa(widget.choice!.confidence)}'),
                    text: widget.choice!.reasonFa.isEmpty ? tr('خوانش «${_cands[chosen].romaji}» با این جمله جور است.', 'この文には読み「${_cands[chosen].romaji}」が合います。') : widget.choice!.reasonFa,
                  ).animate().fadeIn(duration: 300.ms),
                if (widget.choice == null)
                  Text(
                    tr('هنوز خوانشی از روی متن انتخاب نشده (آفلاین یا بی‌پاسخ)؛ همهٔ خوانش‌ها نشان داده می‌شوند.', '文からまだ読みを選べていません（オフラインか返事なし）。読みを全部出しています。'),
                    style: TextStyle(fontSize: 12, color: CN.accent.withValues(alpha: 0.85)),
                  ),
                if (same) ...[
                  const SizedBox(height: 10),
                  Container(
                    key: const ValueKey('same-meaning'),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: CN.accent.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
                    child: Row(
                      children: [
                        Icon(Icons.done_all_rounded, color: CN.accent, size: 18),
                        SizedBox(width: 8),
                        Text(tr('همه یک معنی دارند', 'どれも同じ意味'), style: TextStyle(color: CN.accent, fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ).animate().fadeIn().scaleXY(begin: 0.95),
                ],
                const SizedBox(height: 12),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 280),
                  transitionBuilder: (c, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(position: Tween(begin: const Offset(0.06, 0), end: Offset.zero).animate(a), child: c),
                  ),
                  child: KeyedSubtree(key: ValueKey(_sel), child: _meanings(_sel, senses)),
                ),
                const SizedBox(height: 14),
                Text(tr('منبع معنی‌ها: JMdict (EDRDG). معنی‌های فارسی ترجمهٔ هوش مصنوعی‌اند.', '意味の出典：JMdict（EDRDG）。ペルシア語の意味はAIの訳です。'), style: TextStyle(fontSize: 11, color: CN.text.withValues(alpha: 0.5))),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _meanings(int i, List<List<ReadingSense>>? senses) {
    final c = _cands[i];
    final gloss = ReadingResolver.instanceOrNull?.glossFa(c.lemma, c.dictReading);
    final list = senses?[i];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(tr('معنی‌های ', '意味：'), style: TextStyle(color: CN.text.withValues(alpha: 0.8))),
            Directionality(textDirection: TextDirection.ltr, child: Text(c.romaji, style: TextStyle(fontWeight: FontWeight.w700, color: CN.accent))),
            const SizedBox(width: 6),
            Text('(${c.lemma})', style: JaText.style(size: 13, color: CN.text.withValues(alpha: 0.7))),
          ],
        ),
        const SizedBox(height: 8),
        if (gloss != null)
          Container(
            key: ValueKey('gloss-fa-${c.reading}'),
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: CN.primary.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TagChip(tr('فارسی · هوش مصنوعی', 'ペルシア語・AI'), color: CN.primary, icon: Icons.auto_awesome_rounded),
                const SizedBox(height: 6),
                Text(gloss, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        if (senses == null)
          const Padding(padding: EdgeInsets.all(12), child: Center(child: CNLoader()))
        else if (list == null || list.isEmpty)
          Text(
            gloss == null ? tr('معنی این خوانش در فرهنگ آفلاین پیدا نشد (فرهنگ هنوز آماده نیست یا این خوانش در آن نیست).', 'この読みの意味はオフライン辞書にありませんでした（辞書の準備がまだか、この読みが入っていません）。') : tr('معنی‌های انگلیسی این خوانش در فرهنگ آفلاین پیدا نشد.', 'この読みの英語の意味はオフライン辞書にありませんでした。'),
            style: TextStyle(fontSize: 12.5, color: CN.text.withValues(alpha: 0.7)),
          )
        else
          for (var k = 0; k < list.length; k++) _senseRow(k, list[k]).animate().fadeIn(delay: (40 * k).ms, duration: 240.ms).slideY(begin: 0.15),
      ],
    );
  }

  Widget _senseRow(int k, ReadingSense s) {
    final fa = s.fa;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: CN.accent.withValues(alpha: 0.15)),
            child: Text(faDigits(k + 1), style: TextStyle(fontSize: 11, color: CN.accent)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (fa != null && fa.isNotEmpty) ...[
                  Text(fa.join(tr('، ', '、')), style: const TextStyle(fontSize: 14.5, height: 1.6)),
                  Text(tr('ترجمهٔ هوش مصنوعی', 'AIの訳'), style: TextStyle(fontSize: 10.5, color: CN.primaryText.withValues(alpha: 0.85))),
                ] else
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(s.glosses.join('; '), textAlign: TextAlign.left, style: const TextStyle(fontSize: 14, height: 1.5)),
                  ),
                if (s.pos.isNotEmpty || s.misc.isNotEmpty)
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text([...s.pos, ...s.misc].join(' · '), textAlign: TextAlign.left, style: TextStyle(fontSize: 10.5, color: CN.text.withValues(alpha: 0.5))),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A romaji line that contains words with several readings. Asks [ReadingResolver] for the
/// context choice (cached → instant; online → batched request; offline → all shown unresolved).
class AmbiguousRomajiLine extends StatefulWidget {
  const AmbiguousRomajiLine({super.key, required this.japanese, required this.result, required this.size, this.showLegend = true, this.autoResolve = true});
  final String japanese;
  final RomajiResult result;
  final double size;
  final bool showLegend;
  final bool autoResolve;
  @override
  State<AmbiguousRomajiLine> createState() => _AmbiguousRomajiLineState();
}

class _AmbiguousRomajiLineState extends State<AmbiguousRomajiLine> {
  late Map<int, ReadingQuery> _queries;
  ReadingResolver? _res;

  @override
  void initState() {
    super.initState();
    _setup();
  }

  @override
  void didUpdateWidget(AmbiguousRomajiLine old) {
    super.didUpdateWidget(old);
    if (old.result != widget.result || old.japanese != widget.japanese) _setup();
  }

  void _setup() {
    _queries = queriesForParagraph(widget.japanese, widget.result);
    final r = ReadingResolver.instanceOrNull;
    if (r != _res) {
      _res?.revision.removeListener(_changed);
      r?.revision.addListener(_changed);
      _res = r;
    }
    if (widget.autoResolve) r?.request(_queries.values);
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _res?.revision.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final res = _res;
    final base = RomajiText.style(widget.size);
    final spans = <InlineSpan>[];
    var prev = '';
    var anyChosen = false;
    for (var i = 0; i < widget.result.tokens.length; i++) {
      final t = widget.result.tokens[i];
      if (t.surface.trim().isEmpty) {
        if (t.surface.contains('\n')) {
          spans.add(TextSpan(text: '\n', style: base));
          prev = '\n';
        }
        continue;
      }
      final q = _queries[i];
      if (t.ambiguous && q != null) {
        final choice = res?.cached(q);
        anyChosen |= choice != null;
        if (prev.isNotEmpty && !prev.endsWith('\n') && !'([「『«<'.contains(prev[prev.length - 1])) spans.add(TextSpan(text: ' ', style: base));
        spans.add(
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: ReadingChoices(
              token: t,
              size: widget.size,
              choice: choice,
              pending: res?.isPending(q) ?? false,
              onTap: (k) => showReadingSheet(context, t, k, choice: choice),
            ),
          ),
        );
        prev = 'x';
        continue;
      }
      final piece = t.uncertain ? '${t.surface}?' : t.romaji;
      if (piece.isEmpty) continue;
      if (prev.isNotEmpty && needsRomajiSpace(prev, piece)) spans.add(TextSpan(text: ' ', style: base));
      spans.add(
        TextSpan(
          text: piece,
          style: t.uncertain
              ? base.copyWith(
                  fontFamily: CN.jaFont,
                  color: CN.primary,
                  decoration: TextDecoration.underline,
                  decorationStyle: TextDecorationStyle.dotted,
                  decorationColor: CN.primary,
                )
              : base,
        ),
      );
      prev = piece;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Directionality(
          textDirection: TextDirection.ltr,
          child: SelectionArea(child: Text.rich(TextSpan(children: spans), textAlign: TextAlign.left)),
        ),
        if (widget.showLegend)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              anyChosen
                  ? tr('واژه‌های طلایی چند خوانش دارند؛ خوانش پررنگ را هوش مصنوعی از روی متن انتخاب کرده. روی هر خوانش بزنید تا معنی‌اش را ببینید.', '金色の言葉は読みが複数あります。太字の読みはAIが文から選んだものです。読みをタップすると意味が出ます。')
                  : tr('واژه‌های طلایی چند خوانش دارند و هیچ‌کدام حدس زده نشده؛ روی هر خوانش بزنید تا معنی‌اش را ببینید.', '金色の言葉は読みが複数あり、どれも推測していません。読みをタップすると意味が出ます。'),
              style: TextStyle(fontSize: 11, color: CN.accent.withValues(alpha: 0.85)),
            ),
          ),
        if (widget.showLegend && widget.result.hasUncertain)
          Text(tr('بخش‌های قرمز خوانش قطعی ندارند؛ حدس زده نشده‌اند.', '赤い部分は読みが決まっていません。推測はしていません。'), style: TextStyle(fontSize: 11, color: CN.primaryText.withValues(alpha: 0.85))),
      ],
    );
  }
}
