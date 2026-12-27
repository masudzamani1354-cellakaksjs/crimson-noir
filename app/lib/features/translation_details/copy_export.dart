// «کپی کل» and «کپی بخش»: copy a translation (whole, or a chosen range of sentences) with the parts
// the user ticks — Japanese, Persian, romaji, grammar notes / analysis, variants — formatted for
// pasting into chat apps: Persian section labels, Unicode direction marks (RLM before Persian
// lines, LRM before Japanese / romaji lines) so Telegram & co. lay each line out the right way.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../app/theme.dart';
import '../../core/models/models.dart';
import '../../core/services.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';
import 'result_view.dart' show alignedPairs;
import '../../core/mode/app_side.dart';

const rlm = '\u200F';
const lrm = '\u200E';

/// What to include in a copy.
class CopyParts {
  const CopyParts({this.japanese = true, this.persian = true, this.romaji = true, this.grammar = false, this.variants = false});
  final bool japanese, persian, romaji, grammar, variants;

  bool get isEmpty => !japanese && !persian && !romaji && !grammar && !variants;

  CopyParts copyWith({bool? japanese, bool? persian, bool? romaji, bool? grammar, bool? variants}) => CopyParts(
    japanese: japanese ?? this.japanese,
    persian: persian ?? this.persian,
    romaji: romaji ?? this.romaji,
    grammar: grammar ?? this.grammar,
    variants: variants ?? this.variants,
  );

  String encode() => [japanese, persian, romaji, grammar, variants].map((b) => b ? '1' : '0').join();
  static CopyParts decode(String? s, CopyParts fallback) {
    if (s == null || s.length != 5 || !RegExp(r'^[01]{5}$').hasMatch(s)) return fallback;
    bool b(int i) => s[i] == '1';
    return CopyParts(japanese: b(0), persian: b(1), romaji: b(2), grammar: b(3), variants: b(4));
  }

  /// «متن + روماجی» style summary for the snackbar.
  String labelFa() => [
    if (japanese) tr('ژاپنی', '日本語'),
    if (persian) tr('فارسی', 'ペルシア語'),
    if (romaji) tr('روماجی', 'ローマ字'),
    if (grammar) tr('دستور', '文法'),
    if (variants) tr('گونه‌ها', '言いかえ'),
  ].join(' + ');

  static const prefsAll = 'copy_parts_all';
  static const prefsSection = 'copy_parts_section';
  static const defaultAll = CopyParts();
  static const defaultSection = CopyParts(persian: true, japanese: true, romaji: true);

  static Future<CopyParts> load(String key, CopyParts fallback) async {
    try {
      final p = await SharedPreferences.getInstance();
      return decode(p.getString(key), fallback);
    } catch (_) {
      return fallback;
    }
  }

  static Future<void> save(String key, CopyParts parts) async {
    try {
      final p = await SharedPreferences.getInstance();
      await p.setString(key, parts.encode());
    } catch (_) {}
  }
}

/// One selectable sentence of the result.
class CopySegment {
  CopySegment({required this.index, required this.pair, required this.japanese, required this.persian, required this.paragraph, this.persianIsPairLevel = false});
  final int index;
  final int pair;
  final String japanese;
  /// This sentence's Persian; when the pair's Persian could not be split one-to-one, the whole
  /// pair's Persian (only on the pair's first segment) with [persianIsPairLevel] set.
  final String persian;
  /// The paragraph the sentence came from (the analysis context).
  final String paragraph;
  final bool persianIsPairLevel;
}

/// Persian sentence split: after . ! ? ؟ … (and line breaks).
List<String> splitPersianSentences(String text) {
  final out = <String>[];
  for (final line in text.split('\n')) {
    final parts = line.split(RegExp(r'(?<=[.!?؟…])\s+'));
    out.addAll(parts.map((s) => s.trim()).where((s) => s.isNotEmpty));
  }
  return out;
}

