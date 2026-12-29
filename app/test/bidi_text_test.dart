// Bidi isolation helper (core/widgets/bidi_text.dart): Japanese never laid out RTL, romanization always LTR,
// Persian phrases inside Japanese sentences (and Latin inside Persian) kept as one unit.
import 'package:crimson_noir/core/widgets/bidi_text.dart';
import 'package:crimson_noir/core/widgets/ruby_label.dart' show persianQuote;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// Small glyphs so every sample stays on one line (x positions are compared).
const _st = TextStyle(fontSize: 10);

/// Left edge of the [n]-th occurrence of [ch] in the laid-out paragraph.
double _x(RenderParagraph p, String ch, [int n = 0]) {
  final s = p.text.toPlainText();
  var at = -1;
  for (var k = 0; k <= n; k++) {
    at = s.indexOf(ch, at + 1);
  }
  expect(at, greaterThanOrEqualTo(0), reason: '"$ch" not in "$s"');
  final boxes = p.getBoxesForSelection(TextSelection(baseOffset: at, extentOffset: at + ch.length));
  return boxes.first.left;
}

TextBox _box(RenderParagraph p, String ch) {
  final at = p.text.toPlainText().indexOf(ch);
  expect(at, greaterThanOrEqualTo(0), reason: '"$ch" missing');
  return p.getBoxesForSelection(TextSelection(baseOffset: at, extentOffset: at + ch.length)).first;
}

Future<RenderParagraph> _lay(WidgetTester t, Widget w, TextDirection ambient) async {
  await t.pumpWidget(MaterialApp(home: Directionality(textDirection: ambient, child: Center(child: SizedBox(width: 380, child: w)))));
  return t.renderObject<RenderParagraph>(find.byType(RichText).last);
}

