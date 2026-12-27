// Shared pieces of the new Academy sections: example lines with audio + karaoke, «جدید» badges, section headers,
// multiple-choice questions, search fields. Theme colours only (CN.*), so every palette and light/dark works.
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../core/mode/app_side.dart';
import '../../audio/widgets/speak.dart';
import '../../core/widgets/cn_widgets.dart';
import '../../core/widgets/ja_text.dart';

/// One example: Japanese with karaoke romaji (exact, from the pack's tokens), Persian, speaker button.
class LearnExample extends StatelessWidget {
  const LearnExample(this.e, {super.key, this.jaSize = 18});
  final Map<String, dynamic> e;
  final double jaSize;
  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
        decoration: BoxDecoration(color: CN.surface, borderRadius: BorderRadius.circular(14), border: Border.all(color: CN.line)),
        child: KaraokeBlock(
          japanese: e['ja'] as String,
          persian: e['fa'] as String?,
          tokens: e['tok'] == null ? null : tokensFromJson(e['tok'] as List),
          jaSize: jaSize,
        ),
      );
}

/// «جدید» (fa) / «新» (ja) badge with the entry's date, for entries that came with a server update.
class NewBadge extends StatelessWidget {
  const NewBadge({super.key, required this.item, this.ja = false});
  final Map<String, dynamic> item;
  final bool ja;
  static bool isNew(Map item) => item['_new'] == true;
  @override
  Widget build(BuildContext context) {
    if (!isNew(item)) return const SizedBox.shrink();
    final d = item['updated'] as String? ?? '';
    return Container(
      margin: const EdgeInsetsDirectional.only(start: 6),
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: CN.accent.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(8), border: Border.all(color: CN.accent.withValues(alpha: 0.5))),
      child: Text(ja ? '新 $d' : 'جدید ${faDigits(d)}', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800, color: CN.accentText)),
    ).animate(onPlay: (c) => c.repeat(reverse: true)).fade(begin: 0.65, end: 1, duration: 1200.ms);
  }
}

/// Big animated glyph header card used at the top of each section.
class LearnHeader extends StatelessWidget {
  const LearnHeader({super.key, required this.glyph, required this.title, required this.text, this.jaGlyph = true});
  final String glyph, title, text;
  final bool jaGlyph;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: CN.card(glow: CN.primary),
        child: Row(children: [
          Text(glyph, style: jaGlyph ? JaText.style(size: 42, weight: FontWeight.w700, color: CN.primary) : TextStyle(fontSize: 40, fontWeight: FontWeight.w800, color: CN.primary))
              .animate(onPlay: (c) => c.repeat(reverse: true))
              .scaleXY(begin: 0.96, end: 1.04, duration: 1600.ms, curve: Curves.easeInOut),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: CN.accentText)),
              const SizedBox(height: 4),
              Text(text, style: TextStyle(fontSize: 13, color: CN.textDim, height: 1.5)),
            ]),
          ),
        ]),
      );
}

/// A tappable list card (title, subtitle, optional leading glyph, badge).
class LearnTile extends StatelessWidget {
  const LearnTile({super.key, required this.title, this.subtitle, this.glyph, this.onTap, this.badge, this.trailing, this.jaTitle = false});
  final String title;
  final String? subtitle, glyph;
  final VoidCallback? onTap;
  final Widget? badge, trailing;
  final bool jaTitle;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: PressableCard(
          onTap: onTap,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            if (glyph != null) ...[
              Container(
                constraints: const BoxConstraints(minWidth: 52),
                height: 52,
                padding: const EdgeInsets.symmetric(horizontal: 6),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: CN.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(14), border: Border.all(color: CN.primary.withValues(alpha: 0.3))),
                child: Text(glyph!, style: JaText.style(size: glyph!.characters.length > 2 ? 16 : 24, weight: FontWeight.w700, color: CN.primaryText)),
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(title, style: jaTitle ? JaText.style(size: 16, weight: FontWeight.w700) : const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800))),
                  if (badge != null) badge!,
                ]),
                if (subtitle != null) ...[
                  const SizedBox(height: 3),
                  Text(subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: CN.textDim)),
                ],
              ]),
            ),
            trailing ?? Icon(Icons.chevron_left_rounded, color: CN.textDim),
          ]),
        ),
      );
}

/// Multiple-choice question with immediate feedback (theme colours). [onAnswer] gets whether it was right.
class McqCard extends StatefulWidget {
  const McqCard({super.key, required this.question, required this.options, required this.answer, this.explain, this.onAnswer, this.jaOptions = true, this.header, this.locked, this.rtlOptions = false});
  final String question;
  final List<String> options;
  final int answer;
  final String? explain;
  final ValueChanged<bool>? onAnswer;
  final bool jaOptions;
  final Widget? header;

  /// Persian options (right to left, Persian font first).
  final bool rtlOptions;

  /// Controlled mode (exams): the picked index from outside; null = not answered.
  final int? locked;
  @override
  State<McqCard> createState() => _McqCardState();
}