List<CopySegment> copySegments(TranslationResult r) {
  final out = <CopySegment>[];
  for (final (pi, p) in alignedPairs(r).indexed) {
    final ja = splitJapaneseSentences(p.japanese);
    final fa = splitPersianSentences(p.persian);
    if (ja.isEmpty) {
      if (p.persian.trim().isNotEmpty) {
        out.add(CopySegment(index: out.length, pair: pi, japanese: '', persian: p.persian.trim(), paragraph: p.japanese));
      }
      continue;
    }
    final oneToOne = ja.length == fa.length;
    for (final (k, s) in ja.indexed) {
      out.add(
        CopySegment(
          index: out.length,
          pair: pi,
          japanese: s,
          persian: oneToOne ? fa[k] : (k == 0 ? p.persian.trim() : ''),
          paragraph: p.japanese,
          persianIsPairLevel: !oneToOne && k == 0 && ja.length > 1,
        ),
      );
    }
  }
  return out;
}

typedef RomajiFn = Future<String> Function(String japanese);
typedef AnalysisFn = Future<AnalysisResult?> Function(String sentence, String? context);

Future<String> _defaultRomaji(String ja) async => (await RomajiMemo.of(ja)).romaji;
Future<AnalysisResult?> _defaultAnalysis(String s, String? ctx) async {
  if (!AppServices.isReady) return null;
  try {
    return await AppServices.I.db.cachedAnalysis(s, context: ctx == s ? null : ctx) ??
        (ctx != null && ctx != s ? await AppServices.I.db.cachedAnalysis(s) : null);
  } catch (_) {
    return null;
  }
}

String _faLine(String s) => s.split('\n').map((l) => '$rlm$l').join('\n');
String _jaLine(String s) => s.split('\n').map((l) => '$lrm$l').join('\n');
String _head(String title) => '$rlm■ $title';

String _wordLine(WordAnalysis w) {
  final reading = [if (w.readingKana != null && w.readingKana!.isNotEmpty) w.readingKana!, if (w.romaji != null && w.romaji!.isNotEmpty) w.romaji!].join(' · ');
  final fa = [if (w.meaningFa != null && w.meaningFa!.isNotEmpty) w.meaningFa!, if (w.grammarRoleFa != null && w.grammarRoleFa!.isNotEmpty) w.grammarRoleFa!].join(' — ');
  // "• 猫 (ねこ · neko): گربه — اسم" : the Japanese part is isolated with LRI…PDI so it keeps its order
  return '$rlm• \u2066${w.surface}${reading.isEmpty ? '' : ' ($reading)'}\u2069${fa.isEmpty ? '' : ': $fa'}';
}

Future<List<String>> _grammarLines(TranslationResult r, List<CopySegment> segs, AnalysisFn analysis, {required bool whole}) async {
  final lines = <String>[];
  final pairs = alignedPairs(r);
  final pairIdx = segs.map((s) => s.pair).toSet();
  for (final pi in pairIdx) {
    if (pi < pairs.length) {
      for (final n in pairs[pi].notes) {
        if (n.trim().isNotEmpty) lines.add('$rlm• ${n.trim()}');
      }
    }
  }
  if (whole) {
    for (final u in r.uncertainty) {
      if (u.span.trim().isEmpty) continue;
      final means = u.possibleMeaningsFa.join(' / ');
      lines.add('$rlm• \u2066${u.span}\u2069${means.isEmpty ? '' : ': $means'}${u.reasonFa != null && u.reasonFa!.isNotEmpty ? ' (${u.reasonFa})' : ''}');
    }
  }
  for (final s in segs) {
    if (s.japanese.isEmpty) continue;
    final a = await analysis(s.japanese, s.paragraph);
    if (a == null || a.words.isEmpty) continue;
    lines.add(_jaLine(s.japanese));
    lines.addAll(a.words.map(_wordLine));
  }
  return lines;
}

