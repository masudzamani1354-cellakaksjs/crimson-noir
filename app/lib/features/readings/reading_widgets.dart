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
    final small = base.copyWith(fontSize: size * 0.74, color: CN.gold, fontWeight: FontWeight.w600, letterSpacing: 0.3);
    final children = <Widget>[];
    for (var k = 0; k < order.length; k++) {
      final i = order[k];
      final isChosen = i == chosen;
      if (k > 0) children.add(Text(' · ', style: small.copyWith(color: CN.gold.withValues(alpha: 0.7))));
      Widget w = InkWell(
        key: ValueKey('reading-${token.surface}-${cands[i].reading}'),
        borderRadius: BorderRadius.circular(6),
        onTap: () => onTap(i),
        child: isChosen
            ? Container(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                decoration: BoxDecoration(
                  color: CN.gold.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(6),
                  border: Border(bottom: BorderSide(color: CN.gold.withValues(alpha: 0.9), width: 2)),
                ),
                child: Text(cands[i].romaji, style: base.copyWith(color: CN.pearl)),
              )
            : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1),
                child: Text(cands[i].romaji, style: chosen >= 0 ? small : small.copyWith(fontSize: size * 0.86)),
              ),
      );
      w = isChosen
          ? w.animate(key: ValueKey('chosen-${cands[i].reading}')).fadeIn(duration: 260.ms).scaleXY(begin: 0.85, curve: Curves.easeOutBack).shimmer(delay: 200.ms, duration: 900.ms, color: CN.gold.withValues(alpha: 0.6))
          : w.animate().fadeIn(duration: 320.ms, delay: (60 * k).ms).slideX(begin: 0.25, curve: Curves.easeOut);
      children.add(w);
    }
    return Semantics(
      label: 'چند خوانش: ${cands.map((c) => c.romaji).join('، ')}',
      child: Opacity(
        opacity: pending ? 0.7 : 1,
        child: Container(
          padding: chosen >= 0 ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 4),
          decoration: chosen >= 0
              ? null
              : BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: CN.gold.withValues(alpha: pending ? 0.6 : 0.35)),
                ),
          child: Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: children),
        ),
      ),
    );
  }
}

String confidenceFa(String c) => switch (c) {
  'high' => 'اطمینان زیاد',
  'medium' => 'اطمینان متوسط',
  _ => 'اطمینان کم',
};