class _McqCardState extends State<McqCard> {
  int? _picked;
  @override
  void didUpdateWidget(McqCard old) {
    super.didUpdateWidget(old);
    if (old.question != widget.question) _picked = null;
  }

  @override
  Widget build(BuildContext context) {
    final picked = widget.locked ?? _picked;
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: CN.card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (widget.header != null) widget.header!,
        if (widget.question.isNotEmpty)
          Text(widget.question, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: CN.text, fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], height: 1.5)),
        const SizedBox(height: 8),
        for (final (i, o) in widget.options.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: OutlinedButton(
              key: ValueKey('mcq-$i'),
              style: OutlinedButton.styleFrom(
                alignment: AlignmentDirectional.centerStart,
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                backgroundColor: picked == null
                    ? null
                    : i == widget.answer
                        ? CN.success.withValues(alpha: 0.14)
                        : (picked == i ? CN.error.withValues(alpha: 0.12) : null),
                side: BorderSide(
                  width: 1.4,
                  color: picked == null ? CN.line : (i == widget.answer ? CN.success : (picked == i ? CN.error : CN.line)),
                ),
              ),
              onPressed: picked != null
                  ? null
                  : () {
                      setState(() => _picked = i);
                      widget.onAnswer?.call(i == widget.answer);
                    },
              child: widget.rtlOptions
                  ? Directionality(
                      textDirection: TextDirection.rtl,
                      child: SizedBox(width: double.infinity, child: Text(o, style: TextStyle(fontFamily: CN.faFont, fontFamilyFallback: const [CN.jaFont], fontSize: 16.5, fontWeight: FontWeight.w600, color: CN.text, height: 1.5))),
                    )
                  : Text(o, style: widget.jaOptions ? JaText.style(size: 16, color: CN.text) : TextStyle(fontSize: 15, color: CN.text)),
            ),
          ),
        if (picked != null && widget.explain != null && widget.explain!.isNotEmpty)
          GoldNote(text: widget.explain!).animate().fadeIn(duration: 250.ms).slideY(begin: 0.1, end: 0),
      ]),
    );
  }
}

/// Search box used by the long lists.
class LearnSearch extends StatelessWidget {
  const LearnSearch({super.key, required this.onChanged, this.hint = 'جستجو…'});
  final ValueChanged<String> onChanged;
  final String hint;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          onChanged: onChanged,
          decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: hint, isDense: true),
        ),
      );
}

/// Waits for a pack, shows the loader, then builds. Reloads when a server update was merged.
class PackBuilder extends StatelessWidget {
  const PackBuilder({super.key, required this.load, required this.builder, required this.revision});
  final Future<Map<String, dynamic>> Function() load;
  final Widget Function(BuildContext, Map<String, dynamic>) builder;
  final ValueNotifier<int> revision;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<int>(
        valueListenable: revision,
        builder: (context, _, _) => FutureBuilder<Map<String, dynamic>>(
          future: load(),
          builder: (context, snap) {
            if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('بارگذاری نشد: ${snap.error}')));
            if (!snap.hasData) return const Center(child: CNLoader(size: 22));
            return builder(context, snap.data!);
          },
        ),
      );
}

List<Map<String, dynamic>> maps(Object? l) => [for (final m in (l as List? ?? const [])) if (m is Map) m.cast<String, dynamic>()];

/// The pack's sources (title + address), selectable and copyable; [ja] for the Japanese-speaker side.
class SourcesCard extends StatelessWidget {
  const SourcesCard({super.key, required this.sources, this.ja = false});
  final List<Map<String, dynamic>> sources;
  final bool ja;
  @override
  Widget build(BuildContext context) {
    if (sources.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.only(top: 12, bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: CN.card(),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.menu_book_rounded, size: 18, color: CN.accent),
          const SizedBox(width: 6),
          Text(ja ? '出典' : 'منبع‌ها', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w900, color: CN.accentText)),
        ]),
        for (final s in sources)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s['title'] as String? ?? '', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: CN.text)),
                  if ((s['url'] as String? ?? '').isNotEmpty)
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: SelectableText(s['url'] as String, style: TextStyle(fontSize: 11.5, color: CN.textDim)),
                    ),
                ]),
              ),
              if ((s['url'] as String? ?? '').isNotEmpty) CopyButton(text: s['url'] as String, label: ja ? 'コピー' : 'کپی', compact: true),
            ]),
          ),
      ]),
    );
  }
}

/// Japanese with readings in the notation 漢字《かんじ》 (packs) or 漢字{かんじ} (authoring): each kanji run gets its
/// reading above it (ruby).
/// Used for the Japanese-speaker side's own UI text (やさしい日本語 with furigana on the harder kanji).
class RubyText extends StatelessWidget {
  const RubyText(this.source, {super.key, this.size = 15, this.color, this.weight = FontWeight.w500});
  final String source;
  final double size;
  final Color? color;
  final FontWeight weight;