Future<List<String>> _variantLines(TranslationResult r, List<CopySegment> segs, AnalysisFn analysis, {required bool whole}) async {
  final lines = <String>[];
  final lit = r.translationLiteral?.trim();
  if (whole && lit != null && lit.isNotEmpty) {
    lines.add(tr('$rlm• ترجمهٔ تحت‌اللفظی:', '$rlm• 直訳：'));
    lines.add(_faLine(lit));
  }
  for (final s in segs) {
    if (s.japanese.isEmpty) continue;
    final a = await analysis(s.japanese, s.paragraph);
    if (a == null) continue;
    for (final alt in a.alternatives) {
      lines.add('$rlm• ${alt.style}:');
      lines.add(_jaLine(alt.japanese));
      if (alt.romaji != null && alt.romaji!.isNotEmpty) lines.add(_jaLine(alt.romaji!));
      if (alt.persian != null && alt.persian!.isNotEmpty) lines.add(_faLine(alt.persian!));
    }
  }
  return lines;
}

/// The whole translation, section by section.
Future<String> buildCopyAll(TranslationResult r, CopyParts parts, {RomajiFn? romaji, AnalysisFn? analysis}) async {
  romaji ??= _defaultRomaji;
  analysis ??= _defaultAnalysis;
  final segs = copySegments(r);
  final blocks = <String>[];
  final ja = r.japanese.trim();
  final fa = r.persian.trim();
  // the source language first
  final order = r.isFaToJa ? ['fa', 'ja', 'romaji'] : ['ja', 'romaji', 'fa'];
  for (final o in order) {
    if (o == 'ja' && parts.japanese && ja.isNotEmpty) blocks.add(tr('${_head('متن ژاپنی')}\n${_jaLine(ja)}', '${_head('日本語の文')}\n${_jaLine(ja)}'));
    if (o == 'fa' && parts.persian && fa.isNotEmpty) blocks.add(tr('${_head(r.isFaToJa ? 'متن فارسی' : 'ترجمهٔ فارسی')}\n${_faLine(fa)}', '${_head(r.isFaToJa ? 'ペルシア語の文' : 'ペルシア語訳')}\n${_faLine(fa)}'));
    if (o == 'romaji' && parts.romaji && ja.isNotEmpty) {
      final paras = <String>[];
      for (final p in splitParagraphs(ja)) {
        paras.add(_jaLine(await romaji(p)));
      }
      blocks.add(tr('${_head('روماجی')}\n${paras.join('\n')}', '${_head('ローマ字')}\n${paras.join('\n')}'));
    }
  }
  if (parts.grammar) {
    final g = await _grammarLines(r, segs, analysis, whole: true);
    if (g.isNotEmpty) blocks.add(tr('${_head('دستور و تحلیل')}\n${g.join('\n')}', '${_head('文法と説明')}\n${g.join('\n')}'));
  }
  if (parts.variants) {
    final v = await _variantLines(r, segs, analysis, whole: true);
    if (v.isNotEmpty) blocks.add(tr('${_head('گونه‌ها')}\n${v.join('\n')}', '${_head('言いかえ')}\n${v.join('\n')}'));
  }
  return blocks.join('\n\n');
}

/// Only the chosen sentences, sentence by sentence.
Future<String> buildCopySection(TranslationResult r, Set<int> selected, CopyParts parts, {RomajiFn? romaji, AnalysisFn? analysis}) async {
  romaji ??= _defaultRomaji;
  analysis ??= _defaultAnalysis;
  final segs = copySegments(r).where((s) => selected.contains(s.index)).toList();
  final blocks = <String>[];
  final pairPersianDone = <int>{};
  for (final s in segs) {
    final b = <String>[tr('$rlm— جملهٔ ${faDigits(s.index + 1)} —', '$rlm— 文 ${s.index + 1} —')];
    final faFirst = r.isFaToJa;
    String? faText;
    if (parts.persian && s.persian.isNotEmpty) {
      if (s.persianIsPairLevel) {
        if (pairPersianDone.add(s.pair)) faText = tr('$rlm(ترجمهٔ کل بند)\n${_faLine(s.persian)}', '$rlm（段落全体の訳）\n${_faLine(s.persian)}');
      } else {
        faText = _faLine(s.persian);
      }
    }
    if (faFirst && faText != null) b.add(faText);
    if (parts.japanese && s.japanese.isNotEmpty) b.add(_jaLine(s.japanese));
    if (parts.romaji && s.japanese.isNotEmpty) b.add(_jaLine(await romaji(s.japanese)));
    if (!faFirst && faText != null) b.add(faText);
    if (parts.grammar) {
      final pairs = alignedPairs(r);
      if (s.pair < pairs.length && pairPersianDone.add(-1 - s.pair)) {
        for (final n in pairs[s.pair].notes) {
          if (n.trim().isNotEmpty) b.add('$rlm• ${n.trim()}');
        }
      }
      final a = s.japanese.isEmpty ? null : await analysis(s.japanese, s.paragraph);
      if (a != null) b.addAll(a.words.map(_wordLine));
    }
    if (parts.variants && s.japanese.isNotEmpty) {
      final a = await analysis(s.japanese, s.paragraph);
      for (final alt in a?.alternatives ?? const <AlternativeExpression>[]) {
        b.add('$rlm• ${alt.style}: \u2066${alt.japanese}\u2069${alt.persian != null ? ' — ${alt.persian}' : ''}');
      }
    }
    if (b.length > 1) blocks.add(b.join('\n'));
  }
  return blocks.join('\n\n');
}

