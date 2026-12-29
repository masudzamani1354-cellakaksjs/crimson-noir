// 学校に通って = kayotte (通う), not tōtte (通る): certain context rule, nothing else changes.
import 'package:crimson_noir/romaji/romaji_core.dart';
import 'package:flutter_test/flutter_test.dart';

CoreToken w(String s, String? r, String rom, {String? pos}) => CoreToken(s, r, rom, false, pos: pos);

void main() {
  test('<school>に通って → かよって', () {
    for (final place in ['高校', '学校', '大学', '会社', '塾']) {
      final ts = [w('俺', 'オレ', 'ore'), w('は', 'ハ', 'wa'), w(place, 'X', 'x'), w('に', 'ニ', 'ni'), w('通ってて', 'トオッテテ', 'tōttete', pos: '動詞')];
      applyContextRules(ts);
      expect(ts.last.reading, 'カヨッテテ', reason: place);
      expect(ts.last.romaji, 'kayottete');
      expect(ts.last.rule, 'kayou-after-place-ni');
    }
  });
  test('other frames are left alone (道を通って stays とおって)', () {
    final ts = [w('道', 'ミチ', 'michi'), w('を', 'ヲ', 'o'), w('通って', 'トオッテ', 'tōtte', pos: '動詞')];
    applyContextRules(ts);
    expect(ts.last.reading, 'トオッテ');
    final ts2 = [w('奥', 'オク', 'oku'), w('に', 'ニ', 'ni'), w('通って', 'トオッテ', 'tōtte', pos: '動詞')];
    applyContextRules(ts2);
    expect(ts2.last.reading, 'トオッテ');
  });
}
