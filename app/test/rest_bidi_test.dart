// cn-rest: Persian notes that quote a Latin name (JMdict) read right to left with the Latin run isolated, so the
// final period stays at the end of the Persian sentence (slang detail notes).
import 'package:crimson_noir/core/mode/app_side.dart';
import 'package:crimson_noir/core/widgets/bidi_text.dart';
import 'package:crimson_noir/features/slang/slang_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('fa side: reading-check note is RTL with JMdict isolated', (t) async {
    AppSideController.I.debugSet(AppSide.fa); // set() awaits SharedPreferences, which never answers inside testWidgets
    final s = readingCheckFa('jmdict+furigana');
    await t.pumpWidget(MaterialApp(home: Directionality(textDirection: TextDirection.ltr, child: Scaffold(body: BidiText(s)))));
    final w = t.widget<Text>(find.byType(Text));
    expect(w.textDirection, TextDirection.rtl);
    expect(w.data, contains('${kLRI}JMdict$kPDI'));
    expect(w.data!.endsWith('.'), isTrue);
  });
}