  static final _re = RegExp(r'([\u3400-\u9fff\uf900-\ufaff々〆ヵヶ]+)(?:\{([^}]*)\}|《([^》]*)》)');

  /// The text without readings (for search, semantics, copy).
  static String plain(String s) => s.replaceAllMapped(_re, (m) => m[1]!);

  /// Japanese characters are laid out one by one (so a line can break anywhere, like Japanese text); a run of
  /// other script (Latin, Persian, digits) stays in one piece so Persian letters still join.
  static final _jaChar = RegExp(r'[\u3000-\u30ff\u3400-\u9fff\uf900-\ufaff\uff00-\uffef々〆ヵヶ]');

  @override
  Widget build(BuildContext context) {
    final base = JaText.style(size: size, weight: weight, color: color ?? CN.text).copyWith(height: 1.3);
    if (!source.contains('{') && !source.contains('《')) return Text(source, style: base.copyWith(height: 1.5));
    final rs = (size * 0.5).clamp(9.0, 13.0);
    final ruby = TextStyle(fontFamily: CN.jaFont, fontSize: rs, height: 1.15, color: CN.accentText);
    final cells = <InlineSpan>[];
    final dir = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    double width(String s, TextStyle st) => (TextPainter(text: TextSpan(text: s, style: st), textDirection: dir, textScaler: scaler, maxLines: 1)..layout()).width;
    final rubyH = (TextPainter(text: TextSpan(text: 'あ', style: ruby), textDirection: dir, textScaler: scaler)..layout()).height;
    // Ruby sits centred over its base. A reading wider than its kanji may overhang the neighbours by up to one
    // ruby character on each side (kana / punctuation next to it, as in Japanese typesetting, JIS X 4051) instead
    // of pushing the line apart.
    Widget cell(String b, String r) {
      final baseText = Text(b, style: base, textDirection: _jaChar.hasMatch(b) ? null : (RegExp(r'[\u0600-\u06ff]').hasMatch(b) ? TextDirection.rtl : TextDirection.ltr));
      if (r.isEmpty) return Column(mainAxisSize: MainAxisSize.min, children: [SizedBox(height: rubyH), baseText]);
      final bw = width(b, base), rw = width(r, ruby);
      final w = rw - 2 * rs > bw ? rw - 2 * rs : bw;
      return SizedBox(
        width: w,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            height: rubyH,
            width: w,
            child: OverflowBox(minWidth: 0, maxWidth: double.infinity, child: Text(r, style: ruby, maxLines: 1, softWrap: false)),
          ),
          baseText,
        ]),
      );
    }

    void plainRun(String s) {
      final buf = StringBuffer();
      void flush() {
        if (buf.isEmpty) return;
        cells.add(WidgetSpan(alignment: PlaceholderAlignment.bottom, child: cell(buf.toString(), '')));
        buf.clear();
      }

      for (final ch in s.characters) {
        if (_jaChar.hasMatch(ch)) {
          flush();
          cells.add(WidgetSpan(alignment: PlaceholderAlignment.bottom, child: cell(ch, '')));
        } else if (ch == ' ') {
          buf.write(ch);
          flush();
        } else {
          buf.write(ch);
        }
      }
      flush();
    }

    var at = 0;
    for (final m in _re.allMatches(source)) {
      if (m.start > at) plainRun(source.substring(at, m.start));
      cells.add(WidgetSpan(alignment: PlaceholderAlignment.bottom, child: cell(m[1]!, m[2] ?? m[3] ?? '')));
      at = m.end;
    }
    if (at < source.length) plainRun(source.substring(at));
    return Semantics(label: plain(source), excludeSemantics: true, child: Text.rich(TextSpan(children: cells)));
  }
}

/// Links to sections that live elsewhere (e.g. the slang branch's «ضرب‌المثل» /proverbs and «کنایه» /kinaye):
/// one button per feature id that is registered for the current side; nothing when none is (no duplicate content
/// here, only the way there).
class RelatedSideLinks extends StatelessWidget {
  const RelatedSideLinks({super.key, required this.ids});
  final List<String> ids;
  @override
  Widget build(BuildContext context) {
    final side = AppSide.of(context);
    final fs = [for (final id in ids) ?SideFeatures.byId(id)].where((f) => f.on(side)).toList();
    if (fs.isEmpty) return const SizedBox.shrink();
    final ja = side == AppSide.ja;
    return Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(ja ? 'あわせて読む' : 'ادامه در بخش‌های دیگر', style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: CN.accentText)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final f in fs)
            ActionChip(
              key: Key('related-${f.id}'),
              avatar: Icon(f.icon ?? Icons.arrow_outward_rounded, size: 18, color: CN.accent),
              label: Text(plainRuby(f.title(side)), style: ja ? JaText.style(size: 13.5, weight: FontWeight.w700) : const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
              onPressed: () => f.push ? context.push(f.route) : context.go(f.route),
            ),
        ]),
      ]),
    );
  }
}