// ───────────────────────────── UI ─────────────────────────────


/// The two copy buttons shown on every translation result.
class CopyActionsBar extends StatelessWidget {
  const CopyActionsBar({super.key, required this.result});
  final TranslationResult result;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: _CopyPill(
          key: const Key('copy-all'),
          label: tr('کپی کل', '全部コピー'),
          icon: Icons.copy_all_rounded,
          background: CN.copyAll,
          foreground: CN.onCopyAll,
          onTap: () => showCopyAllSheet(context, result),
        ),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: _CopyPill(
          key: const Key('copy-section'),
          label: tr('کپی بخش', '一部をコピー'),
          icon: Icons.content_cut_rounded,
          background: CN.copySection,
          foreground: CN.onCopySection,
          onTap: () => showCopySectionSheet(context, result),
        ),
      ),
    ],
  );
}

class _CopyPill extends StatefulWidget {
  const _CopyPill({super.key, required this.label, required this.icon, required this.background, required this.foreground, required this.onTap});
  final String label;
  final IconData icon;
  final Color background;
  final Color foreground;
  final VoidCallback onTap;
  @override
  State<_CopyPill> createState() => _CopyPillState();
}

class _CopyPillState extends State<_CopyPill> {
  bool _down = false;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: widget.label,
    excludeSemantics: true,
    child: AnimatedScale(
      scale: _down ? 0.94 : 1,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: Material(
        color: widget.background,
        borderRadius: BorderRadius.circular(16),
        elevation: 0,
        shadowColor: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          splashColor: CN.primary.withValues(alpha: 0.22),
          highlightColor: widget.foreground.withValues(alpha: 0.06),
          onHighlightChanged: (v) => setState(() => _down = v),
          onTap: () {
            Haptics.tap();
            widget.onTap();
          },
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(widget.icon, size: 19, color: widget.foreground),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontWeight: FontWeight.w800, fontSize: 14.5, color: widget.foreground),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> _copyAndTell(BuildContext context, String text, String what) async {
  await Clipboard.setData(ClipboardData(text: text));
  Haptics.medium();
  if (context.mounted) showCnSnack(context, what, icon: Icons.check_circle_rounded, color: CN.accent);
}

Future<void> showCopyAllSheet(BuildContext context, TranslationResult r) async {
  final parts = await CopyParts.load(CopyParts.prefsAll, CopyParts.defaultAll);
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetCtx) => _CopySheet(result: r, initial: parts, section: false, outer: context),
  );
}

Future<void> showCopySectionSheet(BuildContext context, TranslationResult r) async {
  final parts = await CopyParts.load(CopyParts.prefsSection, CopyParts.defaultSection);
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheetCtx) => _CopySheet(result: r, initial: parts, section: true, outer: context),
  );
}

class _CopySheet extends StatefulWidget {
  const _CopySheet({required this.result, required this.initial, required this.section, required this.outer});
  final TranslationResult result;
  final CopyParts initial;
  final bool section;
  final BuildContext outer;
  @override
  State<_CopySheet> createState() => _CopySheetState();
}