/// Opens the meanings sheet for [token], starting on candidate [index].
Future<void> showReadingSheet(BuildContext context, RomajiToken token, int index, {ReadingChoice? choice}) {
  return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
    backgroundColor: CN.graphite,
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
      textDirection: TextDirection.rtl,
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
                  child: Container(width: 42, height: 4, decoration: BoxDecoration(color: CN.pearl.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(2))),
                ),
                const SizedBox(height: 12),
                JaText(widget.token.surface, size: 26, weight: FontWeight.w700, selectable: false)
                    .animate()
                    .fadeIn(duration: 250.ms)
                    .slideY(begin: 0.2),
                const SizedBox(height: 4),
                Text('این واژه ${_cands.length} خوانش دارد؛ هر خوانش معنی خودش را دارد.', style: TextStyle(fontSize: 12.5, color: CN.pearl.withValues(alpha: 0.7))),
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
                          selectedColor: CN.crimson.withValues(alpha: 0.25),
                          backgroundColor: CN.obsidian,
                          side: BorderSide(color: i == chosen ? CN.gold : CN.pearl.withValues(alpha: 0.2)),
                          label: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(_cands[i].romaji, style: TextStyle(fontWeight: FontWeight.w700, color: i == chosen ? CN.gold : CN.pearl)),
                              Text(toHiragana(_cands[i].reading), style: JaText.style(size: 11, color: CN.pearl.withValues(alpha: 0.7))),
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
                    title: 'انتخاب از روی متن (هوش مصنوعی) · ${confidenceFa(widget.choice!.confidence)}',
                    text: widget.choice!.reasonFa.isEmpty ? 'خوانش «${_cands[chosen].romaji}» با این جمله جور است.' : widget.choice!.reasonFa,
                  ).animate().fadeIn(duration: 300.ms),
                if (widget.choice == null)
                  Text(
                    'هنوز خوانشی از روی متن انتخاب نشده (آفلاین یا بی‌پاسخ)؛ همهٔ خوانش‌ها نشان داده می‌شوند.',
                    style: TextStyle(fontSize: 12, color: CN.gold.withValues(alpha: 0.85)),
                  ),
                if (same) ...[
                  const SizedBox(height: 10),
                  Container(
                    key: const ValueKey('same-meaning'),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: CN.gold.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(12)),
                    child: const Row(
                      children: [
                        Icon(Icons.done_all_rounded, color: CN.gold, size: 18),
                        SizedBox(width: 8),
                        Text('همه یک معنی دارند', style: TextStyle(color: CN.gold, fontWeight: FontWeight.w700)),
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
                Text('منبع معنی‌ها: JMdict (EDRDG). معنی‌های فارسی ترجمهٔ هوش مصنوعی‌اند.', style: TextStyle(fontSize: 11, color: CN.pearl.withValues(alpha: 0.5))),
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
            Text('معنی‌های ', style: TextStyle(color: CN.pearl.withValues(alpha: 0.8))),
            Directionality(textDirection: TextDirection.ltr, child: Text(c.romaji, style: const TextStyle(fontWeight: FontWeight.w700, color: CN.gold))),
            const SizedBox(width: 6),
            Text('(${c.lemma})', style: JaText.style(size: 13, color: CN.pearl.withValues(alpha: 0.7))),
          ],
        ),
        const SizedBox(height: 8),
        if (gloss != null)
          Container(
            key: ValueKey('gloss-fa-${c.reading}'),
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: CN.crimson.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const TagChip('فارسی · هوش مصنوعی', color: CN.crimson, icon: Icons.auto_awesome_rounded),
                const SizedBox(height: 6),
                Text(gloss, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        if (senses == null)
          const Padding(padding: EdgeInsets.all(12), child: Center(child: CircularProgressIndicator(strokeWidth: 2)))
        else if (list == null || list.isEmpty)
          Text(
            gloss == null ? 'معنی این خوانش در فرهنگ آفلاین پیدا نشد (فرهنگ هنوز آماده نیست یا این خوانش در آن نیست).' : 'معنی‌های انگلیسی این خوانش در فرهنگ آفلاین پیدا نشد.',
            style: TextStyle(fontSize: 12.5, color: CN.pearl.withValues(alpha: 0.7)),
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
            decoration: BoxDecoration(shape: BoxShape.circle, color: CN.gold.withValues(alpha: 0.15)),
            child: Text(faDigits(k + 1), style: const TextStyle(fontSize: 11, color: CN.gold)),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (fa != null && fa.isNotEmpty) ...[
                  Text(fa.join('، '), style: const TextStyle(fontSize: 14.5, height: 1.6)),
                  Text('ترجمهٔ هوش مصنوعی', style: TextStyle(fontSize: 10.5, color: CN.crimson.withValues(alpha: 0.85))),
                ] else
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(s.glosses.join('; '), textAlign: TextAlign.left, style: const TextStyle(fontSize: 14, height: 1.5)),
                  ),
                if (s.pos.isNotEmpty || s.misc.isNotEmpty)
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text([...s.pos, ...s.misc].join(' · '), textAlign: TextAlign.left, style: TextStyle(fontSize: 10.5, color: CN.pearl.withValues(alpha: 0.5))),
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
                  color: CN.crimson,
                  decoration: TextDecoration.underline,
                  decorationStyle: TextDecorationStyle.dotted,
                  decorationColor: CN.crimson,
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
                  ? 'واژه‌های طلایی چند خوانش دارند؛ خوانش پررنگ را هوش مصنوعی از روی متن انتخاب کرده. روی هر خوانش بزنید تا معنی‌اش را ببینید.'
                  : 'واژه‌های طلایی چند خوانش دارند و هیچ‌کدام حدس زده نشده؛ روی هر خوانش بزنید تا معنی‌اش را ببینید.',
              style: TextStyle(fontSize: 11, color: CN.gold.withValues(alpha: 0.85)),
            ),
          ),
        if (widget.showLegend && widget.result.hasUncertain)
          Text('بخش‌های قرمز خوانش قطعی ندارند؛ حدس زده نشده‌اند.', style: TextStyle(fontSize: 11, color: CN.crimson.withValues(alpha: 0.85))),
      ],
    );
  }
}
