// Kanji level headings are plain Persian, with no "·" (it looks like a Persian zero next to digits)
// and Latin tokens isolated so they never swap places with Persian digits.
import 'package:crimson_noir/features/academy/academy_screen.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the "other kanji" heading and subtitle', () {
    expect(kanjiLevelTitle(0, 395), 'کانجی‌های پرکاربرد دیگر');
    final sub = kanjiLevelSubtitle(0, 395);
    expect(sub, startsWith('۳۹۵ کانجی رایج'));
    expect(sub, contains('نیامده‌اند'));
    expect(sub, isNot(contains('·')));
    expect(sub, isNot(contains('۰۳۹۵')));
  });
  test('JLPT levels', () {
    expect(kanjiLevelTitle(5, 80), contains('ساده‌ترین'));
    expect(kanjiLevelTitle(5, 80), contains('\u2066N5\u2069'));
    expect(kanjiLevelSubtitle(3, 367), startsWith('۳۶۷ کانجی'));
    expect(kanjiLevelTitle(null, 12), '۱۲ نتیجه');
  });
}