class _CopySheetState extends State<_CopySheet> {
  late CopyParts _parts = widget.initial;
  late final List<CopySegment> _segs = copySegments(widget.result);
  late Set<int> _sel = {for (final s in _segs) s.index};
  bool _busy = false;

  void _range(int from, int to) => setState(() => _sel = {for (var i = from; i <= to; i++) i});

  int get _from => _sel.isEmpty ? 0 : _sel.reduce((a, b) => a < b ? a : b);
  int get _to => _sel.isEmpty ? 0 : _sel.reduce((a, b) => a > b ? a : b);

  Future<void> _copy() async {
    if (_parts.isEmpty || (widget.section && _sel.isEmpty)) return;
    setState(() => _busy = true);
    final key = widget.section ? CopyParts.prefsSection : CopyParts.prefsAll;
    await CopyParts.save(key, _parts);
    final text = widget.section ? await buildCopySection(widget.result, _sel, _parts) : await buildCopyAll(widget.result, _parts);
    final what = widget.section
        ? tr('${faDigits(_sel.length)} جمله، ${_parts.labelFa()} کپی شد', '${_sel.length} 文の${_parts.labelFa()}をコピーしました')
        : tr('کل ترجمه (${_parts.labelFa()}) کپی شد', '訳全体（${_parts.labelFa()}）をコピーしました');
    if (!mounted) return;
    Navigator.of(context).pop();
    if (text.trim().isEmpty) {
      if (widget.outer.mounted) showCnSnack(widget.outer, tr('چیزی برای کپی پیدا نشد', 'コピーするものがありません'), icon: Icons.info_outline_rounded, color: CN.primary);
      return;
    }
    if (widget.outer.mounted) await _copyAndTell(widget.outer, text, what);
  }

  Widget _check(String key, String label, bool v, ValueChanged<bool> on, {String? sub}) => CheckboxListTile(
    key: Key('copy-part-$key'),
    value: v,
    onChanged: (x) => setState(() => on(x ?? false)),
    dense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 4),
    controlAffinity: ListTileControlAffinity.leading,
    title: Text(label, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
    subtitle: sub == null ? null : Text(sub, style: TextStyle(fontSize: 12, color: CN.textDim)),
  );

