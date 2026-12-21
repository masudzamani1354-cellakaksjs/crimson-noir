import 'package:crimson_noir/romaji/romaji_engine.dart';
import 'package:flutter_test/flutter_test.dart';
void main() {
  final engine = RomajiEngine.instance;
  setUpAll(() async { engine.useWorker = false; await engine.warmUp(); });
  test('probe', () async {
    for (final s in ['明日なら、来られます。', 'あいつ頭いいし', '謝ろうにも会えない。', '暑くて敵わない。', '今から行ったところで、もう遅いです。', '彼が行ったきり、連絡がない。', 'こちらが入り口でございます。', '雨が降りそうだ。', '雨が降ろうが、試合は行う。', '学生時代は、毎日図書館に通ったものだ。', '彼は日本人らしいです。', '明日行くとすれば、何時がいい？', 'これは愛でなくてなんだろう。', '私は絵を描くのが下手です。', '解決する術がない。','いつ金返すんだよ？','２時に開始するものと決まってんだよ']) {
      final r = await engine.convert(s);
      print('$s → ${r.romaji}   | ${r.tokens.map((t) => "${t.surface}:${t.romaji}${t.ambiguous ? "?" : ""}/${t.rule}").join(" ")}');
    }
  });
}
