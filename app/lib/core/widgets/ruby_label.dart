import 'package:flutter/material.dart';

import '../../app/theme.dart';
import '../mode/app_side.dart';
import 'bidi_text.dart';

final _rubyRe = RegExp(r'([\u3400-\u9fff\uf900-\ufaff々]+)《([^》]+)》');
final _persian = RegExp(r'[\u0600-\u06ff\ufb50-\ufdff\ufe70-\ufeff]');
final _openOnly = RegExp(r'^[「『（【〈《“(\[]+$');
final _closeOnly = RegExp(r'^[」』）】〉》”)\]][、。，．！？…]*$');
final _japanese = RegExp(r'[\u3040-\u30ff\u3400-\u9fff\uf900-\ufaff々]');

// One cell each: a Persian phrase (words joined by spaces/ZWNJ, with its own ، ؛ ! ? .), a Latin word or number,
// a run of spaces, or any other single character (kana/kanji wrap anywhere); a character keeps the closing
// punctuation after it (す。 ね」 i）、), so 。 、 」 ） never start a line on their own.
final _plainPiece = RegExp(
    r'[\u0600-\u06ff\ufb50-\ufdff\ufe70-\ufeff](?:[\u0600-\u06ff\ufb50-\ufdff\ufe70-\ufeff\u200c\u064b-\u0652]|[ ][\u0600-\u06ff\ufb50-\ufdff\ufe70-\ufeff])*[.!]?|[A-Za-z0-9.,:%+\-_/@\u00c0-\u024f\u1e00-\u1eff]+[、。，．」』）】〉》！？…・]*|\s+|[^\s][、。，．」』）】〉》！？…]+|.',
    unicode: true);