  @override
  Widget build(BuildContext context) {
    final accent = widget.section ? CN.copySection : CN.copyAll;
    final onAccent = widget.section ? CN.onCopySection : CN.onCopyAll;
    final r = widget.result;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.86),
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.fromLTRB(18, 12, 18, sheetBottomInset(context)),
          children: [
            Center(
              child: Container(width: 40, height: 4, decoration: BoxDecoration(color: CN.textDisabled, borderRadius: BorderRadius.circular(4))),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(widget.section ? Icons.content_cut_rounded : Icons.copy_all_rounded, color: accent),
                const SizedBox(width: 8),
                Text(widget.section ? tr('کپی بخش', '一部をコピー') : tr('کپی کل', '全部コピー'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              ],
            ),
            const SizedBox(height: 6),
            Text(tr('چه چیزهایی کپی شود؟', '何をコピーしますか？'), style: TextStyle(color: CN.textDim, fontSize: 13)),
            _check('japanese', tr('متن ژاپنی', '日本語の文'), _parts.japanese, (v) => _parts = _parts.copyWith(japanese: v)),
            _check('persian', r.isFaToJa ? tr('متن فارسی', 'ペルシア語の文') : tr('ترجمهٔ فارسی', 'ペルシア語訳'), _parts.persian, (v) => _parts = _parts.copyWith(persian: v)),
            _check('romaji', tr('روماجی', 'ローマ字'), _parts.romaji, (v) => _parts = _parts.copyWith(romaji: v)),
            _check('grammar', tr('دستور و تحلیل', '文法と説明'), _parts.grammar, (v) => _parts = _parts.copyWith(grammar: v),
                sub: tr('یادداشت‌ها و تحلیل واژه‌به‌واژهٔ جمله‌هایی که باز کرده‌اید', '開いた文のメモと単語ごとの説明')),
            _check('variants', tr('گونه‌ها', '言いかえ'), _parts.variants, (v) => _parts = _parts.copyWith(variants: v),
                sub: tr('ترجمهٔ تحت‌اللفظی و جایگزین‌ها (اگر ساخته شده باشند)', '直訳と言いかえ（作ってあれば）')),
            if (widget.section) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(child: Text(tr('کدام جمله‌ها؟', 'どの文？'), style: TextStyle(color: CN.textDim, fontSize: 13))),
                  TextButton(
                    key: const Key('copy-select-all'),
                    onPressed: () => _range(0, _segs.length - 1),
                    child: Text(tr('همه', '全部')),
                  ),
                  TextButton(
                    key: const Key('copy-select-none'),
                    onPressed: () => setState(() => _sel = {}),
                    child: Text(tr('هیچ', 'なし')),
                  ),
                ],
              ),
              if (_segs.length > 1)
                Row(
                  children: [
                    Text(tr('از', 'から'), style: TextStyle(fontSize: 13)),
                    const SizedBox(width: 6),
                    _numDrop('copy-from', _from, (v) => _range(v, v > _to ? v : _to)),
                    const SizedBox(width: 12),
                    Text(tr('تا', 'まで'), style: TextStyle(fontSize: 13)),
                    const SizedBox(width: 6),
                    _numDrop('copy-to', _to, (v) => _range(v < _from ? v : _from, v)),
                  ],
                ),
              const SizedBox(height: 6),
              for (final s in _segs)
                _SegTile(
                  key: Key('copy-seg-${s.index}'),
                  seg: s,
                  selected: _sel.contains(s.index),
                  onTap: () => setState(() => _sel.contains(s.index) ? _sel.remove(s.index) : _sel.add(s.index)),
                ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              height: 52,
              child: FilledButton.icon(
                key: const Key('copy-confirm'),
                style: FilledButton.styleFrom(backgroundColor: accent, foregroundColor: onAccent),
                onPressed: _busy || _parts.isEmpty || (widget.section && _sel.isEmpty) ? null : _copy,
                icon: _busy ? CNLoader(size: 12, color: onAccent) : const Icon(Icons.copy_rounded),
                label: Text(widget.section ? tr('کپی ${faDigits(_sel.length)} جمله', '${_sel.length} 文をコピー') : tr('کپی', 'コピー')),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _numDrop(String key, int value, ValueChanged<int> on) => DropdownButton<int>(
    key: Key(key),
    value: value,
    underline: const SizedBox.shrink(),
    borderRadius: BorderRadius.circular(12),
    dropdownColor: CN.surfaceHigh,
    items: [for (final s in _segs) DropdownMenuItem(value: s.index, child: Text(faDigits(s.index + 1)))],
    onChanged: (v) {
      if (v != null) on(v);
    },
  );
}

class _SegTile extends StatelessWidget {
  const _SegTile({super.key, required this.seg, required this.selected, required this.onTap});
  final CopySegment seg;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: AnimatedContainer(
      duration: CN.fast,
      decoration: BoxDecoration(
        color: selected ? CN.copySection.withValues(alpha: 0.12) : CN.bg.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: selected ? CN.copySection.withValues(alpha: 0.7) : CN.line),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                AnimatedSwitcher(
                  duration: CN.fast,
                  transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
                  child: Icon(
                    selected ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                    key: ValueKey(selected),
                    size: 20,
                    color: selected ? CN.copySection : CN.textDim,
                  ),
                ),
                const SizedBox(width: 8),
                Text(faDigits(seg.index + 1), style: TextStyle(fontSize: 12, color: CN.textFaint, fontWeight: FontWeight.w700)),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (seg.japanese.isNotEmpty) JaText(seg.japanese, size: 15),
                      if (seg.persian.isNotEmpty)
                        Text(
                          seg.persian,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          textDirection: TextDirection.rtl,
                          style: TextStyle(fontSize: 12.5, color: CN.textDim),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  ).animate().fadeIn(duration: 200.ms);
}