void main() {
  group('bidiIsolate', () {
    test('Persian run inside a Japanese sentence is wrapped in RLI…PDI, brackets stay outside', () {
      final s = bidiIsolate('これは「قابل نداره」です。', base: TextDirection.ltr);
      expect(s, 'これは「${kRLI}قابل نداره$kPDI」です。');
      // a Persian sentence's own ASCII full stop goes inside its run (it shows at the Persian sentence's left end)
      expect(bidiIsolate('相手は به です：به دوستم زنگ زدم.', base: TextDirection.ltr), endsWith('${kRLI}به دوستم زنگ زدم.$kPDI'));
      expect(bidiIsolate('دانشجوام.\ndāneshjuam.', base: TextDirection.ltr), '${kRLI}دانشجوام.$kPDI\ndāneshjuam.');
      expect(stripBidi(s), 'これは「قابل نداره」です。');
    });

    test('Latin/Japanese run inside a Persian sentence is wrapped in LRI…PDI, sentence punctuation stays outside', () {
      final s = bidiIsolate('بگویید «bāshe, mersi»!', base: TextDirection.rtl);
      expect(s, 'بگویید «${kLRI}bāshe, mersi$kPDI»!');
      expect(bidiIsolate('واژه‌ی 猫 یعنی گربه.', base: TextDirection.rtl), 'واژه‌ی $kLRI猫$kPDI یعنی گربه.');
    });

    test('text of one script is returned unchanged', () {
      const ja = 'あなたの言葉はどちらですか？';
      expect(identical(bidiIsolate(ja, base: TextDirection.ltr), ja), isTrue);
      const fa = 'زبان شما کدام است؟';
      expect(identical(bidiIsolate(fa, base: TextDirection.rtl), fa), isTrue);
    });
  });

  group('layout', () {
    testWidgets('Japanese in an RTL box: BidiText lays it out LTR, so ？ stays at the end (right)', (t) async {
      final p = await _lay(t, const BidiText('あなたの言葉はどちらですか？', style: _st), TextDirection.rtl);
      expect(p.textDirection, TextDirection.ltr);
      expect(_x(p, '？'), greaterThan(_x(p, 'あ')));
    });

    testWidgets('Finglish in an RTL card: RomanText keeps "!" and "." after the words', (t) async {
      var p = await _lay(t, const RomanText('bāshe, mersi!', style: _st), TextDirection.rtl);
      expect(p.textDirection, TextDirection.ltr);
      expect(_x(p, '!'), greaterThan(_x(p, 'm')));
      p = await _lay(t, const RomanText('na, nemikhām.', style: _st), TextDirection.rtl);
      expect(_x(p, '.'), greaterThan(_x(p, 'n', 1)));
    });

    testWidgets('Persian phrase in a Japanese sentence: 「 left of the phrase, 」 right of it', (t) async {
      final p = await _lay(t, const BidiText('これは「قابل نداره」と言います。', style: _st), TextDirection.ltr);
      expect(p.textDirection, TextDirection.ltr);
      final open = _box(p, '「'), close = _box(p, '」');
      for (final ch in ['ق', 'ا', 'ب', 'ل', 'ن', 'د', 'ر', 'ه']) {
        final b = _box(p, ch);
        expect(b.left, greaterThanOrEqualTo(open.right - 0.5), reason: '$ch after 「');
        expect(b.right, lessThanOrEqualTo(close.left + 0.5), reason: '$ch before 」');
      }
      expect(_box(p, 'と').left, greaterThanOrEqualTo(close.right - 0.5));
      // RTL inside the run: the first word (قابل) is to the right of the second (نداره)
      expect(_box(p, 'ق').left, greaterThan(_box(p, 'ن').left));
    });

    testWidgets('ja-side AI example: 「Persian proverb with ، 」 — brackets outside, words right to left (persianQuote)', (t) async {
      const ph = 'آب که از سر گذشت، چه یک ذرع چه صد ذرع';
      final q = persianQuote('「', ph, '」');
      expect(q, '「\u2067$ph\u2069」');
      // 6 px glyphs: the 40-character line stays on one line in the 380 px box
      final p = await _lay(t, Text(q, style: const TextStyle(fontSize: 6), textDirection: TextDirection.ltr), TextDirection.ltr);
      final open = _box(p, '「'), close = _box(p, '」');
      for (final ch in ['آ', 'گ', '،', 'ص', 'ذ']) {
        final b = _box(p, ch);
        expect(b.left, greaterThanOrEqualTo(open.right - 0.5), reason: '$ch after 「');
        expect(b.right, lessThanOrEqualTo(close.left + 0.5), reason: '$ch before 」');
      }
      // the first word (آب) is at the right end, the last word (ذرع) at the left; the comma sits after گذشت
      expect(_box(p, 'آ').left, greaterThan(_box(p, 'گ').left));
      expect(_box(p, 'گ').left, greaterThan(_box(p, '،').left));
      expect(_box(p, '،').left, greaterThan(_box(p, 'ص').left));
    });

    testWidgets('Persian sentence with an embedded romaji word keeps the word whole and the period at the end (left)', (t) async {
      final p = await _lay(t, const BidiText('بگویید «arigatō» لطفاً.', style: _st), TextDirection.ltr);
      expect(p.textDirection, TextDirection.rtl);
      expect(_x(p, 'g'), greaterThan(_x(p, 'a'))); // the Latin word reads left-to-right
      expect(_x(p, '.'), lessThan(_x(p, 'ل'))); // the sentence period is at the RTL end
    });
  });

  test('digits glued to a Latin code stay with it in a Persian line: N5, N5-01 (not 5N)', () {
    final a = bidiIsolate('خط N5', base: TextDirection.rtl);
    expect(a, 'خط ${kLRI}N5$kPDI');
    final b = bidiIsolate('مقدماتی (حدود N5)', base: TextDirection.rtl);
    expect(b, contains('${kLRI}N5$kPDI'));
    expect(bidiIsolate('درس N5-01 را', base: TextDirection.rtl), contains('${kLRI}N5-01$kPDI'));
    // a number after a space is still its own (neutral) run
    expect(bidiIsolate('mp3 ۱۲', base: TextDirection.rtl), startsWith('${kLRI}mp3$kPDI'));
  });
}