/// A quoted Persian phrase inside a Japanese line, as one left-to-right string: [open] + RLI phrase PDI + [close].
/// The isolate keeps the phrase's words in their right-to-left order and the brackets outside it («「آب که از سر
/// گذشت، چه یک ذرع چه صد ذرع」» shows 「 at the left, the phrase reading right to left, 」 at the right).
String persianQuote(String open, String phrase, String close) => '$open$kRLI${phrase.trim()}$kPDI$close';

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
      // A (mostly) Japanese sentence quoting Persian («「قابل نداره」と言いました»): the Persian run is isolated so the brackets
      // and spaces around it stay where they were typed. Labels without such a mix are a plain Text, as before.
      // On the Japanese side a Persian-only line in a left-to-right box (an explanation «دانشجوام.» + its Latin reading)
      // is isolated too, so its full stop stays at the Persian sentence's end. (The Persian side's boxes are RTL.)
      final ltrBox = Directionality.maybeOf(context) != TextDirection.rtl;
      final mixed = _japanese.hasMatch(markup);
      if (_persian.hasMatch(markup) &&
          ((ltrBox && (mixed || AppSideController.I.value == AppSide.ja)) ||
              (mixed && _japanese.allMatches(markup).length >= _persian.allMatches(markup).length))) {
        return Text(bidiIsolate(markup, base: TextDirection.ltr),
            textDirection: TextDirection.ltr, semanticsLabel: markup, style: style, maxLines: maxLines, overflow: overflow, textAlign: textAlign, softWrap: softWrap);
      }
      return Text(markup, style: style, maxLines: maxLines, overflow: overflow, textAlign: textAlign, softWrap: softWrap);
    }
    final base = DefaultTextStyle.of(context).style.merge(style);
    final size = base.fontSize ?? 14;
    final line = base.copyWith(height: 1.25);
    final rs = (size * 0.52).clamp(8.0, 13.0);
    // the reading takes the label's own colour, a little lighter, so it stays readable on any background (a filled
    // button's white label, a red chip, a dim subtitle)
    final rubyStyle = base.copyWith(fontSize: rs, height: 1.0, fontWeight: FontWeight.w500, color: (base.color ?? CN.text).withValues(alpha: 0.78), letterSpacing: 0);
    final rh = rs * 1.1;
    // Every piece is a cell (room for a reading above, or the reading itself) so a line keeps one baseline. Kana/kanji are one cell
    // per character (Japanese wraps anywhere); a Latin word or a number stays one cell.
    // The cell is as wide as its base text; a reading wider than its kanji overhangs both sides (as printed ruby
    // does) instead of pushing the next characters away.
    // [lead]: the first piece of the label. Its reading may not overhang the label's start (it would be clipped at
    // the edge, «ｯかもの»), so it starts at the kanji's start edge instead of being centred.
    Widget cell(String b, String? r, {bool lead = false}) {
      final base = Padding(padding: EdgeInsets.only(top: rh), child: Text(b, style: line, maxLines: 1, softWrap: false));
      if (r == null) return base;
      return Stack(clipBehavior: Clip.none, children: [
        base,
        Positioned(
          top: 0,
          left: lead ? 0 : -rs * 4,
          right: -rs * 4,
          height: rh,
          child: Align(
            alignment: lead ? Alignment.centerLeft : Alignment.center,
            child: Text(r, key: const Key('ruby'), style: rubyStyle, maxLines: 1, softWrap: false, overflow: TextOverflow.visible),
          ),
        ),
      ]);
    }
    Widget persianQuoteCell(String open, String phrase, String close) => Padding(
          padding: EdgeInsets.only(top: rh),
          child: Text(persianQuote(open, phrase, close), style: line, maxLines: 1, softWrap: false, textDirection: TextDirection.ltr),
        );
    final spans = <InlineSpan>[];
    String? heldNumber; // a number that ends a plain run right before a ruby cell: drawn in that cell's piece
    void plainRun(String s, {bool beforeRuby = false}) {
      final pieces = _plainPiece.allMatches(s).map((m) => m[0]!).toList();
      if (beforeRuby && pieces.isNotEmpty && (RegExp(r'^[0-9][0-9.,]*$').hasMatch(pieces.last) || _openOnly.hasMatch(pieces.last))) heldNumber = pieces.removeLast();
      String? open; // an opening bracket 「 ( never ends a line on its own: it is drawn with the piece after it
      for (var pi = 0; pi < pieces.length; pi++) {
        var t = pieces[pi];
        if (_openOnly.hasMatch(t)) {
          open = (open ?? '') + t;
          continue;
        }
        if (open != null && !t.contains('\n') && t.trim().isNotEmpty && _persian.hasMatch(t)) {
          // 「Persian」: the brackets and the quoted phrase are ONE left-to-right cell, the phrase isolated (RLI…PDI)
          // so it reads right to left as a unit and the brackets stay where they were typed — 「 before it, 」 after
          // it — however the phrase ends (، . ! a digit). The closing bracket is taken into the cell so it never
          // starts a line on its own.
          var close = '';
          if (pi + 1 < pieces.length && _closeOnly.hasMatch(pieces[pi + 1])) close = pieces[++pi];
          spans.add(WidgetSpan(alignment: PlaceholderAlignment.bottom, child: persianQuoteCell(open, t, close)));
          open = null;
          continue;
        }
        if (open != null) {
          if (t.contains('\n') || t.trim().isEmpty) {
            spans.add(WidgetSpan(alignment: PlaceholderAlignment.bottom, child: cell(open, null)));
          } else {
            t = open + t;
          }
          open = null;
        }
        if (t.contains('\n')) {
          // a line break in an explanation (two lines: Persian, then Finglish) stays a line break
          spans.add(TextSpan(text: '\n' * '\n'.allMatches(t).length));
          continue;
        }
        if (_persian.hasMatch(t)) {
          // a Persian phrase is one cell laid out right to left, so its letters join and its words keep their order
          spans.add(WidgetSpan(
            alignment: PlaceholderAlignment.bottom,
            child: Padding(padding: EdgeInsets.only(top: rh), child: Text(t, style: line, maxLines: 1, softWrap: false, textDirection: TextDirection.rtl)),
          ));
        } else {
          spans.add(WidgetSpan(alignment: PlaceholderAlignment.bottom, child: cell(t, null)));
        }
      }
      if (open != null) spans.add(WidgetSpan(alignment: PlaceholderAlignment.bottom, child: cell(open, null)));
    }

    var at = 0;
    for (final m in _rubyRe.allMatches(markup)) {
      if (m.start > at) plainRun(markup.substring(at, m.start), beforeRuby: true);
      final rubyCell = cell(m[1]!, m[2], lead: m.start == 0);
      final n = heldNumber;
      heldNumber = null;
      spans.add(WidgetSpan(
        alignment: PlaceholderAlignment.bottom,
        child: n == null ? rubyCell : Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [cell(n, null), rubyCell]),
      ));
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
