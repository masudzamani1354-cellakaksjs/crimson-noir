import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../mode/app_side.dart';

final _rubyRe = RegExp(r'([\u3400-\u9fff\uf900-\ufaff々]+)《([^》]+)》');

/// A UI label that may carry ruby markup 漢字《かな》 (the Japanese side's strings, see [tr] / [rb]): the reading is
/// drawn small ABOVE the kanji, not as （かな） after it. Text without markup (every Persian-side label) is a plain
/// [Text], so nothing changes there. Takes the same main arguments as [Text], so `Text(trp(fa, ja))` becomes
/// `RubyLabel(tr(fa, ja))`.
class RubyLabel extends StatelessWidget {
  const RubyLabel(this.markup, {super.key, this.style, this.maxLines, this.overflow, this.textAlign, this.softWrap});

  final String markup;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;
  final bool? softWrap;

  /// The label as plain text (readings in brackets): for semantics, copy and tests.
  String get plain => plainRuby(markup);

  static bool hasRuby(String s) => _rubyRe.hasMatch(s);

  @override
  Widget build(BuildContext context) {
    if (!hasRuby(markup)) {
      return Text(markup, style: style, maxLines: maxLines, overflow: overflow, textAlign: textAlign, softWrap: softWrap);
    }
    final base = DefaultTextStyle.of(context).style.merge(style);
    final size = base.fontSize ?? 14;
    final line = base.copyWith(height: 1.25);
    final rs = (size * 0.52).clamp(8.0, 13.0);
    final rubyStyle = base.copyWith(fontSize: rs, height: 1.0, fontWeight: FontWeight.w500, color: CN.accentText, letterSpacing: 0);
    final rh = rs * 1.1;
    // Every piece is a cell (an empty ruby line, or its reading) so a line keeps one baseline. Kana/kanji are one cell
    // per character (Japanese wraps anywhere); a Latin word or a number stays one cell.
    // A cell with a reading is exactly as wide as its kanji: the reading is centred above and may overhang the
    // neighbours by up to half a character each side (shrunk beyond that), so «本当の意味» never opens a gap.
    final scaler = MediaQuery.textScalerOf(context);
    double widthOf(String t, TextStyle st) {
      final tp = TextPainter(text: TextSpan(text: t, style: st), textDirection: TextDirection.ltr, textScaler: scaler, maxLines: 1)..layout();
      final w = tp.width;
      tp.dispose();
      return w;
    }

    Widget cell(String b, String? r) {
      if (r == null) {
        return Column(mainAxisSize: MainAxisSize.min, children: [SizedBox(height: rh), Text(b, style: line, maxLines: 1, softWrap: false)]);
      }
      final bw = widthOf(b, line);
      final maxRuby = bw + scaler.scale(size);
      Widget ruby = Text(r, key: const Key('ruby'), style: rubyStyle, maxLines: 1, softWrap: false, overflow: TextOverflow.visible);
      if (widthOf(r, rubyStyle) > maxRuby) ruby = SizedBox(width: maxRuby, child: FittedBox(fit: BoxFit.scaleDown, child: ruby));
      return SizedBox(
        width: bw,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(height: rh, width: bw, child: OverflowBox(minWidth: 0, maxWidth: maxRuby, child: Center(child: ruby))),
          Text(b, style: line, maxLines: 1, softWrap: false, overflow: TextOverflow.visible),
        ]),
      );
    }
    final spans = <InlineSpan>[];
    void plainRun(String s) {
      for (final m in RegExp(r'[A-Za-z0-9.,:%+\-_/@]+|\s+|.', unicode: true).allMatches(s)) {
        final t = m[0]!;
        spans.add(WidgetSpan(alignment: PlaceholderAlignment.bottom, child: cell(t, null)));
      }
    }

    var at = 0;
    for (final m in _rubyRe.allMatches(markup)) {
      if (m.start > at) plainRun(markup.substring(at, m.start));
      spans.add(WidgetSpan(alignment: PlaceholderAlignment.bottom, child: cell(m[1]!, m[2])));
      at = m.end;
    }
    if (at < markup.length) plainRun(markup.substring(at));
    return Semantics(
      label: rubyBase(markup),
      excludeSemantics: true,
      child: Text.rich(
        TextSpan(style: line, children: spans),
        maxLines: maxLines,
        overflow: overflow ?? (maxLines != null ? TextOverflow.ellipsis : null),
        textAlign: textAlign,
        softWrap: softWrap,
      ),
    );
  }
}
